import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../street_bike/solid.dart' show Q;
import '../v3.dart';
import 'ride.dart';

const _haze = Color(0xFFE0653F);

/// Paints the road and all that is on it around the bike.
class HighwayScene {
  HighwayScene(this.canvas, this.size, this.ride, this.matrix)
    : _m = matrix.storage;

  final Canvas canvas;
  final Size size;
  final HighwayRide ride;
  final vm.Matrix4 matrix;
  final List<double> _m;

  final _points = <double>[];
  final _colors = <int>[];

  /// The road bends and rolls far ahead. At the bike it is straight and flat.
  V3 _bend(V3 p) {
    if (p.x <= 0) return p;
    final d = ride.distance / 90000;
    final far = p.x / 10000;
    return V3(
      p.x,
      p.y + 150 * math.sin(d * 1.7) * far * far,
      p.z + 330 * (math.sin(d) + 0.6 * math.sin(d * 2.3)) * far * far,
    );
  }

  (double, double, double) _clip(V3 p) {
    final q = _bend(p);
    return (
      _m[0] * q.x + _m[4] * q.y + _m[8] * q.z + _m[12],
      _m[1] * q.x + _m[5] * q.y + _m[9] * q.z + _m[13],
      _m[3] * q.x + _m[7] * q.y + _m[11] * q.z + _m[15],
    );
  }

  Offset? project(V3 p) {
    final (x, y, w) = _clip(p);
    if (w < 120) return null;
    return Offset((x / w + 1) / 2 * size.width, (1 - y / w) / 2 * size.height);
  }

  double scaleAt(V3 p) =>
      matrix.row1.xyz.length * size.height / 2 / math.max(_clip(p).$3, 120);

  /// Adds a convex polygon. With [cull], only if it is seen from outside.
  void _poly(
    List<V3> corners,
    Color color, {
    bool cull = false,
    double glow = 0,
  }) {
    const near = 120.0;
    final raw = [for (final p in corners) _clip(p)];
    final seen = <(double, double, double)>[];
    for (var i = 0; i < raw.length; i++) {
      final (a, b) = (raw[i], raw[(i + 1) % raw.length]);
      if (a.$3 >= near) seen.add(a);
      if ((a.$3 >= near) != (b.$3 >= near)) {
        final t = (near - a.$3) / (b.$3 - a.$3);
        seen.add((a.$1 + (b.$1 - a.$1) * t, a.$2 + (b.$2 - a.$2) * t, near));
      }
    }
    if (seen.length < 3) return;
    final xs = [for (final p in seen) (p.$1 / p.$3 + 1) / 2 * size.width];
    final ys = [for (final p in seen) (1 - p.$2 / p.$3) / 2 * size.height];
    if (cull) {
      var area = 0.0;
      for (var i = 0; i < xs.length; i++) {
        final j = (i + 1) % xs.length;
        area += xs[i] * ys[j] - xs[j] * ys[i];
      }
      if (area >= 0) return;
    }
    final haze = (1 - math.exp(-math.max(0, corners.first.x) / 42000));
    final argb = Color.lerp(color, _haze, haze * (1 - glow))!.toARGB32();
    for (var i = 1; i < xs.length - 1; i++) {
      _points.addAll([xs[0], ys[0], xs[i], ys[i], xs[i + 1], ys[i + 1]]);
      _colors.addAll([argb, argb, argb]);
    }
  }

  void _flush() {
    if (_points.isEmpty) return;
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      Float32List.fromList(_points),
      colors: Int32List.fromList(_colors),
    );
    canvas.drawVertices(vertices, BlendMode.dst, Paint());
    vertices.dispose();
    _points.clear();
    _colors.clear();
  }

  void _flat(double x0, double x1, double z0, double z1, double y, Color c) =>
      _poly([V3(x0, y, z0), V3(x0, y, z1), V3(x1, y, z1), V3(x1, y, z0)], c);

  void sky() {
    final far = project(const V3(60000, 0, 0));
    final horizon = (far?.dy ?? size.height * 0.4).clamp(0.0, size.height);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, horizon),
          const [
            Color(0xFF140B33),
            Color(0xFF51206B),
            Color(0xFFC23A62),
            Color(0xFFFF9A4D),
          ],
          const [0, 0.45, 0.78, 1],
        ),
    );
    final random = math.Random(4);
    final stars = [
      for (var i = 0; i < 70; i++)
        Offset(
          random.nextDouble() * size.width,
          random.nextDouble() * horizon * 0.5,
        ),
    ];
    canvas.drawPoints(
      ui.PointMode.points,
      stars,
      Paint()
        ..color = const Color(0x99FFFFFF)
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round,
    );
    // A low sun, cut by bars.
    final radius = math.min(size.width * 0.27, horizon * 0.5);
    final sun = Offset(
      size.width / 2 + ((far?.dx ?? 0) - size.width / 2) * 0.35,
      horizon - radius * 0.55,
    );
    canvas
      ..drawCircle(
        sun,
        radius * 2.2,
        Paint()
          ..shader = ui.Gradient.radial(sun, radius * 2.2, const [
            Color(0x66FFB35C),
            Color(0x00FFB35C),
          ]),
      )
      ..save()
      ..clipRect(Rect.fromLTRB(0, 0, size.width, horizon))
      ..drawCircle(
        sun,
        radius,
        Paint()
          ..shader = ui.Gradient.linear(
            sun - Offset(0, radius),
            sun + Offset(0, radius),
            const [Color(0xFFFFF0A0), Color(0xFFFF4F7B)],
          ),
      );
    for (var i = 0; i < 5; i++) {
      canvas.drawRect(
        Rect.fromLTWH(
          sun.dx - radius,
          sun.dy + radius * (0.02 + 0.17 * i),
          radius * 2,
          radius * (0.025 + 0.013 * i),
        ),
        Paint()..color = const Color(0xAAC23A62),
      );
    }
    canvas.restore();
  }

  static const _far = 64000.0;

  void road() {
    const back = -3500.0;
    const step = 2000.0;
    final offset = ride.distance % step;
    // Far to near, in strips, so that it can bend.
    for (var x = _far - offset; x > back; x -= step) {
      final (a, b) = (x - step, x + 8);
      final odd = ((ride.distance + x) / step).round().isOdd;
      _flat(
        a,
        b,
        -60000,
        60000,
        -14,
        odd ? const Color(0xFF241433) : const Color(0xFF291738),
      );
      _flat(
        a,
        b,
        -roadHalf,
        roadHalf,
        -6,
        odd ? const Color(0xFF26242E) : const Color(0xFF292731),
      );
      for (final side in [-1, 1]) {
        _flat(
          a,
          b,
          side * (roadHalf - 70) - 28,
          side * (roadHalf - 70) + 28,
          -4,
          const Color(0xFFE9E2D0),
        );
        // A kerb in black and yellow, as in India.
        _flat(
          a,
          b,
          side * (roadHalf + 60) - 60,
          side * (roadHalf + 60) + 60,
          -4,
          odd ? const Color(0xFFF2B632) : const Color(0xFF17151B),
        );
        _flat(
          a + 500,
          a + 1500,
          side * 525 - 22,
          side * 525 + 22,
          -4,
          const Color(0xFFCFC8BA),
        );
      }
    }
    _flush();
  }

  /// Buildings and street lamps, from far to near.
  void roadside() {
    const step = 3200.0;
    final first = (ride.distance / step).floor() - 1;
    for (var i = first + 19; i >= first; i--) {
      final x = i * step - ride.distance;
      for (final side in [-1.0, 1.0]) {
        final random = math.Random(i * 2 + (side > 0 ? 1 : 0));
        final tall = 2600 + 7500 * math.pow(random.nextDouble(), 2).toDouble();
        final half = 900 + random.nextDouble() * 500;
        final z = side * (4600 + random.nextDouble() * 1800);
        final wall = Color.lerp(
          const Color(0xFF2B1C49),
          const Color(0xFF4B2857),
          random.nextDouble(),
        )!;
        _box(V3(x, 0, z), half, tall, half, wall);
        // Lit windows on the two faces that can be seen.
        final lit = random.nextBool()
            ? const Color(0xFFFFD27A)
            : const Color(0xFF7FE3FF);
        for (var floor = 600.0; floor < tall - 500; floor += 760) {
          final inner = z - side * (half + 6);
          if (random.nextDouble() < 0.75) {
            final from = x - half * 0.8 * random.nextDouble();
            _poly(
              [
                V3(from, floor, inner),
                V3(from + half * 0.7, floor, inner),
                V3(from + half * 0.7, floor + 300, inner),
                V3(from, floor + 300, inner),
              ],
              lit,
              glow: 0.5,
            );
          }
          if (random.nextDouble() < 0.6) {
            final from = z - half * 0.8 * random.nextDouble();
            _poly(
              [
                V3(x - half - 6, floor, from),
                V3(x - half - 6, floor, from + half * 0.7),
                V3(x - half - 6, floor + 300, from + half * 0.7),
                V3(x - half - 6, floor + 300, from),
              ],
              lit,
              glow: 0.5,
            );
          }
        }
        if (i.isEven) {
          final pole = side * (roadHalf + 330);
          _box(V3(x, 0, pole), 26, 2500, 26, const Color(0xFF3A3346));
          _box(
            V3(x, 2500, pole - side * 260),
            40,
            60,
            300,
            const Color(0xFFFFE9B5),
          );
        }
      }
    }
    _flush();
  }

  /// A box that stands on [at]. [top] narrows it, and [turn] is about [pivot].
  void _box(
    V3 at,
    double halfX,
    double tall,
    double halfZ,
    Color color, {
    (double, double)? top,
    Q? turn,
    V3 pivot = V3.zero,
  }) {
    final (topX, topZ) = top ?? (halfX, halfZ);
    V3 place(double x, double y, double z) {
      final p = at + V3(x, y, z);
      return turn == null ? p : turn.rotate(p - pivot) + pivot;
    }

    final c = [
      place(-halfX, 0, -halfZ),
      place(halfX, 0, -halfZ),
      place(halfX, 0, halfZ),
      place(-halfX, 0, halfZ),
      place(-topX, tall, -topZ),
      place(topX, tall, -topZ),
      place(topX, tall, topZ),
      place(-topX, tall, topZ),
    ];
    for (final (shade, a, b, d, e) in const [
      (0.5, 2, 1, 5, 6),
      (0.62, 3, 2, 6, 7),
      (0.62, 1, 0, 4, 5),
      (0.8, 0, 3, 7, 4),
      (1.0, 4, 7, 6, 5),
    ]) {
      _poly(
        [c[a], c[b], c[d], c[e]],
        Color.lerp(Colors.black, color, shade)!,
        cull: true,
      );
    }
  }

  static const _paints = [
    Color(0xFFD9DCE3),
    Color(0xFFB92B2B),
    Color(0xFF2F62B5),
    Color(0xFF23252B),
    Color(0xFFE08A1E),
    Color(0xFF2F8A68),
  ];

  void _vehicle(Vehicle v) {
    final kind = v.kind;
    final (w, l, h) = (kind.halfWidth, kind.halfLength, kind.height);
    final at = V3(v.x, v.y, v.z);
    final pivot = at + V3(0, h / 2, 0);
    final since = v.smashed;
    final turn = since == null
        ? null
        : Q.about(const V3(0.5, 0.3, -1), since * 9) *
              Q.about(const V3(1, 0, 0), since * 4);
    final paint = _paints[v.paint % _paints.length];
    void box(
      double x,
      double y,
      double halfX,
      double tall,
      double halfZ,
      Color color, {
      (double, double)? top,
      double z = 0,
    }) => _box(
      at + V3(x, y, z),
      halfX,
      tall,
      halfZ,
      color,
      top: top,
      turn: turn,
      pivot: pivot,
    );

    /// A flat mark on the back, [out] of it.
    void mark(
      double x,
      double z,
      double y,
      double halfZ,
      double tall,
      Color color, {
      double glow = 0,
    }) {
      V3 p(double dz, double dy) {
        final q = at + V3(x, y + dy, z + dz);
        return turn == null ? q : turn.rotate(q - pivot) + pivot;
      }

      _poly(
        [p(-halfZ, 0), p(halfZ, 0), p(halfZ, tall), p(-halfZ, tall)],
        color,
        cull: true,
        glow: glow,
      );
    }

    if (since == null) {
      _flat(
        v.x - l - 60,
        v.x + l + 60,
        v.z - w - 70,
        v.z + w + 70,
        -2,
        const Color(0x99000000),
      );
    }
    const black = Color(0xFF15151A);
    for (final side in [-1.0, 1.0]) {
      for (final x in [l * 0.62, -l * 0.62]) {
        box(x, 0, 150, 260, 60, black, z: side * (w - 60));
      }
    }
    switch (kind) {
      case VehicleKind.car:
        box(0, 130, l, 360, w, paint, top: (l * 0.97, w * 0.95));
        box(
          -l * 0.08,
          490,
          l * 0.62,
          300,
          w * 0.9,
          const Color(0xFF1D2430),
          top: (l * 0.4, w * 0.72),
        );
        box(-l * 0.08, 782, l * 0.4, 16, w * 0.72, paint);
      case VehicleKind.auto:
        box(0, 130, l, 420, w, const Color(0xFF1E7A3C));
        box(
          0,
          550,
          l * 0.9,
          400,
          w * 0.97,
          const Color(0xFFF4C21F),
          top: (l * 0.7, w * 0.85),
        );
        mark(-l * 0.86, 0, 640, w * 0.55, 170, const Color(0xFF1D2430));
      case VehicleKind.bus:
        box(0, 150, l, 1350, w, v.paint.isEven ? _paints[1] : _paints[4]);
        box(0, 1500, l * 0.96, 24, w * 0.95, const Color(0xFFE9E2D0));
        mark(-l - 5, 0, 880, w * 0.82, 430, const Color(0xFF1D2430));
        mark(-l - 5, 0, 640, w * 0.95, 80, const Color(0xFFE9E2D0));
      case VehicleKind.truck:
        box(l * 0.76, 150, l * 0.24, 1200, w * 0.95, _paints[4]);
        box(-l * 0.26, 250, l * 0.74, 1200, w, paint);
        for (var i = 0; i < 4; i++) {
          mark(
            -l - 5,
            -w * 0.72 + i * w * 0.48,
            420,
            w * 0.17,
            900,
            i.isEven ? const Color(0xFFF2B632) : const Color(0xFF2F62B5),
          );
        }
      case VehicleKind.ramp:
        V3 p(double x, double y, double z) {
          final q = at + V3(x, y, z);
          return turn == null ? q : turn.rotate(q - pivot) + pivot;
        }
        _poly(
          [p(-l, 0, w), p(l, 0, w), p(l, h, w)],
          const Color(0xFF6B4A12),
          cull: true,
        );
        _poly(
          [p(l, 0, -w), p(-l, 0, -w), p(l, h, -w)],
          const Color(0xFF6B4A12),
          cull: true,
        );
        // Arrows that run up the slope.
        for (var i = 0; i < 8; i++) {
          final (a, b) = (i / 8, (i + 1) / 8);
          final lit = (i - ride.time * 9).floor() % 4 == 0;
          _poly(
            [
              p(-l + 2 * l * a, h * a, -w),
              p(-l + 2 * l * a, h * a, w),
              p(-l + 2 * l * b, h * b, w),
              p(-l + 2 * l * b, h * b, -w),
            ],
            lit
                ? const Color(0xFFFFF3B0)
                : i.isEven
                ? const Color(0xFFF2A516)
                : const Color(0xFF2A2320),
            glow: lit ? 0.7 : 0.3,
          );
        }
    }
    if (kind == VehicleKind.ramp) return;
    final lampY = kind == VehicleKind.car ? 330.0 : 300.0;
    final blink = v.changesLane && ride.time % 0.5 < 0.28;
    for (final side in [-1.0, 1.0]) {
      mark(
        -l - 8,
        side * w * 0.74,
        lampY,
        w * 0.17,
        90,
        const Color(0xFFFF2B2B),
        glow: 0.8,
      );
      if (blink && side == (v.goal - v.z).sign) {
        mark(
          -l - 10,
          side * w * 0.82,
          lampY + 110,
          w * 0.2,
          130,
          const Color(0xFFFFB020),
          glow: 1,
        );
      }
    }
    mark(-l - 8, 0, lampY - 60, w * 0.3, 80, const Color(0xFFF0EAD6));
  }

  void _orb(Orb orb) {
    final at = V3(
      orb.x,
      420 + 40 * math.sin(ride.time * 5 + orb.x / 900),
      orb.z,
    );
    final center = project(at);
    if (center == null) return;
    final r = 150 * scaleAt(at);
    if (r < 0.6) return;
    canvas
      ..drawCircle(
        center,
        r * 2.1,
        Paint()
          ..shader = ui.Gradient.radial(center, r * 2.1, const [
            Color(0xAA39E6FF),
            Color(0x0039E6FF),
          ]),
      )
      ..drawPath(
        Path()..addPolygon([
          for (final (x, y) in const [
            (0.25, -1.0),
            (-0.6, 0.15),
            (-0.05, 0.15),
            (-0.25, 1.0),
            (0.6, -0.2),
            (0.05, -0.2),
          ])
            center + Offset(x, y) * r,
        ], true),
        Paint()..color = const Color(0xFFEFFFFF),
      );
  }

  /// What is on the road, [ahead] of the bike or between it and the camera.
  void traffic({required bool ahead}) {
    final things = <(double, void Function())>[
      for (final v in ride.vehicles)
        if ((v.x > 0) == ahead) (v.x, () => _vehicle(v)),
      for (final orb in ride.orbs)
        if ((orb.x > 0) == ahead && orb.x < 30000)
          (
            orb.x,
            () {
              _flush();
              _orb(orb);
            },
          ),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    for (final (_, draw) in things) {
      draw();
    }
    _flush();
  }

  /// Streaks at the edges that tell of speed.
  void speedLines() {
    final fast =
        ((ride.kmh - 85) / 60).clamp(0.0, 1.0) + (ride.isRobot ? 0.6 : 0);
    if (fast <= 0 || ride.phase != RidePhase.riding) return;
    final center = Offset(size.width / 2, size.height * 0.4);
    final paint = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < 26; i++) {
      final random = math.Random(i);
      final angle = random.nextDouble() * 2 * math.pi;
      final t = (ride.time * (1.4 + random.nextDouble()) + i * 0.37) % 1;
      final ray = Offset(math.cos(angle), math.sin(angle));
      final reach = size.longestSide * 0.62;
      paint
        ..color = Colors.white.withValues(alpha: 0.22 * t * math.min(1, fast))
        ..strokeWidth = 1 + 1.6 * t;
      canvas.drawLine(
        center + ray * (reach * (0.55 + 0.45 * t)),
        center + ray * (reach * (0.62 + 0.55 * t)),
        paint,
      );
    }
  }

  /// Blasts, and the points that were just earned.
  void events() {
    for (final (i, event) in ride.events.indexed) {
      final age = ride.time - event.time;
      if (event.blast) _blast(event, age, i);
      if (event.text.isEmpty) continue;
      final at = project(event.at + V3(0, 350 + 500 * age, 0));
      if (at == null) continue;
      final fade = (1 - age / 1.2).clamp(0.0, 1.0);
      final text = TextPainter(
        text: TextSpan(
          text: event.text,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            fontStyle: FontStyle.italic,
            color: Color.fromRGBO(255, 236, 140, fade),
            shadows: [
              Shadow(blurRadius: 6, color: Color.fromRGBO(0, 0, 0, fade)),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(
        canvas,
        Offset(
          (at.dx - text.width / 2).clamp(
            8,
            math.max(8, size.width - text.width - 8),
          ),
          at.dy,
        ),
      );
      text.dispose();
    }
  }

  void _blast(RideEvent event, double age, int index) {
    const life = 0.9;
    if (age > life) return;
    final t = age / life;
    final center = project(event.at);
    if (center == null) return;
    final k = scaleAt(event.at);
    final flash = 1500 * k * (0.35 + t);
    canvas.drawCircle(
      center,
      flash,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          center,
          flash,
          [
            Color.fromRGBO(255, 240, 190, math.pow(1 - t, 2) * 1.0),
            Color.fromRGBO(255, 120, 30, math.pow(1 - t, 2) * 0.6),
            const Color(0x00FF5010),
          ],
          const [0, 0.4, 1],
        ),
    );
    final random = math.Random((event.time * 1000).round());
    for (var i = 0; i < 26; i++) {
      final angle = random.nextDouble() * 2 * math.pi;
      final out = (500 + 2100 * random.nextDouble()) * math.sqrt(t) * k;
      final p =
          center +
          Offset(
            math.cos(angle) * out,
            math.sin(angle) * out + 900 * t * t * k,
          );
      canvas.drawCircle(
        p,
        (30 + 60 * random.nextDouble()) * (1 - t) * k + 0.5,
        Paint()
          ..color = Color.lerp(
            const Color(0xFFFFE08A),
            const Color(0xFFD83A12),
            t,
          )!.withValues(alpha: 1 - t),
      );
    }
  }
}
