import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'mesh3d.dart';

/// A street bike that transforms into a robot, part by part.
///
/// Tap to transform. Drag to rotate the view.
class BikeBotExperiment extends StatefulWidget {
  const BikeBotExperiment({super.key});

  @override
  State<BikeBotExperiment> createState() => _BikeBotExperimentState();
}

class _BikeBotExperimentState extends State<BikeBotExperiment>
    with SingleTickerProviderStateMixin {
  final _bot = BikeBot();
  late final _painter = BikeBotPainter(_bot);
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
      _lastTick = elapsed;
      _bot.step(math.min(dt, 1 / 20));
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _bot.dispose();
    _painter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _bot.toggle,
      onPanUpdate: (d) => _bot.orbit(d.delta),
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: ClipRect(child: CustomPaint(painter: _painter)),
            ),
          ),
          const Positioned(
            left: 0,
            right: 0,
            bottom: 36,
            child: Text(
              'TAP TO TRANSFORM',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Color(0x99BFE6FF),
                fontSize: 12,
                letterSpacing: 4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A unit quaternion.
class _Turn {
  const _Turn(this.w, this.x, this.y, this.z);

  factory _Turn.about(V3 axis, double angle) {
    final s = math.sin(angle / 2);
    return _Turn(math.cos(angle / 2), axis.x * s, axis.y * s, axis.z * s);
  }

  static const none = _Turn(1, 0, 0, 0);
  static _Turn rx(double a) => _Turn.about(const V3(1, 0, 0), a);
  static _Turn ry(double a) => _Turn.about(const V3(0, 1, 0), a);
  static _Turn rz(double a) => _Turn.about(const V3(0, 0, 1), a);

  final double w, x, y, z;

  _Turn operator *(_Turn o) => _Turn(
    w * o.w - x * o.x - y * o.y - z * o.z,
    w * o.x + x * o.w + y * o.z - z * o.y,
    w * o.y - x * o.z + y * o.w + z * o.x,
    w * o.z + x * o.y - y * o.x + z * o.w,
  );

  V3 apply(V3 v) {
    final q = V3(x, y, z);
    final t = q.cross(v) * 2;
    return v + t * w + q.cross(t);
  }

  static _Turn lerp(_Turn a, _Turn b, double t) {
    final dot = a.w * b.w + a.x * b.x + a.y * b.y + a.z * b.z;
    final sign = dot < 0 ? -1.0 : 1.0;
    double mix(double p, double q) => p + (q * sign - p) * t;
    final w = mix(a.w, b.w);
    final x = mix(a.x, b.x);
    final y = mix(a.y, b.y);
    final z = mix(a.z, b.z);
    final l = math.sqrt(w * w + x * x + y * y + z * z);
    return _Turn(w / l, x / l, y / l, z / l);
  }
}

/// A position, rotation and size.
class _Pose {
  const _Pose(this.at, [this.turn = _Turn.none, this.size = 1]);

  final V3 at;
  final _Turn turn;
  final double size;

  V3 apply(V3 v) => at + turn.apply(v * size);
  _Pose operator *(_Pose o) => _Pose(apply(o.at), turn * o.turn, size * o.size);
}

double _smooth(double x) {
  final t = x.clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

enum _Bone {
  pelvis,
  chest,
  head,
  thighR,
  thighL,
  shinR,
  shinL,
  footR,
  footL,
  upperArmR,
  upperArmL,
  forearmR,
  forearmL,
}

/// One rigid piece, with a place on the bike and a place on the robot.
class _Part {
  _Part({
    required this.bike,
    required this.bone,
    required this.robot,
    required this.build,
    this.delay = 0,
    this.spins = 0,
    this.wheel = false,
    this.steers = false,
    this.inner = false,
  });

  final _Pose bike;
  final _Bone bone;
  final _Pose robot;
  final void Function(_Builder) build;

  /// When it starts to move, as a fraction of the transformation.
  final double delay;

  /// Extra full turns on the way.
  final int spins;

  final bool wheel;

  /// Turns with the handlebar.
  final bool steers;

  /// Folded away inside the bike, so not drawn there.
  final bool inner;
}

class _Spark {
  _Spark(this.at, this.velocity, this.life, {this.smoke = false});

  V3 at;
  V3 velocity;
  double life;
  final bool smoke;
}

/// State and motion. +x is forwards, +y is up and +z is to the right.
class BikeBot extends ChangeNotifier {
  static const _seconds = 2.8;
  static const _cruise = 620.0;

  final _random = math.Random(4);
  double time = 0;
  double _yaw = -0.5;
  double _pitch = 0.12;
  bool _toRobot = false;

  /// 0 as a bike, 1 as a robot.
  double progress = 0;
  double speed = _cruise;
  double distance = 0;
  double wheelAngle = 0;

  /// 1 at the moment of landing, then fades.
  double impact = 0;
  double _robotSeconds = 0;
  final sparks = <_Spark>[];

  void toggle() => _toRobot = !_toRobot;

  void orbit(Offset delta) {
    _yaw += delta.dx * 0.008;
    _pitch = (_pitch + delta.dy * 0.004).clamp(0.03, 0.6);
  }

  // The camera swings round to face the robot.
  double get yaw =>
      _yaw - 0.72 * _smooth(progress) + 0.1 * math.sin(time * 0.35);
  double get pitch => _pitch;

  Offset get shake => Offset(
    math.sin(time * 90) * 7 * impact,
    math.cos(time * 77) * 9 * impact,
  );

  double get lean => 0.09 * math.sin(time * 0.9) * (speed / _cruise);

  /// The leap in the middle of the transformation.
  double get leap => 85 * math.sin(math.pi * _smooth(progress));

  void step(double dt) {
    time += dt;
    final before = progress;
    progress = (progress + (_toRobot ? dt : -dt) / _seconds).clamp(0.0, 1.0);
    if (before != progress) {
      if (progress == 1 || progress == 0) _land();
      for (var i = 0; i < 3; i++) {
        final out = V3(_noise() * 90, 90 + _noise() * 90, _noise() * 50);
        sparks.add(
          _Spark(
            out + V3(0, leap, 0),
            V3(_noise() * 190, 90 + _noise() * 190, _noise() * 190),
            0.35 + _random.nextDouble() * 0.4,
          ),
        );
      }
    }
    _robotSeconds = progress == 1 ? _robotSeconds + dt : 0;
    impact *= math.exp(-6 * dt);

    final wanted = progress == 0 && !_toRobot ? _cruise : 0.0;
    speed += (wanted - speed) * (1 - math.exp(-(wanted > 0 ? 1.2 : 3) * dt));
    distance += speed * dt;
    wheelAngle -= (speed / 62 + 5 * math.sin(math.pi * progress)) * dt;

    if (progress == 0 && _random.nextDouble() < dt * 22) {
      sparks.add(
        _Spark(
          const V3(-42, 34, 24),
          V3(-speed * 0.5, 20 + _noise() * 15, _noise() * 20),
          0.6,
          smoke: true,
        ),
      );
    }
    for (final spark in sparks) {
      spark.life -= dt;
      spark.at += spark.velocity * dt;
      if (!spark.smoke) spark.velocity += V3(0, -520 * dt, 0);
    }
    sparks.removeWhere((spark) => spark.life <= 0);
    notifyListeners();
  }

  double _noise() => _random.nextDouble() * 2 - 1;

  void _land() {
    impact = 1;
    for (var i = 0; i < 46; i++) {
      final angle = i / 46 * 2 * math.pi;
      final speed = 110 + 170 * _random.nextDouble();
      sparks.add(
        _Spark(
          V3(math.cos(angle) * 40, 6, math.sin(angle) * 40),
          V3(
            math.cos(angle) * speed,
            16 + 34 * _random.nextDouble(),
            math.sin(angle) * speed,
          ),
          0.5 + 0.5 * _random.nextDouble(),
          smoke: i % 3 > 0,
        ),
      );
    }
  }

  /// Where the whole bike is: it leans about its tyres and buzzes a little.
  _Pose get _bikeBase => _Pose(
    V3(0, leap + 0.7 * math.sin(time * 41) + 1.5 * math.sin(time * 7), 0),
    _Turn.rx(lean) * _Turn.rz(0.5 * math.sin(math.pi * _smooth(progress))),
  );

  /// The robot's skeleton. Each bone's frame sits at its upper joint.
  Map<_Bone, _Pose> _skeleton() {
    final t = _robotSeconds;
    // Lands in a crouch, then rises.
    final rise = _smooth((t - 0.25) / 0.9);
    final bend = 0.85 - 0.71 * rise + 0.02 * math.sin(time * 1.8);
    final breath = math.sin(time * 1.8);
    // Every few seconds it raises the cannon and aims.
    final cycle = t % 9;
    final aim = _smooth((cycle - 3) / 0.5) * (1 - _smooth((cycle - 6.5) / 0.7));

    const spread = 0.17;
    final legs = 88 * math.cos(bend) * math.cos(spread);
    final pelvis = _Pose(
      V3(0, 22 + legs * 2 + leap, 0),
      _Turn.ry(0.06 * math.sin(time * 0.8)),
    );
    final chest =
        pelvis *
        _Pose(
          const V3(0, 26, 0),
          _Turn.rz(-0.3 * (1 - rise) - 0.02 * breath) * _Turn.ry(0.14 * aim),
        );
    final look = 0.5 * math.sin(time * 0.7) * (1 - aim) * rise;
    final bones = {
      _Bone.pelvis: pelvis,
      _Bone.chest: chest,
      _Bone.head:
          chest *
          _Pose(
            const V3(2, 90, 0),
            _Turn.ry(look) * _Turn.rz(0.25 * (1 - rise)),
          ),
    };
    for (final (side, thigh, shin, foot, upper, fore) in const [
      (
        1.0,
        _Bone.thighR,
        _Bone.shinR,
        _Bone.footR,
        _Bone.upperArmR,
        _Bone.forearmR,
      ),
      (
        -1.0,
        _Bone.thighL,
        _Bone.shinL,
        _Bone.footL,
        _Bone.upperArmL,
        _Bone.forearmL,
      ),
    ]) {
      final roll = _Turn.rx(-spread * side);
      final hip = _Pose(
        _Pose(pelvis.at).apply(V3(0, 0, 23 * side)),
        roll * _Turn.rz(bend),
      );
      final knee = _Pose(
        hip.apply(const V3(0, -88, 0)),
        roll * _Turn.rz(-bend),
      );
      bones[thigh] = hip;
      bones[shin] = knee;
      bones[foot] = _Pose(
        knee.apply(const V3(0, -88, 0)),
        _Turn.ry(-0.22 * side),
      );

      final raise = side > 0 ? aim : 0.0;
      final swing = 0.12 + 0.05 * breath + 1.25 * raise - 0.3 * (1 - rise);
      final elbow = 0.5 + 0.06 * breath - 0.2 * raise + 0.5 * (1 - rise);
      bones[upper] =
          chest *
          _Pose(
            V3(0, 62 + 1.5 * breath, 60 * side),
            _Turn.rx(-(0.24 - 0.18 * raise) * side) * _Turn.rz(swing),
          );
      bones[fore] = bones[upper]! * _Pose(const V3(0, -58, 0), _Turn.rz(elbow));
    }
    return bones;
  }
}

/// Adds simple solids to the mesh, in the local space of one part.
class _Builder {
  _Builder(this.mesh);

  final Mesh3D mesh;
  _Pose pose = const _Pose(V3.zero);
  double wheelAngle = 0;

  static const _blank = Rect.fromLTWH(0, 0, 0, 0);

  /// A convex [outline] in x and y, with a size at each depth in z.
  void solid(
    List<Offset> outline,
    List<(double z, double size)> layers,
    V3 color, {
    double mirror = 0.4,
    double glow = 0,
    double bias = 0,
  }) {
    final middle = outline.reduce((a, b) => a + b) / outline.length.toDouble();
    final rings = [
      for (final (z, size) in layers)
        [
          for (final p in outline)
            pose.apply(
              V3(
                middle.dx + (p.dx - middle.dx) * size,
                middle.dy + (p.dy - middle.dy) * size,
                z,
              ),
            ),
        ],
    ];
    final inside = pose.apply(
      V3(middle.dx, middle.dy, (layers.first.$1 + layers.last.$1) / 2),
    );
    void face(List<V3> corners) => mesh.polygon(
      corners,
      inside: inside,
      color: color,
      mirror: mirror,
      glow: glow,
      gloss: 0.5,
      bias: bias,
    );
    face(rings.first);
    face(rings.last);
    for (var i = 0; i < rings.length - 1; i++) {
      for (var k = 0; k < outline.length; k++) {
        final next = (k + 1) % outline.length;
        face([
          rings[i][k],
          rings[i][next],
          rings[i + 1][next],
          rings[i + 1][k],
        ]);
      }
    }
  }

  /// A block with beveled edges, given its centre and half sizes.
  void block(
    V3 c,
    V3 half,
    V3 color, {
    double mirror = 0.4,
    double glow = 0,
    double bias = 0,
    double taper = 1,
  }) {
    final b = math.min(half.x, half.y) * 0.3;
    solid(
      [
        Offset(c.x - half.x * taper, c.y - half.y + b),
        Offset(c.x - half.x * taper + b, c.y - half.y),
        Offset(c.x + half.x * taper - b, c.y - half.y),
        Offset(c.x + half.x * taper, c.y - half.y + b),
        Offset(c.x + half.x, c.y + half.y - b),
        Offset(c.x + half.x - b, c.y + half.y),
        Offset(c.x - half.x + b, c.y + half.y),
        Offset(c.x - half.x, c.y + half.y - b),
      ],
      [
        (c.z - half.z, 0.82),
        (c.z - half.z * 0.8, 1),
        (c.z, 1),
        (c.z + half.z * 0.8, 1),
        (c.z + half.z, 0.82),
      ],
      color,
      mirror: mirror,
      glow: glow,
      bias: bias,
    );
  }

  void tube(
    List<(V3, double)> points,
    V3 color, {
    int segments = 9,
    double glow = 0,
    V3 up = const V3(0, 0, 1),
    double bias = 0,
  }) => mesh.tube(
    [
      for (final (p, r) in points)
        Ring(pose.apply(p), math.max(0.1, r * pose.size)),
    ],
    tint: (_, _) => color,
    texture: _blank,
    up: pose.turn.apply(up),
    segments: segments,
    glow: glow,
    gloss: 0.8,
    bias: bias,
  );

  /// A closed cylinder between two points.
  void rod(V3 a, V3 b, double r, V3 color, {double glow = 0, double bias = 0}) {
    final along = (b - a).unit;
    tube(
      [
        (a, 0),
        (a + along * 0.2, r * 0.92),
        (a + along * 1.5, r),
        (V3.lerp(a, b, 0.5), r),
        (b - along * 1.5, r),
        (b - along * 0.2, r * 0.92),
        (b, 0),
      ],
      color,
      glow: glow,
      bias: bias,
      up: along.z.abs() > 0.9 ? const V3(0, 1, 0) : const V3(0, 0, 1),
    );
  }

  void ring(double radius, double width, double height, V3 color, double z) {
    const steps = 36;
    mesh.tube(
      [
        for (var i = 0; i <= steps; i++)
          Ring(
            pose.apply(
              V3(
                radius * math.cos(i / steps * 2 * math.pi),
                radius * math.sin(i / steps * 2 * math.pi),
                z,
              ),
            ),
            height * pose.size,
            width * pose.size,
          ),
      ],
      tint: (_, _) => color,
      texture: _blank,
      up: pose.turn.apply(const V3(0, 0, 1)),
      segments: 10,
      gloss: 0.5,
    );
  }
}

const _red = V3(0.82, 0.05, 0.06);
const _black = V3(0.055, 0.06, 0.075);
const _graphite = V3(0.17, 0.185, 0.21);
const _steel = V3(0.5, 0.53, 0.58);
const _white = V3(0.88, 0.9, 0.94);
const _rubber = V3(0.035, 0.035, 0.04);
const _lamp = V3(0.85, 0.95, 1);
const _cyan = V3(0.2, 0.85, 1);

List<_Part> _createParts() {
  const quarter = math.pi / 2;
  final parts = <_Part>[];

  void wheel({required bool front}) {
    parts.add(
      _Part(
        bike: _Pose(V3(front ? 137 : -137, 62, 0)),
        bone: front ? _Bone.forearmL : _Bone.chest,
        // A shield on the left arm, and a spare on the back.
        robot: front
            ? const _Pose(V3(0, -30, -27), _Turn.none, 0.72)
            : _Pose(const V3(-58, 42, 0), _Turn.ry(quarter), 0.8),
        delay: front ? 0.3 : 0.12,
        spins: 1,
        wheel: true,
        steers: front,
        build: (b) {
          b.ring(50, front ? 11 : 14, 12, _rubber, 0);
          b.ring(38.5, front ? 8 : 10, 3, _red, 0);
          for (var i = 0; i < 5; i++) {
            for (final split in const [-0.16, 0.16]) {
              final a = b.wheelAngle + i / 5 * 2 * math.pi;
              final outer = a + split;
              b.tube(
                [
                  (V3(9 * math.cos(a), 9 * math.sin(a), 0), 4.2),
                  (V3(24 * math.cos(outer), 24 * math.sin(outer), 0), 2.7),
                  (V3(38 * math.cos(outer), 38 * math.sin(outer), 0), 2.6),
                ],
                _graphite,
                segments: 6,
              );
            }
          }
          b.rod(const V3(0, 0, -15), const V3(0, 0, 15), 8, _steel);
          b.ring(front ? 24 : 19, 1, 4, _steel, front ? 13 : 15);
        },
      ),
    );
  }

  wheel(front: true);
  wheel(front: false);

  // Engine: cases, a finned cylinder and a clutch cover.
  parts.add(
    _Part(
      bike: const _Pose(V3(2, 78, 0)),
      bone: _Bone.pelvis,
      robot: const _Pose(V3(0, 12, 0), _Turn.none, 0.62),
      delay: 0.22,
      build: (b) {
        b.block(const V3(-12, -14, 0), const V3(36, 20, 20), _graphite);
        b.solid(
          const [Offset(2, 2), Offset(34, -6), Offset(48, 34), Offset(18, 42)],
          const [(-17, 0.9), (-14, 1), (0, 1), (14, 1), (17, 0.9)],
          _steel,
        );
        for (var i = 0; i < 4; i++) {
          final y = 6.0 + i * 8;
          b.block(
            V3(20 + i * 3.4, y, 0),
            const V3(19, 1.6, 20),
            _graphite,
            bias: 2,
          );
        }
        for (final side in const [1.0, -1.0]) {
          b.rod(V3(-20, -14, 18 * side), V3(-20, -14, 25 * side), 15, _steel);
          b.rod(V3(6, -16, 18 * side), V3(6, -16, 23 * side), 10, _black);
        }
      },
    ),
  );

  // Radiator.
  parts.add(
    _Part(
      bike: _Pose(const V3(64, 108, 0), _Turn.rz(0.25)),
      bone: _Bone.pelvis,
      robot: const _Pose(V3(22, 16, 0), _Turn.none, 0.72),
      delay: 0.3,
      build: (b) {
        b.block(V3.zero, const V3(5, 26, 22), _black);
        for (var i = 0; i < 6; i++) {
          b.block(
            V3(5.5, -18 + i * 7.2, 0),
            const V3(1.2, 1.5, 18),
            _steel,
            bias: 3,
          );
        }
      },
    ),
  );

  // Headlamp cowl, with a wolfish main lamp and two pilot lamps.
  parts.add(
    _Part(
      bike: _Pose(const V3(104, 162, 0), _Turn.rz(-0.12)),
      bone: _Bone.chest,
      robot: const _Pose(V3(33, 18, 0), _Turn.none, 0.85),
      delay: 0.34,
      steers: true,
      build: (b) {
        b.solid(
          const [
            Offset(-16, -8),
            Offset(6, -24),
            Offset(19, -14),
            Offset(14, 12),
            Offset(-4, 32),
            Offset(-14, 26),
          ],
          const [(-23, 0.55), (-15, 0.88), (0, 1), (15, 0.88), (23, 0.55)],
          _red,
          mirror: 0.6,
        );
        b.block(
          const V3(17, -6, 0),
          const V3(3, 8, 12),
          _lamp,
          glow: 1.2,
          bias: 9,
        );
        for (final side in const [1.0, -1.0]) {
          b.solid(
            const [Offset(8, 8), Offset(18, 4), Offset(16, 9), Offset(8, 14)],
            [(9 * side, 1), (14 * side, 1), (18 * side, 0.6)],
            _lamp,
            glow: 1,
            bias: 9,
          );
        }
        // Smoked screen.
        b.solid(
          const [
            Offset(2, 24),
            Offset(8, 22),
            Offset(-10, 48),
            Offset(-14, 46),
          ],
          const [(-13, 0.8), (0, 1), (13, 0.8)],
          _black,
          mirror: 0.9,
        );
      },
    ),
  );

  // Front mudguard.
  parts.add(
    _Part(
      bike: const _Pose(V3(137, 62, 0)),
      bone: _Bone.pelvis,
      robot: _Pose(const V3(-16, -48, 0), _Turn.rz(-0.3), 0.62),
      delay: 0.26,
      steers: true,
      build: (b) {
        for (var i = 0; i < 5; i++) {
          final a = 0.75 + i * 0.3;
          final c = a + 0.32;
          b.solid(
            [
              Offset(66 * math.cos(a), 66 * math.sin(a)),
              Offset(70 * math.cos(a), 70 * math.sin(a)),
              Offset(70 * math.cos(c), 70 * math.sin(c)),
              Offset(66 * math.cos(c), 66 * math.sin(c)),
            ],
            const [(-14, 0.8), (-9, 1), (0, 1.05), (9, 1), (14, 0.8)],
            _red,
            mirror: 0.6,
          );
        }
      },
    ),
  );

  // Split seats.
  parts.add(
    _Part(
      bike: const _Pose(V3(-62, 150, 0)),
      bone: _Bone.chest,
      robot: _Pose(const V3(-32, 46, 0), _Turn.rz(quarter)),
      delay: 0.06,
      build: (b) => b.solid(
        const [
          Offset(28, -6),
          Offset(26, 12),
          Offset(6, 0),
          Offset(-24, 1),
          Offset(-30, 10),
          Offset(-32, -6),
        ],
        const [(-19, 0.8), (-15, 1), (0, 1), (15, 1), (19, 0.8)],
        _black,
        mirror: 0.12,
      ),
    ),
  );
  parts.add(
    _Part(
      bike: const _Pose(V3(-126, 168, 0)),
      bone: _Bone.pelvis,
      robot: _Pose(const V3(-24, 4, 0), _Turn.rz(quarter), 0.7),
      delay: 0.02,
      build: (b) {
        b.solid(
          const [
            Offset(32, -8),
            Offset(30, 4),
            Offset(0, 11),
            Offset(-30, 13),
            Offset(-30, 6),
          ],
          const [(-13, 0.8), (-10, 1), (0, 1), (10, 1), (13, 0.8)],
          _black,
          mirror: 0.12,
        );
        // Twin tail lamp strips.
        for (final side in const [1.0, -1.0]) {
          b.block(
            V3(-47, 2, 6 * side),
            const V3(2.5, 5, 2),
            const V3(1, 0.05, 0.05),
            glow: 1.4,
            bias: 12,
          );
        }
      },
    ),
  );

  // Rear number plate hanger.
  parts.add(
    _Part(
      bike: const _Pose(V3(-178, 138, 0)),
      bone: _Bone.pelvis,
      robot: const _Pose(V3(28, -20, 0), _Turn.none, 0.6),
      build: (b) {
        b.solid(
          const [
            Offset(12, 22),
            Offset(4, 24),
            Offset(-16, -24),
            Offset(-10, -26),
          ],
          const [(-7, 1), (0, 1), (7, 1)],
          _black,
        );
        b.solid(
          const [
            Offset(-13, -2),
            Offset(-9, 0),
            Offset(-18, -26),
            Offset(-22, -25),
          ],
          const [(-15, 1), (0, 1), (15, 1)],
          _white,
          bias: 3,
        );
      },
    ),
  );

  // Belly exhaust, which becomes the arm cannon.
  parts.add(
    _Part(
      bike: const _Pose(V3(-8, 36, 22)),
      bone: _Bone.forearmR,
      robot: _Pose(const V3(2, -42, 20), _Turn.rz(quarter), 0.95),
      delay: 0.36,
      spins: 1,
      build: (b) {
        b.tube(
          const [
            (V3(52, 14, -8), 4),
            (V3(40, 0, -3), 5),
            (V3(24, -2, 0), 6),
            (V3(18, -2, 0), 10),
            (V3(-24, 0, 0), 12),
            (V3(-34, 2, 0), 10),
            (V3(-40, 3, 0), 7),
          ],
          _steel,
          segments: 12,
        );
        b.rod(const V3(-38, 3, 0), const V3(-42, 3.5, 0), 6, _black, bias: 3);
        b.rod(const V3(-10, -1, 0), const V3(-4, -1, 0), 13, _red, bias: 2);
      },
    ),
  );

  for (final side in const [1.0, -1.0]) {
    final right = side > 0;
    _Bone pick(_Bone r, _Bone l) => right ? r : l;

    // Tank half: becomes one side of the chest.
    parts.add(
      _Part(
        bike: const _Pose(V3(14, 163, 0)),
        bone: _Bone.chest,
        robot: _Pose(
          V3(13, 46, 7 * side),
          _Turn.ry(0.16 * side) * _Turn.rz(-quarter),
          0.82,
        ),
        delay: 0.2,
        build: (b) {
          b.solid(
            const [
              Offset(50, -8),
              Offset(52, 8),
              Offset(40, 24),
              Offset(12, 28),
              Offset(-20, 18),
              Offset(-44, -2),
              Offset(-50, -15),
              Offset(0, -24),
            ],
            [
              (0, 1),
              (10 * side, 0.99),
              (20 * side, 0.93),
              (28 * side, 0.8),
              (33 * side, 0.56),
            ],
            _red,
            mirror: 0.65,
          );
          // Knee recess and a white flash.
          b.solid(
            const [
              Offset(-34, -10),
              Offset(-6, 2),
              Offset(-2, -10),
              Offset(-20, -15),
            ],
            [(26 * side, 1), (31 * side, 0.9)],
            _black,
            bias: 7,
          );
          b.solid(
            const [Offset(4, 4), Offset(30, 9), Offset(34, 4), Offset(8, -1)],
            [(30 * side, 1), (33.5 * side, 0.95)],
            _white,
            bias: 9,
          );
        },
      ),
    );

    // Tank shroud: becomes the shoulder armor.
    parts.add(
      _Part(
        bike: _Pose(V3(64, 138, 30 * side)),
        bone: pick(_Bone.upperArmR, _Bone.upperArmL),
        robot: _Pose(V3(0, 4, 17 * side), _Turn.rz(quarter * 0.9), 1.02),
        delay: 0.1,
        build: (b) {
          b.solid(
            const [
              Offset(20, 24),
              Offset(34, -8),
              Offset(12, -30),
              Offset(-24, -4),
              Offset(-28, 16),
            ],
            [(-6 * side, 1), (2 * side, 1), (9 * side, 0.72)],
            _red,
            mirror: 0.6,
          );
          b.solid(
            const [
              Offset(12, 8),
              Offset(22, -6),
              Offset(8, -16),
              Offset(-6, 0),
            ],
            [(7 * side, 1), (10.5 * side, 0.9)],
            _black,
            bias: 7,
          );
        },
      ),
    );

    // Perimeter frame beam: becomes the thigh armor.
    parts.add(
      _Part(
        bike: _Pose(V3(14, 122, 25 * side)),
        bone: pick(_Bone.thighR, _Bone.thighL),
        robot: _Pose(V3(1, -42, 17 * side), _Turn.rz(0.95), 0.62),
        delay: 0.16,
        build: (b) => b.solid(
          const [
            Offset(62, 36),
            Offset(68, 22),
            Offset(-46, -36),
            Offset(-62, -38),
            Offset(-64, -22),
            Offset(-30, 4),
            Offset(34, 30),
          ],
          [(-4 * side, 1), (0, 1), (4 * side, 0.9)],
          _steel,
          mirror: 0.5,
        ),
      ),
    );

    // Tail panel: becomes the shin armor.
    parts.add(
      _Part(
        bike: _Pose(V3(-118, 151, 14 * side)),
        bone: pick(_Bone.shinR, _Bone.shinL),
        robot: _Pose(V3(6, -42, 14 * side), _Turn.rz(quarter - 0.25), 0.78),
        delay: 0.04,
        build: (b) => b.solid(
          const [
            Offset(58, -8),
            Offset(46, 4),
            Offset(-40, 18),
            Offset(-58, 20),
            Offset(-58, 10),
            Offset(6, -18),
            Offset(52, -24),
          ],
          [(-5 * side, 1), (2 * side, 1), (7 * side, 0.82)],
          _red,
          mirror: 0.6,
        ),
      ),
    );

    // Swingarm: becomes a piston behind the shin.
    parts.add(
      _Part(
        bike: _Pose(V3(-92, 66, 21 * side)),
        bone: pick(_Bone.shinR, _Bone.shinL),
        robot: _Pose(V3(-17, -40, 0), _Turn.rz(quarter), 0.72),
        delay: 0.14,
        build: (b) => b.solid(
          const [
            Offset(46, 10),
            Offset(44, -2),
            Offset(-48, -10),
            Offset(-52, -2),
            Offset(-46, 5),
          ],
          [(-4 * side, 0.95), (0, 1), (4 * side, 0.95)],
          _graphite,
        ),
      ),
    );

    // Fork leg: becomes a piston on the forearm.
    parts.add(
      _Part(
        bike: _Pose(V3(108, 114, 17 * side), _Turn.rz(0.51)),
        bone: pick(_Bone.forearmR, _Bone.forearmL),
        robot: _Pose(V3(-11, -26, 0), _Turn.none, 0.52),
        delay: 0.28,
        steers: true,
        build: (b) {
          b.rod(const V3(0, -60, 0), const V3(0, 6, 0), 6.5, _black);
          b.rod(const V3(0, 4, 0), const V3(0, 62, 0), 4.6, _steel);
        },
      ),
    );

    // Handlebar with its mirror: becomes a fin on the back.
    parts.add(
      _Part(
        bike: _Pose(V3(70, 186, 10 * side)),
        bone: _Bone.chest,
        robot: _Pose(
          V3(-30, 70, 16 * side),
          _Turn.rx(-0.75 * side) * _Turn.ry(0.3 * side),
          0.9,
        ),
        delay: 0.24,
        steers: true,
        build: (b) {
          b.tube(
            [
              (const V3(6, -8, 0), 3),
              (V3(4, 2, 18 * side), 3),
              (V3(-6, 4, 34 * side), 3),
              (V3(-14, 3, 56 * side), 4.4),
              (V3(-15, 3, 57 * side), 0),
            ],
            _black,
            up: const V3(0, 1, 0),
          );
          b.tube(
            [(V3(-3, 5, 30 * side), 1.5), (V3(4, 26, 40 * side), 1.4)],
            _black,
            segments: 6,
            up: const V3(1, 0, 0),
          );
          b.block(
            V3(3, 30, 46 * side),
            const V3(3, 7, 12),
            _black,
            mirror: 0.7,
          );
        },
      ),
    );

    // Belly pan half: becomes the foot.
    parts.add(
      _Part(
        bike: _Pose(V3(22, 40, 9 * side)),
        bone: pick(_Bone.footR, _Bone.footL),
        robot: const _Pose(V3(12, -10, 0), _Turn.none, 0.9),
        delay: 0.32,
        build: (b) => b.solid(
          const [
            Offset(44, 14),
            Offset(46, 2),
            Offset(30, -13),
            Offset(-36, -13),
            Offset(-42, 0),
            Offset(-10, 12),
          ],
          const [(-12, 0.75), (-8, 1), (0, 1), (8, 1), (12, 0.75)],
          _red,
          mirror: 0.5,
        ),
      ),
    );

    void folded(
      _Bone bone,
      V3 bike,
      double size,
      double delay,
      void Function(_Builder) build,
    ) => parts.add(
      _Part(
        bike: _Pose(bike, _Turn.rz(quarter), size),
        bone: bone,
        robot: const _Pose(V3.zero),
        delay: delay,
        inner: true,
        build: build,
      ),
    );

    folded(
      pick(_Bone.thighR, _Bone.thighL),
      V3(-30, 100, 8 * side),
      0.45,
      0.2,
      (b) {
        b.rod(V3(0, 0, -13), const V3(0, 0, 13), 13, _steel);
        b.block(const V3(0, -44, 0), const V3(13, 34, 12), _graphite);
        b.block(const V3(11, -42, 0), const V3(4, 26, 9), _white, bias: 4);
      },
    );
    folded(pick(_Bone.shinR, _Bone.shinL), V3(-60, 130, 7 * side), 0.4, 0.18, (
      b,
    ) {
      b.rod(const V3(0, 0, -14), const V3(0, 0, 14), 12, _steel);
      b.block(const V3(13, 2, 0), const V3(6, 13, 10), _red, bias: 5);
      b.block(
        const V3(0, -48, 0),
        const V3(15, 38, 13),
        _graphite,
        taper: 1.15,
      );
      b.block(const V3(14, -50, 0), const V3(5, 30, 9), _steel, bias: 4);
    });
    folded(
      pick(_Bone.upperArmR, _Bone.upperArmL),
      V3(10, 150, 8 * side),
      0.4,
      0.25,
      (b) {
        b.rod(V3(0, 0, -20 * side), V3(0, 0, 12 * side), 13, _steel);
        b.block(const V3(0, -32, 0), const V3(10, 24, 10), _graphite);
      },
    );
    folded(
      pick(_Bone.forearmR, _Bone.forearmL),
      V3(20, 150, 8 * side),
      0.35,
      0.27,
      (b) {
        b.rod(const V3(0, 0, -12), const V3(0, 0, 12), 10, _steel);
        b.block(const V3(0, -30, 0), const V3(13, 25, 12), _red, mirror: 0.55);
        b.block(const V3(12, -30, 0), const V3(3, 18, 7), _white, bias: 4);
        // A fist.
        b.block(const V3(2, -64, 0), const V3(9, 10, 9), _graphite);
        for (var i = 0; i < 4; i++) {
          b.block(
            V3(10, -68, -6.6 + i * 4.4),
            const V3(4, 6, 1.9),
            _steel,
            bias: 3,
          );
        }
      },
    );
  }

  // Torso core and neck, folded away inside the tank.
  parts.add(
    _Part(
      bike: const _Pose(V3(0, 130, 0), _Turn.none, 0.4),
      bone: _Bone.chest,
      robot: const _Pose(V3.zero),
      delay: 0.15,
      inner: true,
      build: (b) {
        b.block(const V3(-6, 42, 0), const V3(18, 36, 40), _graphite);
        b.rod(const V3(0, 60, -58), const V3(0, 60, 58), 9, _steel);
        b.rod(const V3(0, -24, 0), const V3(0, 10, 0), 16, _black);
        b.rod(const V3(0, 76, 0), const V3(0, 96, 0), 8, _black);
      },
    ),
  );
  parts.add(
    _Part(
      bike: const _Pose(V3(20, 160, 0), _Turn.none, 0.4),
      bone: _Bone.head,
      robot: const _Pose(V3.zero, _Turn.none, 1.1),
      delay: 0.46,
      inner: true,
      build: (b) {
        b.block(const V3(-2, 20, 0), const V3(16, 18, 14), _red, mirror: 0.55);
        b.solid(
          const [
            Offset(10, 4),
            Offset(15, 2),
            Offset(18, 12),
            Offset(16, 26),
            Offset(10, 26),
          ],
          const [(-10, 0.8), (-5, 1), (0, 1.05), (5, 1), (10, 0.8)],
          _steel,
          bias: 4,
        );
        // Brow and a swept crest.
        b.block(const V3(14, 29, 0), const V3(5, 3, 13), _graphite, bias: 7);
        b.solid(
          const [
            Offset(18, 28),
            Offset(19, 34),
            Offset(-16, 52),
            Offset(-12, 34),
          ],
          const [(-3, 0.8), (0, 1), (3, 0.8)],
          _white,
          bias: 6,
        );
        for (final side in const [1.0, -1.0]) {
          b.solid(
            const [
              Offset(17, 20),
              Offset(19, 20),
              Offset(19, 25),
              Offset(17, 24),
            ],
            [(2.5 * side, 1), (6 * side, 1), (9.5 * side, 0.8)],
            _cyan,
            glow: 1.4,
            bias: 12,
          );
          b.rod(V3(-2, 20, 13 * side), V3(-2, 20, 19 * side), 7, _steel);
          b.solid(
            const [Offset(2, 22), Offset(-6, 22), Offset(-12, 50)],
            [(15 * side, 1), (18.5 * side, 0.9)],
            _graphite,
            bias: 3,
          );
        }
      },
    ),
  );
  return parts;
}

class BikeBotPainter extends CustomPainter {
  BikeBotPainter(this.bot) : super(repaint: bot);

  final BikeBot bot;
  final _mesh = Mesh3D();
  late final _builder = _Builder(_mesh);
  final _parts = _createParts();
  final ui.Image _blank = _record(const Size(4, 4), (canvas) {
    canvas.drawColor(Colors.white, BlendMode.src);
  });
  late final _meshPaint = Paint()
    ..shader = ImageShader(
      _blank,
      TileMode.clamp,
      TileMode.clamp,
      Matrix4.identity().storage,
    );
  ui.Image? _city;
  Size _size = Size.zero;

  int get triangleCount => _mesh.triangleCount;

  void dispose() {
    _city?.dispose();
    _meshPaint.shader?.dispose();
    _blank.dispose();
  }

  static ui.Image _record(Size size, void Function(Canvas) paint) {
    final recorder = ui.PictureRecorder();
    paint(Canvas(recorder));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(size.width.ceil(), size.height.ceil());
    picture.dispose();
    return image;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (_size != size) {
      _size = size;
      _city?.dispose();
      _city = _record(const Size(1600, 260), _drawCity);
    }
    canvas.save();
    canvas.translate(bot.shake.dx, bot.shake.dy);
    _mesh
      ..begin(
        center: Offset(size.width / 2, size.height * 0.74),
        scale: math.min(size.width / 455, size.height / 640),
        yaw: bot.yaw,
        pitch: bot.pitch,
      )
      ..flash = 0.1 + bot.impact * 0.2;
    _paintStreet(canvas, size);

    final skeleton = bot._skeleton();
    final base = bot._bikeBase;
    final steer = _Turn.ry(0.1 * math.sin(bot.time * 0.9 + 0.5));
    for (final part in _parts) {
      _place(part, skeleton, base, steer);
    }
    _paintBeam(canvas, base);
    _mesh.draw(canvas, _meshPaint);
    _paintGlows(canvas, skeleton, base);
    _paintSparks(canvas);
    canvas.restore();
  }

  void _place(_Part part, Map<_Bone, _Pose> skeleton, _Pose base, _Turn steer) {
    final raw = ((bot.progress - part.delay) / 0.52).clamp(0.0, 1.0);
    if (part.inner && raw <= 0) return;
    var bike = part.bike;
    if (part.steers && raw < 1) {
      // Turns about the steering head.
      const head = V3(78, 165, 0);
      bike = _Pose(head, steer) * _Pose(bike.at - head, bike.turn, bike.size);
    }
    bike = base * bike;
    final robot = skeleton[part.bone]! * part.robot;

    // Shoots out, then snaps into place with a slight overshoot.
    final t = raw >= 1 || raw <= 0
        ? raw
        : _smooth(raw) + 0.07 * math.sin(raw * 2 * math.pi) * -raw;
    final arc = math.sin(math.pi * raw);
    final out = (V3(
      (bike.at.x + robot.at.x) * 0.5,
      0,
      (bike.at.z + robot.at.z) * 0.8,
    )).unit;
    var turn = _Turn.lerp(bike.turn, robot.turn, t);
    if (part.spins > 0) {
      turn = turn * _Turn.ry(part.spins * 2 * math.pi * _smooth(raw));
    }
    _builder
      ..wheelAngle = bot.wheelAngle
      ..pose = _Pose(
        V3.lerp(bike.at, robot.at, t) + out * (34 * arc),
        turn,
        bike.size + (robot.size - bike.size) * t.clamp(0.0, 1.0),
      );
    part.build(_builder);
  }

  static void _drawCity(Canvas canvas) {
    final random = math.Random(12);
    const width = 1600.0;
    for (final (tall, color, light) in const [
      (210.0, Color(0xFF1B2348), 0.10),
      (140.0, Color(0xFF0E1330), 0.24),
    ]) {
      var x = 0.0;
      while (x < width) {
        final w = math.min(24 + 34 * random.nextDouble(), width - x);
        final h = tall * (0.35 + 0.65 * random.nextDouble());
        canvas.drawRect(
          Rect.fromLTWH(x, 260 - h, w + 1, h),
          Paint()..color = color,
        );
        for (var wx = x + 4; wx < x + w - 5; wx += 6) {
          for (var wy = 260 - h + 6; wy < 252; wy += 8) {
            if (random.nextDouble() > light) continue;
            canvas.drawRect(
              Rect.fromLTWH(wx, wy, 3, 4),
              Paint()
                ..color =
                    (random.nextBool()
                            ? const Color(0xFFFFC977)
                            : const Color(0xFF7FD8FF))
                        .withValues(alpha: 0.35 + 0.5 * random.nextDouble()),
            );
          }
        }
        x += w;
      }
    }
  }

  void _paintStreet(Canvas canvas, Size size) {
    final horizon = _mesh.horizon;
    final bounds = (Offset.zero & size).inflate(20);
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, math.max(horizon, 1)),
          const [Color(0xFF070A1C), Color(0xFF2A1F55), Color(0xFFC2497A)],
          const [0, 0.62, 1],
        ),
    );
    // The skyline turns with the view.
    final city = _city!;
    final width = city.width.toDouble();
    final shift = (bot.yaw * 420) % width;
    for (var x = shift - width; x < size.width + 20; x += width) {
      canvas.drawImage(city, Offset(x, horizon - 258), Paint());
    }
    final ground = Rect.fromLTRB(
      bounds.left,
      horizon,
      bounds.right,
      bounds.bottom,
    );
    canvas.drawRect(
      ground,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, horizon),
          Offset(0, bounds.bottom),
          const [Color(0xFF3A2348), Color(0xFF15172A), Color(0xFF0B0D18)],
          const [0, 0.3, 1],
        ),
    );

    // Road markings, as flat quads on the ground. Skip any near the camera.
    canvas.save();
    canvas.clipRect(ground);
    void strip(double x0, double x1, double z, double half, Color color) {
      final path = Path();
      for (final (i, (x, side)) in [
        (x0, -half),
        (x1, -half),
        (x1, half),
        (x0, half),
      ].indexed) {
        final (p, k) = _mesh.project(V3(x, 0, z + side));
        if (k > _mesh.project(V3.zero).$2 * 5) return;
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path..close(), Paint()..color = color);
    }

    final offset = bot.distance % 240;
    for (var i = -14; i < 14; i++) {
      final x = i * 240 - offset;
      final fade = (1 - x.abs() / 3400).clamp(0.0, 1.0);
      strip(
        x,
        x + 110,
        -170,
        5,
        const Color(0xFFE9E4FF).withValues(alpha: 0.7 * fade),
      );
      strip(
        x,
        x + 110,
        170,
        5,
        const Color(0xFFE9E4FF).withValues(alpha: 0.7 * fade),
      );
      for (final z in const [-420.0, 420.0]) {
        strip(
          x,
          x + 241,
          z,
          5,
          const Color(0xFF39D4FF).withValues(alpha: 0.8 * fade),
        );
      }
    }
    canvas.restore();

    // Contact shadow.
    final robot = _smooth(bot.progress);
    final height = 1 - bot.leap / 170;
    final shadow = Path();
    for (var i = 0; i < 24; i++) {
      final a = i / 24 * 2 * math.pi;
      final (p, _) = _mesh.project(
        V3(
          math.cos(a) * (195 - 120 * robot) * height,
          0,
          math.sin(a) * (34 + 50 * robot) * height,
        ),
      );
      i == 0 ? shadow.moveTo(p.dx, p.dy) : shadow.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      shadow..close(),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.75 * height)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );
  }

  /// The headlamp's light on the road.
  void _paintBeam(Canvas canvas, _Pose base) {
    final strength = 1 - _smooth(bot.progress * 4);
    if (strength <= 0) return;
    final (from, _) = _mesh.project(base.apply(const V3(124, 156, 0)));
    final (left, k) = _mesh.project(const V3(430, 0, -85));
    final (right, _) = _mesh.project(const V3(430, 0, 85));
    if (k <= 0) return;
    canvas.drawPath(
      Path()
        ..moveTo(from.dx, from.dy)
        ..lineTo(left.dx, left.dy)
        ..lineTo(right.dx, right.dy)
        ..close(),
      Paint()
        ..blendMode = BlendMode.plus
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6)
        ..shader = ui.Gradient.linear(from, (left + right) / 2, [
          const Color(0xFFBFE4FF).withValues(alpha: 0.42 * strength),
          const Color(0x00BFE4FF),
        ]),
    );
  }

  void _glow(Canvas canvas, V3 at, double radius, Color color) {
    final (p, k) = _mesh.project(at);
    canvas.drawCircle(
      p,
      radius * k,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(p, radius * k, [
          color,
          color.withValues(alpha: 0),
        ]),
    );
  }

  void _paintGlows(Canvas canvas, Map<_Bone, _Pose> skeleton, _Pose base) {
    final toViewer = V3(-math.sin(bot.yaw), 0, math.cos(bot.yaw));
    final bike = 1 - _smooth(bot.progress * 4);
    if (bike > 0) {
      if (toViewer.x > -0.2) {
        _glow(
          canvas,
          base.apply(const V3(124, 156, 0)),
          46,
          const Color(0xFFBFE4FF).withValues(alpha: 0.8 * bike),
        );
      }
      if (toViewer.x < 0.4) {
        _glow(
          canvas,
          base.apply(const V3(-174, 170, 0)),
          30,
          const Color(0xFFFF2020).withValues(alpha: 0.7 * bike),
        );
      }
    }
    final robot = _smooth((bot.progress - 0.9) / 0.1);
    final head = skeleton[_Bone.head]!;
    if (robot > 0 && head.turn.apply(const V3(1, 0, 0)).dot(toViewer) > 0.1) {
      for (final side in const [1.0, -1.0]) {
        _glow(
          canvas,
          head.apply(V3(21, 25, 6.5 * side)),
          15,
          const Color(0xFF35D6FF).withValues(alpha: 0.75 * robot),
        );
      }
      _glow(
        canvas,
        skeleton[_Bone.chest]!.apply(const V3(50, 13, 0)),
        30,
        const Color(0xFFBFE4FF).withValues(alpha: 0.6 * robot),
      );
    }
  }

  void _paintSparks(Canvas canvas) {
    for (final spark in bot.sparks) {
      final (p, k) = _mesh.project(spark.at);
      if (spark.smoke) {
        canvas.drawCircle(
          p,
          (26 - 20 * spark.life) * k,
          Paint()
            ..color = const Color(0xFFB9B4D6)
                .withValues(alpha: 0.16 * math.min(1, spark.life * 2)),
        );
      } else {
        final (tail, _) = _mesh.project(spark.at - spark.velocity * 0.035);
        canvas.drawLine(
          p,
          tail,
          Paint()
            ..blendMode = BlendMode.plus
            ..strokeWidth = 2 * k
            ..strokeCap = StrokeCap.round
            ..color = const Color(0xFFFFB84A)
                .withValues(alpha: math.min(1, spark.life * 3)),
        );
      }
    }
  }

  @override
  bool shouldRepaint(BikeBotPainter oldDelegate) => oldDelegate.bot != bot;
}
