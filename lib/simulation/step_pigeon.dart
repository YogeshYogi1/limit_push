import 'dart:typed_data';

import 'particles_api.g.dart';

/// Null on platforms where the host app has not registered an implementation.
final _api = ParticlesHostApiForNativeInterop.getInstance();

/// Runs the simulation in Swift (through ffigen) or Kotlin (through jnigen),
/// using Pigeon's native interop rather than platform channels.
///
/// The call is synchronous, but unlike the plain FFI version it copies: the
/// buffers are converted for the platform and the result is copied back.
void stepParticlesPigeon(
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
  final api = _api;
  if (api == null) {
    throw StateError('ParticlesHostApi is not registered on this platform');
  }
  final transformsLength = count * 4;
  final velocitiesLength = count * 2;
  final result = api.step(
    Uint8List.sublistView(transforms, 0, transformsLength),
    Uint8List.sublistView(velocities, 0, velocitiesLength),
    count,
    dt,
    width,
    height,
    ax,
    ay,
    attraction,
  );
  final floats = Float32List.sublistView(result);
  transforms.setRange(0, transformsLength, floats);
  velocities.setRange(0, velocitiesLength, floats, transformsLength);
}
