#include <math.h>
#include <stdint.h>

// Must stay in step with stepParticlesDart in lib/simulation/step_dart.dart.
//
// transforms: [scos, ssin, x, y] per particle. velocities: [vx, vy].
// The loop is branch-free so clang can vectorize it. scos and ssin are written
// back unchanged because that lets it use whole-vector interleaved stores.
__attribute__((visibility("default"))) void limit_push_step_particles(
    float *restrict transforms, float *restrict velocities, int32_t count,
    float dt, float width, float height, float ax, float ay,
    float attraction) {
  const float impulse = attraction * dt;
  for (int32_t i = 0; i < count; i++) {
    float *t = transforms + (intptr_t)i * 4;
    float *v = velocities + (intptr_t)i * 2;
    const float scos = t[0];
    const float ssin = t[1];
    float x = t[2];
    float y = t[3];
    float vx = v[0];
    float vy = v[1];

    const float dx = ax - x;
    const float dy = ay - y;
    const float pull = impulse / (sqrtf(dx * dx + dy * dy) + 1.0f);
    vx += dx * pull;
    vy += dy * pull;

    x += vx * dt;
    y += vy * dt;

    const float speed_x = fabsf(vx);
    const float speed_y = fabsf(vy);
    vx = x < 0.0f ? speed_x : (x > width ? -speed_x : vx);
    vy = y < 0.0f ? speed_y : (y > height ? -speed_y : vy);
    x = x < 0.0f ? 0.0f : (x > width ? width : x);
    y = y < 0.0f ? 0.0f : (y > height ? height : y);

    t[0] = scos;
    t[1] = ssin;
    t[2] = x;
    t[3] = y;
    v[0] = vx;
    v[1] = vy;
  }
}
