uniform Frame {
  mat4 view_projection;
  mat4 model;
  vec4 camera;  // and the time
  vec4 lamp;    // The headlamp of the player, and its power
  vec4 ahead;   // Where it points
  vec4 tint;    // of painted things
}
frame;

in vec3 position;
in vec3 normal;
in vec4 color;  // and the kind
in vec2 uv;

out vec3 v_position;
out vec3 v_normal;
out vec4 v_color;
out vec2 v_uv;
out vec4 v_camera;
out vec4 v_lamp;
out vec3 v_ahead;
out vec3 v_tint;

void main() {
  vec4 p = frame.model * vec4(position, 1.0);
  v_position = p.xyz;
  v_normal = mat3(frame.model) * normal;
  v_color = color;
  v_uv = uv;
  v_camera = frame.camera;
  v_lamp = frame.lamp;
  v_ahead = frame.ahead.xyz;
  v_tint = frame.tint.rgb;
  gl_Position = frame.view_projection * p;
}
