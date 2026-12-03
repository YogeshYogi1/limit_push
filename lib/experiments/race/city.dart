import 'dart:math' as math;
import 'dart:typed_data';

import '../stage/stage_types.dart';
import '../v3.dart';
import 'track.dart';

/// How `world.frag` paints a surface.
enum Surface {
  plain,
  road,
  shining,
  facade,
  pavement,
  paint,
  glow,
  sign,
  arrows,
  smoke,
}

/// The shaders of the city.
const worldSpec = ProgramSpec(
  name: 'world',
  attributes: [('position', 3), ('normal', 3), ('color', 4), ('uv', 2)],
);

/// Collects triangles for the city shaders.
class WorldBuilder {
  static const stride = 12;

  final _floats = <double>[];
  final _indices = <int>[];

  Float32List get vertices => Float32List.fromList(_floats);
  Uint32List get indices => Uint32List.fromList(_indices);

  int vertex(V3 p, V3 normal, V3 color, Surface surface, double u, double v) {
    _floats.addAll([
      p.x, p.y, p.z, //
      normal.x, normal.y, normal.z,
      color.x, color.y, color.z, surface.index.toDouble(),
      u, v,
    ]);
    return _floats.length ~/ stride - 1;
  }

  /// Corners in order around it. The uvs go from [from] to [to] along the first
  /// edge and up the second.
  void quad(
    V3 a,
    V3 b,
    V3 c,
    V3 d,
    V3 color, {
    Surface surface = Surface.plain,
    V3? normal,
    (double, double) from = (0, 0),
    (double, double) to = (1, 1),
  }) {
    final n = normal ?? (b - a).cross(d - a).unit;
    final i = vertex(a, n, color, surface, from.$1, from.$2);
    vertex(b, n, color, surface, to.$1, from.$2);
    vertex(c, n, color, surface, to.$1, to.$2);
    vertex(d, n, color, surface, from.$1, to.$2);
    _indices.addAll([i, i + 1, i + 2, i, i + 2, i + 3]);
  }

  void triangles(List<int> corners) => _indices.addAll(corners);

  /// A box on [base], with its sides along [ahead], up, and right.
  void box(
    V3 base,
    V3 ahead,
    double long,
    double tall,
    double wide,
    V3 color, {
    Surface surface = Surface.plain,
    V3? roof,
  }) {
    final right = V3(-ahead.z, 0, ahead.x).unit;
    final (f, r) = (ahead * (long / 2), right * (wide / 2));
    final up = V3(0, tall, 0);
    final corners = [base - f - r, base + f - r, base + f + r, base - f + r];
    for (var i = 0; i < 4; i++) {
      final (a, b) = (corners[(i + 1) % 4], corners[i]);
      quad(
        a,
        b,
        b + up,
        a + up,
        color,
        surface: surface,
        normal: (a + b - base * 2).unit,
        to: surface == Surface.facade ? ((b - a).length, tall) : (1, 1),
      );
    }
    quad(
      corners[0] + up,
      corners[1] + up,
      corners[2] + up,
      corners[3] + up,
      roof ?? color,
      normal: const V3(0, 1, 0),
    );
  }

  /// A thin pole between two points.
  void pole(V3 a, V3 b, double r, V3 color, {Surface surface = Surface.plain}) {
    final axis = (b - a).unit;
    final x = axis
        .cross(axis.y.abs() > 0.9 ? const V3(1, 0, 0) : const V3(0, 1, 0))
        .unit;
    final y = axis.cross(x);
    for (var i = 0; i < 6; i++) {
      V3 rim(int k) {
        final t = k * math.pi / 3;
        return x * math.cos(t) + y * math.sin(t);
      }

      quad(
        a + rim(i) * r,
        a + rim(i + 1) * r,
        b + rim(i + 1) * r,
        b + rim(i) * r,
        color,
        surface: surface,
        normal: (rim(i) + rim(i + 1)).unit,
      );
    }
  }
}

/// A block of the city, to draw only what is in sight, and the nearest first.
class CityBlock {
  const CityBlock(this.center, this.radius, this.vertices, this.indices);

  final V3 center;
  final double radius;
  final Float32List vertices;
  final Uint32List indices;

  /// Cuts up [all] by where its triangles are.
  static List<CityBlock> cut(WorldBuilder all, {double size = 90}) {
    const stride = WorldBuilder.stride;
    final (vertices, indices) = (all.vertices, all.indices);
    final cells = <(int, int), List<int>>{};
    for (var t = 0; t < indices.length; t += 3) {
      final v = indices[t] * stride;
      cells
          .putIfAbsent((
            (vertices[v] / size).floor(),
            (vertices[v + 2] / size).floor(),
          ), () => [])
          .addAll([indices[t], indices[t + 1], indices[t + 2]]);
    }
    return [for (final cell in cells.values) _block(vertices, cell)];
  }

  static CityBlock _block(Float32List all, List<int> corners) {
    const stride = WorldBuilder.stride;
    final kept = <int, int>{};
    final indices = Uint32List.fromList([
      for (final i in corners) kept.putIfAbsent(i, () => kept.length),
    ]);
    final vertices = Float32List(kept.length * stride);
    var low = const V3(1e9, 1e9, 1e9);
    var high = low * -1;
    for (final MapEntry(key: from, value: to) in kept.entries) {
      final v = from * stride;
      vertices.setRange(to * stride, (to + 1) * stride, all, v);
      final (x, y, z) = (all[v], all[v + 1], all[v + 2]);
      low = V3(math.min(low.x, x), math.min(low.y, y), math.min(low.z, z));
      high = V3(math.max(high.x, x), math.max(high.y, y), math.max(high.z, z));
    }
    return CityBlock(
      V3.lerp(low, high, 0.5),
      (high - low).length / 2,
      vertices,
      indices,
    );
  }
}

/// Where the street lamps are, for their glow.
List<V3> streetLamps(Track track) => [
  for (var s = 0.0; s < track.length - lampGap / 2; s += lampGap)
    for (final side in [-1.0, 1.0]) track.place(s, side * 6.3, 8.1),
];

/// As in `world.frag`.
const lampGap = 36.0;

/// The road and all that stands along it.
WorldBuilder buildCity(Track track) {
  final w = WorldBuilder();
  final random = math.Random(11);
  final n = track.points.length;
  const up = V3(0, 1, 0);

  // Strips along the circuit, from left to right.
  void strip(
    double from,
    double to,
    double y0,
    double y1,
    V3 color,
    Surface surface, {
    int columns = 1,
    bool Function(int i)? where,
  }) {
    for (var i = 0; i < n; i++) {
      if (where != null && !where(i)) continue;
      final p = track.points[i];
      final q = track.points[(i + 1) % n];
      for (var c = 0; c < columns; c++) {
        final (x0, x1) = (
          from + (to - from) * c / columns,
          from + (to - from) * (c + 1) / columns,
        );
        final (h0, h1) = (
          y0 + (y1 - y0) * c / columns,
          y0 + (y1 - y0) * (c + 1) / columns,
        );
        int corner(TrackPoint at, double x, double h, double s) {
          final flat = surface == Surface.road || surface == Surface.pavement;
          return w.vertex(
            at.at + at.right * x + up * h,
            flat
                ? at.ahead
                : (from == to)
                ? at.right * (from > 0 ? -1 : 1)
                : up,
            color,
            surface,
            surface == Surface.arrows ? s : x,
            surface == Surface.arrows ? (h - y0) / (y1 - y0) : s,
          );
        }

        final (s0, s1) = (i * track.gap, (i + 1) * track.gap);
        final a = corner(p, x0, h0, s0);
        corner(p, x1, h1, s0);
        corner(q, x1, h1, s1);
        corner(q, x0, h0, s1);
        w.triangles([a, a + 1, a + 2, a, a + 2, a + 3]);
      }
    }
  }

  strip(
    -wallHalf,
    wallHalf,
    0,
    0,
    const V3(0.026, 0.027, 0.031),
    Surface.road,
    columns: 6,
  );
  const slab = V3(0.085, 0.08, 0.08);
  for (final side in [-1.0, 1.0]) {
    const wall = wallHalf + 0.35;
    // A concrete barrier, then the pavement.
    const concrete = V3(0.17, 0.165, 0.16);
    strip(side * wallHalf, side * wallHalf, 0, 0.75, concrete, Surface.plain);
    strip(side * wallHalf, side * wall, 0.75, 0.75, concrete, Surface.plain);
    strip(side * wall, side * (wall + 4.6), 0.12, 0.12, slab, Surface.pavement);
    strip(
      side * (wall + 4.6),
      side * 34,
      0.12,
      -0.6,
      const V3(0.02, 0.02, 0.024),
      Surface.plain,
      columns: 2,
    );
    // Arrows on the outside of the bends, pointing the way.
    for (var i = 0; i < n; i++) {
      final p = track.points[i];
      if (p.bend * side < 0.011) continue;
      final q = track.points[(i + 1) % n];
      V3 place(TrackPoint t, double h) =>
          t.at + t.right * (side * (wallHalf - 0.03)) + up * h;
      final (s0, s1) = (i * track.gap, (i + 1) * track.gap);
      final flip = side;
      final a = w.vertex(
        place(p, 0.78),
        p.right * -side,
        V3(flip, 0, 0),
        Surface.arrows,
        s0 * flip,
        0,
      );
      w
        ..vertex(
          place(q, 0.78),
          q.right * -side,
          V3(flip, 0, 0),
          Surface.arrows,
          s1 * flip,
          0,
        )
        ..vertex(
          place(q, 1.7),
          q.right * -side,
          V3(flip, 0, 0),
          Surface.arrows,
          s1 * flip,
          1,
        )
        ..vertex(
          place(p, 1.7),
          p.right * -side,
          V3(flip, 0, 0),
          Surface.arrows,
          s0 * flip,
          1,
        )
        ..triangles([a, a + 1, a + 2, a, a + 2, a + 3]);
    }
  }

  // Street lamps.
  const steel = V3(0.05, 0.05, 0.06);
  var index = 0;
  for (var s = 0.0; s < track.length - lampGap / 2; s += lampGap, index++) {
    final p = track.at(s);
    final cool = (index ~/ 6).isOdd;
    for (final side in [-1.0, 1.0]) {
      final foot = track.place(s, side * 8.1, 0.1);
      final head = track.place(s, side * 6.3, 8.2);
      w
        ..pole(foot, foot + up * 7.4, 0.085, steel)
        ..pole(foot + up * 7.4, head, 0.06, steel)
        ..box(
          head - up * 0.12,
          p.ahead,
          0.35,
          0.1,
          1.1,
          cool ? const V3(0.85, 0.95, 1) : const V3(1, 0.78, 0.45),
          surface: Surface.shining,
          roof: steel,
        );
    }
  }

  // Gantries across the road with signs of light. The first is the start.
  for (var i = 0; i < 9; i++) {
    final s = i * track.length / 9 + (i == 0 ? 2 : 0);
    final p = track.at(s);
    final (a, b) = (track.place(s, -8.2), track.place(s, 8.2));
    w
      ..pole(a, a + up * 7.2, 0.16, steel)
      ..pole(b, b + up * 7.2, 0.16, steel)
      ..pole(a + up * 7.2, b + up * 7.2, 0.12, steel)
      ..pole(a + up * 5.4, b + up * 5.4, 0.12, steel);
    final wide = i == 0 ? 6.4 : 3.6;
    final shift = p.ahead * -0.2;
    w.quad(
      a + (b - a) * 0.5 - p.right * wide + up * 5.3 + shift,
      a + (b - a) * 0.5 + p.right * wide + up * 5.3 + shift,
      a + (b - a) * 0.5 + p.right * wide + up * 7.4 + shift,
      a + (b - a) * 0.5 - p.right * wide + up * 7.4 + shift,
      V3(i == 0 ? 0.28 : random.nextDouble(), random.nextDouble(), 0.5),
      surface: Surface.sign,
    );
  }

  // Buildings: a row along the road, and towers behind it.
  bool clear(V3 c, double radius) {
    for (final p in track.points) {
      final d = p.at - c;
      if (d.x * d.x + d.z * d.z < (radius + 12) * (radius + 12)) return false;
    }
    return true;
  }

  final placed = <(V3, double)>[];
  bool free(V3 c, double radius) => placed.every((other) {
    final d = other.$1 - c;
    final gap = (radius + other.$2) * 0.86;
    return d.x * d.x + d.z * d.z > gap * gap;
  });
  for (final (offset, gap, low, high) in const [
    (12.2, 15.0, 9.0, 34.0),
    (52.0, 27.0, 24.0, 95.0),
    (105.0, 44.0, 40.0, 150.0),
  ]) {
    for (var s = 0.0; s < track.length; s += gap) {
      final p = track.at(s);
      for (final side in [-1.0, 1.0]) {
        final long = gap * (0.62 + 0.3 * random.nextDouble());
        final deep = 10 + random.nextDouble() * gap * 0.4;
        final c = p.at + p.right * (side * (offset + deep / 2));
        final radius = math.max(long, deep) / 2;
        // The front stands 12 m from the middle, so only the sides can clash.
        if (!clear(c, deep / 2 - 0.4) || !free(c, radius)) continue;
        placed.add((c, radius));
        final tall =
            low + (high - low) * math.pow(random.nextDouble(), 1.7).toDouble();
        final tone = 0.05 + 0.13 * random.nextDouble();
        final wall = V3(
          tone * (0.9 + 0.35 * random.nextDouble()),
          tone,
          tone * (0.8 + 0.45 * random.nextDouble()),
        );
        final flat = V3(math.cos(p.heading), 0, -math.sin(p.heading));
        final base = V3(c.x, c.y - 0.6, c.z);
        w.box(
          base,
          flat,
          long,
          tall,
          deep,
          wall,
          surface: Surface.facade,
          roof: const V3(0.03, 0.03, 0.04),
        );
        if (tall > 45) {
          w.box(
            base + up * tall,
            flat,
            0.3,
            tall * 0.1,
            0.3,
            const V3(0.06, 0.06, 0.07),
          );
          w.box(
            base + up * (tall * 1.1),
            flat,
            0.7,
            0.7,
            0.7,
            const V3(1, 0.05, 0.03),
            surface: Surface.shining,
          );
        }
        // Signs that stick out over the pavement, and boards on the roofs.
        if (offset < 20 && random.nextDouble() < 0.55) {
          final front = p.at + p.right * (side * (offset - 1.3));
          final high = 5.2 + random.nextDouble() * 2;
          final size = 2.5 + random.nextDouble() * 3.5;
          final from = front - flat * (long * 0.35);
          final across = p.right * (side * 1.2);
          final seed = V3(
            random.nextDouble(),
            random.nextDouble(),
            random.nextDouble(),
          );
          w.quad(
            from + up * high - across * 0.5,
            from + up * high + across * 0.5,
            from + up * (high + size) + across * 0.5,
            from + up * (high + size) - across * 0.5,
            seed,
            surface: Surface.sign,
          );
        }
        if (offset > 20 && offset < 60 && random.nextDouble() < 0.4) {
          final face = c - p.right * (side * (deep / 2 + 0.15));
          final half = flat * (long * 0.36);
          w.quad(
            face - half + up * (tall * 0.68),
            face + half + up * (tall * 0.68),
            face + half + up * (tall * 0.9),
            face - half + up * (tall * 0.9),
            V3(random.nextDouble(), random.nextDouble(), random.nextDouble()),
            surface: Surface.sign,
          );
        }
      }
    }
  }

  // Trees on the pavement.
  for (var s = 11.0; s < track.length; s += 18) {
    for (final side in [-1.0, 1.0]) {
      if (random.nextDouble() < 0.45) continue;
      final foot = track.place(s + random.nextDouble() * 4, side * 10.3, 0.1);
      final tall = 2.6 + random.nextDouble() * 1.4;
      w.pole(foot, foot + up * tall, 0.12, const V3(0.05, 0.035, 0.025));
      for (var k = 0; k < 4; k++) {
        _leaves(
          w,
          foot +
              V3(
                random.nextDouble() * 1.6 - 0.8,
                tall + random.nextDouble() * 1.4,
                random.nextDouble() * 1.6 - 0.8,
              ),
          0.9 + random.nextDouble() * 0.6,
          V3(0.02, 0.05 + 0.03 * random.nextDouble(), 0.025),
        );
      }
    }
  }
  return w;
}

void _leaves(WorldBuilder w, V3 c, double r, V3 color) {
  const rows = 4;
  const columns = 7;
  V3 on(int i, int j) {
    final a = i / rows * math.pi;
    final b = j / columns * 2 * math.pi;
    final rough = 1 + 0.18 * math.sin(i * 5.0 + j % columns * 2.3);
    return V3(
          math.sin(a) * math.cos(b),
          math.cos(a) * 0.8,
          math.sin(a) * math.sin(b),
        ) *
        (r * rough);
  }

  for (var i = 0; i < rows; i++) {
    for (var j = 0; j < columns; j++) {
      final middle = (on(i, j) + on(i + 1, j + 1)).unit;
      w.quad(
        c + on(i, j),
        c + on(i, j + 1),
        c + on(i + 1, j + 1),
        c + on(i + 1, j),
        color,
        normal: middle,
      );
    }
  }
}
