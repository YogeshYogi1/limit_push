import 'dart:typed_data';

/// Used on web, where dart:ffi does not exist.
const bool nativeStepSupported = false;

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
) => throw UnsupportedError('FFI is not available on this platform');
