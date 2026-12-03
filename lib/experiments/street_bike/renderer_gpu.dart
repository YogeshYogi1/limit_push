import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:vector_math/vector_math.dart' as vm;

import 'camera.dart';
import 'solid.dart';

/// Draws a [ModelData] with Flutter GPU: depth buffer, 4x anti-aliasing and
/// our own shaders.
class ModelRenderer {
  ModelRenderer._(this._pipeline, this._livery, this._detail, ModelData model)
    : _indexCount = model.indices.length,
      _vertices = gpu.gpuContext.createDeviceBufferWithCopy(
        ByteData.sublistView(model.vertices),
      ),
      _indices = gpu.gpuContext.createDeviceBufferWithCopy(
        ByteData.sublistView(model.indices),
      );

  static const maxParts = 96;

  /// Throws if Flutter GPU is not available.
  static Future<ModelRenderer> create(
    ModelData model, {
    required ui.Image livery,
    required ui.Image detail,
  }) async {
    final context = gpu.gpuContext;
    final library = (await gpu.ShaderLibrary.fromAsset(
      'build/shaderbundles/bike.shaderbundle',
    ))!;
    final pipeline = context.createRenderPipeline(
      library['BikeVertex']!,
      library['BikeFragment']!,
      vertexLayout: const gpu.VertexLayout(
        buffers: [
          gpu.VertexBuffer(
            strideInBytes: ModelData.floatsPerVertex * 4,
            attributes: [
              gpu.VertexAttribute(
                name: 'position',
                format: gpu.VertexFormat.float32x3,
                offsetInBytes: 0,
              ),
              gpu.VertexAttribute(
                name: 'normal',
                format: gpu.VertexFormat.float32x3,
                offsetInBytes: 12,
              ),
              gpu.VertexAttribute(
                name: 'color',
                format: gpu.VertexFormat.float32x4,
                offsetInBytes: 24,
              ),
              gpu.VertexAttribute(
                name: 'material',
                format: gpu.VertexFormat.float32x4,
                offsetInBytes: 40,
              ),
              gpu.VertexAttribute(
                name: 'uv',
                format: gpu.VertexFormat.float32x2,
                offsetInBytes: 56,
              ),
              gpu.VertexAttribute(
                name: 'robot',
                format: gpu.VertexFormat.float32x3,
                offsetInBytes: 64,
              ),
            ],
          ),
        ],
      ),
    );
    return ModelRenderer._(
      pipeline,
      await _texture(livery),
      await _texture(detail),
      model,
    );
  }

  final gpu.RenderPipeline _pipeline;
  final gpu.Texture _livery;
  final gpu.Texture _detail;
  final gpu.DeviceBuffer _vertices;
  final gpu.DeviceBuffer _indices;
  final int _indexCount;
  final _uniforms = gpu.gpuContext.createHostBuffer(blockLengthInBytes: 16384);

  final _smooth = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.linear,
    magFilter: gpu.MinMagFilter.linear,
    mipFilter: gpu.MipFilter.linear,
    maxAnisotropy: math.min(8, gpu.gpuContext.maxSamplerAnisotropy),
  );

  gpu.GpuImageSurface? _surface;
  gpu.Texture? _color;
  gpu.Texture? _depth;

  /// Uploads [image] with a full chain of smaller copies.
  static Future<gpu.Texture> _texture(ui.Image image) async {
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
    return texture;
  }

  /// Renders one frame on a transparent background.
  ///
  /// [parts] has 12 numbers for each part, as `bike.vert` explains. [night] darkens the
  /// studio, from 0 to 1.
  ///
  /// The returned image belongs to the renderer.
  ui.Image? render({
    required int width,
    required int height,
    required vm.Vector3 eye,
    required vm.Vector3 target,
    required double fieldOfView,
    required Float32List parts,
    double night = 0,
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

    final matrix = viewProjection(eye, target, fieldOfView, width / height);
    _uniforms.reset();
    final uniforms = _uniforms.emplace(
      ByteData.sublistView(
        Float32List(20 + maxParts * 12)
          ..setAll(0, matrix.storage)
          ..setAll(16, [eye.x, eye.y, eye.z, night])
          ..setAll(20, parts),
      ),
    );
    pass
      ..bindPipeline(_pipeline)
      ..setDepthWriteEnable(true)
      ..setDepthCompareOperation(gpu.CompareFunction.less)
      ..setColorBlendEnable(true)
      ..setColorBlendEquation(gpu.ColorBlendEquation())
      ..bindVertexBuffer(
        gpu.BufferView(
          _vertices,
          offsetInBytes: 0,
          lengthInBytes: _vertices.sizeInBytes,
        ),
      )
      ..bindIndexBuffer(
        gpu.BufferView(
          _indices,
          offsetInBytes: 0,
          lengthInBytes: _indices.sizeInBytes,
        ),
        gpu.IndexType.int32,
      )
      ..bindUniform(_pipeline.vertexShader.getUniformSlot('Frame'), uniforms)
      ..bindTexture(
        _pipeline.fragmentShader.getUniformSlot('livery'),
        _livery,
        sampler: _smooth,
      )
      ..bindTexture(
        _pipeline.fragmentShader.getUniformSlot('detail'),
        _detail,
        sampler: _smooth,
      )
      ..drawIndexed(_indexCount);
    frame.present(commands);
    commands.submit();
    return surface.currentImage;
  }
}
