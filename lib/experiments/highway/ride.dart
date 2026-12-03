import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../street_bike/stunt.dart';
import '../v3.dart';

/// 575 units are a metre, as on the bike.
const unitsPerMetre = 575.0;

/// The middle of the lanes, from left to right.
const lanes = [-1050.0, 0.0, 1050.0];
const roadHalf = 1650.0;

enum VehicleKind {
  auto(halfWidth: 340, halfLength: 720, height: 980),
  car(halfWidth: 400, halfLength: 1000, height: 800),
  bus(halfWidth: 450, halfLength: 2100, height: 1500),
  truck(halfWidth: 450, halfLength: 1900, height: 1500),

  /// Not an obstacle: its back is a ramp.
  ramp(halfWidth: 430, halfLength: 1500, height: 620);

  const VehicleKind({
    required this.halfWidth,
    required this.halfLength,
    required this.height,
  });

  final double halfWidth, halfLength, height;
}

class Vehicle {
  Vehicle(this.kind, this.x, this.z, this.paint) : goal = z;

  final VehicleKind kind;

  /// Picks the color.
  final int paint;

  /// Ahead of the bike, and to the right of the middle of the road.
  double x, z;
  double y = 0;

  /// Where a lane change leads.
  double goal;
  bool get changesLane => (goal - z).abs() > 1;

  bool passed = false;

  /// Seconds since the robot hit it, and where that sent it.
  double? smashed;
  V3 flight = V3.zero;
}

class Orb {
  Orb(this.x, this.z);

  double x;
  final double z;
}

enum RidePhase { ready, riding, crashed, over }

/// Something to show: an explosion, a near miss and so on.
class RideEvent {
  const RideEvent(this.text, this.at, this.time, {this.blast = false});

  final String text;
  final V3 at;
  final double time;
  final bool blast;
}

/// The rules of the game. It knows nothing about drawing.
///
/// The bike stays at x = 0 and the traffic comes towards it.
class HighwayRide extends ChangeNotifier {
  HighwayRide({int? seed}) : _random = math.Random(seed);

  final math.Random _random;

  static const trafficSpeed = 6500.0;
  static const startSpeed = 11500.0;
  static const topSpeed = 22500.0;
  static const airSeconds = 1.6;
  static const morphSeconds = 1.3;
  static const robotSeconds = 9.0;
  static const _edge = roadHalf - 250;

  RidePhase phase = RidePhase.ready;
  double time = 0;
  double distance = 0;
  double speed = startSpeed;
  double score = 0;
  double best = 0;

  /// Where the bike is across the road, and where the player wants it.
  double z = 0;
  double goal = 0;
  double drift = 0;

  bool wheelieHeld = false;
  double wheelie = 0;

  /// Seconds since it took off.
  double? air;

  /// From 0 to 1. A full one turns the bike into the robot.
  double energy = 0;

  /// From 0, the bike, to 1, the robot.
  double change = 0;
  double _robotLeft = 0;

  /// Until when nothing can hurt the bike.
  double _safeUntil = 0;
  double crashTime = 0;

  int combo = 0;
  double _comboLeft = 0;

  final vehicles = <Vehicle>[];
  final orbs = <Orb>[];
  final events = <RideEvent>[];
  double _nextRow = 0;

  /// The lane that the latest row leaves free.
  int _free = 1;

  bool get isRobot => change > 0;
  bool get canTransform =>
      phase == RidePhase.riding && energy >= 1 && !isRobot && air == null;
  bool get isSafe => isRobot || air != null || time < _safeUntil;

  /// How much of the robot's time is left.
  double get robotLeft => (_robotLeft / robotSeconds).clamp(0.0, 1.0);
  double get kmh => speed / unitsPerMetre * 3.6;
  double get up {
    final t = (air ?? 0) / airSeconds;
    return 2100 * 4 * t * (1 - t);
  }

  void start() {
    vehicles.clear();
    orbs.clear();
    events.clear();
    phase = RidePhase.riding;
    speed = startSpeed;
    score = distance = z = goal = drift = wheelie = 0;
    energy = change = _robotLeft = _safeUntil = crashTime = 0;
    combo = 0;
    air = null;
    wheelieHeld = false;
    _nextRow = 22000;
    _free = 1;
    notifyListeners();
  }

  void steerBy(double dz) {
    if (phase != RidePhase.riding) return;
    goal = (goal + dz).clamp(-_edge, _edge);
  }

  void transform() {
    if (!canTransform) return;
    energy = 0;
    _robotLeft = robotSeconds;
    change = 1e-6;
  }

  void step(double dt) {
    time += dt;
    events.removeWhere((e) => time - e.time > 1.6);
    switch (phase) {
      case RidePhase.ready:
        speed = startSpeed;
        distance += speed * dt;
      case RidePhase.riding:
        _ride(dt);
      case RidePhase.crashed:
        crashTime += dt;
        speed *= math.exp(-2.2 * dt);
        distance += speed * dt;
        _moveTraffic(dt);
        if (crashTime > 2) phase = RidePhase.over;
      case RidePhase.over:
        _moveTraffic(dt);
    }
    notifyListeners();
  }

  void _ride(double dt) {
    speed = math.min(topSpeed, speed + 190 * dt);
    final pace = isRobot ? 1.25 : 1.0;
    distance += speed * pace * dt;

    final most = wheelie > 0.5 ? 2100.0 : 3600.0;
    final wanted = air != null ? 0.0 : ((goal - z) * 7).clamp(-most, most);
    drift += (wanted - drift) * (1 - math.exp(-12 * dt));
    z = (z + drift * dt).clamp(-_edge, _edge);

    final lift = wheelieHeld && air == null && !isRobot ? 1.0 : 0.0;
    wheelie += (lift - wheelie) * (1 - math.exp(-7 * dt));
    score += speed * pace / unitsPerMetre * dt * (wheelie > 0.5 ? 2 : 1);

    if (air case final since?) {
      air = since + dt;
      if (air! >= airSeconds) {
        air = null;
        goal = z;
        _safeUntil = time + 0.8;
        _earn(300, 'BACKFLIP', const V3(0, 900, 0));
      }
    }
    if (isRobot) {
      _robotLeft -= dt;
      final step = dt / morphSeconds;
      change = (change + (_robotLeft > 0 ? step : -step)).clamp(0.0, 1.0);
      if (change == 0) _safeUntil = time + 1;
    }
    _comboLeft -= dt;
    if (_comboLeft <= 0) combo = 0;

    _moveTraffic(dt, pace);
    _spawn();
    _touch();
  }

  void _moveTraffic(double dt, [double pace = 1]) {
    final closing = speed * pace - trafficSpeed;
    for (final v in vehicles) {
      if (v.smashed case final since?) {
        v.smashed = since + dt;
        v.x += v.flight.x * dt;
        v.z += v.flight.z * dt;
        v.y = math.max(0, v.y + (v.flight.y - 9000 * since) * dt);
        continue;
      }
      v.x -= closing * dt;
      // They signal first, and move over when the bike comes near.
      if (v.changesLane && v.x < 15000 && v.x > 2500) {
        final step = 750 * dt;
        v.z += (v.goal - v.z).clamp(-step, step);
      }
    }
    for (final orb in orbs) {
      orb.x -= closing * dt;
    }
    _nextRow -= closing * dt;
    vehicles.removeWhere((v) => v.x < -6000 || (v.smashed ?? 0) > 2);
    orbs.removeWhere((o) => o.x < -3000);
  }

  /// Fills the road ahead. Every row leaves a lane free, at most one lane away
  /// from that of the row before, so there is always a way through.
  void _spawn() {
    while (_nextRow < 60000) {
      final free = _free = (_free + _random.nextInt(3) - 1).clamp(0, 2);
      final hard = ((speed - startSpeed) / (topSpeed - startSpeed));
      final two = _random.nextDouble() < 0.3 + 0.45 * hard;
      final others = [
        for (var lane = 0; lane < 3; lane++)
          if (lane != free) lane,
      ]..shuffle(_random);
      for (final lane in others.take(two ? 2 : 1)) {
        final kind = _random.nextDouble() < 0.14
            ? VehicleKind.ramp
            : VehicleKind.values[_random.nextInt(4)];
        final vehicle = Vehicle(
          kind,
          _nextRow + _random.nextDouble() * 900,
          lanes[lane],
          _random.nextInt(1000),
        );
        // One that is alone may change lanes, but never to the free one.
        if (!two && kind != VehicleKind.ramp && _random.nextDouble() < 0.5) {
          final other = 3 - free - lane;
          if ((other - lane).abs() == 1) vehicle.goal = lanes[other];
        }
        vehicles.add(vehicle);
      }
      final gap = math.max(8500.0, (speed - trafficSpeed) * 0.95);
      if (_random.nextDouble() < 0.6) {
        for (var i = 0; i < 4; i++) {
          orbs.add(Orb(_nextRow + gap * (0.3 + 0.12 * i), lanes[free]));
        }
      }
      _nextRow += gap + 2600;
    }
  }

  void _touch() {
    orbs.removeWhere((orb) {
      if (orb.x.abs() > 650 || (orb.z - z).abs() > 480 || air != null) {
        return false;
      }
      score += 10;
      if (!isRobot) energy = math.min(1, energy + 0.065);
      return true;
    });
    final half = isRobot ? 380.0 : 190.0;
    for (final v in vehicles) {
      if (v.smashed != null) continue;
      final gap = (v.z - z).abs() - v.kind.halfWidth - half;
      final level = v.x.abs() < v.kind.halfLength + 520;
      if (level && gap < 0) {
        if (isRobot) {
          _smash(v);
        } else if (v.kind == VehicleKind.ramp && v.x > 0 && air == null) {
          air = 0;
          drift = 0;
        } else if (isSafe) {
          // Not until it is clear of what it landed on.
          if (air == null) _safeUntil = math.max(_safeUntil, time + 0.3);
        } else {
          _crash(v);
          return;
        }
      }
      if (!v.passed && v.x < -v.kind.halfLength) {
        v.passed = true;
        if (gap >= 0 && gap < 330 && air == null && !isRobot) {
          combo++;
          _comboLeft = 5;
          energy = math.min(1, energy + 0.07);
          _earn(
            50 * combo,
            combo > 1 ? 'CLOSE  x$combo' : 'CLOSE',
            V3(0, 700, v.z),
          );
        }
      }
    }
  }

  void _earn(int points, String text, V3 at) {
    score += points;
    events.add(RideEvent('$text  +$points', at, time));
  }

  void _smash(Vehicle v) {
    v.smashed = 0;
    final side = v.z >= z ? 1.0 : -1.0;
    v.flight = V3(
      13000 + 7000 * _random.nextDouble(),
      3600 + 1800 * _random.nextDouble(),
      side * (2500 + 3500 * _random.nextDouble()),
    );
    score += 100;
    events.add(RideEvent('SMASH  +100', V3(v.x, 500, v.z), time, blast: true));
  }

  void _crash(Vehicle v) {
    phase = RidePhase.crashed;
    crashTime = 0;
    wheelieHeld = false;
    best = math.max(best, score);
    events.add(RideEvent('', V3(500, 400, z), time, blast: true));
  }

  /// How the bike moves right now. The wheels turn with the road.
  BikeMotion get motion {
    final turns = distance / (2 * math.pi * 190);
    final fallen = smoothStep(crashTime, 0, 0.45);
    final flying = (air ?? 0) / airSeconds;
    final tumble = phase == RidePhase.riding || phase == RidePhase.ready
        ? 0.0
        : 1.0;
    final hop = (crashTime / 0.9).clamp(0.0, 1.0);
    return BikeMotion(
      at: V3(0, up + tumble * (700 * 4 * hop * (1 - hop) + 130 * fallen), z),
      heading:
          -drift / math.max(speed, 6000) * 0.8 +
          tumble * 5 * (1 - math.exp(-2 * crashTime)),
      lean: -drift / 6500 + tumble * 1.4 * fallen,
      steer: drift / 45000,
      pitch:
          (0.62 + 0.03 * math.sin(time * 6)) * wheelie * (1 - tumble * fallen),
      flip:
          2 * math.pi * smoothStep(flying, 0.05, 0.93) +
          tumble * 2 * math.pi * smoothStep(hop, 0, 1),
      frontTurns: turns,
      rearTurns: turns,
      sink: 1.5 * math.sin(time * 33),
      flame: wheelie > 0.4 || air != null
          ? 0.75 + 0.25 * math.sin(time * 50)
          : 0,
    );
  }
}
