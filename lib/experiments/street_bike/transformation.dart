import 'dart:math' as math;
import 'dart:typed_data';

import '../v3.dart';
import 'robot.dart';
import 'solid.dart';
import 'stunt.dart';

/// Where a piece of the bike ends up on the robot, and when it goes there.
class _Dock {
  const _Dock(
    this.joint,
    this.at,
    this.start,
    this.end, {
    this.ahead = const V3(1, 0, 0),
    this.up = const V3(0, 1, 0),
    this.yaw = 0,
    this.scale = 1,
    this.center,
    this.out = 70,
    this.spin = 0,
  });

  /// The joint of the robot that carries it.
  final String joint;

  /// Where its middle, or [center], goes on the standing robot.
  final V3 at;

  /// When it lets go of the bike and when it locks in place, from 0 to 1.
  final double start, end;

  /// Where the bike's forwards and up directions point on the robot. Then it
  /// turns by [yaw] degrees, to the outside.
  final V3 ahead, up;
  final double yaw;
  final double scale;

  /// The point of the bike that goes to [at]. Pieces that share it stay
  /// together.
  final V3? center;

  /// How far it swings away from the body on the way.
  final double out;

  /// Extra whole turns about the axle.
  final int spin;

  Q get turn {
    final x = ahead.unit;
    final y = (up - x * up.dot(x)).unit;
    final z = x.cross(y);
    // From a rotation matrix with columns x, y and z.
    final trace = x.x + y.y + z.z;
    final Q q;
    if (trace > 0) {
      final s = math.sqrt(trace + 1) * 2;
      q = Q((y.z - z.y) / s, (z.x - x.z) / s, (x.y - y.x) / s, s / 4);
    } else if (x.x > y.y && x.x > z.z) {
      final s = math.sqrt(1 + x.x - y.y - z.z) * 2;
      q = Q(s / 4, (y.x + x.y) / s, (z.x + x.z) / s, (y.z - z.y) / s);
    } else if (y.y > z.z) {
      final s = math.sqrt(1 + y.y - x.x - z.z) * 2;
      q = Q((y.x + x.y) / s, s / 4, (z.y + y.z) / s, (z.x - x.z) / s);
    } else {
      final s = math.sqrt(1 + z.z - x.x - y.y) * 2;
      q = Q((z.x + x.z) / s, (z.y + y.z) / s, s / 4, (x.y - y.x) / s);
    }
    return Q.about(const V3(0, 1, 0), -yaw * math.pi / 180) * q;
  }
}

const _down = V3(0, -1, 0);
const _upwards = V3(0, 1, 0);
const _frontAxle = V3(382, 161, 0);
const _rearAxle = V3(-385, 172, 0);
const _wing = V3(-150, 1010, 205);
const _ankle = V3(-84, 146, 150);
const _blade = V3(-22, 672, 254);
const _tailMiddle = V3(-259, 445, 40);

/// For the right side. The left mirrors it.
const _docks = <String, _Dock>{
  // The rear end becomes the lower legs.
  'swingarm': _Dock(
    'shin',
    _ankle,
    0.12,
    0.38,
    ahead: V3(0.3, 1, 0),
    up: V3(-1, 0.3, 0),
    scale: 0.7,
    center: _rearAxle,
  ),
  'rearWheel': _Dock(
    'shin',
    _ankle,
    0.15,
    0.40,
    ahead: V3(0.3, 1, 0),
    up: V3(-1, 0.3, 0),
    scale: 0.7,
    center: _rearAxle,
    out: 130,
    spin: -1,
  ),
  'hugger': _Dock(
    'shin',
    _ankle,
    0.14,
    0.44,
    ahead: V3(1, 1, 0),
    up: V3(-1, 1, 0),
    scale: 0.7,
    center: _rearAxle,
  ),
  'rearGuard': _Dock(
    'shin',
    _ankle,
    0.10,
    0.42,
    ahead: V3(-0.2, 1, 0),
    up: V3(-1, -0.2, 0),
    scale: 0.7,
    center: _rearAxle,
  ),
  'belly': _Dock('foot', V3(40, 50, 164), 0.14, 0.36, scale: 0.8, out: 90),
  // The frame becomes the thighs, the engine the hips and the waist.
  'beam': _Dock(
    'thigh',
    V3(-4, 492, 142),
    0.16,
    0.42,
    ahead: V3(1, 1.05, 0),
    up: V3(-1.05, 1, 0),
    scale: 0.78,
  ),
  'hanger': _Dock(
    'thigh',
    V3(-56, 462, 120),
    0.18,
    0.44,
    ahead: _upwards,
    up: V3(-1, 0, 0),
    scale: 0.62,
  ),
  'crankcase': _Dock(
    'pelvis',
    V3(-4, 628, 118),
    0.22,
    0.46,
    scale: 0.62,
    out: 60,
  ),
  'exhaust': _Dock('pelvis', V3(-66, 640, 0), 0.22, 0.48, scale: 0.72, out: 40),
  'cylinder': _Dock('chest', V3(-16, 792, 0), 0.26, 0.50, scale: 0.72, out: 0),
  'header': _Dock(
    'chest',
    V3(-70, 800, 0),
    0.28,
    0.54,
    ahead: _upwards,
    up: V3(-1, 0, 0),
    scale: 0.6,
    out: 90,
  ),
  'shock': _Dock(
    'chest',
    V3(-82, 760, 0),
    0.30,
    0.54,
    scale: 0.9,
    ahead: V3(1, -0.25, 0),
    up: V3(0.25, 1, 0),
    out: 60,
  ),
  'plate': _Dock(
    'chest',
    V3(-96, 800, 60),
    0.10,
    0.46,
    ahead: _down,
    up: V3(-1, 0, 0),
    scale: 0.6,
    out: 130,
  ),
  // The cooling, the core and the seats make up the torso.
  'radiator': _Dock('chest', V3(36, 800, 0), 0.32, 0.56, scale: 0.62, out: 40),
  'cowl': _Dock('chest', V3(16, 815, 112), 0.34, 0.58, scale: 0.85, out: 90),
  'core': _Dock(
    'chest',
    V3(-34, 890, 0),
    0.34,
    0.58,
    ahead: _upwards,
    up: V3(-1, 0, 0),
    scale: 0.5,
    out: 0,
  ),
  'seat': _Dock(
    'chest',
    V3(-92, 900, 48),
    0.38,
    0.64,
    ahead: _upwards,
    up: V3(-1, 0, 0),
    scale: 0.8,
    out: 120,
  ),
  'pillion': _Dock(
    'chest',
    V3(-84, 740, 34),
    0.34,
    0.60,
    ahead: _upwards,
    up: V3(-1, 0, 0),
    scale: 0.62,
    out: 120,
  ),
  // The tank opens down the middle and folds over the chest.
  'tankBack': _Dock(
    'chest',
    V3(84, 944, 92),
    0.46,
    0.72,
    ahead: V3(0, -1, -0.12),
    up: V3(0, 0.12, -1),
    yaw: 24,
    scale: 0.86,
    out: 130,
  ),
  'tank': _Dock(
    'chest',
    V3(70, 826, 84),
    0.50,
    0.76,
    ahead: V3(0, -1, -0.3),
    up: V3(0, 0.3, -1),
    yaw: 30,
    scale: 0.7,
    out: 150,
  ),
  'lamp': _Dock('chest', V3(112, 920, 0), 0.52, 0.80, scale: 0.72, out: 120),
  // The front end folds onto the back.
  'frontWheel': _Dock(
    'chest',
    _wing,
    0.36,
    0.70,
    ahead: V3(-0.2, -1, 0),
    up: V3(1, -0.2, 0),
    yaw: 48,
    scale: 0.72,
    center: _frontAxle,
    out: 170,
    spin: 1,
  ),
  'fork': _Dock(
    'chest',
    _wing,
    0.36,
    0.70,
    ahead: V3(-0.93, 0.37, 0),
    up: V3(-0.37, -0.93, 0),
    yaw: 48,
    scale: 0.72,
    center: _frontAxle,
    out: 170,
  ),
  'frontGuard': _Dock(
    'chest',
    _wing,
    0.40,
    0.74,
    ahead: V3(1, 0.2, 0),
    up: V3(-0.2, 1, 0),
    yaw: 48,
    scale: 0.72,
    center: _frontAxle,
    out: 170,
  ),
  'bars': _Dock('chest', V3(-92, 1066, 106), 0.58, 0.82, scale: 0.6, out: 110),
  // What is left covers the arms.
  'shroud': _Dock(
    'upperArm',
    V3(-4, 930, 292),
    0.56,
    0.80,
    ahead: V3(0.5, -0.85, 0),
    up: V3(0.85, 0.5, 0),
    scale: 0.9,
    out: 130,
  ),
  'upper': _Dock(
    'upperArm',
    V3(0, 850, 258),
    0.56,
    0.78,
    ahead: _down,
    up: V3(1, 0, 0),
    scale: 0.72,
    out: 90,
  ),
  'cover': _Dock(
    'forearm',
    V3(0, 664, 284),
    0.58,
    0.82,
    ahead: _down,
    up: V3(1, 0, 0),
    scale: 0.6,
    out: 110,
  ),
  'tail': _Dock(
    'forearm',
    _blade,
    0.54,
    0.80,
    ahead: V3(0.2, -1, 0),
    up: V3(1, 0.2, 0),
    scale: 0.78,
    center: _tailMiddle,
    out: 140,
  ),
  'tailTip': _Dock(
    'forearm',
    _blade,
    0.50,
    0.84,
    ahead: V3(0.2, -1, 0),
    up: V3(1, 0.2, 0),
    scale: 0.78,
    center: _tailMiddle,
    out: 150,
  ),
  'stand': _Dock(
    'thigh',
    V3(-58, 520, 100),
    0.14,
    0.40,
    ahead: _upwards,
    up: V3(-1, 0, 0),
    scale: 0.5,
    out: 60,
  ),
  // The rear number plate ends up on the back.
  'number': _Dock(
    'chest',
    V3(-150, 900, 0),
    0.36,
    0.62,
    ahead: V3(0.876, 0.482, 0),
    up: V3(-0.482, 0.876, 0),
    scale: 1,
    out: -130,
  ),
  'pivot': _Dock('pelvis', V3(-40, 660, 0), 0.20, 0.44, scale: 0.6, out: 0),
};

/// When each of the robot's own parts unfolds.
const _unfolds = <String, (double, double)>{
  'pelvis': (0.06, 0.20),
  'thigh': (0.06, 0.20),
  'shin': (0.07, 0.22),
  'foot': (0.09, 0.22),
  'chest': (0.24, 0.44),
  'upperArm': (0.48, 0.62),
  'forearm': (0.52, 0.68),
  'hand': (0.62, 0.74),
  'fingers': (0.66, 0.78),
  'fingertips': (0.68, 0.80),
  'head': (0.76, 0.90),
};

double _bump(double t) => math.sin(t.clamp(0.0, 1.0) * math.pi);

V3 _mirrorIf(int side, V3 p) => side < 0 ? V3(p.x, p.y, -p.z) : p;

/// Slow, fast, then a hard stop that rebounds a little.
double _travel(double t) {
  if (t <= 0) return 0;
  if (t >= 1) return 1;
  if (t < 0.84) {
    final u = t / 0.84;
    return u * u * u * (u * (6 * u - 15) + 10);
  }
  final u = (t - 0.84) / 0.16;
  return 1 - 0.035 * math.sin(u * math.pi) * (1 - u);
}

/// Works out where every part is, from bike to robot.
class Transformation {
  Transformation(this.parts);

  final List<Part> parts;

  /// How long the change takes, in seconds.
  static const seconds = 7.0;

  /// The finished robot at rest, for which the light is baked.
  List<Pose> get standing => poses(1, 0);

  late final int lamp = parts.indexWhere((part) => part.name == 'lamp');

  /// When the parts lock into place, and where: for the sparks.
  late final List<(int, double)> locks = [
    for (final (i, part) in parts.indexed)
      if (_docks[part.name] case final dock? when !part.robot) (i, dock.end),
  ];

  /// [t] runs from 0, the bike, to 1, the robot. [time] drives its idle moves.
  /// [motion] is that of the bike, and only counts at 0.
  List<Pose> poses(double t, double time, [BikeMotion? motion]) {
    if (t == 0 && motion != null) {
      return [
        for (final part in parts)
          part.robot ? const Pose(Q.none, V3.zero, 0) : motion.pose(part.name),
      ];
    }
    final body = _body(t, time);
    final bike = _bike(t);
    return [
      for (final part in parts)
        if (part.robot)
          _unfold(part, body, t)
        else if (_docks[part.name] case final dock?)
          _dock(part, dock, bike, body, t)
        else
          Pose.none,
    ];
  }

  /// The numbers that `bike.vert` needs. [lights] is the power of the bike's
  /// lamps, from 0 to 1, and [highBeam] that of the lower reflector.
  Float32List uniforms(
    List<Pose> poses,
    double t,
    double time, {
    double lights = 1,
    double highBeam = 0,
  }) {
    final out = Float32List(parts.length * 12);
    // The eyes flicker before they stay on.
    final on = smoothStep(t, 0.88, 0.97);
    final eyes = on * (on < 1 ? 0.6 + 0.4 * math.sin(t * 900) : 1);
    final pulse = 1 + 0.25 * _bump(t) * math.sin(time * 18);
    for (final (i, part) in parts.indexed) {
      final pose = poses[i];
      final dock = _docks[part.name];
      out.setAll(i * 12, [
        pose.turn.x, pose.turn.y, pose.turn.z, pose.turn.w, //
        pose.at.x, pose.at.y, pose.at.z, pose.scale,
        if (part.robot)
          1
        else if (dock != null)
          smoothStep(t, dock.start, dock.end)
        else
          smoothStep(t, 0.15, 0.7),
        // The running lamps in front are always on.
        part.robot
            ? eyes
            : part.name == 'lamp'
            ? pulse
            : pulse * lights,
        if (part.name == 'lamp') ...[lights, highBeam] else ...[0, 0],
      ]);
    }
    return out;
  }

  /// The bike first sinks onto its suspension, then rears up.
  Pose _bike(double t) {
    final dip = -10 * _bump(t / 0.1);
    final rear = 0.5 * smoothStep(t, 0.08, 0.45);
    final turn = Q.about(const V3(0, 0, 1), rear);
    return Pose(
      turn,
      _rearAxle -
          turn.rotate(_rearAxle) +
          V3(130 * smoothStep(t, 0.1, 0.4), dip, 0),
    );
  }

  Pose _dock(
    Part part,
    _Dock dock,
    Pose bike,
    Map<(String, int), Pose> body,
    double t,
  ) {
    final raw = ((t - dock.start) / (dock.end - dock.start)).clamp(0.0, 1.0);
    final from = Pose(bike.turn, bike.apply(part.center));
    if (raw == 0) return bike;

    // On the robot. The joints at rest are not turned.
    final side = part.side;
    final right = dock.turn;
    final rest = side < 0 ? right.mirrored : right;
    final center = dock.center ?? part.center;
    final at =
        _mirrorIf(side, dock.at) +
        rest.rotate((part.center - center) * dock.scale);
    final joint = body[_jointOf(dock.joint, side)]!;
    final to = Pose(joint.turn * rest, joint.apply(at), dock.scale);

    // It lifts off, swings round the outside, and slams home.
    final e = _travel(raw);
    final sideways = side != 0
        ? V3(0.25 * (part.center.x > 0 ? 1 : -1), 0.25, side.toDouble())
        : const V3(1, 0.35, 0);
    final lift = _bump(math.min(raw * 1.15, 1));
    final place = V3.lerp(from.at, to.at, e) + sideways * (dock.out * lift);
    var turn = Q.slerp(from.turn, to.turn, e);
    if (dock.spin != 0) {
      turn =
          turn *
          Q.about(
            const V3(0, 0, 1),
            dock.spin * 2 * math.pi * smoothStep(raw, 0, 0.95),
          );
    }
    // Twists about its own length as it goes, like a panel on a hinge.
    final twist = 0.5 * _bump(raw) * (side == 0 ? 0 : side);
    turn = turn * Q.about(const V3(1, 0, 0), twist);
    final scale = 1 + (dock.scale - 1) * e;
    return Pose(turn, place - turn.rotate(part.center * scale), scale);
  }

  Pose _unfold(Part part, Map<(String, int), Pose> body, double t) {
    final (start, end) = _unfolds[part.name]!;
    final grown = smoothStep(t, start, end);
    final joint = body[(part.name, part.side)]!;
    final pivot = _mirrorIf(part.side, joints[part.name]!);
    // The head rises out of the chest. Everything else extends from its joint.
    final sunk = part.name == 'head' ? V3(0, -120 * (1 - grown), 0) : V3.zero;
    final scale = part.name == 'head'
        ? smoothStep(t, start, start + 0.04)
        : grown;
    return Pose(
      joint.turn,
      joint.apply(pivot + sunk) - joint.turn.rotate(pivot * scale),
      scale,
    );
  }

  static (String, int) _jointOf(String name, int side) =>
      joints[name]!.z == 0 ? (name, 0) : (name, side < 0 ? -1 : 1);

  /// Moves points of the standing robot to where each joint has them now.
  Map<(String, int), Pose> _body(double t, double time) {
    final out = <(String, int), Pose>{};
    final idle = smoothStep(t, 0.94, 1);
    final breath = math.sin(time * 1.5) * idle;
    final sway = math.sin(time * 0.55) * idle;
    // Crouched in the bike, then up. It lands hard, and settles.
    final rise = smoothStep(t, 0.22, 0.74);
    final settle = _bump((t - 0.84) / 0.14) * 34;
    final height = 350 + 290 * rise - settle - 16 + breath * 3;

    Pose about(V3 pivot, V3 at, Q turn) => Pose(turn, at - turn.rotate(pivot));
    Q pitch(double a) => Q.about(const V3(0, 0, 1), -a);
    Q yaw(double a) => Q.about(const V3(0, 1, 0), a);
    Q roll(double a) => Q.about(const V3(1, 0, 0), a);

    final pelvisTurn =
        yaw(sway * 0.03) * pitch(0.75 * (1 - smoothStep(t, 0.3, 0.72)));
    final pelvis = about(
      joints['pelvis']!,
      V3(-12 - 30 * (1 - rise), height, sway * 7),
      pelvisTurn,
    );
    out[('pelvis', 0)] = pelvis;

    final lean =
        0.5 * (1 - smoothStep(t, 0.4, 0.8)) +
        0.28 * _bump((t - 0.82) / 0.17) +
        0.02 * breath;
    final chestTurn = pelvisTurn * yaw(-sway * 0.07) * pitch(lean);
    final chest = about(
      joints['chest']!,
      pelvis.apply(joints['chest']!),
      chestTurn,
    );
    out[('chest', 0)] = chest;

    // It looks around now and then.
    final look =
        idle *
        0.45 *
        math.sin(time * 0.7) *
        smoothStep(math.sin(time * 0.31), 0, 0.6);
    out[('head', 0)] = about(
      joints['head']!,
      chest.apply(joints['head']!),
      chestTurn *
          yaw(look + sway * 0.04) *
          pitch(0.6 * _bump((t - 0.8) / 0.19) - 0.03 * breath),
    );

    for (final side in [1, -1]) {
      V3 at(String name) => _mirrorIf(side, joints[name]!);
      Q outwards(double a) => roll(-a * side);

      // Legs: the feet stay put, and the knees follow.
      final hip = pelvis.apply(at('thigh'));
      final ankle = V3(
        side > 0 ? 34 : -44,
        joints['foot']!.y,
        (joints['foot']!.z + 34 * rise) * side,
      );
      final thighRest = at('shin') - at('thigh');
      final shinRest = at('foot') - at('shin');
      final (a, b) = (thighRest.length, shinRest.length);
      final reach = ankle - hip;
      final d = reach.length.clamp(60.0, a + b - 0.5);
      final line = reach.unit;
      var bend = V3(1, 0, 0.3 * side);
      bend = (bend - line * bend.dot(line)).unit;
      final along = (a * a - b * b + d * d) / (2 * d);
      final off = math.sqrt(math.max(0, a * a - along * along));
      final knee = hip + line * along + bend * off;
      out[('thigh', side)] = about(
        at('thigh'),
        hip,
        Q.between(thighRest, knee - hip),
      );
      final shinTurn = Q.between(shinRest, hip + line * d - knee);
      out[('shin', side)] = about(at('shin'), knee, shinTurn);
      out[('foot', side)] = about(
        at('foot'),
        hip + line * d,
        yaw(-0.16 * side * rise),
      );

      // Arms: folded back, thrown wide, then ready for a fight.
      final open = smoothStep(t, 0.56, 0.78);
      final flex = _bump((t - 0.76) / 0.2);
      final fist =
          idle *
          smoothStep(math.sin(time * 0.45 + (side > 0 ? 0 : 2)), 0.5, 0.9);
      final shoulderTurn =
          chestTurn *
          outwards(0.16 + 0.75 * flex + 0.03 * breath) *
          pitch(0.9 * (1 - open) + 0.06 - 0.25 * fist);
      final shoulder = chest.apply(at('upperArm'));
      final upper = about(at('upperArm'), shoulder, shoulderTurn);
      out[('upperArm', side)] = upper;
      final elbow = upper.apply(at('forearm'));
      final elbowTurn =
          shoulderTurn *
          outwards(-0.1) *
          pitch(-(0.42 + 1.5 * (1 - open) + 0.9 * flex + 0.75 * fist));
      final fore = about(at('forearm'), elbow, elbowTurn);
      out[('forearm', side)] = fore;
      final handTurn = elbowTurn * yaw(0.25 * side);
      final hand = about(at('hand'), fore.apply(at('hand')), handTurn);
      out[('hand', side)] = hand;
      // Fingers curl towards the palm, which faces the body.
      final curl =
          0.35 + 1.0 * math.max(fist, _bump((t - 0.8) / 0.18)) + 0.06 * breath;
      final fingerTurn = handTurn * roll(curl * side);
      final fingers = about(
        at('fingers'),
        hand.apply(at('fingers')),
        fingerTurn,
      );
      out[('fingers', side)] = fingers;
      out[('fingertips', side)] = about(
        at('fingertips'),
        fingers.apply(at('fingertips')),
        fingerTurn * roll(curl * 1.15 * side),
      );
    }
    return out;
  }
}
