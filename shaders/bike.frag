// Physically based shading in a made-up photo studio.
// The kinds must match `Kind` in solid.dart.

uniform sampler2D livery;
uniform sampler2D detail;

in vec3 v_position;  // In the world
in vec3 v_local;     // On the bike
in vec3 v_normal;
in vec4 v_color;
in vec4 v_material;
in vec2 v_uv;
in vec4 v_camera;  // and how dark the studio is
in vec4 v_turn;
in vec4 v_state;
in vec4 v_paint;  // instead of red, and where a lamp's light is

out vec4 frag_color;

const float PI = 3.14159265;

// Light arriving from direction d, blurred by roughness.
vec3 studio(vec3 d, float rough) {
  float blur = 0.04 + rough * 0.9;
  vec3 c = mix(vec3(0.10), vec3(0.50, 0.52, 0.56),
               smoothstep(-blur, blur, d.y));
  // A large softbox overhead, and a strip light on each side.
  float top = smoothstep(0.62 - blur, 0.62 + blur, d.y);
  c += vec3(2.3) * top;
  float strip = smoothstep(0.20 + blur * 0.6, 0.20 - blur * 0.6,
                           abs(d.y - 0.34)) *
                smoothstep(0.5 - blur, 0.5 + blur, abs(d.z));
  c += vec3(1.9, 1.95, 2.1) * strip * (1.0 - 0.5 * rough);
  return c;
}

vec3 tone(vec3 c) {
  c = c * (1.0 + c / 9.0) / (1.0 + c * 0.72);
  return pow(clamp(c, 0.0, 1.0), vec3(1.0 / 2.2));
}

vec3 turned(vec3 p) {
  return p + 2.0 * cross(v_turn.xyz, cross(v_turn.xyz, p) + v_turn.w * p);
}

void main() {
  float rough = v_material.x;
  float metal = v_material.y;
  int kind = int(v_material.z + 0.5);
  float open = v_material.w;

  if (kind == 9) {  // The floor: only a shadow.
    float shade = pow(clamp(0.95 - open, 0.0, 1.0), 1.15);
    vec2 out_there = v_local.xz / vec2(880.0, 560.0);
    shade *= smoothstep(1.0, 0.45, length(out_there));
    frag_color = vec4(0.0, 0.0, 0.0, min(shade * 1.1, 0.95));
    return;
  }

  vec3 view = normalize(v_camera.xyz - v_position);
  vec3 n = normalize(v_normal);
  vec3 albedo = v_color.rgb;
  if (dot(turned(n), view) < -0.12) {
    n = -n;
    // Once a panel has come off, its inside shows: bare dark metal.
    if (v_state.x > 0.001 && kind == 1) {
      kind = 0;
      albedo = vec3(0.035, 0.037, 0.042);
      rough = 0.45;
      metal = 0.5;
      open *= 0.6;
    }
  }
  float glow = 0.0;
  float relief = 1.0;

  if (kind == 1 || kind == 10) {
    // Creases tilt the normal (red, green). Blue is relief from the photos.
    // Both are seen from the side, so they fade out on other faces.
    vec2 spot = vec2((v_local.x + 525.0) / 1024.0,
                     (615.0 - v_local.y) / 1024.0);
    vec3 marks_right = texture(detail, spot).rgb;
    vec3 marks_left = texture(detail, spot + vec2(0.0, 0.5)).rgb;
    vec3 marks = v_local.z < 0.0 ? marks_left : marks_right;
    float facing = smoothstep(0.3, 0.75, abs(n.z));
    n = normalize(n + vec3((marks.rg - 128.0 / 255.0) * 1.5 * facing, 0.0));
    relief = mix(1.0, marks.b * 255.0 / 128.0, facing * 0.9);
  }


  if (kind == 1) {  // Painted panels take their graphics from the side.
    vec2 at = vec2((v_local.x + 525.0) / 1024.0,
                   (615.0 - v_local.y) / 1024.0);
    // Sample both halves, so that no seam shows where they meet.
    vec3 right = texture(livery, at).rgb;
    vec3 left = texture(livery, at + vec2(0.0, 0.5)).rgb;
    albedo = v_local.z < 0.0 ? left : right;
    albedo *= albedo;
    if (v_paint.x >= 0.0) {
      float red = clamp(albedo.r - max(albedo.g, albedo.b) * 1.1, 0.0, 1.0);
      albedo = mix(albedo, v_paint.rgb, smoothstep(0.02, 0.25, red));
    }
  } else if ((kind == 0 || kind == 10) && v_paint.x >= 0.0 &&
             albedo.r > 0.3 && max(albedo.g, albedo.b) < 0.1) {
    albedo = v_paint.rgb;  // Other red things.
  } else if (kind == 2) {  // Tyre tread: swept grooves on the crown.
    float across = abs(v_uv.y);
    float sweep = v_uv.x - across * 34.0;
    float groove = abs(fract(sweep / 30.0 + step(0.0, v_uv.y) * 0.5) - 0.5);
    float cut = smoothstep(0.075, 0.045, groove) *
                smoothstep(0.10, 0.18, across) *
                smoothstep(0.92, 0.84, across);
    float sipe = abs(fract(sweep / 30.0 + step(0.0, v_uv.y) * 0.5 + 0.5) - 0.5);
    cut = max(cut, smoothstep(0.06, 0.035, sipe) *
                       smoothstep(0.52, 0.58, across) *
                       smoothstep(1.05, 0.95, across));
    albedo *= 1.0 - 0.85 * cut;
    open *= 1.0 - 0.7 * cut;
  } else if (kind == 3) {  // Perforated or finned surface.
    vec2 g = v_uv / vec2(5.0, 4.4);
    g.x += 0.5 * step(0.5, fract(g.y * 0.5));
    float hole = smoothstep(0.42, 0.30, length(fract(g) - 0.5));
    albedo *= 1.0 - 0.9 * hole;
    open *= 1.0 - 0.6 * hole;
  } else if (kind == 4) {  // Lit lamp.
    glow = clamp(v_state.y, 0.0, 1.2);
    albedo *= mix(0.3, 1.0, min(glow, 1.0));
  } else if (kind == 5) {  // Reflector behind a clear lens.
    vec2 g = abs(fract(v_uv / vec2(7.0, 9.0)) - 0.5);
    float edge = smoothstep(0.36, 0.5, max(g.x, g.y));
    n = normalize(n + vec3(0.0, (fract(v_uv.y / 9.0) - 0.5) * 0.9,
                           (fract(v_uv.x / 7.0) - 0.5) * 0.9));
    albedo *= 1.0 - 0.45 * edge;
    // Red ones are tail lamps. The wide ones in front are the headlamp.
    glow = v_state.y * 0.7 * step(0.5, v_color.r - v_color.b * 2.0);
    // Its wings are above this line, and the lower reflector below.
    glow += (v_local.y > 479.0 ? v_state.z : min(v_state.w, v_state.z)) *
            0.95 * step(abs(v_local.z), 66.0);
  } else if (kind == 6) {  // Brake disc with drilled holes. uv: angle, radius.
    float row = fract(v_uv.x * 10.0 / (2.0 * PI));
    for (int i = 0; i < 3; i++) {
      float k = float(i);
      vec2 d = vec2((row - 0.2 - 0.3 * k) * 2.0 * PI / 10.0 * v_uv.y * 73.0,
                    (v_uv.y - 0.94 - 0.06 * k) * 73.0);
      if (length(d) < 2.7) discard;
    }
  } else if (kind == 7) {  // Rubber grip.
    float rib = smoothstep(0.2, 0.35, abs(fract(v_uv.y / 5.0) - 0.5));
    albedo *= 0.6 + 0.4 * rib;
    open *= 0.7 + 0.3 * rib;
  } else if (kind == 8) {  // Chain links or toothed ring.
    float link = step(0.5, fract(v_uv.x / 9.0));
    albedo *= 0.25 + 0.75 * link;
  }

  n = turned(n);
  float nv = clamp(dot(n, view), 0.02, 1.0);
  vec3 f0 = mix(vec3(0.04), albedo, metal);
  vec3 diffuse = albedo * (1.0 - metal);

  // Soft light from all around.
  float up = n.y * 0.5 + 0.5;
  vec3 ambient = mix(vec3(0.42), vec3(1.0, 1.01, 1.04), up) +
                 0.22 * abs(n.z) * vec3(1.0);
  vec3 c = diffuse * ambient * open;

  // Reflections, with an analytic fit for the split-sum integral.
  vec4 r4 = rough * vec4(-1.0, -0.0275, -0.572, 0.022) +
            vec4(1.0, 0.0425, 1.04, -0.04);
  float a004 = min(r4.x * r4.x, exp2(-9.28 * nv)) * r4.x + r4.y;
  vec2 ab = vec2(-1.04, 1.04) * a004 + r4.zw;
  vec3 mirrored = reflect(-view, n);
  float shut = clamp(pow(nv + open, exp2(-16.0 * rough - 1.0)) - 1.0 + open,
                     0.0, 1.0);
  c += studio(mirrored, rough) * (f0 * ab.x + ab.y) * shut;

  // The key light.
  vec3 l = normalize(vec3(0.35, 0.8, 0.5));
  if (v_position.z < 0.0) l.z = -l.z;
  vec3 h = normalize(l + view);
  float nl = max(dot(n, l), 0.0);
  float nh = max(dot(n, h), 0.0);
  float a = max(rough * rough, 0.01);
  float d = nh * nh * (a * a - 1.0) + 1.0;
  float spec = a * a / (PI * d * d) * 0.25 / max(mix(nl, 1.0, 0.5 * a), 0.1);
  vec3 f = f0 + (1.0 - f0) * pow(1.0 - max(dot(h, view), 0.0), 5.0);
  c += (diffuse * 0.55 + min(spec, 6.0) * f) * nl * v_color.a;

  c *= relief;
  c *= 1.0 - 0.68 * v_camera.w;
  if (v_paint.w != 0.0) {
    // The light of a street lamp runs over it from front to back.
    float gap = mirrored.x * 1.2 - v_paint.w;
    c += vec3(1.0, 0.78, 0.55) * exp(-gap * gap * 14.0) *
         smoothstep(0.1, 0.7, mirrored.y) * (f0 * 1.6 + 0.10) * shut;
  }
  c = mix(c, albedo * 2.6, min(glow, 1.0));
  frag_color = vec4(tone(c), 1.0);
}
