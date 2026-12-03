import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:limit_push/experiments/race/race.dart';
import 'package:limit_push/experiments/race/track.dart';

void main() {
  final track = Track();

  StreetRace started([int seed = 7]) {
    final race = StreetRace(track, seed: seed)..start();
    while (race.phase == RacePhase.countdown) {
      race.step(1 / 60);
    }
    return race;
  }

  test('the circuit is closed, and never comes near itself', () {
    final n = track.points.length;
    for (var i = 0; i < n; i++) {
      final a = track.points[i];
      final b = track.points[(i + 1) % n];
      expect((b.at - a.at).length, closeTo(track.gap, 0.5));
      for (var j = i + 25; j < n; j++) {
        if (n - j + i < 25) continue;
        expect((track.points[j].at - a.at).length, greaterThan(40));
      }
    }
  });

  test('nobody moves before the start', () {
    final race = StreetRace(track)..start();
    race.step(1);
    expect(race.racers.every((r) => r.speed == 0), isTrue);
  });

  test('the AI riders finish the race at a good pace', () {
    final race = started();
    // Off the road, as it were.
    race.player.down = 0;
    while (race.racers.any((r) => r != race.player && r.finished == null)) {
      race.player
        ..down = 0.1
        ..speed = 0;
      race.step(1 / 60);
      expect(race.clock, lessThan(260));
      for (final r in race.racers) {
        expect(r.across.abs(), lessThan(wallHalf));
        expect(r.speed.isFinite, isTrue);
      }
    }
    final times = [for (final r in race.racers) ?r.finished];
    // ignore: avoid_print
    print('AI times: ${times.map((t) => t.toStringAsFixed(1)).toList()}');
    expect(times.reduce(math.max) - times.reduce(math.min), lessThan(40));
  });

  test('nitro makes the player faster, and runs out', () {
    double after(bool boost) {
      final race = started();
      race.player
        ..nitro = 1
        ..boost = boost;
      for (var i = 0; i < 240; i++) {
        race.step(1 / 60);
      }
      return race.player.along + (boost && race.player.nitro > 0.1 ? -1e9 : 0);
    }

    expect(after(true), greaterThan(after(false) + 10));
  });

  test('riding flat out into a car wrecks the bike, which then gets up', () {
    final race = started();
    race.traffic.first.along = race.player.along + 60;
    final car = TrafficCar(
      race.player.along + 60,
      race.player.across,
      5,
      race.traffic.first.color,
    );
    race.traffic
      ..clear()
      ..add(car);
    race.player.speed = 50;
    for (final r in race.racers) {
      if (r != race.player) r.along += 500;
    }
    for (var i = 0; i < 100 && race.player.down == null; i++) {
      race.step(1 / 60);
    }
    expect(race.player.down, isNotNull);
    for (var i = 0; i < 130; i++) {
      race.step(1 / 60);
    }
    expect(race.player.down, isNull);
    expect(race.player.speed, greaterThan(5));
  });

  test('a player who rides like the AI ends the race with a place', () {
    final race = started();
    // This rider does not look out for cars.
    race.traffic.clear();
    while (race.phase != RacePhase.finished && race.clock < 300) {
      // A simple rider: brakes for bends, and keeps to the middle.
      final p = race.player;
      final bend = track.at(p.along + 10 + p.speed * 0.6).bend;
      p
        ..steer = ((p.yaw - p.across * 0.04) * 5).clamp(-1.0, 1.0)
        ..brake = p.speed * p.speed * bend.abs() > 31;
      race.step(1 / 60);
    }
    expect(race.phase, RacePhase.finished);
    // ignore: avoid_print
    print('player ${race.player.finished}, place ${race.position}');
  });

  test('a drift turns tighter than the tyres grip, and fills the nitro', () {
    (double, double) after({required bool brake}) {
      final race = started();
      race.traffic.clear();
      race.player
        ..speed = 45
        ..nitro = 0.2
        ..steer = -1
        ..brake = brake;
      for (var i = 0; i < 30; i++) {
        race.step(1 / 60);
      }
      return (race.player.turning, race.player.nitro);
    }

    final (turning, nitro) = after(brake: false);
    final (drifting, filled) = after(brake: true);
    expect(drifting.abs(), greaterThan(turning.abs()));
    expect(filled, greaterThan(nitro));
  });
}
