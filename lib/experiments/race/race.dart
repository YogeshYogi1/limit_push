import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';

import '../v3.dart';
import 'track.dart';

/// A bike in the race, with who rides it. In metres and seconds.
class Racer {
  Racer(this.name, this.color, {this.skill = 1, this.line = 0});

  final String name;

  /// Null keeps the bike's own.
  final Color? color;

  /// How fast the AI is. The player has 1.
  final double skill;

  /// Where the AI likes to ride, to the right of the ideal line.
  final double line;

  /// Along the circuit since the start line. Each lap adds up.
  double along = 0;

  /// To the right of the middle.
  double across = 0;
  double speed = 0;

  /// Away from the direction of the road, to the left.
  double yaw = 0;
  double turning = 0;

  /// Looks of it: lean to the left, and how far the rear slides out.
  double lean = 0;
  double slip = 0;
  double squat = 0;
  double rolled = 0;
  double nitro = 0.35;
  double flame = 0;

  // What the rider does. [steer] is from -1, left, to 1, right.
  double steer = 0;
  bool brake = false;
  bool boost = false;

  bool drifting = false;
  bool drafting = false;

  /// Seconds since a crash, or null.
  double? down;
  double ghost = 0;

  /// Sparks fly where it touches something.
  double sparks = 0;
  double sparkSide = 1;

  double? finished;
  double bestLap = double.infinity;
  double lapStart = 0;
  int lap = 1;
}

class TrafficCar {
  TrafficCar(this.along, this.across, this.speed, this.color);

  double along;
  final double across, speed;
  final Color color;
  double shove = 0;
}

enum RacePhase { ready, countdown, racing, finished }

/// The rules of the race. It knows nothing about drawing.
class StreetRace extends ChangeNotifier {
  StreetRace(this.track, {int seed = 7}) : _random = math.Random(seed) {
    reset();
  }

  final Track track;
  final math.Random _random;

  static const laps = 3;
  static const topSpeed = 59.0;
  static const boostSpeed = 74.0;
  static const _grip = 33.0;
  static const _driftGrip = 47.0;

  /// Lets the AI ride for the player too.
  @visibleForTesting
  bool autopilot = false;

  RacePhase phase = RacePhase.ready;

  /// The whole time, and that since the start.
  double time = 0;
  double clock = 0;

  /// Runs down to 0 before the start.
  double countdown = 3.6;

  late List<Racer> racers;
  late Racer player;
  late List<TrafficCar> traffic;

  /// A word to show, and since when.
  String message = '';
  double messageAt = -9;

  void reset() {
    phase = RacePhase.ready;
    clock = 0;
    countdown = 3.6;
    player = Racer('YOU', null);
    racers = [
      Racer('RAZOR', const Color(0xFF0B55FF), skill: 1.005, line: -0.6),
      Racer('VIPER', const Color(0xFF12A52B), skill: 0.985, line: 0.8),
      Racer('BLAZE', const Color(0xFFFF5A00), skill: 0.965, line: -1.4),
      Racer('NOVA', const Color(0xFF9A1CFF), skill: 0.94, line: 1.5),
      Racer('GHOST', const Color(0xFF15171C), skill: 0.91, line: 0.2),
      player,
    ];
    for (final (i, racer) in racers.indexed) {
      racer
        ..along = -6.0 - i * 4.5
        ..across = i.isEven ? -1.7 : 1.7;
    }
    traffic = [
      for (var i = 0; i < 11; i++)
        TrafficCar(
          260 + (track.length - 300) * i / 11,
          const [-4.0, 0.0, 4.0][_random.nextInt(3)],
          12 + _random.nextDouble() * 4,
          const [
            Color(0xFFE8EAEE),
            Color(0xFFB01822),
            Color(0xFF1D3F8F),
            Color(0xFFF2B21B),
            Color(0xFF2B2D33),
          ][_random.nextInt(5)],
        ),
    ];
    notifyListeners();
  }

  void start() {
    if (phase != RacePhase.ready) return;
    phase = RacePhase.countdown;
  }

  /// From first to last.
  List<Racer> get standings => [...racers]
    ..sort((a, b) {
      final (x, y) = (a.finished, b.finished);
      if (x != null && y != null) return x.compareTo(y);
      if (x != null) return -1;
      if (y != null) return 1;
      return b.along.compareTo(a.along);
    });

  int get position => standings.indexOf(player) + 1;

  void say(String text) {
    message = text;
    messageAt = time;
  }

  void step(double dt) {
    time += dt;
    switch (phase) {
      case RacePhase.ready:
        break;
      case RacePhase.countdown:
        countdown -= dt;
        if (countdown <= 0) {
          phase = RacePhase.racing;
          say('GO!');
        }
      case RacePhase.racing:
      case RacePhase.finished:
        clock += dt;
        // Small steps keep fast bikes from passing through things.
        final parts = math.max(1, (dt / 0.009).ceil());
        for (var i = 0; i < parts; i++) {
          _advance(dt / parts);
        }
    }
    notifyListeners();
  }

  void _advance(double dt) {
    for (final car in traffic) {
      car
        ..along += (car.speed + car.shove) * dt
        ..shove *= math.exp(-1.2 * dt);
    }
    for (final racer in racers) {
      if (racer != player || autopilot || racer.finished != null) {
        _think(racer);
      }
      _ride(racer, dt);
    }
    _collide(dt);
    for (final racer in racers) {
      _laps(racer);
    }
  }

  /// The distance from [from] to [to] along the circuit, whichever the lap.
  double _gap(double from, double to) {
    final d = (to - from) % track.length;
    return d > track.length / 2 ? d - track.length : d;
  }

  void _ride(Racer r, double dt) {
    r.ghost = math.max(0, r.ghost - dt);
    r.sparks = math.max(0, r.sparks - 4 * dt);
    if (r.down case final since?) {
      // It slides on, then the rider is back on the bike.
      r
        ..down = since + dt
        ..speed *= math.exp(-1.8 * dt)
        ..along += r.speed * dt
        ..flame = 0
        ..drifting = false;
      if (since > 1.7) {
        r
          ..down = null
          ..speed = 14
          ..yaw = 0
          ..turning = 0
          ..slip = 0
          ..lean = 0
          ..ghost = 2.2;
      }
      return;
    }

    final here = track.at(r.along);
    final boosting = r.boost && r.nitro > 0 && !r.brake;
    r.nitro = (r.nitro - (boosting ? 0.27 * dt : 0)).clamp(0.0, 1.0);
    r.flame += ((boosting ? 1 : 0) - r.flame) * (1 - math.exp(-10 * dt));

    r.drafting = racers.any((o) {
      if (o == r || o.down != null) return false;
      final gap = o.along - r.along;
      return gap > 2 && gap < 16 && (o.across - r.across).abs() < 1.1;
    });
    if (r.drafting && r.speed > 30) {
      r.nitro = math.min(1, r.nitro + 0.05 * dt);
    }

    // The AI is held to the pace of the player, but only a little.
    var pace = r.skill;
    if (r != player) {
      pace += ((player.along - r.along) / 700).clamp(-0.09, 0.07);
    }
    r.drifting = r.brake && r.steer.abs() > 0.3 && r.speed > 17;
    final top =
        ((boosting ? boostSpeed : topSpeed) + (r.drafting ? 4 : 0)) * pace;
    final push = (boosting ? 17.0 : 11.5) * (1 - math.pow(r.speed / top, 2));
    final slow = r.drifting
        ? 4.5
        : r.brake
        ? 17.0
        : 0.0;
    r
      ..speed = math.max(
        0,
        r.speed +
            (r.brake ? -slow : math.max(push, -7.0)) * dt -
            9.8 * here.climb * dt,
      )
      ..squat +=
          ((r.brake ? 1 : -push / 17) - r.squat) * (1 - math.exp(-6 * dt));

    // Some help to follow the road. Grip decides how much of it works.
    final help = -here.bend * r.speed * 0.8 + r.yaw * 1.5;
    final most = (r.drifting ? _driftGrip : _grip) / math.max(r.speed, 13);
    final wanted =
        (r.steer *
                    (r.drifting ? 1.25 : 0.85) *
                    math.min(1, 26 / (r.speed + 1)) +
                help)
            .clamp(-most, most);
    r
      ..turning += (wanted - r.turning) * (1 - math.exp(-9 * dt))
      ..yaw = (r.yaw - (r.turning + here.bend * r.speed) * dt).clamp(-0.7, 0.7)
      ..across -= r.speed * math.sin(r.yaw) * dt;
    final gone = r.speed * math.cos(r.yaw) / (1 + here.bend * r.across) * dt;
    r
      ..along += gone
      ..rolled += r.speed * dt
      ..lean +=
          ((-r.turning * r.speed / 32).clamp(-0.85, 0.85) - r.lean) *
          (1 - math.exp(-8 * dt))
      ..slip +=
          ((r.drifting ? -r.steer * 0.5 : 0) - r.slip) *
          (1 - math.exp(-5 * dt));
    if (r.drifting) r.nitro = math.min(1, r.nitro + 0.15 * dt);

    const most0 = wallHalf - 0.45;
    if (r.across.abs() > most0) {
      final side = r.across.sign;
      final into = -r.speed * math.sin(r.yaw) * side;
      r.across = side * most0;
      if (into > 0) {
        r
          ..speed -= math.min(r.speed * 0.45, into * 1.1)
          ..yaw *= -0.25;
        if (into > 3 && r == player) say('');
      }
      r
        ..speed -= r.speed * 0.28 * dt
        ..sparks = 1
        ..sparkSide = side;
    }
  }

  /// Decides what an AI rider does.
  void _think(Racer r) {
    if (r.down != null) return;
    // As fast as the bends ahead allow.
    var most = 200.0;
    for (var d = 0.0; d <= 130; d += 10) {
      final bend = track.at(r.along + d).bend.abs();
      if (bend < 0.002) continue;
      most = math.min(
        most,
        math.sqrt(30 * r.skill * r.skill / bend + 2 * 13 * d),
      );
    }
    // Wide, then close to the inside of the bend.
    final soon = track.at(r.along + 8 + r.speed * 0.45).bend;
    final later = track.at(r.along + 30 + r.speed * 1.4).bend;
    var goal =
        (-soon * 260).clamp(-3.8, 3.8) +
        (later * 90).clamp(-1.5, 1.5) +
        r.line * 0.8;

    // Round whatever is in the way.
    void avoid(double gap, double across, double closing, double room) {
      if (gap < -2 || gap > 8 + closing * 1.7 || closing < -1) return;
      final off = goal - across;
      if (off.abs() >= room) return;
      final left = across - room;
      final right = across + room;
      final canLeft = left > -wallHalf + 0.8;
      final canRight = right < wallHalf - 0.8;
      goal = canLeft && (r.across < across || !canRight) ? left : right;
    }

    for (final other in racers) {
      if (other == r) continue;
      avoid(other.along - r.along, other.across, r.speed - other.speed, 1.5);
    }
    for (final car in traffic) {
      avoid(_gap(r.along, car.along), car.across, r.speed - car.speed, 2.5);
    }
    goal = goal.clamp(-wallHalf + 1, wallHalf - 1);
    final aim = (-(goal - r.across) * 0.07).clamp(-0.22, 0.22);
    final ahead = track.at(r.along).bend.abs();
    r
      ..brake = r.speed > most + 1
      ..steer = ((r.yaw - aim) * 7).clamp(-1.0, 1.0)
      ..boost =
          r.finished == null &&
          most > 80 &&
          ahead < 0.004 &&
          (r.nitro > 0.45 || (r.boost && r.nitro > 0.03));
    // It brakes in a line, and does not drift.
    if (r.brake) r.steer = r.steer.clamp(-0.29, 0.29);
    r.nitro = math.min(1, r.nitro + 0.0006);
  }

  void _fall(Racer r) {
    r
      ..down = 0
      ..sparks = 1
      ..boost = false;
    if (r == player) say('WRECKED');
  }

  void _collide(double dt) {
    for (var i = 0; i < racers.length; i++) {
      final a = racers[i];
      if (a.down != null || a.ghost > 0) continue;
      for (var j = i + 1; j < racers.length; j++) {
        final b = racers[j];
        if (b.down != null || b.ghost > 0) continue;
        final gap = b.along - a.along;
        final side = b.across - a.across;
        if (gap.abs() > 1.9 || side.abs() > 0.85) continue;
        final push = (0.85 - side.abs()) * 5 * dt;
        final way = side >= 0 ? 1.0 : -1.0;
        a
          ..across -= way * push
          ..sparks = math.max(a.sparks, 0.6)
          ..sparkSide = way;
        b
          ..across += way * push
          ..sparks = math.max(b.sparks, 0.6)
          ..sparkSide = -way;
        final (rear, front) = gap > 0 ? (a, b) : (b, a);
        if (side.abs() < 0.45 && rear.speed > front.speed) {
          final swap = (rear.speed - front.speed) * 0.5;
          rear.speed -= swap;
          front.speed += swap * 0.6;
        }
      }
      for (final car in traffic) {
        final gap = _gap(a.along, car.along);
        final side = a.across - car.across;
        if (a == player &&
            gap < -2.4 &&
            gap > -2.4 - (a.speed - car.speed) * dt &&
            side.abs() < 2.1 &&
            a.speed > 35) {
          a.nitro = math.min(1, a.nitro + 0.1);
          say('NEAR MISS');
        }
        if (gap.abs() > 3 || side.abs() > 1.3) continue;
        final closing = a.speed - car.speed;
        if (gap > 2 && side.abs() < 1.05) {
          if (closing > 15) {
            car.shove = closing * 0.4;
            _fall(a);
            break;
          }
          if (closing > 0) a.speed = car.speed - 1;
        } else {
          a
            ..across = car.across + (side >= 0 ? 1.3 : -1.3)
            ..speed *= 1 - 0.5 * dt
            ..sparks = 1
            ..sparkSide = side >= 0 ? -1 : 1;
        }
      }
    }
  }

  void _laps(Racer r) {
    if (r.finished != null || r.along < r.lap * track.length) return;
    r
      ..bestLap = math.min(r.bestLap, clock - r.lapStart)
      ..lapStart = clock
      ..lap += 1;
    if (r.lap <= laps) {
      if (r == player) say(r.lap == laps ? 'FINAL LAP' : 'LAP ${r.lap}');
      return;
    }
    r.finished = clock;
    if (r == player) {
      phase = RacePhase.finished;
      r
        ..boost = false
        ..brake = false;
    }
  }

  /// The place of [r] in the city.
  V3 place(Racer r) => track.place(r.along, r.across);
}
