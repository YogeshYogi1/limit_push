import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'scene.dart';

/// Must match the haze of `world.frag`.
const _haze = Color(0xFF2A2740);

const _bright = ColorFilter.matrix([
  1.2, 0, 0, 0, -150, //
  0, 1.2, 0, 0, -150,
  0, 0, 1.2, 0, -150,
  0, 0, 0, 1, 0,
]);

/// The sky, then [image] of the [scene] with a glow round what is bright.
void paintRace(Canvas canvas, Size size, RaceScene scene, ui.Image image) {
  final all = Offset.zero & size;
  final horizon = scene.horizon * size.height;
  canvas
    ..save()
    ..clipRect(all)
    ..drawRect(
      all,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, horizon - size.height * 0.75),
          Offset(0, horizon),
          const [Color(0xFF070914), Color(0xFF15152B), _haze],
          const [0, 0.55, 1],
        ),
    );
  _moon(canvas, size, scene, horizon);
  final from = Offset.zero & Size(image.width * 1.0, image.height * 1.0);
  canvas
    ..drawImageRect(
      image,
      from,
      all,
      Paint()..filterQuality = FilterQuality.low,
    )
    ..drawImageRect(
      image,
      from,
      all,
      Paint()
        ..blendMode = BlendMode.plus
        ..colorFilter = _bright
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: size.shortestSide * 0.022,
          sigmaY: size.shortestSide * 0.022,
          tileMode: TileMode.decal,
        ),
    );
  _speedLines(canvas, size, scene);
  canvas
    ..drawRect(
      all,
      Paint()
        ..shader = ui.Gradient.radial(
          size.center(Offset.zero),
          size.longestSide * 0.62,
          const [Color(0x00000000), Color(0x00000000), Color(0x8C02030A)],
          const [0, 0.55, 1],
        ),
    )
    ..restore();
}

void _moon(Canvas canvas, Size size, RaceScene scene, double horizon) {
  // As far to the side as the camera is turned away from it.
  final off = math.sin(scene.heading - 1.1);
  if (math.cos(scene.heading - 1.1) < 0.2) return;
  final at = Offset(
    size.width / 2 + off * size.height * 1.1,
    horizon - size.height * 0.40,
  );
  final r = size.shortestSide * 0.045;
  canvas
    ..drawCircle(
      at,
      r * 5,
      Paint()
        ..shader = ui.Gradient.radial(at, r * 5, const [
          Color(0x4088A0FF),
          Color(0x0088A0FF),
        ]),
    )
    ..drawCircle(at, r, Paint()..color = const Color(0xFFDDE3F5))
    ..drawCircle(
      at + Offset(r * 0.35, -r * 0.2),
      r * 0.22,
      Paint()..color = const Color(0x33707A9A),
    )
    ..drawCircle(
      at + Offset(-r * 0.3, r * 0.3),
      r * 0.3,
      Paint()..color = const Color(0x33707A9A),
    );
}

void _speedLines(Canvas canvas, Size size, RaceScene scene) {
  final race = scene.race;
  final p = race.player;
  final power =
      ((p.speed - 46) / 60).clamp(0.0, 0.3) + p.flame * (p.speed / 60) * 0.5;
  if (power < 0.02) return;
  final center = Offset(size.width / 2, scene.horizon * size.height);
  final long = size.longestSide * 0.75;
  final path = Path();
  for (var i = 0; i < 46; i++) {
    final a = (i * 2.399963) % (2 * math.pi);
    final phase = (race.time * (1.6 + i % 5 * 0.25) + i * 0.618) % 1;
    final from = long * (0.5 + 0.6 * phase);
    final d = Offset(math.cos(a), math.sin(a));
    final n = Offset(-d.dy, d.dx) * (0.8 + 1.6 * phase);
    final to = from + long * 0.14;
    path.addPolygon([
      center + d * from,
      center + d * to + n,
      center + d * to - n,
    ], true);
  }
  canvas.drawPath(
    path,
    Paint()
      ..blendMode = BlendMode.plus
      ..color = Color.lerp(
        const Color(0xFFFFFFFF),
        const Color(0xFF6FB4FF),
        p.flame,
      )!.withValues(alpha: power.clamp(0.0, 0.5)),
  );
}
