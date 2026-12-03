// Run with: flutter test integration_test -d <simulator-id>
// ignore_for_file: avoid_print
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:limit_push/simulation/step.dart';
import 'package:limit_push/simulation/step_pigeon.dart';

(Float32List, Float32List) _particles(int count) {
  final random = math.Random(1);
  final t = Float32List(count * 4);
  final v = Float32List(count * 2);
  for (var i = 0; i < count; i++) {
    t[i * 4] = 0.4;
    t[i * 4 + 2] = random.nextDouble() * 800;
    t[i * 4 + 3] = random.nextDouble() * 600;
    v[i * 2] = random.nextDouble() * 2000 - 1000;
    v[i * 2 + 1] = random.nextDouble() * 2000 - 1000;
  }
  return (t, v);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Pigeon and Dart steps agree', (_) async {
    for (final pull in [0.0, 900.0]) {
      final (t, v) = _particles(1003);
      final tPigeon = Float32List.fromList(t);
      final vPigeon = Float32List.fromList(v);
      stepParticlesDart(t, v, 1000, 1 / 60, 800, 600, 300, 200, pull);
      stepParticlesPigeon(
        tPigeon,
        vPigeon,
        1000,
        1 / 60,
        800,
        600,
        300,
        200,
        pull,
      );
      for (var i = 0; i < t.length; i++) {
        expect(tPigeon[i], closeTo(t[i], 0.01));
      }
      for (var i = 0; i < v.length; i++) {
        expect(vPigeon[i], closeTo(v[i], 0.01));
      }
    }
  });

  testWidgets('timings', (_) async {
    for (final count in [10000, 50000, 200000]) {
      for (final (name, step) in [
        ('Dart', stepParticlesDart),
        ('FFI', stepParticlesNative),
        ('Pigeon', stepParticlesPigeon),
      ]) {
        final (t, v) = _particles(count);
        void run(int steps) {
          for (var i = 0; i < steps; i++) {
            step(t, v, count, 1 / 60, 800, 600, 300, 200, 900);
          }
        }

        run(20);
        final watch = Stopwatch()..start();
        run(100);
        final ms = watch.elapsedMicroseconds / 100 / 1000;
        print('TIMING $count $name: ${ms.toStringAsFixed(2)} ms');
      }
    }
  });
}
