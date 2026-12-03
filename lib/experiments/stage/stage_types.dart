import 'dart:typed_data';

/// Triangles on the GPU.
abstract interface class StageMesh {}

abstract interface class StageTexture {}

/// A vertex and a fragment shader with what they take.
abstract interface class StageProgram {}

/// What [StageProgram] is made from.
class ProgramSpec {
  const ProgramSpec({
    required this.name,
    required this.attributes,
    this.textures = const [],
  });

  /// `bike` stands for `shaders/bike.vert` and `.frag`, which the shader bundle
  /// calls `BikeVertex` and `BikeFragment`. Each has one uniform block, `Frame`,
  /// in the vertex shader.
  final String name;

  /// The vertex inputs in order, with how many floats each has.
  final List<(String, int)> attributes;
  final List<String> textures;

  int get stride => attributes.fold(0, (sum, a) => sum + a.$2);
}

class Draw {
  const Draw({
    required this.program,
    required this.uniforms,
    this.mesh,
    this.vertices,
    this.textures = const [],
    this.writesDepth = true,
  }) : assert((mesh == null) != (vertices == null));

  final StageProgram program;
  final Float32List uniforms;
  final StageMesh? mesh;

  /// Loose triangles that only live for this frame, instead of a [mesh].
  final Float32List? vertices;
  final List<StageTexture> textures;
  final bool writesDepth;
}
