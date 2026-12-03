import 'package:flutter_test/flutter_test.dart';
import 'package:limit_push/experiments/highway/ride.dart';

void main() {
  void run(HighwayRide ride, double seconds) {
    for (var i = 0; i < seconds * 60; i++) {
      ride.step(1 / 60);
    }
  }

  /// A ride with an empty road, but for what a test puts there.
  HighwayRide empty() => HighwayRide(seed: 1)..start();
  Vehicle ahead(VehicleKind kind, [double z = 0]) => Vehicle(kind, 3000, z, 0);

  test('riding into a car ends the ride and keeps the best score', () {
    final ride = empty()..vehicles.add(ahead(VehicleKind.car));
    run(ride, 1);
    expect(ride.phase, RidePhase.crashed);
    run(ride, 3);
    expect(ride.phase, RidePhase.over);
    expect(ride.best, ride.score);
    final best = ride.best;
    ride.start();
    expect(ride.phase, RidePhase.riding);
    expect(ride.score, 0);
    expect(ride.best, best);
  });

  test('a near miss earns points and energy', () {
    final ride = empty()..vehicles.add(ahead(VehicleKind.car, 750));
    run(ride, 1.2);
    expect(ride.phase, RidePhase.riding);
    expect(ride.combo, 1);
    expect(ride.energy, greaterThan(0));
  });

  test('a ramp throws the bike over the traffic', () {
    final ride = empty()..vehicles.add(ahead(VehicleKind.ramp));
    run(ride, 0.8);
    expect(ride.air, isNotNull);
    expect(ride.up, greaterThan(0));
    run(ride, 2);
    expect(ride.air, isNull);
    expect(ride.phase, RidePhase.riding);
  });

  test('the robot needs full energy, smashes, and turns back', () {
    final ride = empty()..transform();
    expect(ride.isRobot, isFalse);
    ride
      ..energy = 1
      ..transform();
    expect(ride.isRobot, isTrue);
    ride.vehicles.add(ahead(VehicleKind.bus));
    run(ride, 1);
    expect(ride.phase, RidePhase.riding);
    expect(ride.vehicles.where((v) => v.smashed != null), isNotEmpty);
    run(ride, HighwayRide.robotSeconds + HighwayRide.morphSeconds - 0.9);
    expect(ride.isRobot, isFalse);
  });

  test('there is always a way through', () {
    for (var seed = 0; seed < 30; seed++) {
      final ride = HighwayRide(seed: seed)..start();
      ride.step(1 / 60);
      // Rows are far apart, and the cars of one are close together.
      final cars = [...ride.vehicles]..sort((a, b) => a.x.compareTo(b.x));
      var reachable = {...lanes};
      for (var i = 0; i < cars.length;) {
        final row = cars.where((v) => (v.x - cars[i].x).abs() < 1000).toList();
        final free = lanes.where(
          (lane) => row.every((v) => v.z != lane && v.goal != lane),
        );
        reachable = {
          for (final lane in free)
            if (reachable.any((from) => (from - lane).abs() < 1100)) lane,
        };
        expect(reachable, isNotEmpty, reason: 'seed $seed, car $i');
        i += row.length;
      }
    }
  });
}
