// A wet city at night. In metres. The kinds must match `Surface` in city.dart.

in vec3 v_position;
in vec3 v_normal;
in vec4 v_color;
in vec2 v_uv;
in vec4 v_camera;
in vec4 v_lamp;
in vec3 v_ahead;
in vec3 v_tint;

out vec4 frag_color;

const vec3 HAZE = vec3(0.034, 0.030, 0.072);
const float LAMP_GAP = 36.0;

float hash(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * 0.1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

vec3 neon(float seed) {
  float h = fract(seed * 7.13);
  if (h < 0.25) return vec3(1.0, 0.10, 0.42);
  if (h < 0.50) return vec3(0.05, 0.72, 1.0);
  if (h < 0.70) return vec3(1.0, 0.42, 0.06);
  if (h < 0.86) return vec3(0.55, 0.20, 1.0);
  return vec3(0.12, 1.0, 0.45);
}

vec3 lamp_color(float index) {
  return mix(vec3(1.0, 0.62, 0.28), vec3(0.75, 0.88, 1.0),
             step(0.5, fract(floor(index / 6.0) * 0.5)));
}

// The light of the street lamps at a place on the road.
vec3 street(vec2 at) {
  float index = floor(at.y / LAMP_GAP + 0.5);
  float along = at.y - index * LAMP_GAP;
  vec2 d = vec2(abs(at.x) - 6.0, along);
  return lamp_color(index) * (0.05 + 1.9 * exp(-dot(d, d) / 70.0));
}

// What a wet road mirrors: lamps overhead, and neon on both sides.
vec3 mirrored(vec2 at, vec3 r) {  // r: right, up, along
  vec3 c = vec3(0.0);
  float rise = max(r.y, 0.015);
  vec2 hit = at + r.xz / rise * 8.2;
  float index = floor(hit.y / LAMP_GAP + 0.5);
  vec2 d = vec2(abs(hit.x) - 6.3, hit.y - index * LAMP_GAP);
  // Small waves stretch each light towards the eye.
  float spread = 2.6 + 0.9 / rise;
  float wide = 0.6 + 0.10 / rise;
  c += lamp_color(index) * 3.4 *
       exp(-d.x * d.x / (wide * wide) - d.y * d.y / (spread * spread)) *
       smoothstep(260.0, 60.0, length(hit - at));
  float side = r.x < 0.0 ? -1.0 : 1.0;
  float reach = (11.0 - side * at.x) / max(abs(r.x), 0.02);
  float height = r.y * reach;
  float z = (at.y + r.z * reach) / 7.0;
  vec3 neons = vec3(0.0);
  for (int i = 0; i < 2; i++) {  // Two shops, so that they run into each other.
    float shop = floor(z - 0.5) + float(i);
    float near = 1.0 - smoothstep(0.15, 1.0, abs(z - shop - 0.5));
    neons += neon(hash(vec2(shop, side * 3.0 + 9.0))) * near *
             step(0.35, hash(vec2(shop, side * 3.0)));
  }
  float tall = (height - 3.6) / 2.6;
  c += neons * 0.75 * exp(-tall * tall) * smoothstep(120.0, 12.0, reach);
  return c;
}

void main() {
  int kind = int(v_color.a + 0.5);

  if (kind == 6) {  // A glow. It only adds light.
    float d = length(v_uv);
    float far = length(v_position - v_camera.xyz);
    float a = pow(max(1.0 - d, 0.0), 2.4) * v_normal.x * exp(-far / 420.0);
    frag_color = vec4(v_color.rgb * a, 0.0);
    return;
  }
  if (kind == 9) {  // Smoke.
    float a = pow(max(1.0 - length(v_uv), 0.0), 1.3) * v_normal.x;
    frag_color = vec4(v_color.rgb * a, a);
    return;
  }

  vec3 to_eye = v_camera.xyz - v_position;
  float far = length(to_eye);
  vec3 view = to_eye / far;
  vec3 n = normalize(v_normal);
  vec3 albedo = v_color.rgb;
  vec3 c = vec3(0.0);
  vec3 up = vec3(0.0, 1.0, 0.0);
  float shine = 0.0;

  // The headlamp.
  vec3 from = v_position - v_lamp.xyz;
  float reach = max(length(from), 0.5);
  float cone = smoothstep(0.80, 0.985, dot(from / reach, v_ahead));
  vec3 beam = vec3(0.92, 0.96, 1.0) * cone * v_lamp.w *
              smoothstep(75.0, 8.0, reach) * 0.9;

  if (kind == 1 || kind == 4) {  // Road and pavement. The normal points along.
    vec3 along = n;
    vec3 right = normalize(cross(along, up));
    float grain = noise(v_uv * 9.0) * 0.5 + noise(v_uv * 41.0) * 0.5;
    float fine = smoothstep(70.0, 10.0, far);
    albedo *= 1.0 + (grain - 0.5) * 0.7 * fine;
    float puddle = smoothstep(0.42, 0.72, noise(v_uv * vec2(0.5, 0.16)) * 0.7 +
                                              noise(v_uv * 1.1) * 0.3);
    float paint = 0.0;
    if (kind == 1) {
      float x = abs(v_uv.x);
      float soft = 0.02 + far * 0.0012;
      paint = smoothstep(0.07 + soft, 0.07, abs(x - 5.9));
      float dash = step(fract(v_uv.y / 9.0), 0.42);
      paint = max(paint, smoothstep(0.06 + soft, 0.06, abs(x - 2.0)) * dash);
      // Worn by tyres.
      paint *= 0.55 + 0.45 * noise(v_uv * 3.0);
      albedo = mix(albedo, vec3(0.5), paint);
      albedo *= 1.0 - 0.22 * smoothstep(0.9, 0.2, abs(abs(x - 0.0) - 3.2));
      // The line where the race starts.
      if (v_uv.y < 1.6) {
        float check = mod(floor(v_uv.x / 0.4) + floor(v_uv.y / 0.4), 2.0);
        albedo = mix(vec3(0.02), vec3(0.7), check);
      }
    } else {
      vec2 tile = abs(fract(v_uv / 0.6) - 0.5);
      albedo *= 1.0 - 0.5 * fine * smoothstep(0.46, 0.5, max(tile.x, tile.y));
    }
    c = albedo * (street(v_uv) + vec3(0.05, 0.05, 0.09) + beam * 1.5);
    vec2 ripple = (vec2(noise(v_uv * 5.0), noise(v_uv * 5.0 + 31.0)) - 0.5) *
                  mix(0.11, 0.012, puddle) * fine;
    vec3 r = vec3(-dot(view, right) + ripple.x, abs(view.y),
                  -dot(view, along) + ripple.y);
    float fresnel = 0.05 + 0.95 * pow(1.0 - clamp(view.y, 0.0, 1.0), 4.0);
    float wet = mix(0.30, 0.90, puddle) * (kind == 1 ? 1.0 : 0.4);
    c += mirrored(v_uv, r) * fresnel * wet;
    c += HAZE * fresnel * wet * 2.0;
  } else if (kind == 2) {  // Shines by itself.
    c = albedo * 2.4;
  } else if (kind == 3) {  // A facade. uv: metres along and up.
    // Rounded, because it must be the same all over the wall.
    float seed = floor(v_color.r * 911.0 + 0.5) + floor(v_color.b * 373.0 + 0.5);
    seed = mod(seed, 97.0);
    vec2 cell = floor(v_uv / vec2(1.9, 3.1));
    vec2 in_cell = fract(v_uv / vec2(1.9, 3.1));
    float window = step(0.14, in_cell.x) * step(in_cell.x, 0.86) *
                   step(0.24, in_cell.y) * step(in_cell.y, 0.84);
    float h = hash(cell + seed);
    float lit = step(0.70, h) * window;
    vec3 glass = mix(vec3(1.0, 0.66, 0.32), vec3(0.62, 0.82, 1.0),
                     step(0.82, fract(h * 13.0)));
    float curtain = 0.35 + 0.65 * hash(cell * 1.7 + seed);
    float frame = step(0.05, in_cell.x) * step(in_cell.x, 0.95) *
                  step(0.16, in_cell.y) * step(in_cell.y, 0.90);
    c = albedo * (0.05 + 0.85 * exp(-v_uv.y / 6.0) + beam) *
        (1.0 - 0.45 * frame + 0.2 * step(in_cell.y, 0.06));
    c = mix(c, vec3(0.012, 0.016, 0.03), window);
    float blend = smoothstep(260.0, 90.0, far);
    c = mix(vec3(0.07, 0.06, 0.08), c + glass * lit * curtain * (0.55 + 0.6 * in_cell.y), blend);
    if (v_uv.y < 4.6) {  // Shops with bright signs.
      float shop = floor(v_uv.x / 7.0);
      float sx = fract(v_uv.x / 7.0);
      float open = step(0.4, hash(vec2(shop, seed)));
      vec3 sign = neon(hash(vec2(shop, seed + 5.0)));
      float inside = step(0.06, sx) * step(sx, 0.94) * step(0.3, v_uv.y) *
                     step(v_uv.y, 3.2);
      float board = step(0.04, sx) * step(sx, 0.96) * step(3.4, v_uv.y) *
                    step(v_uv.y, 4.3);
      float letters = step(0.45, hash(floor(vec2(v_uv.x * 3.0, shop + seed)))) *
                      step(0.2, fract(v_uv.x * 3.0)) * step(3.6, v_uv.y) *
                      step(v_uv.y, 4.1);
      // Shelves with things on them, and window frames.
      vec2 shelf = v_uv / vec2(0.35, 0.72);
      float thing = hash(floor(shelf) + seed);
      float on = step(fract(shelf.y), 0.25 + 0.55 * thing) *
                 step(0.12, fract(shelf.x)) * smoothstep(60.0, 25.0, far);
      vec3 goods = mix(vec3(1.0, 0.78, 0.5), sign, 0.25) *
                   (0.30 + 0.45 * v_uv.y / 3.2);
      goods *= mix(vec3(1.0), 0.15 + 0.7 * neon(thing * 3.1), on * 0.75);
      goods *= step(0.03, abs(fract(v_uv.x / 1.75) - 0.5));
      c = albedo * 0.2;
      c += open * (inside * goods * 0.8 + board * sign * 0.22 +
                   letters * (sign + 0.3) * 2.2);
    }
  } else if (kind == 5) {  // Painted: cars.
    vec3 body = albedo * v_tint;
    float f = 0.04 + 0.96 * pow(1.0 - max(dot(n, view), 0.0), 5.0);
    vec3 r = reflect(-view, n);
    float strip = smoothstep(0.25, 0.0, abs(r.y - 0.55)) +
                  0.5 * smoothstep(0.1, 0.0, abs(r.y - 0.15));
    c = body * (0.18 + 0.5 * max(n.y, 0.0) + 1.6 * beam);
    c += vec3(0.9, 0.75, 0.6) * strip * (f + 0.07);
  } else if (kind == 7) {  // A sign of light. uv: 0 to 1, color: its seed.
    vec2 q = v_uv;
    vec3 a = neon(v_color.r);
    vec3 b = neon(v_color.g);
    float frame = step(0.93, max(abs(q.x - 0.5), abs(q.y - 0.5)) * 2.0);
    float bars = step(0.5, fract(q.x * 6.0 + sin(q.y * 8.0 + v_camera.w) * 0.4 +
                                 v_camera.w * 0.3 * (v_color.b - 0.5)));
    c = mix(a * 0.16, b, bars * step(0.2, q.y) * step(q.y, 0.8)) + frame * a;
    c *= 1.15;
  } else if (kind == 8) {  // Arrows on the outside of a bend.
    float arrow = fract(v_uv.x / 1.6 + abs(v_uv.y - 0.5) * 0.9 * v_color.r);
    float lit = step(0.5, arrow);
    c = mix(vec3(0.02), vec3(1.0, 0.07, 0.03), lit) *
        (0.5 + 0.4 * step(0.5, fract(v_camera.w * 1.5)) + beam * 1.5);
  } else {  // Plain.
    float top = max(n.y, 0.0);
    c = albedo * (vec3(0.16, 0.14, 0.2) + vec3(0.5, 0.36, 0.24) * top +
                  beam * max(dot(n, -from / reach), 0.15) * 1.6);
  }

  float haze = 1.0 - exp(-pow(far / 330.0, 1.6));
  // Darker higher up, like the sky.
  c = mix(c, HAZE * mix(1.6, 0.25, smoothstep(0.02, 0.34, -view.y)), haze);
  c = max(c - 0.0035, 0.0) * 1.15;
  c = c * (1.0 + c / 12.0) / (1.0 + c * 0.55);
  c = mix(c, c * c * (3.0 - 2.0 * c), 0.35);
  frag_color = vec4(pow(clamp(c, 0.0, 1.0), vec3(1.0 / 2.2)), 1.0);
}
