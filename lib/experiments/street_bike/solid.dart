import 'dart:math' as math;
import 'dart:typed_data';

import '../v3.dart';

/// How a surface is shaded. The order must match `shaders/bike.frag`.
enum Kind {
  plain,
  livery,
  tread,
  mesh,
  lamp,
  lens,
  disc,
  grip,
  chain,
  floor,

  /// Plain, with creases and relief from the photos.
  detail,
}

class Finish {
  const Finish(
    this.color, {
    this.rough = 0.45,
    this.metal = 0,
    this.kind = Kind.plain,
  });

  final V3 color;
  final double rough;
  final double metal;
  final Kind kind;
}

/// A 2D point in the outline of a panel.
typedef P2 = (double, double);

/// A piece of the model that moves as one.
class Part {
  const Part(this.name, this.side, this.center, {required this.robot});

  final String name;

  /// 1 on the rider's right, -1 on the left, 0 if it is in one piece.
  final int side;

  /// The middle of its bounding box.
  final V3 center;

  /// Whether it only exists on the robot. Its points are then where they are on
  /// the standing robot, not on the bike.
  final bool robot;
}

/// Turns, scales and moves a part.
class Pose {
  const Pose(this.turn, this.at, [this.scale = 1]);

  static const none = Pose(Q.none, V3.zero);

  final Q turn;
  final V3 at;
  final double scale;

  V3 apply(V3 p) => turn.rotate(p * scale) + at;
}

/// A rotation.
class Q {
  const Q(this.x, this.y, this.z, this.w);

  static const none = Q(0, 0, 0, 1);

  factory Q.about(V3 axis, double radians) {
    final v = axis.unit * math.sin(radians / 2);
    return Q(v.x, v.y, v.z, math.cos(radians / 2));
  }

  /// The shortest turn from [a] to [b].
  factory Q.between(V3 a, V3 b) {
    final c = a.unit.cross(b.unit);
    return Q(c.x, c.y, c.z, 1 + a.unit.dot(b.unit)).unit;
  }

  final double x, y, z, w;

  Q get unit {
    final k = 1 / math.sqrt(x * x + y * y + z * z + w * w);
    return Q(x * k, y * k, z * k, w * k);
  }

  /// The same turn as seen in a mirror between left and right.
  Q get mirrored => Q(-x, -y, z, w);

  /// First [o], then this.
  Q operator *(Q o) => Q(
    w * o.x + x * o.w + y * o.z - z * o.y,
    w * o.y - x * o.z + y * o.w + z * o.x,
    w * o.z + x * o.y - y * o.x + z * o.w,
    w * o.w - x * o.x - y * o.y - z * o.z,
  );

  V3 rotate(V3 p) {
    final v = V3(x, y, z);
    final t = v.cross(p) * 2;
    return p + t * w + v.cross(t);
  }

  static Q slerp(Q a, Q b, double t) {
    var dot = a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w;
    final sign = dot < 0 ? -1.0 : 1.0;
    dot = math.min(dot.abs(), 1);
    final angle = math.acos(dot);
    final sin = math.sin(angle);
    final ka = sin < 1e-4 ? 1 - t : math.sin((1 - t) * angle) / sin;
    final kb = (sin < 1e-4 ? t : math.sin(t * angle) / sin) * sign;
    return Q(
      a.x * ka + b.x * kb,
      a.y * ka + b.y * kb,
      a.z * ka + b.z * kb,
      a.w * ka + b.w * kb,
    ).unit;
  }
}

/// A finished model, ready for the GPU.
class ModelData {
  const ModelData(this.vertices, this.indices, this.parts);

  /// Position 3, normal 3, color 3, key light, roughness, metalness, kind,
  /// openness, uv 2, part, and the key light and openness as a robot.
  static const floatsPerVertex = 19;

  final Float32List vertices;
  final Uint32List indices;
  final List<Part> parts;

  /// Fills in what [bake] found: the key light and the openness of each vertex.
  void setLight(Float32List light, {required bool robot}) {
    for (var i = 0; i < light.length ~/ 2; i++) {
      vertices[i * floatsPerVertex + (robot ? 17 : 9)] = light[i * 2];
      vertices[i * floatsPerVertex + (robot ? 18 : 13)] = light[i * 2 + 1];
    }
  }

  int get triangleCount => indices.length ~/ 3;
}

double _spline(double a, double b, double c, double d, double t) =>
    b +
    0.5 *
        t *
        (c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)));

V3 _spline3(V3 a, V3 b, V3 c, V3 d, double t) => V3(
  _spline(a.x, b.x, c.x, d.x, t),
  _spline(a.y, b.y, c.y, d.y, t),
  _spline(a.z, b.z, c.z, d.z, t),
);

/// The point at [t] on the curve through [points], counted in points.
V3 curveAt(List<V3> points, double t) {
  final n = points.length;
  final i = t.floor().clamp(0, n - 2);
  V3 at(int k) => points[k.clamp(0, n - 1)];
  return _spline3(at(i - 1), at(i), at(i + 1), at(i + 2), t - i);
}

/// A Catmull-Rom curve through [points], with [steps] pieces per span.
List<V3> curve(List<V3> points, {int steps = 8, bool closed = false}) {
  final n = points.length;
  V3 at(int i) => closed ? points[i % n] : points[i.clamp(0, n - 1)];
  return [
    for (var i = 0; i < (closed ? n : n - 1); i++)
      for (var k = 0; k < steps; k++)
        _spline3(
          at(i + (closed ? n : 0) - 1),
          at(i),
          at(i + 1),
          at(i + 2),
          k / steps,
        ),
    if (!closed) points.last,
  ];
}

/// Builds a triangle mesh out of simple solids.
class Modeler {
  final _floats = <double>[];
  final _indices = <int>[];
  final _parts = <(String, int, bool)>[];
  int _part = 0;

  /// What follows belongs to the part called [name]. Parts of the bike are cut
  /// into a left and a right one, unless [whole]. Those of the [robot] say which
  /// [side] they are on.
  void part(
    String name, {
    bool whole = false,
    bool robot = false,
    int side = 0,
  }) {
    final key = (name, whole || robot ? side : 2, robot);
    _part = _parts.indexOf(key);
    if (_part >= 0) return;
    _part = _parts.length;
    _parts.add(key);
  }

  /// Stretches what follows by these factors along x, y and z, around a point.
  (V3, V3)? stretch;

  static const _stride = ModelData.floatsPerVertex;

  /// Cuts part [index] where coordinate [axis] is [at]. What lies below becomes
  /// part [below].
  void _cut(int index, int axis, double at, int below) {
    final count = _indices.length;
    final moved = <int, int>{};
    final middles = <(int, int, bool), int>{};
    double side(int v) => _floats[v * _stride + axis] - at;
    int move(int v) => moved.putIfAbsent(v, () {
      _floats.addAll(_floats.sublist(v * _stride, (v + 1) * _stride));
      _floats[_floats.length - _stride + 16] = below.toDouble();
      return _floats.length ~/ _stride - 1;
    });
    int middle(int a, int b, bool low) {
      final key = (math.min(a, b), math.max(a, b), low);
      return middles.putIfAbsent(key, () {
        final (p, q) = (key.$1, key.$2);
        final t = side(p) / (side(p) - side(q));
        for (var k = 0; k < _stride; k++) {
          final from = _floats[p * _stride + k];
          _floats.add(from + (_floats[q * _stride + k] - from) * t);
        }
        _floats[_floats.length - _stride + 16] = (low ? below : index)
            .toDouble();
        return _floats.length ~/ _stride - 1;
      });
    }

    for (var t = 0; t < count; t += 3) {
      final corners = _indices.sublist(t, t + 3);
      if (_floats[corners[0] * _stride + 16] != index) continue;
      final sides = [for (final v in corners) side(v)];
      const e = 0.01;
      if (sides.every((d) => d > -e)) continue;
      if (sides.every((d) => d < e)) {
        for (var k = 0; k < 3; k++) {
          _indices[t + k] = move(corners[k]);
        }
        continue;
      }
      // Keep the piece above in place of the triangle, and add the rest.
      final out = <int>[];
      for (final low in [false, true]) {
        final ring = <int>[];
        for (var k = 0; k < 3; k++) {
          final (a, b) = (corners[k], corners[(k + 1) % 3]);
          final (da, db) = (sides[k], sides[(k + 1) % 3]);
          if (low ? da <= 0 : da >= 0) ring.add(low ? move(a) : a);
          if (da * db < 0) ring.add(middle(a, b, low));
        }
        for (var k = 1; k < ring.length - 1; k++) {
          out.addAll([ring[0], ring[k], ring[k + 1]]);
        }
      }
      _indices.setRange(t, t + 3, out);
      _indices.addAll(out.skip(3));
    }
  }

  /// Builds twice: as given, and mirrored to the other side of the bike.
  void both(void Function(double side) build) {
    build(1);
    build(-1);
  }

  /// Adds triangles. Normals are smoothed across edges flatter than [crease]
  /// degrees, unless [normals] gives them.
  void add(
    List<V3> points,
    List<int> triangles,
    Finish finish, {
    List<P2>? uvs,
    List<V3?>? normals,
    double crease = 38,
    bool? flip,
  }) {
    if (stretch case (final by, final center)) {
      V3 scaled(V3 p) => V3(p.x * by.x, p.y * by.y, p.z * by.z);
      points = [for (final p in points) center + scaled(p - center)];
      normals = [
        if (normals != null)
          for (final n in normals)
            n == null ? null : V3(n.x / by.x, n.y / by.y, n.z / by.z).unit,
      ];
      if (normals.isEmpty) normals = null;
    }
    final count = triangles.length ~/ 3;
    final faces = List<V3>.filled(count, V3.zero);
    var middle = V3.zero;
    for (final p in points) {
      middle += p * (1 / points.length);
    }
    var volume = 0.0;
    for (var t = 0; t < count; t++) {
      final a = points[triangles[t * 3]];
      final b = points[triangles[t * 3 + 1]];
      final c = points[triangles[t * 3 + 2]];
      faces[t] = (b - a).cross(c - a);
      volume += (a - middle).dot(faces[t]);
    }
    // Make the faces point outwards. This also works for an open shell, as long
    // as it bulges.
    if (flip ?? volume < 0) {
      for (var t = 0; t < count; t++) {
        faces[t] = faces[t] * -1;
      }
    }

    // Points at the same place share their faces.
    final spots = <(int, int, int), List<int>>{};
    final spotOf = [
      for (final p in points)
        spots.putIfAbsent((
          (p.x * 50).round(),
          (p.y * 50).round(),
          (p.z * 50).round(),
        ), () => []),
    ];
    for (var t = 0; t < count; t++) {
      if (faces[t].dot(faces[t]) < 1e-12) continue;
      for (var k = 0; k < 3; k++) {
        spotOf[triangles[t * 3 + k]].add(t);
      }
    }

    final limit = math.cos(crease * math.pi / 180);
    final units = [for (final face in faces) face.unit];
    final made = <(int, int, int, int), int>{};
    for (var t = 0; t < count; t++) {
      if (faces[t].dot(faces[t]) < 1e-12) continue;
      for (var k = 0; k < 3; k++) {
        final i = triangles[t * 3 + k];
        var normal = normals?[i];
        if (normal == null) {
          var sum = V3.zero;
          for (final other in spotOf[i]) {
            if (units[other].dot(units[t]) >= limit) sum += faces[other];
          }
          normal = sum.unit;
        }
        final key = (
          i,
          (normal.x * 200).round(),
          (normal.y * 200).round(),
          (normal.z * 200).round(),
        );
        _indices.add(
          made.putIfAbsent(key, () {
            final p = points[i];
            final (u, v) = uvs?[i] ?? (p.x + p.z * 0.5, p.y);
            _floats.addAll([
              p.x, p.y, p.z, //
              normal!.x, normal.y, normal.z,
              finish.color.x, finish.color.y, finish.color.z, 1,
              finish.rough, finish.metal, finish.kind.index.toDouble(), 1,
              u, v,
              _part.toDouble(), 1, 1,
            ]);
            return _floats.length ~/ ModelData.floatsPerVertex - 1;
          }),
        );
      }
    }
  }

  /// Joins rows of points, each as long as the others, into a surface.
  void _rows(
    List<List<V3>> rows,
    Finish finish, {
    bool caps = false,
    bool? flip,
    double crease = 38,
    List<List<P2>>? uvs,
  }) {
    final width = rows.first.length;
    final points = [for (final row in rows) ...row];
    final triangles = <int>[];
    for (var i = 0; i < rows.length - 1; i++) {
      for (var j = 0; j < width - 1; j++) {
        final a = i * width + j;
        final b = a + width;
        triangles.addAll([a, b, a + 1, a + 1, b, b + 1]);
      }
    }
    final flatUvs = uvs == null ? null : [for (final row in uvs) ...row];
    if (caps) {
      for (final first in [true, false]) {
        final row = first ? rows.first : rows.last;
        final start = first ? 0 : (rows.length - 1) * width;
        final center = points.length;
        var middle = V3.zero;
        for (final p in row) {
          middle += p;
        }
        points.add(middle * (1 / width));
        flatUvs?.add(flatUvs[start]);
        for (var j = 0; j < width - 1; j++) {
          triangles.addAll(
            first
                ? [center, start + j, start + j + 1]
                : [center, start + j + 1, start + j],
          );
        }
      }
    }
    add(points, triangles, finish, crease: crease, uvs: flatUvs, flip: flip);
  }

  /// A smooth surface through a grid of control points, with a hard crease
  /// along each of the [sharp] columns. With [mirror], each row runs from the
  /// middle of the bike to one side, and the other side is added.
  void patch(
    List<List<V3>> grid,
    Finish finish, {
    int along = 8,
    int across = 5,
    bool mirror = false,
    bool closed = false,
    double crease = 50,
    Set<int> sharp = const {},
  }) {
    final half = grid.first.first.z.abs() < 0.01 ? 1 : 0;
    final full = [
      for (final row in grid)
        mirror
            ? [
                for (final p in row.reversed) V3(p.x, p.y, -p.z),
                ...row.skip(half),
              ]
            : row,
    ];
    final n = grid.first.length;
    final last = full.first.length - 1;
    // The surface is cut into strips at the sharp columns. Each strip gets its
    // own curve and normals.
    final cuts = {
      0,
      last,
      for (final j in sharp)
        if (mirror) ...[n - 1 - j, n - half + j] else j,
    }.toList()..sort();
    final strips = [
      for (var c = 0; c < cuts.length - 1; c++)
        () {
          final fine = [
            for (final row in full)
              curve(row.sublist(cuts[c], cuts[c + 1] + 1), steps: across),
          ];
          final columns = [
            for (var j = 0; j < fine.first.length; j++)
              curve([for (final row in fine) row[j]], steps: along),
          ];
          return [
            for (var i = 0; i < columns.first.length; i++)
              [for (final column in columns) column[i]],
          ];
        }(),
    ];

    // Which way is out only shows on the whole surface.
    final everything = [for (final strip in strips) ...strip.expand((r) => r)];
    var middle = V3.zero;
    for (final p in everything) {
      middle += p * (1 / everything.length);
    }
    var volume = 0.0;
    for (final strip in strips) {
      for (var i = 0; i < strip.length - 1; i++) {
        for (var j = 0; j < strip[i].length - 1; j++) {
          final a = strip[i][j];
          final b = strip[i + 1][j];
          final c = strip[i][j + 1];
          final d = strip[i + 1][j + 1];
          volume += (a - middle).dot((b - a).cross(c - a));
          volume += (c - middle).dot((b - c).cross(d - c));
        }
      }
    }
    final flip = volume < 0;
    for (final strip in strips) {
      _rows(strip, finish, crease: crease, flip: flip);
    }
    if (!closed) return;
    for (final atStart in [true, false]) {
      final rim = [
        for (final strip in strips) ...(atStart ? strip.first : strip.last),
      ];
      var center = V3.zero;
      for (final p in rim) {
        center += p * (1 / rim.length);
      }
      add(
        [...rim, center],
        [
          for (var j = 0; j < rim.length - 1; j++)
            ...atStart ? [rim.length, j, j + 1] : [rim.length, j + 1, j],
        ],
        finish,
        flip: flip,
      );
    }
  }

  /// A round tube along [points]. [flat] squashes it along its own z.
  void pipe(
    List<V3> points,
    double radius,
    Finish finish, {
    double Function(double t)? taper,
    double flat = 1,
    int segments = 12,
    int steps = 6,
    bool closed = false,
    bool smooth = true,
    V3 up = const V3(0, 0, 1),
  }) {
    final line = smooth && points.length > 2 || closed
        ? curve(points, steps: smooth ? steps : 1, closed: closed)
        : points;
    if (closed) line.add(line.first);
    final rows = <List<V3>>[];
    final uvs = <List<P2>>[];
    var length = 0.0;
    var side = up;
    for (var i = 0; i < line.length; i++) {
      final before = closed && i == 0
          ? line[line.length - 2]
          : line[math.max(i - 1, 0)];
      final after = closed && i == line.length - 1
          ? line[1]
          : line[math.min(i + 1, line.length - 1)];
      final ahead = (after - before).unit;
      if (i > 0) length += (line[i] - line[i - 1]).length;
      side = side - ahead * side.dot(ahead);
      if (side.length < 0.05) {
        side = ahead.cross(
          ahead.x.abs() > 0.7 ? const V3(0, 1, 0) : const V3(1, 0, 0),
        );
      }
      side = side.unit;
      final other = ahead.cross(side);
      final r = radius * (taper?.call(i / (line.length - 1)) ?? 1);
      rows.add([
        for (var k = 0; k <= segments; k++)
          line[i] +
              side * (r * flat * math.cos(k / segments * 2 * math.pi)) +
              other * (r * math.sin(k / segments * 2 * math.pi)),
      ]);
      uvs.add([
        for (var k = 0; k <= segments; k++) (k / segments * 60, length),
      ]);
    }
    _rows(rows, finish, caps: !closed, uvs: uvs);
  }

  /// Turns a profile of (distance along [axis], radius) around the axis.
  ///
  /// [from] and [to] limit it to an arc, in radians.
  void lathe(
    V3 origin,
    List<P2> profile,
    Finish finish, {
    V3 axis = const V3(0, 0, 1),
    int segments = 40,
    double from = 0,
    double to = 2 * math.pi,
    double crease = 38,
    List<P2> Function(double angle)? uvs,
  }) {
    final z = axis.unit;
    final x = z.z.abs() > 0.9
        ? (const V3(1, 0, 0) - z * z.x).unit
        : z.cross(const V3(0, 0, 1)).unit;
    final y = z.cross(x);
    final angles = [
      for (var i = 0; i <= segments; i++) from + (to - from) * i / segments,
    ];
    _rows(
      [
        for (final a in angles)
          [
            for (final (d, r) in profile)
              origin + z * d + x * (r * math.cos(a)) + y * (r * math.sin(a)),
          ],
      ],
      finish,
      crease: crease,
      uvs: uvs == null ? null : [for (final a in angles) uvs(a)],
    );
  }

  /// A cylinder from [a] to [b] with softened rims.
  void rod(
    V3 a,
    V3 b,
    double r,
    Finish finish, {
    double? r2,
    int segments = 24,
  }) {
    final length = (b - a).length;
    final end = r2 ?? r;
    final soft = math.min(1.2, math.min(r, length) * 0.25);
    lathe(
      a,
      [
        (0, 0),
        (0, r - soft),
        (soft, r),
        (length - soft, end),
        (length, end - soft),
        (length, 0),
      ],
      finish,
      axis: b - a,
      segments: segments,
      crease: 30,
    );
  }

  /// A hexagonal bolt head facing out along z.
  void bolt(
    double x,
    double y,
    double z,
    double side,
    Finish finish, [
    double r = 4,
  ]) {
    lathe(
      V3(x, y, z),
      [
        (0, r * 1.25),
        (1.2 * side, r * 1.25),
        (1.2 * side, r),
        (3.5 * side, r),
        (4.2 * side, r * 0.8),
        (4.2 * side, r * 0.45),
        (2.2 * side, r * 0.4),
        (2.2 * side, 0),
      ],
      finish,
      segments: 12,
      crease: 25,
    );
  }

  /// A box with beveled edges, centred on [c] and turned about z.
  void box(V3 c, V3 half, Finish finish, {double turn = 0, double bevel = 2}) {
    final cos = math.cos(turn);
    final sin = math.sin(turn);
    slab(
      [
        for (final (x, y) in [
          (-half.x, -half.y),
          (half.x, -half.y),
          (half.x, half.y),
          (-half.x, half.y),
        ])
          (c.x + x * cos - y * sin, c.y + x * sin + y * cos),
      ],
      c.z - half.z,
      c.z + half.z,
      finish,
      bevel: math.min(bevel, math.min(half.x, math.min(half.y, half.z)) * 0.6),
      corner: math.min(half.x, half.y) * 0.25,
    );
  }

  /// An outline in x and y, extruded from z [back] to [front].
  void slab(
    List<P2> outline,
    double back,
    double front,
    Finish finish, {
    double bevel = 2,
    double corner = 3,
    List<List<P2>> holes = const [],
  }) => panel(
    outline,
    (u, v, h) => V3(u, v, front + h * (front >= back ? 1 : -1)),
    (front - back).abs(),
    finish,
    bevel: bevel,
    corner: corner,
    holes: holes,
    bothBevels: true,
  );

  /// A plate with [outline], [thickness] and rounded edges, bent by [place],
  /// which maps the outline and a height above the surface to 3D.
  void panel(
    List<P2> outline,
    V3 Function(double u, double v, double h) place,
    double thickness,
    Finish finish, {
    double bevel = 1.5,
    double corner = 3,
    double detail = 0,
    bool bothBevels = false,
    List<List<P2>> holes = const [],
  }) {
    var edge = _rounded(outline, corner);
    if (_area(edge) < 0) edge = edge.reversed.toList();
    final rims = [
      edge,
      for (final hole in holes)
        _area(_rounded(hole, 1.5)) > 0
            ? _rounded(hole, 1.5).reversed.toList()
            : _rounded(hole, 1.5),
    ];
    final insets = [for (final rim in rims) _inset(rim, bevel)];

    final (flat, triangles) = _refine(_triangulate(insets), detail);
    V3 normal(double u, double v) {
      const e = 0.5;
      final n = (place(u + e, v, 0) - place(u - e, v, 0)).cross(
        place(u, v + e, 0) - place(u, v - e, 0),
      );
      final out = place(u, v, 1) - place(u, v, 0);
      return n.dot(out) < 0 ? (n * -1).unit : n.unit;
    }

    final points = [for (final (u, v) in flat) place(u, v, 0)];
    final normals = <V3?>[for (final (u, v) in flat) normal(u, v)];
    final all = [...triangles];
    final uvs = [...flat];

    // The bottom.
    final bottom = points.length;
    for (final (u, v) in flat) {
      points.add(place(u, v, -thickness));
      normals.add(normal(u, v) * -1);
      uvs.add((u, v));
    }
    for (var t = 0; t < triangles.length; t += 3) {
      all.addAll([
        bottom + triangles[t],
        bottom + triangles[t + 2],
        bottom + triangles[t + 1],
      ]);
    }

    // The edges, as a ring of quads from the top inset down to the bottom.
    for (var r = 0; r < rims.length; r++) {
      final (inset, rim) = _refineEdges(insets[r], rims[r], detail);
      final rings = [
        (inset, 0.0),
        for (final a in const [0.3, 0.65, 1.0])
          (
            [
              for (var i = 0; i < rim.length; i++)
                _mix(inset[i], rim[i], math.sin(a * math.pi / 2)),
            ],
            -bevel * (1 - math.cos(a * math.pi / 2)),
          ),
        if (bothBevels) (rim, -thickness + bevel),
        (bothBevels ? inset : rim, -thickness),
        if (!bothBevels) (inset, -thickness),
      ];
      final start = points.length;
      final n = rim.length;
      for (final (k, (ring, h)) in rings.indexed) {
        for (final (u, v) in ring) {
          points.add(place(u, v, h));
          normals.add(k == 0 ? normal(u, v) : null);
          uvs.add((u, v));
        }
      }
      for (var k = 0; k < rings.length - 1; k++) {
        for (var i = 0; i < n; i++) {
          final a = start + k * n + i;
          final b = start + k * n + (i + 1) % n;
          all.addAll([a, a + n, b, b, a + n, b + n]);
        }
      }
    }
    add(points, all, finish, normals: normals, uvs: uvs, crease: 40);
  }

  /// Cuts the parts and hands over the mesh, without any light yet.
  ///
  /// [cuts] splits a part once more, at some x. What lies behind it gets a new
  /// name.
  ModelData finish({required Map<String, (double, String)> cuts}) {
    final made = <(String, int, bool)>[for (final part in _parts) part];
    for (var i = 0; i < made.length; i++) {
      final (name, side, robot) = made[i];
      if (cuts[name] case (final at, final behind) when !robot) {
        made.add((behind, side, robot));
        _cut(i, 0, at, made.length - 1);
      }
    }
    for (var i = 0; i < made.length; i++) {
      final (name, side, robot) = made[i];
      if (side != 2) continue;
      made[i] = (name, 1, robot);
      made.add((name, -1, robot));
      _cut(i, 2, 0, made.length - 1);
    }

    // Cutting leaves unused vertices behind.
    final kept = <int, int>{};
    final indices = Uint32List.fromList([
      for (final i in _indices) kept.putIfAbsent(i, () => kept.length),
    ]);
    final vertices = Float32List(kept.length * _stride);
    for (final MapEntry(:key, :value) in kept.entries) {
      for (var k = 0; k < _stride; k++) {
        vertices[value * _stride + k] = _floats[key * _stride + k];
      }
    }
    final low = List.filled(made.length, const V3(1e9, 1e9, 1e9));
    final high = List.filled(made.length, const V3(-1e9, -1e9, -1e9));
    for (final i in indices) {
      final v = i * _stride;
      final part = vertices[v + 16].toInt();
      final (a, b) = (low[part], high[part]);
      final (x, y, z) = (vertices[v], vertices[v + 1], vertices[v + 2]);
      low[part] = V3(math.min(a.x, x), math.min(a.y, y), math.min(a.z, z));
      high[part] = V3(math.max(b.x, x), math.max(b.y, y), math.max(b.z, z));
    }
    final parts = [
      for (final (i, (name, side, robot)) in made.indexed)
        Part(
          name,
          side,
          // Nothing may be left of a part on one side.
          low[i].x > high[i].x ? V3.zero : V3.lerp(low[i], high[i], 0.5),
          robot: robot,
        ),
    ];
    return ModelData(vertices, indices, parts);
  }
}

P2 _mix(P2 a, P2 b, double t) =>
    (a.$1 + (b.$1 - a.$1) * t, a.$2 + (b.$2 - a.$2) * t);

double _area(List<P2> p) {
  var sum = 0.0;
  for (var i = 0; i < p.length; i++) {
    final (ax, ay) = p[i];
    final (bx, by) = p[(i + 1) % p.length];
    sum += ax * by - bx * ay;
  }
  return sum / 2;
}

/// Rounds each corner with a small curve of about [radius].
List<P2> _rounded(List<P2> p, double radius) {
  if (radius <= 0) return p;
  final out = <P2>[];
  for (var i = 0; i < p.length; i++) {
    final a = p[(i - 1 + p.length) % p.length];
    final b = p[i];
    final c = p[(i + 1) % p.length];
    double far(P2 q) =>
        math.sqrt(math.pow(q.$1 - b.$1, 2) + math.pow(q.$2 - b.$2, 2));
    final from = _mix(b, a, math.min(0.4, radius / math.max(far(a), 1e-6)));
    final to = _mix(b, c, math.min(0.4, radius / math.max(far(c), 1e-6)));
    for (final t in const [0.0, 0.33, 0.67, 1.0]) {
      out.add(_mix(_mix(from, b, t), _mix(b, to, t), t));
    }
  }
  return out;
}

/// Moves a counterclockwise outline inwards. Clockwise holes grow.
List<P2> _inset(List<P2> p, double by) {
  if (by <= 0) return p;
  final n = p.length;
  return List.generate(n, (i) {
    final (ax, ay) = p[(i - 1 + n) % n];
    final (bx, by0) = p[i];
    final (cx, cy) = p[(i + 1) % n];
    var d1 = (bx - ax, by0 - ay);
    var d2 = (cx - bx, cy - by0);
    final l1 = math.max(math.sqrt(d1.$1 * d1.$1 + d1.$2 * d1.$2), 1e-6);
    final l2 = math.max(math.sqrt(d2.$1 * d2.$1 + d2.$2 * d2.$2), 1e-6);
    d1 = (d1.$1 / l1, d1.$2 / l1);
    d2 = (d2.$1 / l2, d2.$2 / l2);
    var nx = -d1.$2 - d2.$2;
    var ny = d1.$1 + d2.$1;
    final l = math.max(math.sqrt(nx * nx + ny * ny), 1e-6);
    nx /= l;
    ny /= l;
    final miter = by / math.max(nx * -d1.$2 + ny * d1.$1, 0.5);
    return (bx + nx * miter, by0 + ny * miter);
  });
}

/// Ear clipping. The first ring is the outline, the rest are holes.
(List<P2>, List<int>) _triangulate(List<List<P2>> rings) {
  final points = [for (final ring in rings) ...ring];
  final loop = [for (var i = 0; i < rings.first.length; i++) i];
  var start = rings.first.length;
  for (final hole in rings.skip(1)) {
    // Bridge the hole to the nearest point of the loop.
    var best = double.infinity;
    var at = 0;
    var from = 0;
    for (var i = 0; i < loop.length; i++) {
      for (var j = 0; j < hole.length; j++) {
        final dx = points[loop[i]].$1 - hole[j].$1;
        final dy = points[loop[i]].$2 - hole[j].$2;
        if (dx * dx + dy * dy < best) {
          best = dx * dx + dy * dy;
          at = i;
          from = j;
        }
      }
    }
    loop.insertAll(at + 1, [
      for (var j = 0; j <= hole.length; j++) start + (from + j) % hole.length,
      loop[at],
    ]);
    start += hole.length;
  }

  double cross(P2 a, P2 b, P2 c) =>
      (b.$1 - a.$1) * (c.$2 - a.$2) - (b.$2 - a.$2) * (c.$1 - a.$1);
  final triangles = <int>[];
  var i = 0;
  var misses = 0;
  while (loop.length > 3) {
    final n = loop.length;
    i %= n;
    final ia = loop[(i + n - 1) % n];
    final ib = loop[i];
    final ic = loop[(i + 1) % n];
    final (a, b, c) = (points[ia], points[ib], points[ic]);
    var ear = cross(a, b, c) > 0;
    for (var k = 0; ear && k < n; k++) {
      final p = points[loop[k]];
      if (p == a || p == b || p == c) continue;
      if (cross(a, b, p) >= 0 && cross(b, c, p) >= 0 && cross(c, a, p) >= 0) {
        ear = false;
      }
    }
    // Give up on finding a clean ear rather than loop forever.
    if (ear || misses > n) {
      triangles.addAll([ia, ib, ic]);
      loop.removeAt(i);
      misses = 0;
    } else {
      i++;
      misses++;
    }
  }
  triangles.addAll(loop);
  return (points, triangles);
}

/// Splits the edges of [inset] as [_refine] does, and those of [rim] to match.
/// Otherwise a bent panel would have cracks between its face and its edge.
(List<P2>, List<P2>) _refineEdges(List<P2> inset, List<P2> rim, double size) {
  if (size <= 0) return (inset, rim);
  final fineInset = <P2>[];
  final fineRim = <P2>[];
  for (var i = 0; i < inset.length; i++) {
    final j = (i + 1) % inset.length;
    final dx = inset[j].$1 - inset[i].$1;
    final dy = inset[j].$2 - inset[i].$2;
    var parts = 1;
    while (dx * dx + dy * dy > size * size * parts * parts && parts < 256) {
      parts *= 2;
    }
    for (var k = 0; k < parts; k++) {
      fineInset.add(_mix(inset[i], inset[j], k / parts));
      fineRim.add(_mix(rim[i], rim[j], k / parts));
    }
  }
  return (fineInset, fineRim);
}

/// Splits edges longer than [size], so that a bent panel can follow its curve.
(List<P2>, List<int>) _refine((List<P2>, List<int>) mesh, double size) {
  if (size <= 0) return mesh;
  final points = [...mesh.$1];
  var triangles = mesh.$2;
  for (var pass = 0; pass < 8; pass++) {
    final middles = <(int, int), int>{};
    var split = false;
    int? middle(int a, int b) {
      final dx = points[a].$1 - points[b].$1;
      final dy = points[a].$2 - points[b].$2;
      if (dx * dx + dy * dy <= size * size) return null;
      split = true;
      return middles.putIfAbsent((math.min(a, b), math.max(a, b)), () {
        points.add(_mix(points[a], points[b], 0.5));
        return points.length - 1;
      });
    }

    final next = <int>[];
    for (var t = 0; t < triangles.length; t += 3) {
      var (a, b, c) = (triangles[t], triangles[t + 1], triangles[t + 2]);
      var (ab, bc, ca) = (middle(a, b), middle(b, c), middle(c, a));
      // Turn the triangle until its split edges come first.
      while ((ab == null && (bc != null || ca != null)) ||
          (ab != null && bc == null && ca != null)) {
        (a, b, c) = (b, c, a);
        (ab, bc, ca) = (bc, ca, ab);
      }
      if (ab == null) {
        next.addAll([a, b, c]);
      } else if (bc == null) {
        next.addAll([a, ab, c, ab, b, c]);
      } else if (ca == null) {
        next.addAll([ab, b, bc, a, ab, bc, a, bc, c]);
      } else {
        next.addAll([a, ab, ca, ab, b, bc, ca, bc, c, ab, bc, ca]);
      }
    }
    triangles = next;
    if (!split) break;
  }
  return (points, triangles);
}

/// Works out the soft shadows.
///
/// The model is dropped into a voxel grid, and short rays from each vertex find
/// how open it is to the studio and to the key light. Without [poses], this is
/// for the bike, and the robot's own parts are left out.
///
/// Returns the key light and the openness of each vertex.
Float32List bake(ModelData model, List<Pose>? poses) {
  final ModelData(:vertices, :indices, :parts) = model;
  final light = Float32List(vertices.length ~/ ModelData.floatsPerVertex * 2)
    ..fillRange(0, vertices.length ~/ ModelData.floatsPerVertex * 2, 1);
  const cell = 5.0;
  const nx = 260, ny = 270, nz = 160;
  const left = -650.0, floor = -10.0, back = -400.0;
  const stride = ModelData.floatsPerVertex;
  final grid = Uint8List(nx * ny * nz);
  int index(double x, double y, double z) {
    final i = (x - left) ~/ cell;
    final j = (y - floor) ~/ cell;
    final k = (z - back) ~/ cell;
    if (x < left || y < floor || z < back) return -1;
    if (i >= nx || j >= ny || k >= nz) return -1;
    return (k * ny + j) * nx + i;
  }

  Part partOf(int i) => parts[vertices[i * stride + 16].toInt()];
  bool skipped(int i) => poses == null && partOf(i).robot;
  V3 point(int i) {
    final p = V3(
      vertices[i * stride],
      vertices[i * stride + 1],
      vertices[i * stride + 2],
    );
    return poses?[vertices[i * stride + 16].toInt()].apply(p) ?? p;
  }

  for (var t = 0; t < indices.length; t += 3) {
    // Lamps and the floor cast no shadow.
    if (vertices[indices[t] * stride + 12] == Kind.floor.index) continue;
    if (skipped(indices[t])) continue;
    final a = point(indices[t]);
    final ab = point(indices[t + 1]) - a;
    final ac = point(indices[t + 2]) - a;
    final longest = math.max((ab - ac).length, math.max(ab.length, ac.length));
    final steps = (longest / (cell * 0.7)).ceil();
    for (var i = 0; i <= steps; i++) {
      for (var j = 0; j <= steps - i; j++) {
        final p = a + ab * (i / steps) + ac * (j / steps);
        final at = index(p.x, p.y, p.z);
        if (at >= 0) grid[at] = 1;
      }
    }
  }

  // Directions spread evenly over a sphere.
  List<V3> sphere(int count) => List.generate(count, (i) {
    final y = 1 - 2 * (i + 0.5) / count;
    final r = math.sqrt(1 - y * y);
    final a = i * 2.39996;
    return V3(r * math.cos(a), y, r * math.sin(a));
  });
  final few = sphere(64);
  final many = sphere(260);

  // How far a ray gets, from 0 to 1.
  double reach(V3 from, V3 d, int steps) {
    for (var s = 0; s < steps; s++) {
      final k = cell * s;
      final at = index(from.x + d.x * k, from.y + d.y * k, from.z + d.z * k);
      if (at < 0) return 1;
      if (grid[at] != 0) {
        final t = s / steps;
        return t * t;
      }
    }
    return 1;
  }

  for (var i = 0; i < vertices.length; i += stride) {
    if (skipped(i ~/ stride)) continue;
    final p = point(i ~/ stride);
    var n = V3(vertices[i + 3], vertices[i + 4], vertices[i + 5]);
    n = poses?[vertices[i + 16].toInt()].turn.rotate(n) ?? n;
    final isFloor = vertices[i + 12] == Kind.floor.index;
    final from = p + n * (cell * (isFloor ? 1 : 2.2));
    var sum = 0.0;
    var weight = 0.0;
    for (final d in isFloor ? many : few) {
      final w = d.dot(n);
      if (w <= (isFloor ? 0.05 : 0.2)) continue;
      sum += w * reach(from, d, isFloor ? 70 : 22);
      weight += w;
    }
    light[i ~/ stride * 2 + 1] = sum / weight;
    if (isFloor) continue;
    final side = p.z < 0 ? -1 : 1;
    var lit = 0.0;
    for (final d in [
      V3(0.35, 0.8, 0.5 * side),
      V3(0.15, 0.9, 0.4 * side),
      V3(0.55, 0.7, 0.45 * side),
      V3(0.35, 0.7, 0.7 * side),
    ]) {
      lit += reach(from, d.unit, 60) < 1 ? 0 : 0.25;
    }
    light[i ~/ stride * 2] = lit;
  }

  // Blend with the neighbours, to hide the steps of the voxels.
  final count = vertices.length ~/ stride;
  for (final slot in const [0, 1]) {
    for (var pass = 0; pass < 3; pass++) {
      final sums = Float32List(count);
      final weights = Float32List(count);
      for (var t = 0; t < indices.length; t += 3) {
        var sum = 0.0;
        for (var k = 0; k < 3; k++) {
          sum += light[indices[t + k] * 2 + slot];
        }
        for (var k = 0; k < 3; k++) {
          sums[indices[t + k]] += sum;
          weights[indices[t + k]] += 3;
        }
      }
      for (var i = 0; i < count; i++) {
        light[i * 2 + slot] = sums[i] / weights[i];
      }
    }
  }
  return light;
}
