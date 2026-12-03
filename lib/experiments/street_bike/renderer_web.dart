import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui_web' as ui_web;

import 'package:flutter/services.dart';
import 'package:vector_math/vector_math.dart' as vm;
import 'package:web/web.dart' as web;

import 'camera.dart';
import 'solid.dart';

typedef _GL = web.WebGL2RenderingContext;

/// Draws a [ModelData] with WebGL 2, because Flutter GPU does not run on the
/// web. It uses the same shaders.
class ModelRenderer {
  ModelRenderer._(this._canvas, this._gl, this._frame, this._indexCount);

  static const maxParts = 96;

  /// Throws if WebGL 2 is not available.
  static Future<ModelRenderer> create(
    ModelData model, {
    required ui.Image livery,
    required ui.Image detail,
  }) async {
    final canvas = web.OffscreenCanvas(16, 16);
    final gl = canvas.getContext(
      'webgl2',
      web.WebGLContextAttributes(alpha: true, antialias: true),
    ) as _GL?;
    if (gl == null) throw UnsupportedError('WebGL 2 is not available.');

    final program = gl.createProgram()!;
    for (final (type, name) in [
      (_GL.VERTEX_SHADER, 'bike.vert'),
      (_GL.FRAGMENT_SHADER, 'bike.frag'),
    ]) {
      final shader = gl.createShader(type)!;
      final source = await rootBundle.loadString('shaders/$name');
      gl
        ..shaderSource(
          shader,
          '#version 300 es\nprecision highp float;\nprecision highp int;\n'
          'layout(std140) uniform;\n$source',
        )
        ..compileShader(shader);
      if (!(gl.getShaderParameter(
        shader,
        _GL.COMPILE_STATUS,
      ) as JSBoolean).toDart) {
        throw StateError('$name: ${gl.getShaderInfoLog(shader)}');
      }
      gl.attachShader(program, shader);
    }
    const attributes = [
      ('position', 3),
      ('normal', 3),
      ('color', 4),
      ('material', 4),
      ('uv', 2),
      ('robot', 3),
    ];
    for (final (i, (name, _)) in attributes.indexed) {
      gl.bindAttribLocation(program, i, name);
    }
    gl.linkProgram(program);
    if (!(gl.getProgramParameter(
      program,
      _GL.LINK_STATUS,
    ) as JSBoolean).toDart) {
      throw StateError('${gl.getProgramInfoLog(program)}');
    }

    gl
      ..useProgram(program)
      ..bindBuffer(_GL.ARRAY_BUFFER, gl.createBuffer())
      ..bufferData(_GL.ARRAY_BUFFER, model.vertices.toJS, _GL.STATIC_DRAW)
      ..bindBuffer(_GL.ELEMENT_ARRAY_BUFFER, gl.createBuffer())
      ..bufferData(
        _GL.ELEMENT_ARRAY_BUFFER,
        model.indices.toJS,
        _GL.STATIC_DRAW,
      );
    var offset = 0;
    for (final (i, (_, size)) in attributes.indexed) {
      gl
        ..enableVertexAttribArray(i)
        ..vertexAttribPointer(
          i,
          size,
          _GL.FLOAT,
          false,
          ModelData.floatsPerVertex * 4,
          offset,
        );
      offset += size * 4;
    }
    for (final (unit, (name, image)) in [
      ('livery', livery),
      ('detail', detail),
    ].indexed) {
      final pixels = (await image.toByteData())!;
      gl
        ..activeTexture(_GL.TEXTURE0 + unit)
        ..bindTexture(_GL.TEXTURE_2D, gl.createTexture())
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
      if (gl.getExtension('EXT_texture_filter_anisotropic') != null) {
        const maxAnisotropy = 0x84FF;
        final most = (gl.getParameter(maxAnisotropy) as JSNumber).toDartDouble;
        gl.texParameterf(_GL.TEXTURE_2D, 0x84FE, math.min(8, most));
      }
      gl.uniform1i(gl.getUniformLocation(program, name), unit);
    }

    final frame = gl.createBuffer()!;
    gl
      ..bindBufferBase(_GL.UNIFORM_BUFFER, 0, frame)
      ..uniformBlockBinding(
        program,
        gl.getUniformBlockIndex(program, 'Frame'),
        0,
      )
      ..enable(_GL.DEPTH_TEST)
      ..enable(_GL.BLEND)
      ..blendFunc(_GL.ONE, _GL.ONE_MINUS_SRC_ALPHA)
      ..clearColor(0, 0, 0, 0);
    return ModelRenderer._(canvas, gl, frame, model.indices.length);
  }

  final web.OffscreenCanvas _canvas;
  final _GL _gl;
  final web.WebGLBuffer _frame;
  final int _indexCount;

  ui.Image? _image;

  /// The browser only reads an image when it draws the frame, so the latest few
  /// must live on.
  final _recent = <ui.Image>[];
  bool _busy = false;

  /// Renders one frame on a transparent background.
  ///
  /// [parts] has 12 numbers for each part, as `bike.vert` explains. [night]
  /// darkens the studio, from 0 to 1.
  ///
  /// The browser hands over the image a moment later, so this returns the
  /// previous one. It belongs to the renderer.
  ui.Image? render({
    required int width,
    required int height,
    required vm.Vector3 eye,
    required vm.Vector3 target,
    required double fieldOfView,
    required Float32List parts,
    double night = 0,
  }) {
    if (_busy) return _image;
    if (_canvas.width != width) _canvas.width = width;
    if (_canvas.height != height) _canvas.height = height;
    final uniforms = Float32List(20 + maxParts * 12)
      ..setAll(
        0,
        viewProjection(eye, target, fieldOfView, width / height).storage,
      )
      ..setAll(16, [eye.x, eye.y, eye.z, night])
      ..setAll(20, parts);
    _gl
      ..bindBuffer(_GL.UNIFORM_BUFFER, _frame)
      ..bufferData(_GL.UNIFORM_BUFFER, uniforms.toJS, _GL.DYNAMIC_DRAW)
      ..viewport(0, 0, width, height)
      ..clear(_GL.COLOR_BUFFER_BIT | _GL.DEPTH_BUFFER_BIT)
      ..drawElements(_GL.TRIANGLES, _indexCount, _GL.UNSIGNED_INT, 0);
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
