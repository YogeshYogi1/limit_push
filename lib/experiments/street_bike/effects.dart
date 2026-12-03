import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../mesh3d.dart' show V3;
import 'solid.dart';
import 'street_bike.dart';
import 'stunt.dart';
import 'transformation.dart';

/// What is painted around the 3D image: light, smoke, skid marks and sparks.
class StuntEffects {
  StuntEffects(this.canvas, this.size, this.viewProjection);

  final Canvas canvas;
  final Size size;
  final vm.Matrix4 viewProjection;

  /// Null if [p] is behind the camera or right in front of it.
  Offset? _project(V3 p) {
    final q = viewProjection.transformed(vm.Vector4(p.x, p.y, p.z, 1));
    if (q.w < 100) return null;
    return Offset(
      (q.x / q.w + 1) / 2 * size.width,
      (1 - q.y / q.w) / 2 * size.height,
    );
  }

  /// How many pixels one unit takes up at [p].
  double _scaleAt(V3 p) {
    final w = viewProjection.transformed(vm.Vector4(p.x, p.y, p.z, 1)).w;
    return viewProjection.row1.xyz.length * size.height / 2 / math.max(w, 100);
  }

  static const _lampAt = V3(372, 452, 0);

  /// The light the headlamp throws on the floor.
  void pool(Pose lamp, double power) {
    if (power <= 0) return;
    final from = lamp.apply(_lampAt);
    final ahead = lamp.turn.rotate(const V3(1, 0, 0));
    final flat = V3(ahead.x, 0, ahead.z);
    if (flat.length < 0.2) return;
    final forward = flat.unit;
    final across = V3(-forward.z, 0, forward.x);
    final start = V3(from.x, 0, from.z);
    for (var ring = 28; ring >= 1; ring--) {
      final k = ring / 28;
      final path = Path();
      for (var i = 0; i <= 36; i++) {
        final a = i / 36 * 2 * math.pi;
        final p = _project(
          start +
              forward * (560 + 470 * k * math.cos(a)) +
              across * (math.sin(a) * k * (230 + 70 * math.cos(a))),
        );
        if (p == null) return;
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..blendMode = BlendMode.plus
          ..color = const Color(0xFFDDE9FF).withValues(alpha: 0.014 * power),
      );
    }
  }

  /// The beam in the air, and the glare around the lamp.
  void beam(Pose lamp, double power) {
    if (power <= 0) return;
    final from = lamp.apply(_lampAt);
    final ahead = lamp.turn.rotate(const V3(1, -0.16, 0)).unit;
    final tip = _project(from + ahead * 900);
    final start = _project(from);
    if (start == null) return;
    if (tip != null && (tip - start).distance > 1) {
      for (var layer = 1; layer <= 14; layer++) {
        final wide = 0.25 * layer / 14;
        // A cone, seen as the hull of its two ends.
        final points = <Offset>[];
        for (final (distance, radius) in [(0.0, 26.0), (900.0, 900 * wide)]) {
          final center = from + ahead * distance;
          final side = ahead.cross(const V3(0, 1, 0)).unit;
          final up = side.cross(ahead);
          for (var i = 0; i < 20; i++) {
            final a = i * math.pi / 10;
            final p = _project(
              center +
                  side * (radius * math.cos(a)) +
                  up * (radius * math.sin(a)),
            );
            if (p != null) points.add(p);
          }
        }
        canvas.drawPath(
          Path()..addPolygon(_hull(points), true),
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.linear(start, tip, [
              const Color(0xFFDCE8FF).withValues(alpha: 0.038 * power),
              const Color(0x00DCE8FF),
            ]),
        );
      }
    }
    // Glare, if the lamp points this way at all.
    final toEye = _facing(from, ahead);
    if (toEye <= 0) return;
    final radius = 230 * _scaleAt(from);
    canvas.drawCircle(
      start,
      radius,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          start,
          radius,
          [
            const Color(0xFFF2F7FF).withValues(alpha: 0.75 * power * toEye),
            const Color(0xFFBFD6FF).withValues(alpha: 0.22 * power * toEye),
            const Color(0x00BFD6FF),
          ],
          const [0, 0.3, 1],
        ),
    );
  }

  /// How directly [ahead] points at the camera, from -1 to 1.
  double _facing(V3 from, V3 ahead) {
    double depth(V3 p) =>
        viewProjection.transformed(vm.Vector4(p.x, p.y, p.z, 1)).w;
    return depth(from) - depth(from + ahead);
  }

  static List<Offset> _hull(List<Offset> points) {
    if (points.length < 3) return points;
    points.sort(
      (a, b) => a.dx != b.dx ? a.dx.compareTo(b.dx) : a.dy.compareTo(b.dy),
    );
    List<Offset> half(Iterable<Offset> sorted) {
      final out = <Offset>[];
      for (final p in sorted) {
        while (out.length > 1) {
          final (a, b) = (out[out.length - 2], out.last);
          final cross =
              (b.dx - a.dx) * (p.dy - a.dy) - (b.dy - a.dy) * (p.dx - a.dx);
          if (cross > 0) break;
          out.removeLast();
        }
        out.add(p);
      }
      return out..removeLast();
    }

    return [...half(points), ...half(points.reversed)];
  }

  /// Rubber on the floor, which fades before the stunt ends.
  void skidMarks(BikeView view) {
    final stunt = view.stunt;
    if (stunt == null) return;
    final fade =
        1 - smoothStep(view.stuntTime, stunt.seconds - 1, stunt.seconds);
    const step = 0.05;
    for (var s = 0.0; s < view.stuntTime - step; s += step) {
      final motion = BikeMotion.during(stunt, s);
      if (motion.smoke < 0.05) continue;
      final from = motion.tyre;
      final to = BikeMotion.during(stunt, s + step).tyre;
      final along = to - from;
      // Not while it stands still, nor across the jump in a ride.
      if (along.length < 0.5 || along.length > 1500) continue;
      final side = along.cross(const V3(0, 1, 0)).unit * 17;
      final corners = [
        for (final p in [from + side, to + side, to - side, from - side])
          ?_project(p),
      ];
      if (corners.length < 4) continue;
      canvas.drawPath(
        Path()..addPolygon(corners, true),
        Paint()..color = Color.fromRGBO(12, 12, 14, 0.3 * motion.smoke * fade),
      );
    }
  }

  /// Smoke from the rear tyre. Each puff is left where the tyre was.
  void smoke(BikeView view) {
    final stunt = view.stunt;
    if (stunt == null) return;
    const every = 0.035;
    const life = 1.5;
    final newest = (view.stuntTime / every).floor();
    final oldest = math.max(0, ((view.stuntTime - life) / every).ceil());
    for (var i = oldest; i <= newest; i++) {
      final born = i * every;
      final motion = BikeMotion.during(stunt, born);
      if (motion.smoke < 0.05) continue;
      final age = (view.stuntTime - born) / life;
      final random = math.Random(i);
      double drift() => (random.nextDouble() - 0.5) * 2;
      final at =
          motion.tyre +
          V3(
            drift() * 30 + drift() * 130 * age,
            20 + (90 + 130 * random.nextDouble()) * age,
            drift() * 30 + drift() * 130 * age,
          );
      final center = _project(at);
      if (center == null) continue;
      final radius = (36 + 150 * math.sqrt(age)) * _scaleAt(at);
      final alpha =
          0.34 * motion.smoke * math.pow(1 - age, 1.6) * math.min(1, age * 12);
      final color = Color.lerp(
        const Color(0xFFB4B8C0),
        const Color(0xFF6E747F),
        view.night,
      )!;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(
            center,
            radius,
            [
              color.withValues(alpha: alpha),
              color.withValues(alpha: alpha * 0.55),
              color.withValues(alpha: 0),
            ],
            const [0, 0.5, 1],
          ),
      );
    }
  }

  /// The flame from the exhaust, under the bike on the right.
  void flame(BikeMotion motion, double time) {
    if (motion.flame < 0.02) return;
    final pose = motion.pose('exhaust');
    final from = pose.apply(const V3(-54, 100, 78));
    // From the left, the engine is in front of it.
    if (_facing(from, pose.turn.rotate(const V3(0, 0, 1))) < -0.2) return;
    final ahead = pose.turn.rotate(const V3(-0.75, -0.12, 0.62)).unit;
    for (final (i, (color, long, wide)) in const [
      (Color(0xFFFF5A12), 1.0, 25.0),
      (Color(0xFFFFA62B), 0.72, 18.0),
      (Color(0xFFFFE9A8), 0.46, 11.0),
      (Color(0xFF7DB4FF), 0.2, 9.0),
    ].indexed) {
      for (var k = 11; k >= 0; k--) {
        final s = k / 11;
        final flicker = math.sin(time * 43 + k * 1.7 + i) * 9 * s;
        final p = from + ahead * (250 * motion.flame * long * s);
        final center = _project(V3(p.x, p.y + flicker, p.z));
        if (center == null) continue;
        final radius = wide * (1.1 - s) * (0.6 + 0.4 * motion.flame);
        final r = math.max(0.5, radius * 1.5 * _scaleAt(p));
        canvas.drawCircle(
          center,
          r,
          Paint()
            ..shader = ui.Gradient.radial(center, r, [
              color.withValues(alpha: 0.6),
              color.withValues(alpha: 0),
            ]),
        );
      }
    }
  }

  static const _signals = [
    ('lamp', V3(317, 459, 104), 0.7),
    ('tail', V3(-527, 454, 80), -0.7),
  ];

  /// The glow of the turn signals, which blink together.
  void signals(BikeMotion motion, double time) {
    if (time % 0.8 > 0.42) return;
    for (final (part, at, ahead) in _signals) {
      final pose = motion.pose(part);
      for (final side in [1.0, -1.0]) {
        final from = pose.apply(V3(at.x, at.y, at.z * side));
        final seen = _facing(from, pose.turn.rotate(V3(ahead, 0, side).unit));
        final center = _project(from);
        if (seen <= 0 || center == null) continue;
        final alpha = math.min(1.0, seen * 3);
        final radius = 75 * _scaleAt(from);
        canvas.drawCircle(
          center,
          radius,
          Paint()
            ..shader = ui.Gradient.radial(
              center,
              radius,
              [
                const Color(0xFFFFE2A0).withValues(alpha: alpha),
                const Color(0xFFFF9A1A).withValues(alpha: 0.75 * alpha),
                const Color(0xFFFF8A00).withValues(alpha: 0.2 * alpha),
                const Color(0x00FF8A00),
              ],
              const [0, 0.2, 0.45, 1],
            ),
        );
      }
    }
  }

  /// A ring of dust, [age] seconds after something heavy landed.
  void dust(double age, double night) {
    const life = 1.1;
    if (age <= 0 || age >= life) return;
    final t = age / life;
    final random = math.Random(5);
    final color = Color.lerp(
      const Color(0xFFA9A49B),
      const Color(0xFF6E747F),
      night,
    )!;
    for (var i = 0; i < 44; i++) {
      final angle = (i + random.nextDouble()) / 44 * 2 * math.pi;
      final far = 180 + (330 + 260 * random.nextDouble()) * math.sqrt(t);
      final at = V3(
        math.cos(angle) * far,
        14 + 90 * random.nextDouble() * t,
        math.sin(angle) * far,
      );
      final center = _project(at);
      if (center == null) continue;
      final radius = (34 + 90 * t) * _scaleAt(at);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(center, radius, [
            color.withValues(alpha: 0.5 * (1 - t) * (1 - t)),
            color.withValues(alpha: 0),
          ]),
      );
    }
  }

  /// Sparks fly from each part as it locks into place.
  void sparks(BikeView view, Transformation transformation, List<Pose> poses) {
    const life = 0.55;
    for (final (index, lock) in transformation.locks) {
      final age = (view.change - lock) * Transformation.seconds;
      if (age <= 0 || age >= life) continue;
      final at = poses[index].apply(transformation.parts[index].center);
      final random = math.Random(index);
      for (var i = 0; i < 9; i++) {
        final angle = random.nextDouble() * 2 * math.pi;
        final speed = 150 + 330 * random.nextDouble();
        final up = 60 + 320 * random.nextDouble();
        Offset? when(double s) => _project(
          V3(
            at.x + math.cos(angle) * speed * s,
            math.max(2, at.y + up * s - 700 * s * s),
            at.z + math.sin(angle) * speed * s,
          ),
        );
        final (a, b) = (when(age), when(math.max(0, age - 0.045)));
        if (a == null || b == null) continue;
        final left = 1 - age / life;
        canvas.drawLine(
          a,
          b,
          Paint()
            ..color = Color.lerp(
              const Color(0xFFE2470A),
              const Color(0xFFFFC23D),
              left,
            )!.withValues(alpha: left)
            ..strokeWidth = 0.6 + 1.6 * left
            ..strokeCap = StrokeCap.round,
        );
      }
    }
  }
}
