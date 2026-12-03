import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_gpu/gpu.dart' as gpu;

import 'stage_types.dart';

class _Mesh implements StageMesh {
  _Mesh(this.vertices, this.indices, this.indexCount);

  final gpu.DeviceBuffer vertices, indices;
  final int indexCount;
}

class _Texture implements StageTexture {
  _Texture(this.texture);

  final gpu.Texture texture;
}

class _Program implements StageProgram {
  _Program(this.spec, this.pipeline)
    : frame = pipeline.vertexShader.getUniformSlot('Frame'),
      slots = [
        for (final name in spec.textures)
          pipeline.fragmentShader.getUniformSlot(name),
      ];

  final ProgramSpec spec;
  final gpu.RenderPipeline pipeline;
  final gpu.UniformSlot frame;
  final List<gpu.UniformSlot> slots;
}

/// Draws 3D scenes with Flutter GPU: a depth buffer, 4x anti-aliasing, and
/// premultiplied blending.
class Stage {
  Stage._(this._library);

  final gpu.ShaderLibrary _library;

  /// Throws if Flutter GPU is not available.
  static Future<Stage> create() async => Stage._(
    (await gpu.ShaderLibrary.fromAsset(
      'build/shaderbundles/bike.shaderbundle',
    ))!,
  );

  final _scratch = gpu.gpuContext.createHostBuffer();
  final _smooth = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.linear,
    magFilter: gpu.MinMagFilter.linear,
    mipFilter: gpu.MipFilter.linear,
    maxAnisotropy: math.min(8, gpu.gpuContext.maxSamplerAnisotropy),
  );

  gpu.GpuImageSurface? _surface;
  gpu.Texture? _color;
  gpu.Texture? _depth;

  Future<StageProgram> program(ProgramSpec spec) async {
    final name = spec.name[0].toUpperCase() + spec.name.substring(1);
    var offset = 0;
    gpu.VertexAttribute attribute((String, int) input) {
      final (name, size) = input;
      final result = gpu.VertexAttribute(
        name: name,
        format: switch (size) {
          1 => gpu.VertexFormat.float32,
          2 => gpu.VertexFormat.float32x2,
          3 => gpu.VertexFormat.float32x3,
          _ => gpu.VertexFormat.float32x4,
        },
        offsetInBytes: offset,
      );
      offset += size * 4;
      return result;
    }

    return _Program(
      spec,
      gpu.gpuContext.createRenderPipeline(
        _library['${name}Vertex']!,
        _library['${name}Fragment']!,
        vertexLayout: gpu.VertexLayout(
          buffers: [
            gpu.VertexBuffer(
              strideInBytes: spec.stride * 4,
              attributes: [
                for (final input in spec.attributes) attribute(input),
              ],
            ),
          ],
        ),
      ),
    );
  }

  StageMesh mesh(
    StageProgram program,
    Float32List vertices,
    Uint32List indices,
  ) => _Mesh(
    gpu.gpuContext.createDeviceBufferWithCopy(ByteData.sublistView(vertices)),
    gpu.gpuContext.createDeviceBufferWithCopy(ByteData.sublistView(indices)),
    indices.length,
  );

  /// Uploads [image] with a full chain of smaller copies.
  Future<StageTexture> texture(ui.Image image) async {
    final levels = gpu.Texture.fullMipCount(image.width, image.height);
    final texture = gpu.gpuContext.createTexture(
      gpu.StorageMode.hostVisible,
      image.width,
      image.height,
      enableRenderTargetUsage: false,
      mipLevelCount: levels,
    );
    for (var level = 0; level < levels; level++) {
      final recorder = ui.PictureRecorder();
      final width = texture.getMipLevelWidth(level);
      final height = texture.getMipLevelHeight(level);
      ui.Canvas(recorder).drawImageRect(
        image,
        ui.Offset.zero & ui.Size(image.width * 1.0, image.height * 1.0),
        ui.Offset.zero & ui.Size(width * 1.0, height * 1.0),
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      );
      final picture = recorder.endRecording();
      final small = await picture.toImage(width, height);
      final bytes = await small.toByteData();
      texture.overwrite(bytes!, mipLevel: level);
      small.dispose();
      picture.dispose();
    }
    return _Texture(texture);
  }

  /// Renders one frame on a transparent background, in the order of [draws].
  ///
  /// The returned image belongs to the stage.
  ui.Image? render({
    required int width,
    required int height,
    required List<Draw> draws,
  }) {
    final context = gpu.gpuContext;
    final surface = _surface ??= context.createImageSurface(width, height);
    if (surface.width != width || surface.height != height) {
      surface.resize(width, height);
    }
    if (_color?.width != width || _color?.height != height) {
      _color = context.createTexture(
        gpu.StorageMode.deviceTransient,
        width,
        height,
        format: surface.format,
        sampleCount: 4,
        enableShaderReadUsage: false,
      );
      _depth = context.createTexture(
        gpu.StorageMode.deviceTransient,
        width,
        height,
        format: context.defaultDepthStencilFormat,
        sampleCount: 4,
        enableShaderReadUsage: false,
      );
    }

    final frame = surface.acquireNextFrame();
    final commands = context.createCommandBuffer();
    final pass = commands.createRenderPass(
      gpu.RenderTarget.singleColor(
        gpu.ColorAttachment(
          texture: _color!,
          resolveTexture: frame.colorTexture,
          storeAction: gpu.StoreAction.multisampleResolve,
        ),
        depthStencilAttachment: gpu.DepthStencilAttachment(
          texture: _depth!,
          depthClearValue: 1,
        ),
      ),
    );
    _scratch.reset();
    for (final draw in draws) {
      final program = draw.program as _Program;
      pass
        ..clearBindings()
        ..bindPipeline(program.pipeline)
        ..setDepthWriteEnable(draw.writesDepth)
        ..setDepthCompareOperation(gpu.CompareFunction.less)
        ..setColorBlendEnable(true)
        ..setColorBlendEquation(gpu.ColorBlendEquation())
        ..bindUniform(
          program.frame,
          _scratch.emplace(ByteData.sublistView(draw.uniforms)),
        );
      for (final (i, texture) in draw.textures.indexed) {
        pass.bindTexture(
          program.slots[i],
          (texture as _Texture).texture,
          sampler: _smooth,
        );
      }
      if (draw.vertices case final vertices?) {
        if (vertices.isEmpty) continue;
        pass
          ..bindVertexBuffer(_scratch.emplace(ByteData.sublistView(vertices)))
          ..draw(vertices.length ~/ program.spec.stride);
        continue;
      }
      final mesh = draw.mesh! as _Mesh;
      pass
        ..bindVertexBuffer(
          gpu.BufferView(
            mesh.vertices,
            offsetInBytes: 0,
            lengthInBytes: mesh.vertices.sizeInBytes,
          ),
        )
        ..bindIndexBuffer(
          gpu.BufferView(
            mesh.indices,
            offsetInBytes: 0,
            lengthInBytes: mesh.indices.sizeInBytes,
          ),
          gpu.IndexType.int32,
        )
        ..drawIndexed(mesh.indexCount);
    }
    frame.present(commands);
    commands.submit();
    return surface.currentImage;
  }
}
