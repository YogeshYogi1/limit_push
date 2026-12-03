/// The models that only the race needs: lighter bikes, riders and cars.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../street_bike/solid.dart';
import '../v3.dart';
import 'city.dart';

/// [model] without the robot, and with the details smaller than [cell] merged.
ModelData lighter(ModelData model, double cell) {
  const stride = ModelData.floatsPerVertex;
  final ModelData(:vertices, :indices, :parts) = model;

  // Points that share a cell become one, in the middle of them.
  final cells = <int, int>{};
  final sums = <double>[];
  final cellOf = Int32List(vertices.length ~/ stride);
  for (var i = 0; i < cellOf.length; i++) {
    final v = i * stride;
    final part = vertices[v + 16].toInt();
    if (parts[part].robot) continue;
    int at(int axis) => (vertices[v + axis] / cell).floor() + 512;
    // Numbers must stay below 2^53 for the web, so no shifts.
    final key = ((part * 1024 + at(0)) * 1024 + at(1)) * 1024 + at(2);
    final c = cells.putIfAbsent(key, () {
      sums.addAll(const [0, 0, 0, 0]);
      return sums.length ~/ 4 - 1;
    });
    cellOf[i] = c;
    for (var axis = 0; axis < 3; axis++) {
      sums[c * 4 + axis] += vertices[v + axis];
    }
    sums[c * 4 + 3]++;
  }

  final made = <int, int>{};
  final seen = <(int, int, int)>{};
  final out = <double>[];
  final triangles = <int>[];
  int vertex(int i) {
    final v = i * stride;
    final kind = vertices[v + 12].toInt();
    final faces =
        (vertices[v + 3] > 0.3 ? 2 : (vertices[v + 3] < -0.3 ? 1 : 0)) * 9 +
        (vertices[v + 4] > 0.3 ? 2 : (vertices[v + 4] < -0.3 ? 1 : 0)) * 3 +
        (vertices[v + 5] > 0.3 ? 2 : (vertices[v + 5] < -0.3 ? 1 : 0));
    final c = cellOf[i];
    return made.putIfAbsent((c * 16 + kind) * 27 + faces, () {
      final at = out.length;
      out.addAll(Float32List.sublistView(vertices, v, v + stride));
      for (var axis = 0; axis < 3; axis++) {
        out[at + axis] = sums[c * 4 + axis] / sums[c * 4 + 3];
      }
      return at ~/ stride;
    });
  }

  for (var t = 0; t < indices.length; t += 3) {
    final (a, b, c) = (indices[t], indices[t + 1], indices[t + 2]);
    if (parts[vertices[a * stride + 16].toInt()].robot) continue;
    final corners = [cellOf[a], cellOf[b], cellOf[c]]..sort();
    final [x, y, z] = corners;
    if (x == y || y == z) continue;
    // Both faces of a thin sheet end up in the same place.
    if (!seen.add((x, y, z))) continue;
    triangles.addAll([vertex(a), vertex(b), vertex(c)]);
  }
  return ModelData(
    Float32List.fromList(out),
    Uint32List.fromList(triangles),
    parts,
  );
}

const _suit = Finish(V3(0.022, 0.023, 0.027), rough: 0.5);

/// Red, because `bike.frag` swaps that for the color of the racer.
const _bright = Finish(V3(0.62, 0.012, 0.015), rough: 0.38);
const _white = Finish(V3(0.72, 0.72, 0.74), rough: 0.35);
const _visor = Finish(V3(0.01, 0.012, 0.02), rough: 0.06);
const _rubber = Finish(V3(0.014, 0.014, 0.015), rough: 0.75);

/// Someone in a racing suit, sitting on the bike. One part, in its units.
ModelData buildRider() {
  final m = Modeler()..part('rider', whole: true);

  void ball(V3 c, V3 size, Finish finish, {double turn = 0, double from = 0}) {
    const rows = 14;
    const columns = 22;
    final tilt = Q.about(const V3(0, 0, 1), turn);
    final points = <V3>[];
    for (var i = 0; i <= rows; i++) {
      final a = from + (math.pi - from) * i / rows;
      for (var j = 0; j <= columns; j++) {
        final b = j / columns * 2 * math.pi;
        points.add(
          c +
              tilt.rotate(
                V3(
                  size.x * math.sin(a) * math.cos(b),
                  size.y * math.cos(a),
                  size.z * math.sin(a) * math.sin(b),
                ),
              ),
        );
      }
    }
    m.add(
      points,
      [
        for (var i = 0; i < rows; i++)
          for (var j = 0; j < columns; j++) ...[
            for (final (p, q) in const [
              (0, 0),
              (0, 1),
              (1, 1),
              (0, 0),
              (1, 1),
              (1, 0),
            ])
              (i + p) * (columns + 1) + j + q,
          ],
      ],
      finish,
      crease: 70,
    );
  }

  void limb(List<V3> line, double r, List<double> widths, Finish finish) {
    m.pipe(
      line,
      r,
      finish,
      segments: 14,
      steps: 5,
      taper: (t) {
        final x = t * (widths.length - 1);
        final i = x.floor().clamp(0, widths.length - 2);
        final f = x - i;
        return widths[i] + (widths[i + 1] - widths[i]) * f * f * (3 - 2 * f);
      },
    );
  }

  // The back bends from the hips to the neck. Wider than deep.
  final spine = [
    (const V3(-208, 512, 0), 62.0, 92.0),
    (const V3(-196, 562, 0), 78.0, 98.0),
    (const V3(-156, 618, 0), 74.0, 92.0),
    (const V3(-100, 680, 0), 78.0, 104.0),
    (const V3(-44, 735, 0), 80.0, 122.0),
    (const V3(2, 772, 0), 60.0, 112.0),
    (const V3(34, 794, 0), 34.0, 54.0),
  ];
  for (final (from, to, finish) in [(0, 3, _suit), (3, 6, _bright)]) {
    final points = <V3>[];
    const across = 24;
    const fine = 6;
    final rows = (to - from) * fine;
    for (var i = 0; i <= rows; i++) {
      final s = from + i / fine;
      final k = s.floor().clamp(0, spine.length - 2);
      final f = s - k;
      final (a, deepA, wideA) = spine[k];
      final (b, deepB, wideB) = spine[k + 1];
      final (p, _, _) = spine[math.max(k - 1, 0)];
      final (n, _, _) = spine[math.min(k + 2, spine.length - 1)];
      final ease = f * f * (3 - 2 * f);
      final along = V3.lerp(b - p, n - a, f).unit;
      final front = V3(along.y, -along.x, 0);
      for (var j = 0; j <= across; j++) {
        final angle = j / across * 2 * math.pi;
        points.add(
          V3.lerp(a, b, f) +
              front * ((deepA + (deepB - deepA) * ease) * math.cos(angle)) +
              V3(0, 0, (wideA + (wideB - wideA) * ease) * math.sin(angle)),
        );
      }
    }
    m.add(
      points,
      [
        for (var i = 0; i < rows; i++)
          for (var j = 0; j < across; j++)
            for (final (p, q) in const [
              (0, 0),
              (0, 1),
              (1, 1),
              (0, 0),
              (1, 1),
              (1, 0),
            ])
              (i + p) * (across + 1) + j + q,
      ],
      finish,
      crease: 80,
    );
  }
  ball(const V3(-196, 520, 0), const V3(74, 52, 100), _suit);
  // The hump of a racing suit.
  ball(const V3(-62, 800, 0), const V3(84, 34, 46), _suit, turn: 0.72);

  m.both((s) {
    // Legs.
    limb(
      [V3(-185, 520, 58 * s), V3(-70, 490, 112 * s), V3(48, 428, 128 * s)],
      60,
      const [1.15, 1.1, 0.82],
      _suit,
    );
    ball(V3(52, 424, 128 * s), const V3(50, 48, 46), _bright);
    limb(
      [V3(50, 424, 128 * s), V3(-30, 318, 134 * s), V3(-98, 226, 130 * s)],
      46,
      const [1.0, 1.02, 0.72],
      _suit,
    );
    // Boots.
    limb(
      [V3(-70, 262, 131 * s), V3(-100, 214, 130 * s)],
      40,
      const [1.0, 0.92],
      _rubber,
    );
    limb(
      [V3(-122, 206, 130 * s), V3(-40, 196, 134 * s), V3(22, 186, 136 * s)],
      28,
      const [1.15, 1.1, 0.7],
      _rubber,
    );
    // Arms.
    ball(V3(-16, 752, 112 * s), const V3(54, 50, 46), _white);
    limb(
      [V3(-12, 748, 116 * s), V3(22, 700, 172 * s), V3(52, 648, 206 * s)],
      44,
      const [1.08, 1.0, 0.82],
      _bright,
    );
    ball(V3(54, 645, 207 * s), const V3(37, 36, 36), _suit);
    limb(
      [V3(54, 645, 207 * s), V3(104, 618, 202 * s), V3(146, 596, 190 * s)],
      35,
      const [1.0, 0.96, 0.72],
      _suit,
    );
    ball(V3(160, 592, 186 * s), const V3(34, 26, 34), _white);
  });

  // The helmet looks ahead, over the tank.
  limb([const V3(20, 782, 0), const V3(62, 836, 0)], 44, const [1, 1], _suit);
  ball(const V3(78, 872, 0), const V3(88, 84, 74), _bright, turn: -0.2);
  ball(const V3(112, 842, 0), const V3(62, 46, 56), _white, turn: -0.25);
  ball(const V3(100, 876, 0), const V3(72, 34, 69.5), _visor, turn: -0.18);
  // A fin at the back of it.
  ball(const V3(10, 900, 0), const V3(44, 14, 36), _white, turn: 0.35);

  final model = m.finish(cuts: const {});
  // Darker where the body hides the sky.
  const stride = ModelData.floatsPerVertex;
  final v = model.vertices;
  for (var i = 0; i < v.length; i += stride) {
    final below = ((v[i + 1] - 200) / 420).clamp(0.0, 1.0);
    final faces = 0.62 + 0.38 * v[i + 4];
    final open = (0.35 + 0.65 * below) * (0.45 + 0.55 * faces);
    v[i + 9] = open;
    v[i + 13] = open;
  }
  return model;
}

/// A hatchback, 4.3 m long, with its middle on the ground. x is ahead.
WorldBuilder buildCar() {
  final w = WorldBuilder();
  const white = V3(1, 1, 1);
  const glass = V3(0.035, 0.04, 0.05);
  const dark = V3(0.02, 0.02, 0.022);

  // Rows from the back to the front: x, bottom, belt, half width, roof, and
  // half the width of the roof.
  const rows = [
    (-2.12, 0.42, 0.78, 0.74, 0.80, 0.66),
    (-2.02, 0.26, 0.96, 0.84, 1.00, 0.70),
    (-1.72, 0.22, 0.99, 0.88, 1.34, 0.60),
    (-1.10, 0.20, 0.98, 0.90, 1.46, 0.60),
    (-0.10, 0.20, 0.96, 0.90, 1.47, 0.60),
    (0.45, 0.20, 0.94, 0.90, 1.34, 0.59),
    (1.12, 0.20, 0.92, 0.89, 0.96, 0.72),
    (1.75, 0.24, 0.80, 0.86, 0.84, 0.68),
    (2.06, 0.34, 0.64, 0.74, 0.67, 0.60),
  ];
  List<V3> ring(int i) {
    final (x, low, belt, wide, roof, top) = rows[i];
    final side = [
      V3(x, low, wide * 0.94),
      V3(x, (low + belt) / 2, wide),
      V3(x, belt, wide * 0.97),
      V3(x, roof, top),
    ];
    return [
      ...side,
      V3(x, roof + 0.03, 0),
      for (final p in side.reversed) V3(p.x, p.y, -p.z),
    ];
  }

  for (var i = 0; i < rows.length - 1; i++) {
    final (a, b) = (ring(i), ring(i + 1));
    for (var j = 0; j < a.length - 1; j++) {
      final window = (j == 2 || j == a.length - 4) && i >= 2 && i <= 5;
      // The windscreen, and the one at the back.
      final screen = (j == 3 || j == 4) && (i == 5 || i == 1);
      var n = (b[j] - a[j]).cross(a[j + 1] - a[j]).unit;
      final middle =
          (a[j] + b[j + 1]) * 0.5 - V3((a[j].x + b[j].x) / 2, 0.6, 0);
      if (n.dot(middle) < 0) n = n * -1;
      w.quad(
        a[j],
        b[j],
        b[j + 1],
        a[j + 1],
        window || screen ? glass : white,
        surface: Surface.paint,
        normal: n,
      );
    }
  }
  for (final i in [0, rows.length - 1]) {
    final r = ring(i);
    final n = V3(i == 0 ? -1 : 1, 0, 0);
    final from = w.vertex(V3(r[0].x, 0.5, 0), n, white, Surface.paint, 0, 0);
    for (final p in r) {
      w.vertex(p, n, white, Surface.paint, 0, 0);
    }
    for (var j = 0; j < r.length - 1; j++) {
      w.triangles([from, from + 1 + j, from + 2 + j]);
    }
  }
  const ahead = V3(1, 0, 0);
  for (final side in [-1.0, 1.0]) {
    // Lamps, wheels and mirrors.
    w
      ..box(
        V3(-2.09, 0.66, side * 0.58),
        ahead,
        0.08,
        0.17,
        0.30,
        const V3(1, 0.03, 0.02),
        surface: Surface.shining,
      )
      ..box(
        V3(1.98, 0.52, side * 0.54),
        ahead,
        0.12,
        0.12,
        0.30,
        const V3(1, 0.97, 0.9),
        surface: Surface.shining,
      )
      ..box(
        V3(0.55, 0.98, side * 1.0),
        ahead,
        0.12,
        0.13,
        0.18,
        white,
        surface: Surface.paint,
      );
    for (final x in [-1.32, 1.36]) {
      final hub = V3(x, 0.33, side * 0.93);
      for (final (r, z, color) in const [
        (0.34, 0.0, dark),
        (0.22, 0.012, V3(0.3, 0.31, 0.33)),
        (0.07, 0.02, dark),
      ]) {
        final n = V3(0, 0, side);
        final c = w.vertex(hub + n * z, n, color, Surface.plain, 0, 0);
        for (var k = 0; k <= 20; k++) {
          final a = k * math.pi / 10;
          w.vertex(
            hub + n * z + V3(math.cos(a) * r, math.sin(a) * r, 0),
            n,
            color,
            Surface.plain,
            0,
            0,
          );
        }
        for (var k = 0; k < 20; k++) {
          w.triangles([c, c + 1 + k, c + 2 + k]);
        }
      }
      for (var k = 0; k < 20; k++) {
        V3 rim(int k) =>
            V3(math.cos(k * math.pi / 10), math.sin(k * math.pi / 10), 0);
        final in_ = V3(0, 0, side * -0.22);
        w.quad(
          hub + rim(k) * 0.34,
          hub + rim(k + 1) * 0.34,
          hub + rim(k + 1) * 0.34 + in_,
          hub + rim(k) * 0.34 + in_,
          dark,
          normal: rim(k),
        );
      }
    }
  }
  // The plate, and the shadow below.
  w
    ..box(
      const V3(-2.13, 0.48, 0),
      ahead,
      0.03,
      0.12,
      0.48,
      const V3(0.6, 0.6, 0.55),
    )
    ..quad(
      const V3(-2.05, 0.2, -0.86),
      const V3(2.0, 0.2, -0.86),
      const V3(2.0, 0.2, 0.86),
      const V3(-2.05, 0.2, 0.86),
      const V3(0.004, 0.004, 0.005),
      normal: const V3(0, -1, 0),
    );
  return w;
}
