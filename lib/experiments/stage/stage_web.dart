import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui_web' as ui_web;

import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

import 'stage_types.dart';

typedef _GL = web.WebGL2RenderingContext;

class _Mesh implements StageMesh {
  _Mesh(this.array, this.indexCount);

  final web.WebGLVertexArrayObject array;
  final int indexCount;
}

class _Texture implements StageTexture {
  _Texture(this.texture);

  final web.WebGLTexture texture;
}

class _Program implements StageProgram {
  _Program(this.spec, this.program);

  final ProgramSpec spec;
  final web.WebGLProgram program;

  /// For the vertices that only live for one frame.
  _Mesh? loose;
  web.WebGLBuffer? looseBuffer;
}

/// Draws 3D scenes with WebGL 2, because Flutter GPU does not run on the web. It
/// uses the same shaders.
class Stage {
  Stage._(this._canvas, this._gl) : _frame = _gl.createBuffer()! {
    _gl
      ..bindBufferBase(_GL.UNIFORM_BUFFER, 0, _frame)
      ..enable(_GL.DEPTH_TEST)
      ..enable(_GL.BLEND)
      ..blendFunc(_GL.ONE, _GL.ONE_MINUS_SRC_ALPHA)
      ..clearColor(0, 0, 0, 0);
  }

  /// Throws if WebGL 2 is not available.
  static Future<Stage> create() async {
    final canvas = web.OffscreenCanvas(16, 16);
    final gl = canvas.getContext(
      'webgl2',
      web.WebGLContextAttributes(alpha: true, antialias: true),
    ) as _GL?;
    if (gl == null) throw UnsupportedError('WebGL 2 is not available.');
    return Stage._(canvas, gl);
  }

  final web.OffscreenCanvas _canvas;
  final _GL _gl;
  final web.WebGLBuffer _frame;

  ui.Image? _image;

  /// The browser only reads an image when it draws the frame, so the latest few
  /// must live on.
  final _recent = <ui.Image>[];
  bool _busy = false;

  Future<StageProgram> program(ProgramSpec spec) async {
    final program = _gl.createProgram()!;
    for (final (type, name) in [
      (_GL.VERTEX_SHADER, '${spec.name}.vert'),
      (_GL.FRAGMENT_SHADER, '${spec.name}.frag'),
    ]) {
      final shader = _gl.createShader(type)!;
      final source = await rootBundle.loadString('shaders/$name');
      _gl
        ..shaderSource(
          shader,
          '#version 300 es\nprecision highp float;\nprecision highp int;\n'
          'layout(std140) uniform;\n$source',
        )
        ..compileShader(shader);
      if (!(_gl.getShaderParameter(
        shader,
        _GL.COMPILE_STATUS,
      ) as JSBoolean).toDart) {
        throw StateError('$name: ${_gl.getShaderInfoLog(shader)}');
      }
      _gl.attachShader(program, shader);
    }
    for (final (i, (name, _)) in spec.attributes.indexed) {
      _gl.bindAttribLocation(program, i, name);
    }
    _gl.linkProgram(program);
    if (!(_gl.getProgramParameter(
      program,
      _GL.LINK_STATUS,
    ) as JSBoolean).toDart) {
      throw StateError('${_gl.getProgramInfoLog(program)}');
    }
    _gl
      ..useProgram(program)
      ..uniformBlockBinding(
        program,
        _gl.getUniformBlockIndex(program, 'Frame'),
        0,
      );
    for (final (unit, name) in spec.textures.indexed) {
      _gl.uniform1i(_gl.getUniformLocation(program, name), unit);
    }
    return _Program(spec, program);
  }

  web.WebGLVertexArrayObject _array(ProgramSpec spec, web.WebGLBuffer buffer) {
    final array = _gl.createVertexArray()!;
    _gl
      ..bindVertexArray(array)
      ..bindBuffer(_GL.ARRAY_BUFFER, buffer);
    var offset = 0;
    for (final (i, (_, size)) in spec.attributes.indexed) {
      _gl
        ..enableVertexAttribArray(i)
        ..vertexAttribPointer(
          i,
          size,
          _GL.FLOAT,
          false,
          spec.stride * 4,
          offset,
        );
      offset += size * 4;
    }
    return array;
  }

  StageMesh mesh(
    StageProgram program,
    Float32List vertices,
    Uint32List indices,
  ) {
    final array = _array((program as _Program).spec, _gl.createBuffer()!);
    _gl
      ..bufferData(_GL.ARRAY_BUFFER, vertices.toJS, _GL.STATIC_DRAW)
      ..bindBuffer(_GL.ELEMENT_ARRAY_BUFFER, _gl.createBuffer())
      ..bufferData(_GL.ELEMENT_ARRAY_BUFFER, indices.toJS, _GL.STATIC_DRAW)
      ..bindVertexArray(null);
    return _Mesh(array, indices.length);
  }

  Future<StageTexture> texture(ui.Image image) async {
    final pixels = (await image.toByteData())!;
    final texture = _gl.createTexture()!;
    _gl
      ..bindTexture(_GL.TEXTURE_2D, texture)
      ..texImage2D(
        _GL.TEXTURE_2D,
        0,
        _GL.RGBA8,
        image.width.toJS,
        image.height.toJS,
        0.toJS,
        _GL.RGBA,
        _GL.UNSIGNED_BYTE,
        pixels.buffer.asUint8List().toJS,
      )
      ..generateMipmap(_GL.TEXTURE_2D)
      ..texParameteri(
        _GL.TEXTURE_2D,
        _GL.TEXTURE_MIN_FILTER,
        _GL.LINEAR_MIPMAP_LINEAR,
      );
    // The same sharpness at a slant as on the other platforms.
    if (_gl.getExtension('EXT_texture_filter_anisotropic') != null) {
      final most = (_gl.getParameter(0x84FF) as JSNumber).toDartDouble;
      _gl.texParameterf(_GL.TEXTURE_2D, 0x84FE, math.min(8, most));
    }
    return _Texture(texture);
  }

  /// Renders one frame on a transparent background, in the order of [draws].
  ///
  /// The browser hands over the image a moment later, so this returns the
  /// previous one. It belongs to the stage.
  ui.Image? render({
    required int width,
    required int height,
    required List<Draw> draws,
  }) {
    if (_busy) return _image;
    if (_canvas.width != width) _canvas.width = width;
    if (_canvas.height != height) _canvas.height = height;
    _gl
      ..viewport(0, 0, width, height)
      ..depthMask(true)
      ..clear(_GL.COLOR_BUFFER_BIT | _GL.DEPTH_BUFFER_BIT);
    for (final draw in draws) {
      final program = draw.program as _Program;
      _gl
        ..useProgram(program.program)
        ..depthMask(draw.writesDepth)
        ..bindBuffer(_GL.UNIFORM_BUFFER, _frame)
        ..bufferData(_GL.UNIFORM_BUFFER, draw.uniforms.toJS, _GL.DYNAMIC_DRAW);
      for (final (unit, texture) in draw.textures.indexed) {
        _gl
          ..activeTexture(_GL.TEXTURE0 + unit)
          ..bindTexture(_GL.TEXTURE_2D, (texture as _Texture).texture);
      }
      if (draw.vertices case final vertices?) {
        if (vertices.isEmpty) continue;
        final buffer = program.looseBuffer ??= _gl.createBuffer()!;
        final loose = program.loose ??= _Mesh(_array(program.spec, buffer), 0);
        _gl
          ..bindVertexArray(loose.array)
          ..bindBuffer(_GL.ARRAY_BUFFER, buffer)
          ..bufferData(_GL.ARRAY_BUFFER, vertices.toJS, _GL.DYNAMIC_DRAW)
          ..drawArrays(
            _GL.TRIANGLES,
            0,
            vertices.length ~/ program.spec.stride,
          );
        continue;
      }
      final mesh = draw.mesh! as _Mesh;
      _gl
        ..bindVertexArray(mesh.array)
        ..drawElements(_GL.TRIANGLES, mesh.indexCount, _GL.UNSIGNED_INT, 0);
    }
    _gl.bindVertexArray(null);
    unawaited(_handOver(_canvas.transferToImageBitmap()));
    return _image;
  }

  Future<void> _handOver(web.ImageBitmap bitmap) async {
    _busy = true;
    try {
      final next = await ui_web.createImageFromImageBitmap(bitmap);
      _image = next;
      _recent.add(next);
      if (_recent.length > 4) _recent.removeAt(0).dispose();
    } finally {
      _busy = false;
    }
  }
}
