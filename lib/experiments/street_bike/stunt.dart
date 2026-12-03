import 'dart:math' as math;

import '../v3.dart';
import 'solid.dart';

/// What the bike can do before it transforms.
enum Stunt {
  /// Two laps of a circle, sideways.
  drift(7),

  /// A burnout and a wheelie out of the picture, then back in on the brakes.
  ride(6),

  /// A turn on the rear wheel.
  wheelie(5.5),

  /// A backflip on the spot.
  flip(3.6, landing: 1.9),

  /// A burnout on the spot, with flames from the exhaust.
  rev(4.5);

  const Stunt(this.seconds, {this.landing});

  final double seconds;

  /// When it hits the floor, for the dust.
  final double? landing;
}

double smoothStep(double x, double from, double to) {
  final t = ((x - from) / (to - from)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

const _frontAxle = V3(382, 161, 0);
const _rearAxle = V3(-385, 172, 0);

/// Where the rear tyre touches the ground.
const rearContact = V3(-385, 0, 0);
const _frontContact = V3(382, 0, 0);

/// The line of the fork, which the front end turns about.
const _steeringAxis = V3(-162, 405, 0);

const _front = {'frontWheel', 'fork', 'frontGuard', 'lamp', 'bars'};
const _unsprung = {
  'frontWheel',
  'rearWheel',
  'fork',
  'frontGuard',
  'swingarm',
  'hugger',
};

/// How the bike is moving at one moment.
class BikeMotion {
  const BikeMotion({
    this.at = V3.zero,
    this.heading = 0,
    this.lean = 0,
    this.pitch = 0,
    this.steer = 0,
    this.frontTurns = 0,
    this.rearTurns = 0,
    this.sink = 0,
    this.smoke = 0,
    this.flip = 0,
    this.flame = 0,
  });

  /// Standing still with the engine running, which shakes it a little.
  factory BikeMotion.idle(double time) => BikeMotion(
    sink: 0.7 * math.sin(time * 31) + 0.6 * math.sin(time * 23.7),
    steer: 0.012 * math.sin(time * 1.3),
  );

  factory BikeMotion.during(Stunt stunt, double time) => switch (stunt) {
    Stunt.drift => _drift(time / stunt.seconds),
    Stunt.ride => _ride(time),
    Stunt.wheelie => _wheelie(time),
    Stunt.flip => _flip(time),
    Stunt.rev => _rev(time),
  };

  /// The middle of the bike on the ground.
  final V3 at;

  /// To the left, in radians, like [lean] and [steer].
  final double heading, lean, steer;

  /// Nose up is positive: it lifts the front wheel. Negative lifts the rear.
  final double pitch;

  /// Whole turns of the wheels since the start.
  final double frontTurns, rearTurns;

  /// How far the suspension is pressed in.
  final double sink;

  /// How hard the rear tyre smokes, from 0 to 1.
  final double smoke;

  /// A turn about the middle of the bike, backwards, in radians.
  final double flip;

  /// How long the flame from the exhaust is, from 0 to 1.
  final double flame;

  static const _radius = 290.0;

  static BikeMotion _drift(double p) {
    final lap = smoothStep(p, 0.1, 0.96) * 4 * math.pi;
    final hard = smoothStep(p, 0.1, 0.28) * (1 - smoothStep(p, 0.74, 0.95));
    final wobble = math.sin(p * 46) * 0.05 * hard;
    return BikeMotion(
      at: V3(_radius * math.sin(lap), 0, _radius * (math.cos(lap) - 1)),
      heading: lap + 0.62 * hard + wobble,
      lean: 0.34 * hard + wobble * 0.5,
      // Into the slide, not into the bend.
      steer: -0.5 * hard - wobble * 2,
      frontTurns: 4 * smoothStep(p, 0.1, 0.96),
      rearTurns: 26 * smoothStep(p, 0.02, 0.96),
      sink: 9 * hard + 5 * math.sin(math.pi * smoothStep(p, 0, 0.12)),
      smoke: math.max(
        hard,
        smoothStep(p, 0.03, 0.08) * (1 - smoothStep(p, 0.2, 0.3)),
      ),
    );
  }

  /// Far enough to be out of the picture.
  static const _far = 2300.0;

  static BikeMotion _ride(double t) {
    final out = ((t - 0.9) / 1.4).clamp(0.0, 1.0);
    final back = ((t - 2.4) / 2.2).clamp(0.0, 1.0);
    final x = t < 2.45
        ? _far * out * out * out
        : -_far * math.pow(1 - back, 2.6);
    final covered = t < 2.45 ? x / _far : 2 + x / _far;
    final wheelie = smoothStep(t, 0.95, 1.5) * (t < 2.45 ? 1 : 0);
    final brake = smoothStep(t, 3.7, 4.3) * (1 - smoothStep(t, 4.5, 5.0));
    return BikeMotion(
      at: V3(x.toDouble(), 0, 0),
      pitch: 0.5 * wheelie - 0.2 * brake,
      frontTurns: covered * 3,
      rearTurns: covered * 3 + 14 * smoothStep(t, 0.1, 2.4),
      sink:
          10 * smoothStep(t, 0, 0.25) * (1 - smoothStep(t, 0.9, 1.3)) +
          12 * smoothStep(t, 4.9, 5.05) * (1 - smoothStep(t, 5.05, 5.7)),
      smoke: smoothStep(t, 0.15, 0.4) * (1 - smoothStep(t, 1.3, 1.9)),
    );
  }

  static BikeMotion _wheelie(double t) {
    final up = smoothStep(t, 0.5, 1.2) * (1 - smoothStep(t, 4.1, 4.8));
    final heading = 2 * math.pi * smoothStep(t, 1, 4.3);
    final landed = smoothStep(t, 4.65, 4.85) * (1 - smoothStep(t, 4.85, 5.5));
    return BikeMotion(
      // The rear tyre stays where it is.
      at: rearContact - Q.about(const V3(0, 1, 0), heading).rotate(rearContact),
      heading: heading,
      pitch: (0.8 + 0.05 * math.sin(t * 7)) * up,
      steer: 0.18 * math.sin(t * 4) * up,
      frontTurns: 3 * smoothStep(t, 0.5, 4.8),
      rearTurns: 5 * smoothStep(t, 0.3, 4.6),
      sink:
          11 * smoothStep(t, 0, 0.4) * (1 - smoothStep(t, 0.5, 1)) +
          15 * landed,
      smoke: 0.5 * smoothStep(t, 0.35, 0.6) * (1 - smoothStep(t, 1, 1.5)),
    );
  }

  static BikeMotion _flip(double t) {
    final landing = Stunt.flip.landing!;
    final air = ((t - 0.6) / (landing - 0.6)).clamp(0.0, 1.0);
    final since = math.max(0, t - landing);
    return BikeMotion(
      at: V3(0, 640 * 4 * air * (1 - air), 0),
      flip: 2 * math.pi * smoothStep(air, 0.04, 0.96),
      frontTurns: 2 * smoothStep(t, 0.6, 3),
      rearTurns: 5 * smoothStep(t, 0.3, 3),
      // Pressed in for the jump, then it bounces on the landing.
      sink:
          16 * smoothStep(t, 0, 0.45) * (1 - smoothStep(t, 0.5, 0.65)) +
          24 *
              math.sin(since * 11) *
              math.exp(-3.5 * since) *
              (1 - smoothStep(t, 3, 3.6)),
    );
  }

  static BikeMotion _rev(double t) {
    final on = smoothStep(t, 0.1, 0.5) * (1 - smoothStep(t, 3.6, 4.2));
    // Three pulls on the throttle, each with a burst of flame.
    final pull = math.pow(math.sin(t * math.pi / 1.5).abs(), 0.6) * on;
    return BikeMotion(
      heading: 0.06 * math.sin(t * 9) * on,
      lean: 0.03 * math.sin(t * 13) * on,
      rearTurns: 34 * smoothStep(t, 0.1, 4.3),
      sink: 9 * pull + 1.8 * math.sin(t * 70) * on,
      smoke: on,
      flame: pull * (0.75 + 0.25 * math.sin(t * 61)),
    );
  }

  V3 _place(V3 p) => Q.about(const V3(0, 1, 0), heading).rotate(p) + at;

  /// Where the rear tyre is on the ground.
  V3 get tyre => _place(rearContact);

  /// Moves the parts called [name], which are still on the bike.
  Pose pose(String name) {
    final facing = Q.about(const V3(0, 1, 0), heading);
    // The shadow stays flat.
    if (name == 'floor') {
      return Pose(facing, V3(at.x, 0, at.z), 1 - at.y / 1600);
    }

    Pose around(V3 center, Q turn) => Pose(turn, center - turn.rotate(center));
    Pose after(Pose a, Pose b) =>
        Pose(b.turn * a.turn, b.turn.rotate(a.at) + b.at);

    var result = Pose.none;
    final turns = name == 'frontWheel'
        ? frontTurns
        : name == 'rearWheel'
        ? rearTurns
        : 0.0;
    if (turns != 0) {
      result = around(
        name == 'frontWheel' ? _frontAxle : _rearAxle,
        Q.about(const V3(0, 0, 1), -turns % 1 * 2 * math.pi),
      );
    }
    if (_front.contains(name)) {
      result = after(result, around(_frontAxle, Q.about(_steeringAxis, steer)));
    }
    if (!_unsprung.contains(name)) {
      result = Pose(result.turn, result.at + V3(0, -sink, 0));
    }
    result = after(
      result,
      around(
        pitch > 0 ? rearContact : _frontContact,
        Q.about(const V3(0, 0, 1), pitch),
      ),
    );
    if (flip != 0) {
      result = after(
        result,
        around(const V3(0, 330, 0), Q.about(const V3(0, 0, 1), flip)),
      );
    }
    result = after(result, Pose(Q.about(const V3(1, 0, 0), -lean), V3.zero));
    return after(result, Pose(facing, at));
  }
}
