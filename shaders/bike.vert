uniform Frame {
  mat4 view_projection;
  vec4 camera;  // and how dark the studio is
  vec4 paint;   // instead of red, if not negative, and where a lamp's light is
  // For each part: its turn (a quaternion), its place and scale, then how far
  // it is from bike to robot, how much its lamps glow, and how much the
  // upper and the lower reflectors of its headlamp do.
  // The length must match `ModelRenderer.maxParts`.
  vec4 parts[288];
}
frame;

in vec3 position;
in vec3 normal;
in vec4 color;     // rgb, and how much of the key light arrives
in vec4 material;  // roughness, metalness, kind, openness
in vec2 uv;
in vec3 robot;     // part, and the key light and openness as a robot

out vec3 v_position;
out vec3 v_local;
out vec3 v_normal;
out vec4 v_color;
out vec4 v_material;
out vec2 v_uv;
out vec4 v_camera;
out vec4 v_turn;
out vec4 v_state;
out vec4 v_paint;

void main() {
  int part = int(robot.x + 0.5) * 3;
  vec4 turn = frame.parts[part];
  vec4 place = frame.parts[part + 1];
  vec4 state = frame.parts[part + 2];
  vec3 p = position * place.w;
  p += 2.0 * cross(turn.xyz, cross(turn.xyz, p) + turn.w * p);
  p += place.xyz;

  v_position = p;
  v_local = position;
  v_normal = normal;
  v_color = vec4(color.rgb, mix(color.a, robot.y, state.x));
  v_material = vec4(material.xyz, mix(material.w, robot.z, state.x));
  v_uv = uv;
  v_camera = frame.camera;
  v_turn = turn;
  v_state = state;
  v_paint = frame.paint;
  gl_Position = frame.view_projection * vec4(p, 1.0);
}
