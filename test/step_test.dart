import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:limit_push/simulation/step.dart';

void main() {
  for (final attraction in [0.0, 900.0]) {
    test('C and Dart steps agree (attraction $attraction)', () {
      const count = 1003; // Not a multiple of the SIMD width.
      const capacity = count + 5; // The tail must stay untouched.
      final random = math.Random(1);
      final t = Float32List(capacity * 4);
      final v = Float32List(capacity * 2);
      for (var i = 0; i < capacity; i++) {
        t[i * 4] = 0.4;
        t[i * 4 + 2] = random.nextDouble() * 800;
        t[i * 4 + 3] = random.nextDouble() * 600;
        v[i * 2] = random.nextDouble() * 2000 - 1000;
        v[i * 2 + 1] = random.nextDouble() * 2000 - 1000;
      }
      final tNative = Float32List.fromList(t);
      final vNative = Float32List.fromList(v);

      // One step at a time from identical state, so float32 vs float64
      // rounding cannot accumulate.
      for (var step = 0; step < 50; step++) {
        tNative.setAll(0, t);
        vNative.setAll(0, v);
        stepParticlesDart(t, v, count, 1 / 60, 800, 600, 300, 200, attraction);
        stepParticlesNative(
          tNative,
          vNative,
          count,
          1 / 60,
          800,
          600,
          300,
          200,
          attraction,
        );
        for (var i = 0; i < t.length; i++) {
          expect(tNative[i], closeTo(t[i], 0.01), reason: 'transform $i');
        }
        for (var i = 0; i < v.length; i++) {
          expect(vNative[i], closeTo(v[i], 0.01), reason: 'velocity $i');
        }
      }
    });
  }
}
