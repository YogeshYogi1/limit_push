import 'package:pigeon/pigeon.dart';

// Uses Pigeon's native interop: ffigen for Swift and jnigen for Kotlin, rather
// than platform channels. After changing this file, see "Pigeon" in README.md.
@ConfigurePigeon(
  PigeonOptions(
    appDirectory: './',
    dartOut: 'lib/simulation/particles_api.g.dart',
    swiftOut: 'darwin/ParticlesApi.g.swift',
    swiftOptions: SwiftOptions(useFfi: true, ffiModuleName: 'Runner'),
    kotlinOut:
        'android/app/src/main/kotlin/com/example/limit_push/ParticlesApi.g.kt',
    kotlinOptions: KotlinOptions(
      package: 'com.example.limit_push',
      useJni: true,
      jniClassPaths: <String>['build/app/tmp/kotlin-classes/release'],
    ),
    dartPackageName: 'limit_push',
  ),
)
@HostApi()
abstract class ParticlesHostApi {
  /// Buffers are little-endian float32, as bytes. They are separate arguments,
  /// not fields of a data class, so that they cross the boundary directly.
  ///
  /// Returns the new transforms followed by the new velocities.
  Uint8List step(
    Uint8List transforms,
    Uint8List velocities,
    int count,
    double dt,
    double width,
    double height,
    double ax,
    double ay,
    double attraction,
  );
}
