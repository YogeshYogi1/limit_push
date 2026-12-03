import 'package:flutter_test/flutter_test.dart';
import 'package:limit_push/experiments/mesh3d.dart' show V3;
import 'package:limit_push/experiments/street_bike/build.dart';
import 'package:limit_push/experiments/street_bike/renderer.dart';
import 'package:limit_push/experiments/street_bike/solid.dart';
import 'package:limit_push/experiments/street_bike/street_bike.dart';
import 'package:limit_push/experiments/street_bike/stunt.dart';
import 'package:limit_push/experiments/street_bike/transformation.dart';

void main() {
  late ModelData model;
  late Transformation transformation;

  setUpAll(() async {
    model = await buildBike();
    transformation = Transformation(model.parts);
  });

  test('the shader has room for every part', () {
    expect(model.parts.length, lessThanOrEqualTo(ModelRenderer.maxParts));
  });

  test('it starts as the untouched bike', () {
    final poses = transformation.poses(0, 3);
    for (final (i, part) in model.parts.indexed) {
      if (part.robot) {
        expect(poses[i].scale, 0, reason: part.name);
      } else {
        const p = V3(100, 200, 30);
        expect((poses[i].apply(p) - p).length, lessThan(1e-6));
      }
    }
  });

  test('every piece of the bike has a place on the robot', () {
    final moving = {for (final (i, _) in transformation.locks) i};
    for (final (i, part) in model.parts.indexed) {
      if (part.robot || part.name == 'floor') continue;
      expect(moving, contains(i), reason: part.name);
    }
  });

  test('nothing jumps on the way', () {
    const steps = 1400;
    var before = transformation.poses(0, 0);
    for (var s = 1; s <= steps; s++) {
      final poses = transformation.poses(s / steps, s / 200);
      for (final (i, part) in model.parts.indexed) {
        final moved =
            poses[i].apply(part.center) - before[i].apply(part.center);
        // 200 steps a second, so this is 6000 units a second.
        expect(moved.length, lessThan(30), reason: '${part.name} at step $s');
      }
      before = poses;
    }
  });

  test('one press goes all the way, and the next one comes back', () {
    final view = BikeView();
    void run(double seconds) {
      for (var i = 0; i < seconds * 60; i++) {
        view.step(1 / 60);
      }
    }

    run(2);
    expect(view.change, 0);
    view.transform();
    run(Transformation.seconds / 2);
    expect(view.change, closeTo(0.5, 0.01));
    run(Transformation.seconds / 2 + 2);
    expect(view.change, 1);
    view.transform();
    run(Transformation.seconds + 1);
    expect(view.change, 0);
    view.dispose();
  });

  for (final stunt in Stunt.values) {
    test('a ${stunt.name} starts and ends where the bike stands', () {
      for (final time in [0.0, stunt.seconds]) {
        final poses = transformation.poses(
          0,
          0,
          BikeMotion.during(stunt, time),
        );
        for (final (i, part) in model.parts.indexed) {
          if (part.robot) continue;
          for (final p in const [V3(400, 300, 50), V3(-300, 100, -50)]) {
            expect(
              (poses[i].apply(p) - p).length,
              lessThan(0.5),
              reason: '${part.name} at $time',
            );
          }
        }
      }
    });
  }

  test('the light button goes from low to high beam, then off', () {
    final view = BikeView();
    expect(view.lights, isFalse);
    for (final next in [Headlamp.low, Headlamp.high, Headlamp.off]) {
      view.toggleLights();
      expect(view.headlamp, next);
    }
    view.dispose();
  });

  test('a stunt blocks everything else until it is over', () {
    final view = BikeView()..start(Stunt.drift);
    expect(view.isBike, isFalse);
    view
      ..transform()
      ..scrub(0.5)
      ..start(Stunt.ride);
    expect(view.change, 0);
    expect(view.stunt, Stunt.drift);
    for (var i = 0; i < (Stunt.drift.seconds + 0.1) * 60; i++) {
      view.step(1 / 60);
    }
    expect(view.isBike, isTrue);
    view.dispose();
  });
}
