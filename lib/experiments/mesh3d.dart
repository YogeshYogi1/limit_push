import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'v3.dart';

export 'v3.dart';

/// One ring of a tube: centre, half width (sideways) and half height (up).
class Ring {
  const Ring(this.center, this.width, [double? height])
    : height = height ?? width;

  final V3 center;
  final double width, height;
}

/// Smooths [points] into [count] rings along a Catmull-Rom curve.
List<Ring> smoothRings(List<Ring> points, int count) {
  double spline(double a, double b, double c, double d, double t) =>
      b +
      0.5 *
          t *
          (c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)));
  return List.generate(count, (i) {
    final f = i / (count - 1) * (points.length - 1);
    final k = math.min(f.floor(), points.length - 2);
    final t = f - k;
    final a = points[math.max(k - 1, 0)];
    final b = points[k];
    final c = points[k + 1];
    final d = points[math.min(k + 2, points.length - 1)];
    double on(double Function(Ring) get) =>
        spline(get(a), get(b), get(c), get(d), t);
    return Ring(
      V3(on((r) => r.center.x), on((r) => r.center.y), on((r) => r.center.z)),
      math.max(0.2, on((r) => r.width)),
      math.max(0.2, on((r) => r.height)),
    );
  });
}

/// Surface color at [s] along a tube and [up], from -1 underneath to 1 on top.
typedef Tint = V3 Function(double s, double up);

/// A small software 3D pipeline: transforms and lights vertices in Dart, sorts
/// triangles by depth, and draws them in one [ui.Canvas.drawVertices] call.
class Mesh3D {
  static const _maxVertices = 40000; // Indices are 16-bit: keep below 65536.
  static const _maxTriangles = 80000;
  static const _buckets = 4096;
  static const _cameraDistance = 1150.0;
  static const _key = V3(-0.46, 0.68, 0.57);
  static const _rim = V3(0.62, 0.62, -0.48);

  final _positions = Float32List(_maxVertices * 2);
  final _texture = Float32List(_maxVertices * 2);
  final _colors = Int32List(_maxVertices);
  final _depth = Float32List(_maxVertices);
  final _facing = Float32List(_maxVertices);
  final _triangles = Uint16List(_maxTriangles * 3);
  final _sorted = Uint16List(_maxTriangles * 3);
  final _bucketOf = Uint16List(_maxTriangles);
  final _bucketStart = Int32List(_buckets + 1);

  int _vertexCount = 0;
  int _triangleCount = 0;
  int get triangleCount => _triangleCount;

  late double _cosYaw, _sinYaw, _cosPitch, _sinPitch;
  late double _scale, _centerX, _centerY;

  V3 _fireLight = V3.zero;
  double _fireStrength = 0;

  /// Extra light from everywhere, for example from lightning.
  double flash = 0;

  /// Flat anime shading, with one lit tone and one shadow tone.
  bool toon = false;

  void begin({
    required ui.Offset center,
    required double scale,
    required double yaw,
    required double pitch,
  }) {
    _vertexCount = 0;
    _triangleCount = 0;
    _centerX = center.dx;
    _centerY = center.dy;
    _scale = scale;
    _cosYaw = math.cos(yaw);
    _sinYaw = math.sin(yaw);
    _cosPitch = math.cos(pitch);
    _sinPitch = math.sin(pitch);
  }

  void setFireLight(V3 position, double strength) {
    _fireLight = _toView(position);
    _fireStrength = strength;
  }

  V3 _toView(V3 p) {
    final x = p.x * _cosYaw + p.z * _sinYaw;
    final z = p.z * _cosYaw - p.x * _sinYaw;
    return V3(
      x,
      p.y * _cosPitch - z * _sinPitch,
      p.y * _sinPitch + z * _cosPitch,
    );
  }

  /// Screen position of [p], and the number of pixels per unit there.
  (ui.Offset, double) project(V3 p) {
    final v = _toView(p);
    final k = _scale * _cameraDistance / math.max(_cameraDistance - v.z, 50);
    return (ui.Offset(_centerX + v.x * k, _centerY - v.y * k), k);
  }

  /// [bias] moves a vertex towards the camera for sorting only.
  int vertex(
    V3 position,
    V3 normal,
    V3 color,
    ui.Offset texture, {
    bool twoSided = false,
    double glow = 0,
    double gloss = 0.35,
    double bias = 0,
    bool unlit = false,
    double mirror = 0,
  }) {
    final v = _toView(position);
    var n = _toView(normal);
    final toCamera = V3(-v.x, -v.y, _cameraDistance - v.z).unit;
    var facing = n.dot(toCamera);
    if (twoSided && facing < 0) {
      n = n * -1;
      facing = -facing;
    }

    final key = n.dot(_key);
    var diffuse = math.max(0.0, key);
    // Thin skin lets some light through from behind.
    if (twoSided) diffuse += 0.45 * math.max(0.0, -key) + 0.12;
    final sky = 0.5 + 0.5 * n.y;
    final edge = math.pow(1 - facing.clamp(0.0, 1.0), 3).toDouble();
    final rim = edge * math.max(0.0, n.dot(_rim) + 0.35) * 0.9;
    final half = (_key + toCamera).unit;
    final shine = math.pow(math.max(0.0, n.dot(half)), 26).toDouble() * gloss;

    var r = color.x * (0.16 + 0.12 * sky + diffuse * 1.12);
    var g = color.y * (0.17 + 0.16 * sky + diffuse * 1.02);
    var b = color.z * (0.24 + 0.26 * sky + diffuse * 0.9);
    r += rim * 0.55 + shine;
    g += rim * 0.68 + shine * 0.9;
    b += rim * 1.0 + shine * 0.75;

    if (mirror > 0) {
      // A made-up studio: a bright band at the horizon under a soft sky.
      final reflected = n.y * 2 * n.dot(toCamera) - toCamera.y;
      final band = reflected - 0.15;
      final light =
          mirror *
          (0.75 * math.exp(-band * band * 22) + 0.3 * math.max(0, reflected));
      r += light * (0.35 + 0.65 * color.x);
      g += light * (0.4 + 0.6 * color.y);
      b += light * (0.5 + 0.5 * color.z);
    }

    if (_fireStrength > 0) {
      final to = _fireLight - v;
      final distance2 = to.dot(to);
      final lit =
          (0.25 + 0.75 * math.max(0.0, n.dot(to.unit))) *
          _fireStrength *
          9000 /
          (distance2 + 5000);
      r += lit * (0.25 + color.x);
      g += lit * (0.08 + color.y * 0.6);
      b += lit * color.z * 0.2;
    }
    r += color.x * (glow + flash);
    g += color.y * (glow + flash);
    b += color.z * (glow + flash * 1.2);

    if (toon) {
      final t = unlit ? 1.0 : ((key + 0.2) / 0.22).clamp(0.0, 1.0);
      final tone = 0.66 + 0.34 * t * t * (3 - 2 * t) + (unlit ? 0 : flash);
      r = color.x * tone;
      g = color.y * (tone + 0.03 * (1 - t));
      b = color.z * (tone + 0.08 * (1 - t));
    }

    final i = _vertexCount++;
    final k = _scale * _cameraDistance / (_cameraDistance - v.z);
    _positions[i * 2] = _centerX + v.x * k;
    _positions[i * 2 + 1] = _centerY - v.y * k;
    _texture[i * 2] = texture.dx;
    _texture[i * 2 + 1] = texture.dy;
    _depth[i] = v.z + bias;
    _facing[i] = twoSided ? 1 : facing;
    int channel(double value) => (value.clamp(0.0, 1.0) * 255).round();
    _colors[i] = 0xFF000000 | channel(r) << 16 | channel(g) << 8 | channel(b);
    return i;
  }

  void triangle(int a, int b, int c) {
    // Skip triangles that face away from the camera.
    if (_facing[a] < 0 && _facing[b] < 0 && _facing[c] < 0) return;
    final t = _triangleCount++ * 3;
    _triangles[t] = a;
    _triangles[t + 1] = b;
    _triangles[t + 2] = c;
  }

  void _quads(List<int> previous, List<int> next) {
    for (var j = 0; j < next.length - 1; j++) {
      triangle(previous[j], previous[j + 1], next[j]);
      triangle(previous[j + 1], next[j + 1], next[j]);
    }
  }

  /// A closed tube through [rings]. [up] fixes the roll of the cross-section,
  /// or [ups] does so ring by ring.
  ///
  /// With an [outline], the far side of a slightly larger dark tube is added
  /// too. Only its edge shows, like an inked line.
  void tube(
    List<Ring> rings, {
    required Tint tint,
    required ui.Rect texture,
    V3 up = const V3(0, 1, 0),
    int segments = 8,
    double glow = 0,
    double gloss = 0.35,
    double bias = 0,
    List<V3>? ups,
    double outline = 0,
    V3 ink = const V3(0.03, 0.13, 0.08),
    ui.Offset inkTexture = ui.Offset.zero,
  }) {
    List<int>? previous;
    List<int>? previousInk;
    for (var i = 0; i < rings.length; i++) {
      final ring = rings[i];
      final before = rings[math.max(i - 1, 0)];
      final after = rings[math.min(i + 1, rings.length - 1)];
      final along = after.center - before.center;
      final forward = along.unit;
      final side = forward.cross(ups?[i] ?? up).unit;
      final top = side.cross(forward);
      final slope =
          (after.width + after.height - before.width - before.height) /
          2 /
          math.max(along.length, 0.01);
      final s = i / (rings.length - 1);
      final row = <int>[];
      final inkRow = <int>[];
      for (var j = 0; j <= segments; j++) {
        // Starts underneath, so that the texture seam is on the belly.
        final angle = j / segments * 2 * math.pi - math.pi / 2;
        final c = math.cos(angle);
        final n = math.sin(angle);
        final position =
            ring.center + side * (c * ring.width) + top * (n * ring.height);
        final normal =
            ((side * (c * ring.height) + top * (n * ring.width)).unit -
                    forward * slope.clamp(-2.5, 2.5))
                .unit;
        row.add(
          vertex(
            position,
            normal,
            tint(s, n),
            ui.Offset(
              texture.left + texture.width * s,
              texture.top + texture.height * j / segments,
            ),
            glow: glow,
            gloss: gloss,
            bias: bias,
          ),
        );
        if (outline > 0) {
          // The reversed normal keeps only the side facing away.
          inkRow.add(
            vertex(
              position + normal * outline,
              normal * -1,
              ink,
              inkTexture,
              bias: bias - 3,
              unlit: true,
            ),
          );
        }
      }
      if (previousInk != null && outline > 0) _quads(previousInk, inkRow);
      previousInk = inkRow;
      if (previous != null) _quads(previous, row);
      previous = row;
    }
  }

  /// A flat convex polygon on a solid, facing away from the point [inside].
  void polygon(
    List<V3> corners, {
    required V3 inside,
    required V3 color,
    double glow = 0,
    double gloss = 0.35,
    double mirror = 0,
    double bias = 0,
  }) {
    var middle = V3.zero;
    var normal = V3.zero;
    for (var i = 0; i < corners.length; i++) {
      final a = corners[i];
      middle += a;
      normal += a.cross(corners[(i + 1) % corners.length]);
    }
    middle *= 1 / corners.length;
    normal = normal.unit;
    if (normal.dot(middle - inside) < 0) normal = normal * -1;
    int add(V3 p) => vertex(
      p,
      normal,
      color,
      ui.Offset.zero,
      glow: glow,
      gloss: gloss,
      mirror: mirror,
      bias: bias,
    );
    final center = add(middle);
    final rim = [for (final corner in corners) add(corner)];
    for (var i = 0; i < rim.length; i++) {
      triangle(center, rim[i], rim[(i + 1) % rim.length]);
    }
  }

  /// Where the ground meets the sky on screen.
  double get horizon =>
      _centerY - _scale * _cameraDistance * _sinPitch / _cosPitch;

  /// A thin two-sided surface, with [at] giving its points for u, v in 0..1.
  void sheet(
    V3 Function(double u, double v) at, {
    required int columns,
    required int rows,
    required V3 Function(double u, double v) tint,
    required ui.Rect texture,
  }) {
    final grid = [
      for (var i = 0; i <= rows; i++)
        [for (var j = 0; j <= columns; j++) at(j / columns, i / rows)],
    ];
    List<int>? previous;
    for (var i = 0; i <= rows; i++) {
      final row = <int>[];
      for (var j = 0; j <= columns; j++) {
        // Rows can meet in a point, so take the slope from a wider one.
        final across = grid[math.max(i, 1)];
        final du =
            across[math.min(j + 1, columns)] - across[math.max(j - 1, 0)];
        final dv = grid[math.min(i + 1, rows)][j] - grid[math.max(i - 1, 0)][j];
        row.add(
          vertex(
            grid[i][j],
            du.cross(dv).unit,
            tint(j / columns, i / rows),
            ui.Offset(
              texture.left + texture.width * j / columns,
              texture.top + texture.height * i / rows,
            ),
            twoSided: true,
            gloss: 0.12,
          ),
        );
      }
      if (previous != null) _quads(previous, row);
      previous = row;
    }
  }

  void draw(ui.Canvas canvas, ui.Paint paint) {
    if (_triangleCount == 0) return;
    _sortBackToFront();
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      Float32List.sublistView(_positions, 0, _vertexCount * 2),
      textureCoordinates: Float32List.sublistView(
        _texture,
        0,
        _vertexCount * 2,
      ),
      colors: Int32List.sublistView(_colors, 0, _vertexCount),
      indices: Uint16List.sublistView(_sorted, 0, _triangleCount * 3),
    );
    canvas.drawVertices(vertices, ui.BlendMode.modulate, paint);
    vertices.dispose();
  }

  /// Counting sort on quantized depth: linear time, unlike a comparison sort.
  void _sortBackToFront() {
    var low = double.infinity;
    var high = double.negativeInfinity;
    for (var i = 0; i < _vertexCount; i++) {
      low = math.min(low, _depth[i]);
      high = math.max(high, _depth[i]);
    }
    final scale = (_buckets - 1) / math.max(high - low, 1e-3) / 3;
    _bucketStart.fillRange(0, _bucketStart.length, 0);
    for (var t = 0; t < _triangleCount; t++) {
      final sum =
          _depth[_triangles[t * 3]] +
          _depth[_triangles[t * 3 + 1]] +
          _depth[_triangles[t * 3 + 2]];
      final bucket = ((sum - low * 3) * scale).toInt().clamp(0, _buckets - 1);
      _bucketOf[t] = bucket;
      _bucketStart[bucket + 1]++;
    }
    for (var i = 0; i < _buckets; i++) {
      _bucketStart[i + 1] += _bucketStart[i];
    }
    for (var t = 0; t < _triangleCount; t++) {
      final to = _bucketStart[_bucketOf[t]]++ * 3;
      _sorted[to] = _triangles[t * 3];
      _sorted[to + 1] = _triangles[t * 3 + 1];
      _sorted[to + 2] = _triangles[t * 3 + 2];
    }
  }
}
