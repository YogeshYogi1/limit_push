import 'dart:math' as math;
import 'dart:typed_data';

/// Advances [count] particles by [dt] seconds, in place.
///
/// [transforms] holds `[scos, ssin, x, y]` per particle and [velocities] holds
/// `[vx, vy]`. Particles are pulled towards ([ax], [ay]) unless [attraction] is
/// zero. Must stay in step with src/particles.c.
void stepParticlesDart(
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
  final pulling = attraction != 0;
  for (var i = 0; i < count; i++) {
    final v = i * 2;
    final t = i * 4 + 2;
    var x = transforms[t];
    var y = transforms[t + 1];
    var vx = velocities[v];
    var vy = velocities[v + 1];

    if (pulling) {
      final dx = ax - x;
      final dy = ay - y;
      final pull = attraction * dt / (math.sqrt(dx * dx + dy * dy) + 1);
      vx += dx * pull;
      vy += dy * pull;
    }

    x += vx * dt;
    y += vy * dt;
    if (x < 0 || x > width) {
      vx = x < 0 ? vx.abs() : -vx.abs();
      x = x.clamp(0, width);
    }
    if (y < 0 || y > height) {
      vy = y < 0 ? vy.abs() : -vy.abs();
      y = y.clamp(0, height);
    }

    transforms[t] = x;
    transforms[t + 1] = y;
    velocities[v] = vx;
    velocities[v + 1] = vy;
  }
}
