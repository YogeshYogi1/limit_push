import 'dart:ffi';
import 'dart:typed_data';

const bool nativeStepSupported = true;

@Native<
  Void Function(
    Pointer<Float>,
    Pointer<Float>,
    Int32,
    Float,
    Float,
    Float,
    Float,
    Float,
    Float,
  )
>(symbol: 'limit_push_step_particles', isLeaf: true)
external void _step(
  Pointer<Float> transforms,
  Pointer<Float> velocities,
  int count,
  double dt,
  double width,
  double height,
  double ax,
  double ay,
  double attraction,
);

/// Runs the simulation in C (src/particles.c), directly on the Dart buffers.
void stepParticlesNative(
  Float32List transforms,
  Float32List velocities,
  int count,
  double dt,
  double width,
  double height,
  double ax,
  double ay,
  double attraction,
) {
  // `.address` is allowed because the call is a leaf: nothing is copied.
  _step(
    transforms.address,
    velocities.address,
    count,
    dt,
    width,
    height,
    ax,
    ay,
    attraction,
  );
}
