import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'mesh3d.dart';

/// A 3D dragon whose whole mesh is rebuilt in Dart every frame.
///
/// Drag to rotate the view. Tap and it breathes fire.
class DragonExperiment extends StatefulWidget {
  const DragonExperiment({super.key});

  @override
  State<DragonExperiment> createState() => _DragonExperimentState();
}

class _DragonExperimentState extends State<DragonExperiment>
    with SingleTickerProviderStateMixin {
  final _dragon = Dragon();
  late final _painter = DragonPainter(_dragon);
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
      _lastTick = elapsed;
      _dragon.step(math.min(dt, 1 / 20));
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _dragon.dispose();
    _painter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _dragon.breatheFire,
      onPanUpdate: (d) => _dragon.orbit(d.delta),
      child: RepaintBoundary(
        child: ClipRect(
          child: CustomPaint(size: Size.infinite, painter: _painter),
        ),
      ),
    );
  }
}

/// Animation state. The dragon faces +x, with +y up and +z to its right.
class Dragon extends ChangeNotifier {
  double time = 0;
  double _yaw = -0.8;
  double _pitch = 0.48;
  double _fireUntil = 0;

  /// 0 with the mouth closed, 1 when breathing fire.
  double jaw = 0;

  final FirePool fire = FirePool();

  double get yaw => _yaw + 0.22 * math.sin(time * 0.35);
  double get pitch => _pitch;
  double get flapPhase => time * 3.4;
  bool get breathing => time < _fireUntil;

  void orbit(Offset delta) {
    _yaw += delta.dx * 0.008;
    _pitch = (_pitch + delta.dy * 0.006).clamp(-0.9, 1.2);
  }

  void breatheFire() => _fireUntil = time + 1.8;

  // The neck and head frame.
  V3 get headBase => V3(
    188 + 4 * math.sin(time * 1.1),
    128 + bob + 5 * math.sin(time * 1.3),
    16 * math.sin(time * 0.7),
  );
  // It turns to its right, towards the default camera, to breathe fire.
  V3 get headForward => V3(
    1,
    -0.22 + 0.12 * jaw + 0.07 * math.sin(time * 1.3),
    0.3 * math.sin(time * 0.7) + 0.4 * jaw,
  ).unit;
  V3 get headSide => headForward.cross(const V3(0, 1, 0)).unit;
  V3 get headUp => headSide.cross(headForward);

  /// The body rises on the downstroke.
  double get bob => -13 * math.sin(flapPhase);

  /// A point relative to the head: forwards, up and to the right.
  V3 head(double forward, double up, double side) =>
      headBase + headForward * forward + headUp * up + headSide * side;

  void step(double dt) {
    time += dt;
    jaw += ((breathing ? 1 : 0) - jaw) * (1 - math.exp(-9 * dt));
    fire.step(dt);
    if (breathing && jaw > 0.5) fire.emit(head(80, -10, 0), headForward, dt);
    notifyListeners();
  }
}

/// Fixed pool of fire particles, drawn with one [Canvas.drawRawAtlas] call.
class FirePool {
  static const _capacity = 900;
  static const _life = 1.0;
  static const _spriteSize = 32.0;

  final _random = math.Random(7);
  final _position = List.filled(_capacity, V3.zero);
  final _velocity = List.filled(_capacity, V3.zero);
  final _age = List.filled(_capacity, double.infinity);
  int _next = 0;
  double _pending = 0;

  final _transforms = Float32List(_capacity * 4);
  final _rects = Float32List(_capacity * 4);
  final _colors = Int32List(_capacity);
  final _paint = Paint()
    ..blendMode = BlendMode.plus
    ..filterQuality = FilterQuality.low;

  double _noise() => _random.nextDouble() - _random.nextDouble();

  void emit(V3 mouth, V3 forward, double dt) {
    _pending += dt * 620;
    while (_pending >= 1) {
      _pending--;
      final direction =
          forward + V3(_noise() * 0.13, _noise() * 0.13, _noise() * 0.13);
      _position[_next] = mouth + direction * (_random.nextDouble() * 10);
      _velocity[_next] = direction * (330 + _random.nextDouble() * 190);
      _age[_next] = _random.nextDouble() * 0.1;
      _next = (_next + 1) % _capacity;
    }
  }

  void step(double dt) {
    final drag = math.exp(-1.5 * dt);
    for (var i = 0; i < _capacity; i++) {
      if (_age[i] >= _life) continue;
      _age[i] += dt;
      // Hot gas rises.
      _velocity[i] = _velocity[i] * drag + V3(0, 90 * dt, 0);
      _position[i] += _velocity[i] * dt;
    }
  }

  void paint(Canvas canvas, Mesh3D mesh, ui.Image sprite) {
    var n = 0;
    for (var i = 0; i < _capacity; i++) {
      final t = _age[i] / _life;
      if (t >= 1) continue;
      final (position, k) = mesh.project(_position[i]);
      final scale = (9 + t * 52) * k / _spriteSize;
      _transforms[n * 4] = scale;
      _transforms[n * 4 + 2] = position.dx - scale * _spriteSize / 2;
      _transforms[n * 4 + 3] = position.dy - scale * _spriteSize / 2;
      _rects[n * 4 + 2] = _spriteSize;
      _rects[n * 4 + 3] = _spriteSize;
      _colors[n] = Color.from(
        alpha: (1 - t) * 0.22,
        red: 1,
        green: math.max(0, 0.62 - t * 0.6),
        blue: math.max(0, 0.26 - t * 0.9),
      ).toARGB32();
      n++;
    }
    if (n == 0) return;
    canvas.drawRawAtlas(
      sprite,
      Float32List.sublistView(_transforms, 0, n * 4),
      Float32List.sublistView(_rects, 0, n * 4),
      Int32List.sublistView(_colors, 0, n),
      BlendMode.modulate,
      null,
      _paint,
    );
  }
}

/// Textures painted once with Canvas. The mesh tints them per vertex.
abstract final class _Texture {
  static const size = 1024.0;
  static const scales = Rect.fromLTWH(2, 2, 1020, 508);
  static const skin = Rect.fromLTWH(2, 516, 506, 506);
  static const plain = Rect.fromLTWH(700, 700, 100, 100);

  static ui.Image _record(double size, void Function(Canvas) paint) {
    final recorder = ui.PictureRecorder();
    paint(Canvas(recorder));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(size.toInt(), size.toInt());
    picture.dispose();
    return image;
  }

  static ui.Image atlas() => _record(size, (canvas) {
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, size, size),
      Paint()..color = Colors.white,
    );

    // Overlapping scales. +x is towards the head, so scales further right are
    // drawn later and cover the ones behind them.
    canvas.save();
    canvas.clipRect(const Rect.fromLTWH(0, 0, size, 512));
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, size, 512),
      Paint()..color = const Color(0xFF4A4A4A),
    );
    const dx = 10.0;
    const dy = 512 / 26;
    final random = math.Random(3);
    for (var column = -1; column < size / dx + 3; column++) {
      for (var row = -1; row < 28; row++) {
        final center = Offset(
          column * dx,
          (row + (column.isEven ? 0 : .5)) * dy,
        );
        final shade = 0.74 + random.nextDouble() * 0.16;
        for (final (grow, tone, shift) in [
          (1.0, 0.3, 0.0),
          (0.86, shade * 0.8, 0.8),
          (0.62, shade, 2.0),
          (0.3, math.min(1.0, shade * 1.18), 3.0),
        ]) {
          canvas.drawOval(
            Rect.fromCenter(
              center: center + Offset(shift, 0),
              width: 25 * grow,
              height: dy * 1.06 * grow,
            ),
            Paint()
              ..color = Color.from(
                alpha: 1,
                red: tone,
                green: tone,
                blue: tone,
              ),
          );
        }
      }
    }
    canvas.restore();

    // Wing skin: veins branching from the wrist (top) to the edge (bottom).
    canvas.save();
    canvas.clipRect(const Rect.fromLTWH(0, 514, 510, 510));
    canvas.drawRect(
      const Rect.fromLTWH(0, 512, 512, 512),
      Paint()..color = const Color(0xFFDADADA),
    );
    void vein(Offset from, double angle, double length, double width) {
      if (length < 16) return;
      final to = from + Offset.fromDirection(angle, length);
      canvas.drawLine(
        from,
        to,
        Paint()
          ..color = const Color(0x70503030)
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );
      final bend = 0.16 + random.nextDouble() * 0.26;
      vein(to, angle + bend, length * 0.78, width * 0.72);
      vein(to, angle - bend, length * 0.78, width * 0.72);
    }

    for (final x in const [90.0, 256.0, 420.0]) {
      vein(Offset(x, 516), math.pi / 2, 120, 5);
    }
    canvas.restore();
  });

  static ui.Image glow() => _record(FirePool._spriteSize, (canvas) {
    const r = FirePool._spriteSize / 2;
    canvas.drawCircle(
      const Offset(r, r),
      r,
      Paint()
        ..shader = ui.Gradient.radial(const Offset(r, r), r, const [
          Color(0xFFFFFFFF),
          Color(0x00FFFFFF),
        ]),
    );
  });
}

class DragonPainter extends CustomPainter {
  DragonPainter(this.dragon) : super(repaint: dragon);

  final Dragon dragon;
  final _mesh = Mesh3D();
  final _atlas = _Texture.atlas();
  final _glow = _Texture.glow();
  late final _meshPaint = Paint()
    ..shader = ImageShader(
      _atlas,
      TileMode.clamp,
      TileMode.clamp,
      Matrix4.identity().storage,
      filterQuality: FilterQuality.medium,
    );

  /// Triangles drawn in the last frame, after skipping hidden ones.
  int get triangleCount => _mesh.triangleCount;

  ui.Picture? _background;
  Size _backgroundSize = Size.zero;

  void dispose() {
    _background?.dispose();
    _meshPaint.shader?.dispose();
    _atlas.dispose();
    _glow.dispose();
  }

  static const _red = V3(0.78, 0.11, 0.07);
  static const _darkRed = V3(0.36, 0.04, 0.06);
  static const _belly = V3(1.0, 0.66, 0.3);
  static const _boneDark = V3(0.2, 0.13, 0.12);
  static const _boneLight = V3(0.95, 0.84, 0.64);

  /// Dark along the back, red on the flanks, golden underneath.
  static V3 _skin(double s, double up) {
    if (up > 0) return V3.lerp(_red, _darkRed, up * up);
    final t = ((-up - 0.5) / 0.3).clamp(0.0, 1.0);
    return V3.lerp(_red, _belly, t);
  }

  static V3 _hide(double s, double up) =>
      V3.lerp(_red, _darkRed, 0.35 + s * 0.4);
  static V3 _horn(double s, double up) => V3.lerp(_boneDark, _boneLight, s);
  static V3 _claw(double s, double up) => V3.lerp(_boneLight, _boneDark, s);

  /// The part of the scale texture that keeps scales a similar size.
  static Rect _scalesFor(double length, double radius) {
    final all = _Texture.scales;
    return Rect.fromLTWH(
      all.left,
      all.top,
      all.width * math.min(1, length / 640),
      all.height * math.min(1, radius / 40),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    _paintBackground(canvas, size);

    final scale = math.min(size.width / 720, size.height / 700);
    _mesh.begin(
      // The tail is longer than the neck, so shift the middle into view.
      center: Offset(
        size.width * 0.5 + 70 * math.cos(dragon.yaw) * scale,
        size.height * 0.52,
      ),
      scale: scale,
      yaw: dragon.yaw,
      pitch: dragon.pitch,
    );
    final flicker = 0.85 + 0.15 * math.sin(dragon.time * 47);
    _mesh.setFireLight(
      dragon.head(120, -10, 0),
      dragon.breathing ? dragon.jaw * flicker : 0,
    );
    _addBody();
    _addHead();
    for (final side in const [1.0, -1.0]) {
      _addWing(side);
      _addLegs(side);
    }
    _mesh.draw(canvas, _meshPaint);
    dragon.fire.paint(canvas, _mesh, _glow);
  }

  void _addBody() {
    final t = dragon.time;
    final bob = dragon.bob;
    // A wave that travels to the tail and grows on the way.
    Ring ring(double x, double y, double w, double h) {
      final loose = ((60 - x) / 400).clamp(0.0, 1.0);
      return Ring(
        V3(
          x,
          y + bob * (1 - loose) + 46 * loose * math.sin(t * 1.9 + x * 0.013),
          95 * loose * math.sin(t * 1.3 + x * 0.011),
        ),
        w,
        h,
      );
    }

    final base = dragon.headBase;
    final body = smoothRings([
      ring(-390, 20, 1.5, 1.5),
      ring(-320, 2, 4.5, 5),
      ring(-245, -12, 8, 9),
      ring(-170, -14, 14, 15),
      ring(-100, -6, 25, 27),
      ring(-40, 0, 33, 36),
      ring(20, 4, 37, 42),
      ring(72, 18, 34, 40),
      ring(112, 46, 22, 27),
      ring(134, 82, 16, 19),
      Ring(V3(152, 112 + bob, base.z * 0.5), 14, 16),
      Ring(base, 14, 15),
    ], 84);
    _mesh.tube(body, tint: _skin, texture: _Texture.scales, segments: 22);

    // Back spikes, from the neck to the tail.
    for (var i = 8; i < body.length - 2; i += 3) {
      final ring = body[i];
      final forward = (body[i + 1].center - body[i - 1].center).unit;
      final side = forward.cross(const V3(0, 1, 0)).unit;
      final up = side.cross(forward);
      final size = 7 + ring.height * 0.5;
      final foot = ring.center + up * (ring.height * 0.86);
      _mesh.tube(
        [
          Ring(foot, 2.4, size * 0.5),
          Ring(
            foot + up * (size * 0.6) - forward * (size * 0.25),
            1.6,
            size * 0.28,
          ),
          Ring(foot + up * size - forward * (size * 0.8), 0.2, 0.2),
        ],
        tint: _horn,
        texture: _Texture.plain,
        up: forward,
        segments: 6,
      );
    }

    // Tail blade.
    final tip = body.first.center;
    final back = (tip - body[3].center).unit;
    _mesh.tube(
      smoothRings([
        Ring(tip - back * 10, 2, 2),
        Ring(tip + back * 8, 19, 2.6),
        Ring(tip + back * 28, 11, 2),
        Ring(tip + back * 56, 0.3, 0.3),
      ], 12),
      tint: _horn,
      texture: _Texture.plain,
    );
  }

  void _addHead() {
    final d = dragon;
    final up = d.headUp;
    Ring at(double x, double y, double w, double h) =>
        Ring(d.head(x, y, 0), w, h);

    _mesh.tube(
      smoothRings([
        at(-16, -1, 13, 14),
        at(-2, 3, 18, 16),
        at(14, 6, 19, 15),
        at(28, 5, 14, 11.5),
        at(44, 2, 10.5, 8.5),
        at(60, 1, 10, 8),
        at(72, 0, 8, 6.5),
        at(79, -2, 0.5, 0.5),
      ], 28),
      tint: (s, n) => V3.lerp(_red, _darkRed, 0.15 + 0.5 * math.max(0, n)),
      texture: _scalesFor(150, 22),
      up: up,
      segments: 18,
    );

    // The lower jaw turns about a hinge below the eyes.
    final open = 0.07 + d.jaw * 0.5;
    V3 jaw(double x, double y, double z) => d.head(
      4 + x * math.cos(open) + y * math.sin(open),
      -8 - x * math.sin(open) + y * math.cos(open),
      z,
    );
    _mesh.tube(
      smoothRings([
        Ring(jaw(-8, 0, 0), 12, 6),
        Ring(jaw(10, -1, 0), 13.5, 5.5),
        Ring(jaw(34, 0, 0), 9.5, 4),
        Ring(jaw(54, 0, 0), 8, 3.6),
        Ring(jaw(66, 1, 0), 0.5, 0.5),
      ], 16),
      tint: (s, n) => n > 0.3
          ? const V3(0.5, 0.06, 0.08)
          : V3.lerp(_red, _belly, (-n).clamp(0.0, 1.0) * 0.8),
      texture: _scalesFor(120, 18),
      up: up,
      segments: 14,
    );

    if (d.jaw > 0.05) {
      _mesh.tube(
        smoothRings([
          Ring(d.head(18, -9, 0), 1, 1),
          Ring(d.head(34, -11, 0), 8, 4 * d.jaw + 1),
          Ring(d.head(56, -13, 0), 1, 1),
        ], 8),
        tint: (_, _) => const V3(1, 0.55, 0.16),
        texture: _Texture.plain,
        up: up,
        glow: 1.4,
      );
    }

    for (final side in const [1.0, -1.0]) {
      void spike(List<Ring> rings, {Tint tint = _horn, int count = 10}) =>
          _mesh.tube(
            smoothRings(rings, count),
            tint: tint,
            texture: _Texture.plain,
            up: d.headForward,
            segments: 8,
          );
      Ring p(double x, double y, double z, double r) =>
          Ring(d.head(x, y, z * side), r);

      // Two pairs of swept-back horns, then cheek and brow spikes.
      spike([
        p(4, 15, 9, 6.5),
        p(-20, 30, 17, 5.6),
        p(-48, 37, 24, 4),
        p(-78, 52, 22, 0.3),
      ], count: 16);
      spike([p(-4, 6, 15, 4.5), p(-24, 10, 26, 3.4), p(-48, 18, 31, 0.3)]);
      spike([p(0, -5, 15, 3.5), p(-14, -9, 23, 2.4), p(-30, -10, 27, 0.3)]);
      spike([p(24, 12, 11, 3.2), p(13, 18, 15, 2.4), p(0, 24, 17, 0.3)]);
      spike([p(70, 5, 4, 2), p(67, 10, 5, 1.4), p(62, 14, 5, 0.3)]);

      for (var i = 0; i < 6; i++) {
        final x = 30 + i * 7.6;
        final z = (11.5 - i * 0.9) * side;
        final long = i == 4 ? 10.0 : 6.0;
        _mesh.tube(
          [
            Ring(d.head(x, -4, z * 0.88), 1.7),
            Ring(d.head(x - 1.5, -4 - long, z * 0.86), 0.2),
          ],
          tint: (_, _) => _boneLight,
          texture: _Texture.plain,
          up: d.headForward,
          segments: 5,
        );
        if (i == 5) continue;
        _mesh.tube(
          [
            Ring(jaw(x - 4, 2, z * 0.78), 1.5),
            Ring(jaw(x - 5, 8, z * 0.8), 0.2),
          ],
          tint: (_, _) => _boneLight,
          texture: _Texture.plain,
          up: d.headForward,
          segments: 5,
        );
      }

      void ball(
        double x,
        double y,
        double z,
        double r,
        V3 color,
        double glow,
      ) => _mesh.tube(
        smoothRings([
          p(x - r, y, z, 0.2),
          Ring(d.head(x, y, z * side), r * 0.6, r * 0.75),
          p(x + r, y, z, 0.2),
        ], 7),
        tint: (_, _) => color,
        texture: _Texture.plain,
        up: up,
        glow: glow,
        bias: 5,
      );
      ball(24, 8.5, 14.5, 5.2, const V3(1, 0.74, 0.12), 1.1);
      ball(25, 8.5, 17.0, 1.9, const V3(0.02, 0.01, 0.01), 0);
      ball(73, 2.5, 5.6, 1.8, const V3(0.05, 0.01, 0.01), 0);
    }
  }

  void _addWing(double side) {
    final phase = dragon.flapPhase;
    // Each section of the wing lags behind the one closer to the body.
    final inner = 0.34 + 0.5 * math.sin(phase);
    final middle = 0.2 + 0.56 * math.sin(phase - 0.5);
    final outer = -0.02 + 0.62 * math.sin(phase - 1.0);
    final shoulder = V3(58, 34 + dragon.bob, 22);

    // The wing is laid out flat, as (forwards, outwards), then bent upwards.
    V3 bend(Offset p, [double lift = 0]) {
      final a = p.dy.clamp(-20.0, 78.0);
      final b = (p.dy - 78).clamp(0.0, 80.0);
      final c = math.max(0.0, p.dy - 158);
      return V3(
        shoulder.x + p.dx,
        shoulder.y +
            a * math.sin(inner) +
            b * math.sin(middle) +
            c * math.sin(outer) +
            lift,
        (shoulder.z +
                a * math.cos(inner) +
                b * math.cos(middle) +
                c * math.cos(outer)) *
            side,
      );
    }

    const elbow = Offset(-26, 78);
    const wrist = Offset(24, 158);
    const root = Offset(-128, -6);
    const tips = [
      Offset(-26, 368),
      Offset(-112, 336),
      Offset(-176, 266),
      Offset(-196, 172),
    ];

    V3 skinTint(double u, double v) =>
        V3.lerp(const V3(0.95, 0.36, 0.14), const V3(0.5, 0.06, 0.1), v);

    for (var i = 0; i < tips.length - 1; i++) {
      _mesh.sheet(
        (u, v) {
          final arch = math.sin(u * math.pi);
          final edge = Offset.lerp(tips[i], tips[i + 1], u)!;
          final p = Offset.lerp(wrist, edge, v * (1 - 0.2 * arch))!;
          return bend(p, arch * v * 11);
        },
        columns: 10,
        rows: 12,
        tint: skinTint,
        texture: _Texture.skin,
      );
    }
    // Between the last finger, the arm and the body.
    _mesh.sheet(
      (u, v) {
        final arm = u < 0.5
            ? Offset.lerp(Offset.zero, elbow, u * 2)!
            : Offset.lerp(elbow, wrist, u * 2 - 1)!;
        final arch = math.sin(u * math.pi);
        final edge = Offset.lerp(root, tips.last, u)!;
        final p = Offset.lerp(arm, edge, v * (1 - 0.2 * arch))!;
        return bend(p, arch * v * 11);
      },
      columns: 14,
      rows: 12,
      tint: skinTint,
      texture: _Texture.skin,
    );

    void bone(List<(Offset, double)> points, int count) => _mesh.tube(
      smoothRings([for (final (p, r) in points) Ring(bend(p, 1), r)], count),
      tint: _hide,
      texture: _scalesFor(160, 14),
      up: const V3(1, 0, 0),
      segments: 8,
      bias: 3,
    );
    bone([
      (const Offset(0, -14), 15),
      (Offset.lerp(Offset.zero, elbow, 0.5)!, 12),
      (elbow, 8.5),
      (Offset.lerp(elbow, wrist, 0.5)!, 7.5),
      (wrist, 6.5),
    ], 20);
    for (final tip in tips) {
      final middle = Offset.lerp(wrist, tip, 0.5)! + const Offset(7, 4);
      bone([(wrist, 5), (middle, 3), (tip, 0.6)], 16);
    }
    _mesh.tube(
      smoothRings([
        Ring(bend(wrist), 4.5),
        Ring(bend(wrist + const Offset(16, 4), 5), 3),
        Ring(bend(wrist + const Offset(30, 14), 1), 0.3),
      ], 8),
      tint: _horn,
      texture: _Texture.plain,
      up: const V3(0, 0, 1),
      bias: 3,
    );
  }

  void _addLegs(double side) {
    final sway = 5 * math.sin(dragon.time * 1.7 + side);
    final y = dragon.bob * 0.9;
    void leg(List<(V3, double)> joints) {
      V3 place(V3 p, double s) => V3(p.x - sway * s, p.y + y, p.z * side);
      final rings = [
        for (final (i, (p, r)) in joints.indexed)
          Ring(place(p, i / joints.length), r),
      ];
      _mesh.tube(
        smoothRings(rings, 22),
        tint: _hide,
        texture: _scalesFor(170, 26),
        up: const V3(0, 0, 1),
        segments: 12,
      );
      final foot = rings.last.center;
      for (final spread in const [-1.0, 0.0, 1.0]) {
        final toe = foot + V3(13, -7, spread * 8);
        _mesh.tube(
          [
            Ring(foot, 4.5),
            Ring(foot + V3(7, -1, spread * 5), 4),
            Ring(toe, 3),
          ],
          tint: _hide,
          texture: _scalesFor(40, 8),
          up: const V3(0, 0, 1),
        );
        _mesh.tube(
          smoothRings([
            Ring(toe, 2.9),
            Ring(toe + V3(8, -5, spread * 2), 2),
            Ring(toe + V3(10, -15, spread * 2), 0.2),
          ], 7),
          tint: _claw,
          texture: _Texture.plain,
          up: const V3(0, 0, 1),
          segments: 6,
        );
      }
    }

    leg([
      (const V3(74, 6, 20), 17),
      (const V3(58, -20, 36), 14),
      (const V3(38, -44, 42), 9),
      (const V3(62, -60, 42), 7.5),
      (const V3(84, -70, 40), 5.5),
    ]);
    leg([
      (const V3(-62, 2, 16), 22),
      (const V3(-42, -22, 32), 19),
      (const V3(-28, -48, 38), 11),
      (const V3(-58, -70, 37), 8),
      (const V3(-82, -84, 36), 6),
      (const V3(-76, -98, 36), 5.5),
    ]);
  }

  /// Dusk sky, moon and mountains, recorded once per size.
  void _paintBackground(Canvas canvas, Size size) {
    if (_background == null || _backgroundSize != size) {
      _background?.dispose();
      _backgroundSize = size;
      final recorder = ui.PictureRecorder();
      _drawBackground(Canvas(recorder), size);
      _background = recorder.endRecording();
    }
    canvas.drawPicture(_background!);
  }

  static void _drawBackground(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, h),
          const [
            Color(0xFF070B1E),
            Color(0xFF1B2350),
            Color(0xFF54386B),
            Color(0xFFB65B4E),
          ],
          const [0, 0.42, 0.7, 0.92],
        ),
    );
    final random = math.Random(11);
    for (var i = 0; i < 130; i++) {
      canvas.drawCircle(
        Offset(random.nextDouble() * w, random.nextDouble() * h * 0.55),
        0.4 + random.nextDouble() * 0.8,
        Paint()
          ..color = Colors.white.withValues(alpha: random.nextDouble() * 0.8),
      );
    }
    final moon = Offset(w * 0.7, h * 0.22);
    final r = size.shortestSide * 0.15;
    canvas.drawCircle(
      moon,
      r * 3.2,
      Paint()
        ..shader = ui.Gradient.radial(moon, r * 3.2, const [
          Color(0x77C9D8FF),
          Color(0x00C9D8FF),
        ]),
    );
    canvas.drawCircle(
      moon,
      r,
      Paint()
        ..shader = ui.Gradient.radial(
          moon - Offset(r * 0.3, r * 0.3),
          r * 1.5,
          const [Color(0xFFFFFDF2), Color(0xFFB9C3E2)],
        ),
    );
    for (final (base, rise, color) in const [
      (0.8, 0.1, Color(0xFF4A2F5C)),
      (0.87, 0.09, Color(0xFF2A1D42)),
      (0.94, 0.07, Color(0xFF110E24)),
    ]) {
      final path = Path()..moveTo(0, h);
      for (var i = 0; i <= 24; i++) {
        final peak = i.isEven ? 0.3 : 1.0;
        path.lineTo(
          w * i / 24,
          h * (base - rise * peak * (0.3 + 0.7 * random.nextDouble())),
        );
      }
      path
        ..lineTo(w, h)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(DragonPainter oldDelegate) => oldDelegate.dragon != dragon;
}
