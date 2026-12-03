import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:vector_math/vector_math.dart' as vm;

import '../stage/stage.dart';
import 'camera.dart';
import 'solid.dart';

/// Draws a [ModelData] with the bike's shaders.
class ModelRenderer {
  ModelRenderer._(this.stage, this._program, this._mesh, this._textures);

  static const maxParts = 96;

  static const _spec = ProgramSpec(
    name: 'bike',
    attributes: [
      ('position', 3),
      ('normal', 3),
      ('color', 4),
      ('material', 4),
      ('uv', 2),
      ('robot', 3),
    ],
    textures: ['livery', 'detail'],
  );

  /// Throws if the device cannot draw in 3D.
  static Future<ModelRenderer> create(
    ModelData model, {
    required ui.Image livery,
    required ui.Image detail,
  }) async {
    final stage = await Stage.create();
    final program = await stage.program(_spec);
    return ModelRenderer._(
      stage,
      program,
      stage.mesh(program, model.vertices, model.indices),
      [await stage.texture(livery), await stage.texture(detail)],
    );
  }

  final Stage stage;
  final StageProgram _program;
  final StageMesh _mesh;
  final List<StageTexture> _textures;

  /// Uploads another model that uses the same shaders and textures.
  StageMesh upload(ModelData model) =>
      stage.mesh(_program, model.vertices, model.indices);

  /// Draws the bike, or another [mesh], as seen from [eye] through [matrix].
  ///
  /// [parts] has 12 numbers for each part, as `bike.vert` explains. [night]
  /// darkens the studio, from 0 to 1. [paint] replaces the red of the graphics,
  /// and [streak] is where the light of a street lamp runs along the bike.
  Draw draw({
    required vm.Matrix4 matrix,
    required vm.Vector3 eye,
    required Float32List parts,
    double night = 0,
    ui.Color? paint,
    double streak = 0,
    StageMesh? mesh,
  }) => Draw(
    program: _program,
    mesh: mesh ?? _mesh,
    textures: _textures,
    uniforms: Float32List(24 + maxParts * 12)
      ..setAll(0, matrix.storage)
      ..setAll(16, [eye.x, eye.y, eye.z, night])
      ..setAll(20, [
        paint == null ? -1 : paint.r,
        paint?.g ?? 0,
        paint?.b ?? 0,
        streak,
      ])
      ..setAll(24, parts),
  );

  /// Renders the bike alone on a transparent background.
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
  }) => stage.render(
    width: width,
    height: height,
    draws: [
      draw(
        matrix: viewProjection(eye, target, fieldOfView, width / height),
        eye: eye,
        parts: parts,
        night: night,
      ),
    ],
  );
}
