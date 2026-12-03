import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../stage/stage.dart';
import '../street_bike/bike.dart';
import '../street_bike/renderer.dart';
import '../street_bike/solid.dart';
import '../street_bike/stunt.dart';
import '../v3.dart';
import 'city.dart';
import 'figures.dart';
import 'race.dart';
import 'track.dart';

vm.Vector3 _vm(V3 p) => vm.Vector3(p.x, p.y, p.z);

/// The units of the bike model in a metre.
const _units = 575.0;

const _up = V3(0, 1, 0);

/// What the race needs on the GPU.
class RaceModels {
  RaceModels._(
    this.bike,
    this._world,
    this._city,
    this._car,
    this._bikes,
    this._rider,
    this._lamps,
  );

  final Bike bike;
  final StageProgram _world;
  final List<(CityBlock, StageMesh)> _city;
  final StageMesh _car, _rider;

  /// That of the player, then that of the others.
  final List<StageMesh> _bikes;
  final List<V3> _lamps;

  static Future<RaceModels>? _loading;

  static Future<RaceModels> load(Track track) async {
    try {
      return await (_loading ??= _build(track));
    } catch (_) {
      _loading = null;
      rethrow;
    }
  }

  static Future<RaceModels> _build(Track track) async {
    final bike = await Bike.load();
    final stage = bike.renderer.stage;
    final world = await stage.program(worldSpec);
    // One at a time, so that the screen can change in between on the web.
    final near = await compute(_nearBike, bike.model);
    final far = await compute(_farBike, bike.model);
    final rider = await compute(_buildRider, null);
    final city = CityBlock.cut(buildCity(track));
    final car = buildCar();
    return RaceModels._(
      bike,
      world,
      [
        for (final block in city)
          (block, stage.mesh(world, block.vertices, block.indices)),
      ],
      stage.mesh(world, car.vertices, car.indices),
      [bike.renderer.upload(near), bike.renderer.upload(far)],
      bike.renderer.upload(rider),
      streetLamps(track),
    );
  }

  static ModelData _nearBike(ModelData model) => lighter(model, 3);
  static ModelData _farBike(ModelData model) => lighter(model, 11);
  static ModelData _buildRider(void _) => buildRider();
}

enum _Puff { smoke, spark, ember }

class _Particle {
  _Particle(this.kind, this.at, this.speed, this.life, this.size, this.color);

  final _Puff kind;
  V3 at, speed;
  final double life, size;
  final V3 color;
  double age = 0;
}

/// Films the race: the camera, and what flies about.
class RaceScene {
  RaceScene(this.models, this.race);

  final RaceModels models;
  final StreetRace race;
  final _random = math.Random(3);
  final _particles = <_Particle>[];

  /// Marks of the tyre: the left and the right edge, and how dark.
  final _skids = <(V3, V3, double)>[];
  var _skidding = false;

  // The camera follows with springs.
  double _across = 0;
  double _turn = 0;
  double _roll = 0;
  double _far = 0;
  double _wide = 0;
  double _shake = 0;
  double _orbit = 0;
  bool _placed = false;

  late V3 _eye;
  late vm.Matrix4 _matrix;

  /// Where the horizon is, from 0 at the top to 1, and how the camera rolls.
  double horizon = 0.4;
  double get roll => _roll;

  /// Where the camera looks, for what is far away.
  double heading = 0;

  Track get _track => race.track;

  void step(double dt) {
    final p = race.player;
    double ease(double from, double to, double rate) =>
        from + (to - from) * (1 - math.exp(-rate * dt));
    if (!_placed) {
      _placed = true;
      _across = p.across;
      _far = 4.6;
    }
    final boost = p.flame;
    _across = ease(_across, p.across * 0.93, 7);
    _turn = ease(_turn, p.yaw * 0.55 + p.slip * 0.25, 5);
    _roll = ease(_roll, p.lean * 0.14, 5);
    _far = ease(_far, 3.9 + p.speed * 0.008 + boost * 0.5, 4);
    _wide = ease(_wide, (p.speed / 60) * 0.16 + boost * 0.2, 5);
    _shake = math.max(
      _shake * math.exp(-5 * dt),
      p.down != null && p.down! < 0.1 ? 1 : p.sparks * 0.2,
    );
    _orbit = switch (race.phase) {
      RacePhase.ready => _orbit + dt * 0.25,
      RacePhase.finished => _orbit + dt * 0.35,
      _ => ease(wrapAngle(_orbit), 0, 3),
    };

    for (final racer in race.racers) {
      _emit(racer, dt);
    }
    for (final q in _particles) {
      q
        ..age += dt
        ..at += q.speed * dt
        ..speed = switch (q.kind) {
          _Puff.smoke => q.speed * math.exp(-1.6 * dt) + V3(0, 0.9 * dt, 0),
          _Puff.spark => q.speed + V3(0, -9.8 * dt, 0),
          _Puff.ember => q.speed * math.exp(-3 * dt),
        };
    }
    _particles.removeWhere((q) => q.age > q.life);
    if (_particles.length > 420) {
      _particles.removeRange(0, _particles.length - 420);
    }
  }

  double _spread(double by) => (_random.nextDouble() * 2 - 1) * by;

  void _emit(Racer r, double dt) {
    final road = _track.at(r.along);
    final ahead = _ahead(road, r.yaw);
    final tail = race.place(r) - _ahead(road, r.yaw + r.slip) * 0.67;
    bool often(double perSecond) => _random.nextDouble() < perSecond * dt;

    final player = r == race.player;
    if (r.drifting) {
      for (var i = 0; i < (player ? 2 : 1); i++) {
        if (!often(60)) continue;
        _particles.add(
          _Particle(
            _Puff.smoke,
            tail + V3(_spread(0.15), 0.1, _spread(0.15)),
            ahead * (r.speed * 0.72) +
                V3(_spread(1.2), 0.6 + _random.nextDouble(), _spread(1.2)),
            0.9 + _random.nextDouble() * 0.6,
            0.32,
            const V3(0.62, 0.58, 0.68),
          ),
        );
      }
    }
    if (player) {
      if (r.drifting) {
        final side = road.right * 0.07;
        final lift = V3(0, 0.025, 0);
        _skids.add((tail - side + lift, tail + side + lift, _skidding ? 1 : 0));
        if (_skids.length > 260) _skids.removeRange(0, 40);
      }
      _skidding = r.drifting;
    }
    if (r.sparks > 0.1 && often(90 * r.sparks)) {
      _particles.add(
        _Particle(
          _Puff.spark,
          race.place(r) +
              road.right * (r.sparkSide * 0.4) +
              V3(0, 0.25 + _random.nextDouble() * 0.3, 0),
          ahead * (r.speed * (0.4 + 0.4 * _random.nextDouble())) -
              road.right * (r.sparkSide * 3 * _random.nextDouble()) +
              V3(_spread(1), 1 + 3 * _random.nextDouble(), _spread(1)),
          0.3 + 0.4 * _random.nextDouble(),
          0.016,
          const V3(1.0, 0.62, 0.22),
        ),
      );
    }
    if (r.flame > 0.4 && often(50)) {
      _particles.add(
        _Particle(
          _Puff.ember,
          tail + V3(_spread(0.1), 0.25, _spread(0.1)),
          ahead * (r.speed * 0.7),
          0.25,
          0.1,
          const V3(0.1, 0.35, 1.0),
        ),
      );
    }
  }

  static V3 _ahead(TrackPoint road, double yaw) {
    final h = road.heading + yaw;
    return V3(math.cos(h), road.climb, -math.sin(h)).unit;
  }

  void _aim(double width, double height) {
    final p = race.player;
    final road = _track.at(p.along);
    final tall = height > width;
    final far = _far + (tall ? 0.7 : 0);
    final orbiting = math.sin(_orbit / 2).abs().clamp(0.0, 1.0);

    // Behind it on the road, so that the camera never leaves the circuit.
    final behind = _track.at(p.along - far);
    final angle = road.heading + _turn;
    final straight = V3(math.cos(angle), 0, -math.sin(angle));
    final onRoad = behind.at + behind.right * _across;
    final direct = race.place(p) - straight * far;
    var eye = V3.lerp(onRoad, direct, 0.5) + V3(0, 1.62 + far * 0.03, 0);
    final soon = _track.at(p.along + 12);
    var target =
        V3.lerp(
          race.place(p) + straight * 12,
          soon.at + soon.right * (_across * 0.8),
          0.55,
        ) +
        const V3(0, 0.55, 0);
    if (orbiting > 0.001) {
      final a = road.heading + _orbit;
      final round =
          race.place(p) -
          V3(math.cos(a), 0, -math.sin(a)) * (tall ? 4.4 : 3.6) +
          const V3(0, 1.15, 0);
      final k = smoothStep(orbiting, 0, 0.35);
      eye = V3.lerp(eye, round, k);
      target = V3.lerp(target, race.place(p) + const V3(0, 0.75, 0), k);
    }
    final t = race.time;
    final rough = _shake * 0.16 + (p.speed / 60) * 0.006 + p.flame * 0.014;
    eye += V3(
      math.sin(t * 61) * rough,
      math.sin(t * 73) * rough,
      math.sin(t * 57) * rough,
    );
    // Not through the walls.
    final look = (target - eye).unit;
    final right = look.cross(_up).unit;
    // To the left is against the clock as seen from behind.
    final up = (_up - right * math.tan(_roll)).unit;

    final field = (tall ? 1.16 : 0.86) + _wide;
    const near = 0.3;
    const depth = 900.0;
    final f = 1 / math.tan(field / 2);
    final projection = vm.Matrix4.zero()
      ..setEntry(0, 0, f / (width / height))
      ..setEntry(1, 1, f)
      ..setEntry(2, 2, depth / (near - depth))
      ..setEntry(2, 3, near * depth / (near - depth))
      ..setEntry(3, 2, -1);
    _eye = eye;
    _matrix =
        projection * vm.makeViewMatrix(_vm(eye), _vm(target), _vm(up))
            as vm.Matrix4;
    horizon = 0.5 + 0.5 * f * look.y / math.sqrt(1 - look.y * look.y);
    heading = math.atan2(-look.z, look.x);
  }

  ui.Image? render(int width, int height) {
    _aim(width.toDouble(), height.toDouble());
    final p = race.player;
    final road = _track.at(p.along);
    final lamp = race.place(p) + _ahead(road, p.yaw + p.slip) * 0.8 + _up * 0.8;
    final beam = _ahead(road, p.yaw + p.slip) + const V3(0, -0.07, 0);

    Float32List world([vm.Matrix4? model, ui.Color? tint]) => Float32List(48)
      ..setAll(0, _matrix.storage)
      ..setAll(16, (model ?? vm.Matrix4.identity()).storage)
      ..setAll(32, [
        _eye.x, _eye.y, _eye.z, race.time, //
        lamp.x, lamp.y, lamp.z, p.down == null ? 1 : 0,
        beam.unit.x, beam.unit.y, beam.unit.z, 0,
        if (tint != null) ...[
          _linear(tint.r),
          _linear(tint.g),
          _linear(tint.b),
        ] else ...[
          1,
          1,
          1,
        ],
        0,
      ]);

    final blocks = [
      for (final (block, mesh) in models._city)
        if (_inside(block.center, block.radius))
          ((block.center - _eye).length - block.radius, mesh),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final still = world();
    final draws = [
      for (final (_, mesh) in blocks)
        Draw(program: models._world, mesh: mesh, uniforms: still),
    ];
    final lights = _Lights(_eye);

    for (final car in race.traffic) {
      final at = _track.at(car.along);
      final place = _track.place(car.along, car.across);
      if (!_seen(place, 3)) continue;
      final model = _frame(at, at.ahead, place, 1);
      draws.add(
        Draw(
          program: models._world,
          mesh: models._car,
          uniforms: world(model, car.color),
        ),
      );
      for (final side in [-0.58, 0.58]) {
        lights
          ..glow(
            place + at.ahead * -2.2 + at.right * side + _up * 0.74,
            0.55,
            const V3(1, 0.05, 0.03),
            0.9,
          )
          ..beam(
            place + at.ahead * -2.3 + at.right * side + _up * 0.03,
            place + at.ahead * -7 + at.right * side + _up * 0.03,
            0.5,
            const V3(1, 0.05, 0.03),
            0.22,
          );
      }
    }

    for (final racer in race.racers) {
      _bike(racer, draws, lights);
    }

    // The lamps of the street near the camera.
    for (final at in models._lamps) {
      final d = (at - _eye).length;
      if (d > 260 || !_seen(at, 3)) continue;
      lights.glow(at, 1.5 + d * 0.008, const V3(1, 0.8, 0.55), 0.75);
    }
    for (final q in _particles) {
      final t = q.age / q.life;
      switch (q.kind) {
        case _Puff.smoke:
          // It would fill the whole picture, which is slow.
          final near = (q.at - _eye).length;
          if (near < 1) continue;
          lights.smoke(
            q.at,
            q.size + t * 1.6,
            q.color,
            0.5 * (1 - t) * math.min(1, t * 22) * math.min(1, near - 1),
          );
        case _Puff.spark:
          lights.beam(
            q.at,
            q.at - q.speed * 0.035,
            q.size,
            q.color * 2.5,
            1 - t * t,
          );
        case _Puff.ember:
          lights.glow(q.at, q.size * (2 - t), q.color, 0.7 * (1 - t));
      }
    }
    final marks = _Lights(_eye);
    for (var i = 1; i < _skids.length; i++) {
      final (a, b, _) = _skids[i - 1];
      final (c, d, joined) = _skids[i];
      if (joined > 0) marks.mark(a, b, c, d);
    }
    for (final some in [marks, lights]) {
      if (some.isEmpty) continue;
      draws.add(
        Draw(
          program: models._world,
          vertices: some.vertices,
          uniforms: world(),
          writesDepth: false,
        ),
      );
    }
    return models.bike.renderer.stage.render(
      width: width,
      height: height,
      draws: draws,
    );
  }

  static double _linear(double c) => math.pow(c, 2.2).toDouble();

  /// Whether a ball is at least partly between the edges of the picture.
  bool _inside(V3 at, double radius) {
    final m = _matrix;
    final (x, y, w) = (m.getRow(0), m.getRow(1), m.getRow(3));
    return [w + x, w - x, w + y, w - y].every(
      (p) =>
          p.x * at.x + p.y * at.y + p.z * at.z + p.w > -radius * p.xyz.length,
    );
  }

  /// Whether a small thing of this [radius] may be in the picture.
  bool _seen(V3 at, double radius) {
    final q = _matrix.transformed(vm.Vector4(at.x, at.y, at.z, 1));
    return q.w > -radius &&
        q.w < 420 &&
        q.x.abs() < q.w.abs() + radius * 3 &&
        q.y.abs() < q.w.abs() + radius * 3;
  }

  /// From the space of a thing that looks [ahead] to the world.
  vm.Matrix4 _frame(TrackPoint road, V3 ahead, V3 at, double scale) {
    final right = ahead.cross(_up).unit;
    final up = right.cross(ahead);
    final (x, y, z) = (ahead * scale, up * scale, right * scale);
    return vm.Matrix4(
      x.x,
      x.y,
      x.z,
      0, //
      y.x,
      y.y,
      y.z,
      0,
      z.x,
      z.y,
      z.z,
      0,
      at.x,
      at.y,
      at.z,
      1,
    );
  }

  void _bike(Racer r, List<Draw> draws, _Lights lights) {
    final place = race.place(r);
    if (!_seen(place, 2)) return;
    // It blinks while nothing can hurt it.
    if (r.ghost > 0 && race.time % 0.18 < 0.07) return;
    final player = r == race.player;
    final road = _track.at(r.along);
    final ahead = _ahead(road, 0);
    // A bit above the road, so that its shadow shows.
    final model = _frame(road, ahead, place + _up * 0.016, 1 / _units);
    final inverse = vm.Matrix4.inverted(model);
    final eye = inverse.transformed3(_vm(_eye));

    final down = r.down;
    final fall = down == null ? 0.0 : smoothStep(down, 0, 0.35);
    final side = r.sparkSide;
    final wobble = math.sin(race.time * 17 + r.line * 9) * 0.004;
    final motion = BikeMotion(
      heading: r.yaw + r.slip + (down == null ? 0 : down * 2.6 * side),
      // On its side, it rests on the bars and the footrest.
      at: V3(0, 150 * fall, 0),
      lean: r.lean * (1 - fall) + wobble + fall * 1.32 * side,
      pitch:
          (down == null ? 1 : 0) *
          (r.flame * 0.10 * (1 - smoothStep(r.speed, 45, 70)) +
              (r.squat > 0.6 && r.speed > 12 && !r.drifting ? -0.03 : 0)),
      steer: (r.slip * -0.9 + r.turning * -0.12).clamp(-0.5, 0.5),
      frontTurns: r.rolled / 1.76,
      rearTurns: r.rolled / 1.88,
      sink:
          5 +
          (race.phase == RacePhase.countdown ? 2 : 1) *
              math.sin(race.time * 43 + r.line * 5) +
          9 * r.lean.abs(),
      flame: r.flame,
    );
    final transformation = models.bike.transformation;
    final poses = transformation.poses(0, race.time, motion);
    // Street lamps pass by overhead.
    final gap = (r.along / lampGap) % 1;
    final streak = 0.001 + (0.5 - gap) * 5;
    final matrix = _matrix * model as vm.Matrix4;
    final paint = switch (r.color) {
      null => null,
      final c => ui.Color.from(
        alpha: 1,
        red: _linear(c.r),
        green: _linear(c.g),
        blue: _linear(c.b),
      ),
    };
    final close = (place - _eye).length < 7;
    draws.add(
      models.bike.renderer.draw(
        matrix: matrix,
        eye: eye,
        parts: transformation.uniforms(
          poses,
          0,
          race.time,
          highBeam: player ? 1 : 0,
        ),
        night: 0.8,
        paint: paint,
        streak: streak,
        mesh: models._bikes[player || close ? 0 : 1],
      ),
    );

    // The rider hangs off into the bends, and flies off in a crash.
    final seat = motion.pose('seat');
    var pose = seat;
    if (down == null) {
      final hang = Q.about(const V3(1, 0, 0), -r.lean * 0.16);
      const bars = V3(0, 590, 0);
      pose = Pose(
        seat.turn * hang,
        seat.apply(bars - hang.rotate(bars) + V3(0, 0, -r.lean * 18)),
      );
    } else {
      final tumble =
          Q.about(const V3(0, 1, 0), r.yaw) *
          Q.about(const V3(0, 0, 1), -8.5 * (1 - math.exp(-1.5 * down)));
      const middle = V3(-60, 560, 0);
      final high =
          150 +
          410 * math.exp(-3 * down) +
          700 * math.max(0, down * (0.75 - down));
      pose = Pose(
        tumble,
        V3(500 * (1 - math.exp(-2 * down)) - 60, high, -260.0 * side * fall) -
            tumble.rotate(middle),
      );
    }
    draws.add(
      models.bike.renderer.draw(
        matrix: matrix,
        eye: eye,
        parts: Float32List(ModelRenderer.maxParts * 12)
          ..setAll(0, [
            pose.turn.x, pose.turn.y, pose.turn.z, pose.turn.w, //
            pose.at.x, pose.at.y, pose.at.z, 1,
          ]),
        night: 0.74,
        paint: paint,
        streak: streak,
        mesh: models._rider,
      ),
    );

    V3 from(String part, V3 p) {
      final q = model.transformed3(_vm(motion.pose(part).apply(p)));
      return V3(q.x, q.y, q.z);
    }

    final tail = from('tail', const V3(-500, 503, 0));
    lights.glow(
      tail,
      r.brake ? 0.55 : 0.34,
      const V3(1, 0.04, 0.03),
      r.brake ? 1.3 : 0.75,
    );
    // Its tail lamp in the wet road.
    final wet = place - ahead * 0.9 + _up * 0.03;
    lights.beam(
      wet,
      wet - ahead * 3.4,
      0.28,
      const V3(1, 0.04, 0.03),
      r.brake ? 0.4 : 0.2,
    );
    final lamp = from('lamp', const V3(395, 452, 0));
    if ((_eye - lamp).dot(ahead) > 0) {
      lights.glow(lamp, 0.6, const V3(0.85, 0.93, 1), 0.6);
    }
    if (r.flame > 0.03) {
      final pipe = from('exhaust', const V3(-54, 100, 78));
      final out = (from('exhaust', const V3(-254, 78, 160)) - pipe).unit;
      // Mostly backwards, as the wind takes it along.
      final blown = (out * 0.35 - ahead).unit;
      final long = r.flame * (1.0 + 0.16 * math.sin(race.time * 71 + r.line));
      lights
        ..beam(
          pipe,
          pipe + blown * (2.1 * long),
          0.26,
          const V3(0.1, 0.3, 1),
          2.4,
        )
        ..beam(
          pipe,
          pipe + blown * (1.2 * long),
          0.10,
          const V3(0.55, 0.8, 1),
          2.2,
        )
        ..glow(pipe, 0.5, const V3(0.25, 0.5, 1), r.flame * 0.8);
    }
  }
}

/// Loose triangles that face the camera.
class _Lights {
  _Lights(this._eye);

  final V3 _eye;
  final _floats = <double>[];

  bool get isEmpty => _floats.isEmpty;
  Float32List get vertices => Float32List.fromList(_floats);

  void _quad(
    V3 a,
    V3 b,
    V3 c,
    V3 d,
    V3 color,
    Surface surface,
    double strength, {
    bool flat = false,
  }) {
    void corner(V3 p, double u, double v) => _floats.addAll([
      p.x, p.y, p.z, //
      strength, 0, 0,
      color.x, color.y, color.z, surface.index.toDouble(),
      u, flat ? 0 : v,
    ]);
    corner(a, -1, -1);
    corner(b, 1, -1);
    corner(c, 1, 1);
    corner(a, -1, -1);
    corner(c, 1, 1);
    corner(d, -1, 1);
  }

  void _disc(V3 at, double r, V3 color, Surface surface, double strength) {
    final view = (_eye - at).unit;
    final right = _up.cross(view).unit * r;
    final up = view.cross(right);
    _quad(
      at - right - up,
      at + right - up,
      at + right + up,
      at - right + up,
      color,
      surface,
      strength,
    );
  }

  void glow(V3 at, double r, V3 color, double strength) =>
      // In front of what shines.
      _disc(at + (_eye - at).unit * 0.2, r, color, Surface.glow, strength);

  void smoke(V3 at, double r, V3 color, double alpha) =>
      _disc(at, r, color, Surface.smoke, alpha);

  /// A soft line of light.
  void beam(V3 from, V3 to, double wide, V3 color, double strength) {
    final along = to - from;
    final side = along.cross(_eye - from).unit * wide;
    _quad(
      from - side,
      from + side,
      to + side,
      to - side,
      color,
      Surface.glow,
      strength,
    );
  }

  /// Rubber on the road.
  void mark(V3 a, V3 b, V3 c, V3 d) => _quad(
    a,
    b,
    d,
    c,
    const V3(0.004, 0.004, 0.004),
    Surface.smoke,
    0.8,
    flat: true,
  );
}
