import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'mesh3d.dart';

/// A coiling, wish-granting serpent dragon in the style of 90s anime.
///
/// It swims through the clouds, then rises to face you. Drag to rotate the
/// view, and it keeps watching you. Tap to make it roar.
class EternalDragonExperiment extends StatefulWidget {
  const EternalDragonExperiment({super.key});

  @override
  State<EternalDragonExperiment> createState() =>
      _EternalDragonExperimentState();
}

class _EternalDragonExperimentState extends State<EternalDragonExperiment>
    with SingleTickerProviderStateMixin {
  final _dragon = EternalDragon();
  late final _painter = EternalDragonPainter(_dragon);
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
      onTap: _dragon.roar,
      onPanUpdate: (d) => _dragon.orbit(d.delta),
      child: RepaintBoundary(
        child: ClipRect(
          child: CustomPaint(size: Size.infinite, painter: _painter),
        ),
      ),
    );
  }
}

/// The closed route that the dragon swims along, by distance.
///
/// The loops are placed by hand, so that they are uneven and cross each other.
/// Strands that cross are kept apart in z. The tail starts at distance 0 and
/// the head stops at [stop], facing the viewer.
class _Route {
  _Route() {
    const perSegment = 40;
    final dense = <V3>[];
    for (var i = 0; i < _controls.length; i++) {
      V3 at(int k) => _controls[(i + k) % _controls.length];
      final (a, b, c, d) = (at(_controls.length - 1), at(0), at(1), at(2));
      for (var k = 0; k < perSegment; k++) {
        final t = k / perSegment;
        dense.add(
          b +
              (c - a) * (0.5 * t) +
              (a * 2 - b * 5 + c * 4 - d) * (0.5 * t * t) +
              (b * 3 - c * 3 + d - a) * (0.5 * t * t * t),
        );
      }
    }

    // Resample to even spacing.
    final lengths = [0.0];
    for (var i = 0; i < dense.length; i++) {
      final next = dense[(i + 1) % dense.length];
      lengths.add(lengths.last + (next - dense[i]).length);
    }
    total = lengths.last;
    stop = lengths[_stopControl * perSegment];
    final count = (total / 8).round();
    _spacing = total / count;
    var k = 0;
    for (var i = 0; i < count; i++) {
      final distance = i * _spacing;
      while (lengths[k + 1] < distance) {
        k++;
      }
      final t = (distance - lengths[k]) / (lengths[k + 1] - lengths[k]);
      _points.add(V3.lerp(dense[k], dense[(k + 1) % dense.length], t));
    }

    // The back points out of each loop and away from the viewer, so the belly
    // shows on the inside. Smoothing turns it gently where a loop reverses.
    V3 point(int i) => _points[i % count];
    V3 square(int i, V3 v) {
      final along = (point(i + 1) - point(i + count - 1)).unit;
      return (v - along * v.dot(along)).unit;
    }

    for (var i = 0; i < count; i++) {
      final inwards = point(i + 6) + point(i + count - 6) - point(i) * 2;
      final bend = math.min(1.0, inwards.length / 12);
      _backs.add(square(i, inwards.unit * -bend + const V3(0, 0, -0.12)));
    }
    for (var pass = 0; pass < 12; pass++) {
      final before = List.of(_backs);
      for (var i = 0; i < count; i++) {
        var sum = V3.zero;
        for (var j = -4; j <= 4; j++) {
          sum += before[(i + j + count) % count];
        }
        _backs[i] = square(i, sum);
      }
    }
  }

  static const _controls = [
    // Tail.
    V3(0, -262, 35),
    V3(70, -335, 25),
    V3(165, -318, -15),
    V3(205, -232, -55),
    V3(120, -165, -85),
    V3(10, -110, -100),
    V3(-95, -35, -105),
    // Small loop at the upper left, behind everything.
    V3(-178, 70, -100),
    V3(-190, 175, -100),
    V3(-110, 232, -115),
    V3(-15, 160, -135),
    V3(90, 70, -125),
    // Behind the large right loop, then down to the left.
    V3(160, -25, -70),
    V3(95, -120, 10),
    V3(-25, -195, 45),
    V3(-145, -205, 30),
    // Big loop on the left.
    V3(-222, -115, 15),
    V3(-195, -5, 35),
    V3(-90, 30, 70),
    // Across the front, below the head.
    V3(50, -5, 95),
    V3(165, 35, 70),
    // Over the top right, and into the neck.
    V3(228, 140, 30),
    V3(190, 248, 10),
    V3(95, 285, 15),
    V3(22, 238, 65),
    // Head, when it stops to look at the viewer.
    V3(0, 178, 140),
    // The way back down to the tail, in front.
    V3(-60, 110, 225),
    V3(-125, 10, 215),
    V3(-175, -140, 150),
    V3(-165, -285, 80),
    V3(-95, -320, 45),
  ];
  static const _stopControl = 25;

  final _points = <V3>[];
  final _backs = <V3>[];
  late final double total;
  late final double stop;
  late final double _spacing;

  (V3 point, V3 back) sample(double distance) {
    final f = (distance % total) / _spacing;
    final i = f.floor() % _points.length;
    final j = (i + 1) % _points.length;
    final t = f - f.floor();
    return (
      V3.lerp(_points[i], _points[j], t),
      V3.lerp(_backs[i], _backs[j], t).unit,
    );
  }
}

/// The dragon's behavior and motion, with +y up and the viewer towards +z.
///
/// The head travels along a closed route and the body follows the same route,
/// so it really swims. Once per lap it stops to look at the viewer.
class EternalDragon extends ChangeNotifier {
  EternalDragon() {
    _updateSpine(0);
    _headForward = _neckDirection;
    _updateSpine(0);
    for (final (i, chain) in whiskers.indexed) {
      final root = _whiskerRoot(i);
      for (var k = 0; k < chain.length; k++) {
        chain[k] = root - _headForward * (k * _whiskerLink);
        _whiskersBefore[i][k] = chain[k];
      }
    }
  }

  static const _headScale = 1.95;
  static const _joints = 72;
  static const _rings = 210;
  static final _route = _Route();
  static final double _length = _route.stop;
  static const _topSpeed = 290.0;
  static const _hoverSeconds = 9.0;
  static const _roarSeconds = 2.1;
  static const _whiskerLink = 20.0;

  final _random = math.Random(5);
  final _motes = _Motes();
  double time = 0;
  double _yaw = 0;
  double _pitch = 0;

  /// Distance of the head along the route. It starts a little before the stop.
  double _progress = _route.stop - 900;
  double speed = _topSpeed;
  double _hoverUntil = 0;
  bool _hovering = false;

  /// 0 when flying, 1 when facing the viewer.
  double attention = 0;

  double _roarStart = double.negativeInfinity;
  double _nextBlink = 1;
  double _blinkStart = double.negativeInfinity;
  double _nextGlance = 2;
  double _glanceX = 0;
  double _glanceY = 0;

  double jaw = 0;

  /// 1 when lightning strikes, then fades to 0.
  double flash = 0;
  int boltSeed = 0;

  /// From the tail to the head.
  List<Ring> spine = const [];

  /// The direction of the back at each ring of the [spine].
  List<V3> backs = const [];
  V3 headBase = V3.zero;
  V3 _headForward = const V3(0, 0, 1);
  V3 _headUp = const V3(0, 1, 0);

  /// Smoothed movement of the head, which the mane trails behind.
  V3 headVelocity = V3.zero;
  V3 _neckDirection = const V3(0, 0, 1);

  final whiskers = List.generate(2, (_) => List.filled(13, V3.zero));
  final _whiskersBefore = List.generate(2, (_) => List.filled(13, V3.zero));

  double get yaw => _yaw + 0.08 * math.sin(time * 0.4);
  double get pitch => _pitch;
  double get breath => math.sin(time * 1.9);

  /// How hard it is swimming, from 0 to 1.
  double get effort => speed / _topSpeed;

  double get _roarTime => time - _roarStart;

  /// Rears back before the roar, then lunges forwards: -1 to 1.
  double get lunge {
    final t = _roarTime;
    if (t < 0 || t > _roarSeconds) return 0;
    if (t < 0.4) return -math.sin(t / 0.4 * math.pi / 2);
    if (t < 0.6) return -1 + 2 * _smooth((t - 0.4) / 0.2);
    return 1 - _smooth((t - 0.6) / (_roarSeconds - 0.6));
  }

  /// Strength of the roar itself, from 0 to 1.
  double get roarPower {
    final t = _roarTime;
    if (t < 0.4 || t > _roarSeconds) return 0;
    return _smooth((t - 0.4) / 0.15) *
        (1 - _smooth((t - _roarSeconds + 0.5) / 0.5));
  }

  Offset get shake => Offset(
    math.sin(time * 71) * 7 * roarPower,
    math.sin(time * 83 + 1) * 7 * roarPower,
  );

  /// 1 when the eyes are open, near 0 in the middle of a blink.
  double get eyeOpenness {
    final t = (time - _blinkStart) / 0.2;
    final lid = t < 0 || t > 1 ? 0.0 : math.sin(t * math.pi);
    return math.max(0.04, 1 - lid);
  }

  /// Where the pupils point: straight at the viewer, with quick glances away.
  V3 get gaze {
    final side = toViewer.cross(const V3(0, 1, 0)).unit;
    return (toViewer + side * _glanceX + V3(0, _glanceY, 0)).unit;
  }

  /// Direction towards the camera. The inverse of the mesh's view rotation.
  V3 get toViewer => V3(
    -math.sin(yaw) * math.cos(pitch),
    math.sin(pitch),
    math.cos(yaw) * math.cos(pitch),
  );

  static double _smooth(double x) {
    final t = x.clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  void orbit(Offset delta) {
    _yaw += delta.dx * 0.008;
    _pitch = (_pitch + delta.dy * 0.006).clamp(-0.8, 0.9);
  }

  void roar() {
    if (_roarTime > _roarSeconds) _roarStart = time;
  }

  void _strike() {
    flash = 1;
    boltSeed = _random.nextInt(1 << 30);
  }

  void step(double dt) {
    if (dt <= 0) return;
    final before = _roarTime;
    time += dt;
    flash *= math.exp(-4.5 * dt);
    if (before < 0.4 && _roarTime >= 0.4) _strike();

    if (time > _nextBlink) {
      _blinkStart = time;
      // Sometimes a double blink.
      _nextBlink =
          time +
          (_random.nextDouble() < 0.25 ? 0.3 : 2 + 3 * _random.nextDouble());
    }
    if (time > _nextGlance) {
      final away = _random.nextDouble() < 0.4;
      _glanceX = away ? (_random.nextDouble() - 0.5) * 1.3 : 0;
      _glanceY = away ? (_random.nextDouble() - 0.5) * 0.5 : 0;
      _nextGlance = time + (away ? 0.5 : 1.2) + _random.nextDouble();
    }

    _travel(dt);

    final wanted = 0.1 + 0.28 * attention + 0.07 * breath + roarPower;
    jaw += (wanted.clamp(0.0, 1.0) - jaw) * (1 - math.exp(-14 * dt));

    final previous = headBase;
    _updateSpine(dt);
    final velocity = (headBase - previous) * (1 / dt);
    headVelocity = V3.lerp(headVelocity, velocity, 1 - math.exp(-5 * dt));
    _updateWhiskers(dt);
    _motes.update(this, dt);
    notifyListeners();
  }

  @override
  void dispose() {
    _motes.sprite.dispose();
    super.dispose();
  }

  void _travel(double dt) {
    if (_hovering && time > _hoverUntil && _roarTime > _roarSeconds) {
      _hovering = false;
      _progress += 0.5; // Past the stop, so that it counts as the next one.
    }
    final ahead = (_route.stop - _progress) % _route.total;
    if (!_hovering) {
      // Brake in time to stop exactly at the target.
      final limit = math.sqrt(2 * 75 * ahead) + 4;
      speed = math.min(limit, math.min(_topSpeed, speed + 110 * dt));
      if (speed * dt >= ahead) {
        _progress = _route.stop;
        speed = 0;
        _hovering = true;
        _hoverUntil = time + _hoverSeconds;
      } else {
        _progress = (_progress + speed * dt) % _route.total;
      }
    }
    // Turns to the viewer while still gliding in.
    final near = !_hovering && ahead < 260 ? 1.0 : 0.0;
    final wanted = _hovering ? 1.0 : near;
    attention += (wanted - attention) * (1 - math.exp(-1.7 * dt));
  }

  void _updateSpine(double dt) {
    final spacing = _length / (_joints - 1);
    final a = attention;
    final sway = V3(
      15 * math.sin(time * 0.7),
      10 * math.sin(time * 1.05) + 5 * breath,
      9 * math.sin(time * 0.83),
    );
    final lean = toViewer * (lunge * 48) + V3(0, -lunge * 14, 0);
    final reach = sway * a + lean;

    final points = <V3>[];
    final jointBacks = <V3>[];
    for (var i = 0; i < _joints; i++) {
      final distance = i * spacing;
      final (p, back) = _route.sample(_progress - distance);
      final (next, _) = _route.sample(_progress - distance + 8);
      final side = (next - p).unit.cross(back);
      // A wave running from head to tail pushes it through the air.
      final wave = distance * 0.0125 - time * (1.7 + 1.5 * effort);
      final loose = 1 - 0.85 * _smooth(1 - distance / 300);
      points.add(
        p +
            back * (13 * loose * math.sin(wave)) +
            side * (9 * loose * math.sin(wave * 0.8 + 1.3)) +
            reach * _smooth(1 - distance / 620),
      );
      // Near the head, the neck turns the same way up as the head.
      final near = _smooth(1 - distance / 260);
      jointBacks.add(V3.lerp(back, _headUp, near).unit);
    }
    headBase = points.first;
    _neckDirection = (points[0] - points[2]).unit;

    if (dt > 0) {
      // Watch the viewer, unless that would twist the neck too far.
      final viewer = toViewer;
      final able = _smooth((_neckDirection.dot(viewer) + 0.55) / 0.6);
      final nod = V3(
        0.14 * math.sin(time * 0.62),
        -0.3 + 0.06 * math.sin(time * 1.05) + 0.2 * lunge,
        0,
      );
      final wanted = V3
          .lerp(
            _neckDirection,
            viewer + nod + viewer.cross(const V3(0, 1, 0)) * 0.08,
            able * (0.1 + 0.88 * a),
          )
          .unit;
      final follow = 1 - math.exp(-(3.5 + 3 * effort) * dt);
      _headForward = V3.lerp(_headForward, wanted, follow).unit;
      // Upright when facing the viewer, and banking with the body in flight.
      final bank = V3.lerp(
        _route.sample(_progress).$2 + const V3(0, 0.7, 0),
        const V3(0, 1, 0),
        a,
      );
      _headUp = V3.lerp(_headUp, bank.unit, follow * 0.7).unit;
    }
    // The end of the neck lines up with the head.
    points[1] = V3.lerp(points[1], headBase - headForward * spacing, 0.65);

    spine = smoothRings([
      for (var i = _joints - 1; i >= 0; i--)
        Ring(points[i], _radius(1 - i / (_joints - 1), i)),
    ], _rings);
    backs = List.generate(_rings, (i) {
      final f = (1 - i / (_rings - 1)) * (_joints - 1);
      final k = math.min(f.floor(), _joints - 2);
      return V3.lerp(jointBacks[k], jointBacks[k + 1], f - k).unit;
    });
  }

  double _radius(double s, int joint) {
    const at = [0.0, 0.2, 0.5, 0.8, 1.0];
    const radius = [2.0, 17.0, 30.0, 35.0, 31.0];
    var i = 3;
    while (i > 0 && s < at[i]) {
      i--;
    }
    final t = ((s - at[i]) / (at[i + 1] - at[i])).clamp(0.0, 1.0);
    // The chest fills with air, and more of it just before a roar.
    final chest = math.exp(-math.pow((joint - 8) / 4, 2));
    final air = 0.06 * breath + 0.2 * math.max(0.0, -lunge);
    return (radius[i] + (radius[i + 1] - radius[i]) * t) * (1 + chest * air);
  }

  V3 _whiskerRoot(int i) => head(60, -1, i == 0 ? 13 : -13);

  /// Verlet chains: they keep their momentum, so they trail and whip.
  void _updateWhiskers(double dt) {
    final keep = math.exp(-2.6 * dt);
    for (var i = 0; i < 2; i++) {
      final chain = whiskers[i];
      final old = _whiskersBefore[i];
      final outward = headSide * (i == 0 ? 1.0 : -1.0);
      for (var k = 1; k < chain.length; k++) {
        final flutter = math.sin(time * 3.1 - k * 0.6 + i * 2);
        final force =
            outward * (560.0 - k * 22) -
            headForward * (20 + 110 * roarPower) +
            V3(0, (k < 5 ? -260 : 190) + 120 * flutter, 0);
        final current = chain[k];
        chain[k] += (current - old[k]) * keep + force * (dt * dt);
        old[k] = current;
      }
      chain[0] = _whiskerRoot(i);
      old[0] = chain[0];
      for (var k = 1; k < chain.length; k++) {
        // Each link leans towards a resting shape: out and down, then up in a
        // wide arc, then out again. The arc keeps rolling slowly.
        final arc = -math.cos(
          (k - 1) * 0.52 - 0.5 + 0.35 * math.sin(time * 1.3),
        );
        final rest = (outward + headUp * (1.25 * arc)).unit;
        final link = V3.lerp((chain[k] - chain[k - 1]).unit, rest, 0.16).unit;
        chain[k] = chain[k - 1] + link * _whiskerLink;
      }
    }
  }

  V3 get headForward {
    final tremble = 0.035 * roarPower;
    return (_headForward +
            V3(tremble * math.sin(time * 61), tremble * math.sin(time * 53), 0))
        .unit;
  }

  V3 get headSide => headForward.cross(_headUp).unit;
  V3 get headUp => headSide.cross(headForward);

  /// A point relative to the head: forwards, up and to the side.
  V3 head(double forward, double up, double side) =>
      headBase +
      headForward * (forward * _headScale) +
      headUp * (up * _headScale) +
      headSide * (side * _headScale);
}

/// Soft round particles: drifting debris and the dragon's breath.
class _Motes {
  static const _capacity = 260;
  static const _spriteSize = 32.0;

  final _random = math.Random(9);
  final _position = List.filled(_capacity, V3.zero);
  final _velocity = List.filled(_capacity, V3.zero);
  final _age = List.filled(_capacity, 1.0);
  final _life = List.filled(_capacity, 1.0);
  final _isBreath = List.filled(_capacity, false);
  final _transforms = Float32List(_capacity * 4);
  final _rects = Float32List(_capacity * 4);
  final _colors = Int32List(_capacity);
  final _paint = Paint()..filterQuality = FilterQuality.low;
  final ui.Image sprite = _softDot();
  int _next = 0;
  double _embers = 0;
  double _breath = 0;

  static ui.Image _softDot() {
    const c = Offset(_spriteSize / 2, _spriteSize / 2);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawCircle(
      c,
      _spriteSize / 2,
      Paint()
        ..shader = ui.Gradient.radial(c, _spriteSize / 2, const [
          Color(0xFFFFFFFF),
          Color(0x00FFFFFF),
        ]),
    );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(32, 32);
    picture.dispose();
    return image;
  }

  double _noise() => _random.nextDouble() * 2 - 1;

  void _add(V3 position, V3 velocity, double life, {required bool breath}) {
    _position[_next] = position;
    _velocity[_next] = velocity;
    _age[_next] = 0;
    _life[_next] = life;
    _isBreath[_next] = breath;
    _next = (_next + 1) % _capacity;
  }

  void update(EternalDragon d, double dt) {
    for (_embers += dt * 16; _embers >= 1; _embers--) {
      _add(
        V3(_noise() * 260, -380, _noise() * 200),
        V3(_noise() * 14, 90 + 90 * _random.nextDouble(), 0),
        4 + 2 * _random.nextDouble(),
        breath: false,
      );
    }
    // Breathes out through the nostrils, or through the mouth in a roar.
    final out = math.max(0.0, -math.cos(d.time * 1.9)) * 26 + d.roarPower * 110;
    for (_breath += dt * out; _breath >= 1; _breath--) {
      final roaring = d.roarPower > 0.1;
      final side = _random.nextBool() ? 1.0 : -1.0;
      _add(
        roaring ? d.head(70, -12, _noise() * 6) : d.head(93, 8, 8 * side),
        d.headForward * (roaring ? 420 : 75) +
            d.headSide * (roaring ? _noise() * 80 : side * 30) +
            V3(0, _noise() * (roaring ? 70 : 10), 0),
        roaring ? 0.7 : 1.1,
        breath: true,
      );
    }
    for (var i = 0; i < _capacity; i++) {
      if (_age[i] >= _life[i]) continue;
      _age[i] += dt;
      _position[i] += _velocity[i] * dt;
    }
  }

  void paint(Canvas canvas, Mesh3D mesh) {
    var n = 0;
    for (var i = 0; i < _capacity; i++) {
      final t = _age[i] / _life[i];
      if (t >= 1) continue;
      final (p, k) = mesh.project(_position[i]);
      final breath = _isBreath[i];
      final scale = (breath ? 14 + 60 * t : 5.5) * k / _spriteSize;
      _transforms[n * 4] = scale;
      _transforms[n * 4 + 2] = p.dx - scale * _spriteSize / 2;
      _transforms[n * 4 + 3] = p.dy - scale * _spriteSize / 2;
      _rects[n * 4 + 2] = _spriteSize;
      _rects[n * 4 + 3] = _spriteSize;
      final fade = math.min(1, t * 8) * (1 - t);
      _colors[n] = (breath ? Colors.white : const Color(0xFF2E6B3A))
          .withValues(alpha: fade * (breath ? 0.35 : 0.8))
          .toARGB32();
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

class EternalDragonPainter extends CustomPainter {
  EternalDragonPainter(this.dragon) : super(repaint: dragon);

  final EternalDragon dragon;
  final _mesh = Mesh3D();
  final _atlas = _paintAtlas();
  late final _meshPaint = Paint()
    ..shader = ImageShader(
      _atlas,
      TileMode.repeated,
      TileMode.clamp,
      Matrix4.identity().storage,
      filterQuality: FilterQuality.medium,
    );

  /// Triangles drawn in the last frame, after skipping hidden ones.
  int get triangleCount => _mesh.triangleCount;

  // Kept as images, since redrawing this many blurs every frame is expensive.
  ui.Image? _sky;
  ui.Image? _clouds;
  Size _size = Size.zero;

  void dispose() {
    _sky?.dispose();
    _clouds?.dispose();
    _meshPaint.shader?.dispose();
    _atlas.dispose();
  }

  static const _white = V3(1, 1, 1);
  static const _green = V3(0.27, 0.68, 0.3);
  static const _lightGreen = V3(0.62, 0.86, 0.46);
  static const _finGreen = V3(0.1, 0.4, 0.27);
  static const _cream = V3(1.0, 0.92, 0.68);
  static const _antlerBrown = V3(0.74, 0.5, 0.2);
  static const _mouthRed = V3(0.5, 0.08, 0.12);
  static const _ivory = V3(1, 0.98, 0.9);

  // The atlas repeats sideways. Its top 512 pixels wrap around the body,
  // starting and ending under the belly. Below are white and green scales.
  static const _bodySkin = Rect.fromLTWH(0, 1, 1024, 510);
  static const _plain = Rect.fromLTWH(0, 560, 100, 40);
  static const _greenSkin = Rect.fromLTWH(0, 680, 250, 300);
  static const _inkSpot = Offset(50, 580);

  /// Flat colors with thin lines, like a painted animation cel.
  static ui.Image _paintAtlas() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    Paint fill(int color) => Paint()..color = Color(color);
    void band(double top, double bottom, int color) =>
        canvas.drawRect(Rect.fromLTRB(0, top, 1024, bottom), fill(color));

    void scales(double top, double bottom) {
      band(top, bottom, 0xFF45AD4D);
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(0, top, 1024, bottom));
      final line = Paint()
        ..color = const Color(0xFF2C8440)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      var row = 0;
      for (var y = top; y < bottom + 10; y += 9, row++) {
        for (var x = -16.0; x < 1040; x += 16) {
          canvas.drawArc(
            Rect.fromCenter(
              center: Offset(x + (row.isEven ? 0 : 8), y),
              width: 14,
              height: 15,
            ),
            math.pi * 0.55,
            math.pi * 0.9,
            false,
            line,
          );
        }
      }
      canvas.restore();
    }

    band(0, 1024, 0xFFFFFFFF);
    scales(640, 1024);
    scales(0, 512);
    // Both halves mirror each other around the back, at 256.
    for (final mirrored in const [false, true]) {
      void strip(double from, double to, int color) =>
          mirrored ? band(512 - to, 512 - from, color) : band(from, to, color);
      strip(0, 92, 0xFFFFEDB4);
      strip(92, 104, 0xFFD23A2A);
      strip(104, 108, 0xFF1B5A33);
      strip(160, 186, 0xFFB5DF8C);
      strip(226, 256, 0xFF2F8F4A);
      final plate = Paint()
        ..color = const Color(0xFFB98F4E)
        ..strokeWidth = 3;
      for (var x = 32.0; x < 1024; x += 64) {
        final from = mirrored ? 512.0 : 0.0;
        final to = mirrored ? 420.0 : 92.0;
        canvas.drawLine(Offset(x, from), Offset(x - 8, to), plate);
      }
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(1024, 1024);
    picture.dispose();
    return image;
  }

  static V3 _untinted(double s, double up) => _white;
  static V3 _hair(double s, double up) =>
      V3.lerp(_finGreen, _green, 0.35 * (1 - s));

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (_size != size) _recordScenery(size);
    final t = dragon.time;
    void scenery(ui.Image image, Offset drift, double zoom) {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Rect.fromCenter(
          center: size.center(drift),
          width: size.width * zoom,
          height: size.height * zoom,
        ),
        Paint()..filterQuality = FilterQuality.low,
      );
    }

    canvas.save();
    canvas.translate(dragon.shake.dx, dragon.shake.dy);
    scenery(_sky!, Offset.zero, 1.06);
    scenery(_clouds!, Offset(size.width * 0.1 * math.sin(t * 0.13), 0), 1.3);
    _paintLightning(canvas, size);

    _mesh
      ..begin(
        center: Offset(size.width * 0.5, size.height * 0.49),
        // Pulls back in flight, so that wide turns stay in view.
        scale: math.min(
          size.width / (720 - 120 * dragon.attention),
          size.height / 860,
        ),
        yaw: dragon.yaw,
        pitch: dragon.pitch,
      )
      ..toon = true
      ..flash = dragon.flash * 0.3;
    final body = dragon.spine;
    _addBody(body);
    _addArms(body, 0.56);
    _addArms(body, 0.765);
    _addHead();
    _paintAura(canvas, body);
    _mesh.draw(canvas, _meshPaint);
    _paintEyeGlow(canvas);
    dragon._motes.paint(canvas, _mesh);

    _paintBalls(canvas, size);
    canvas.restore();
  }

  void _leaf(
    List<V3> points,
    double width, {
    double flat = 0.4,
    V3 up = const V3(0, 1, 0),
    Tint tint = _hair,
    double ink = 0,
  }) {
    final last = points.length - 1;
    _mesh.tube(
      smoothRings([
        for (final (i, p) in points.indexed)
          Ring(
            p,
            width * (1 - i / last) + 0.2,
            width * flat * (1 - i / last) + 0.2,
          ),
      ], 6),
      tint: tint,
      texture: _plain,
      up: up,
      segments: 6,
      outline: ink,
      inkTexture: _inkSpot,
    );
  }

  /// A white glow around the whole silhouette, behind the dragon.
  void _paintAura(Canvas canvas, List<Ring> body) {
    final paint = Paint()
      ..color = const Color(0xE6F4FFF0)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    const pieces = 10;
    final step = (body.length - 1) ~/ pieces;
    for (var piece = 0; piece < pieces; piece++) {
      final from = piece * step;
      final to = piece == pieces - 1 ? body.length - 1 : from + step;
      final path = Path();
      var widest = 0.0;
      for (var i = from; i <= to; i++) {
        final (p, k) = _mesh.project(body[i].center);
        i == from ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
        widest = math.max(widest, body[i].width * k);
      }
      canvas.drawPath(path, paint..strokeWidth = widest * 2 + 15);
    }
    final (head, k) = _mesh.project(dragon.head(0, 4, 0));
    canvas.drawCircle(
      head,
      82 * k,
      Paint()
        ..color = paint.color
        ..maskFilter = paint.maskFilter,
    );
  }

  void _addBody(List<Ring> body) {
    _mesh.tube(
      body,
      tint: _untinted,
      texture: Rect.fromLTWH(0, _bodySkin.top, 1024 * 4, _bodySkin.height),
      ups: dragon.backs,
      segments: 24,
      outline: 2.4,
      inkTexture: _inkSpot,
    );

    // Short jagged fins, swept back along the whole spine.
    for (var i = 5; i < body.length - 5; i += 2) {
      final (forward, up, side) = _frame(body, i);
      final ring = body[i];
      final size = 7 + ring.height * 0.5 * (i % 4 == 1 ? 1.15 : 0.85);
      final flutter =
          side * (size * 0.25 * math.sin(dragon.time * 5 + i * 0.33));
      final sweep = 1.1 + 0.4 * dragon.effort;
      final foot = ring.center + up * (ring.height * 0.88);
      _leaf(
        [
          foot + forward * 4,
          foot + up * (size * 0.6) - forward * (size * 0.4) + flutter * 0.4,
          foot + up * (size * 0.95) - forward * (size * sweep) + flutter,
        ],
        size * 0.22,
        up: forward,
        flat: 3.2,
      );
    }

    // Tail tuft.
    final tip = body.first.center;
    final (forward, up, side) = _frame(body, 1);
    for (var i = -2; i <= 2; i++) {
      final spread = up * (i * 9.0) + side * (6.0 - i.abs() * 4);
      _leaf([
        tip + forward * 14,
        tip - forward * 14 + spread,
        tip - forward * (48.0 - i.abs() * 8) + spread * 1.5,
      ], 8);
    }
  }

  (V3, V3, V3) _frame(List<Ring> body, int i) {
    final forward = (body[i + 1].center - body[i - 1].center).unit;
    final side = forward.cross(dragon.backs[i]).unit;
    return (forward, side.cross(forward), side);
  }

  /// A pair of strong arms with four-clawed hands, at [s] along the body.
  void _addArms(List<Ring> body, double s) {
    final index = (s * (body.length - 1)).round();
    final (forward, up, right) = _frame(body, index);
    final ring = body[index];
    final r = ring.width;
    for (final sign in const [1.0, -1.0]) {
      final out = right * sign;
      final beat =
          dragon.time * (1.4 + 1.6 * dragon.effort) + s * 9 + sign * 0.8;
      final sway = 8 * math.sin(beat);
      final stroke = (7 + 14 * dragon.effort) * math.cos(beat);
      // Claws open and close slowly, and spread wide in a roar.
      final curl =
          (0.35 + 0.35 * math.sin(dragon.time * 1.6 + sign + s * 5)) *
          (1 - dragon.roarPower);
      V3 at(double f, double u, double o) =>
          ring.center + forward * f + up * u + out * o;
      final hand = at(42 + stroke, 66 + sway, r + 20);
      _mesh.tube(
        smoothRings([
          Ring(at(-4, 4, r * 0.55), 19),
          Ring(at(-18, 24, r + 8), 17),
          Ring(at(-22 + stroke * 0.4, 50 + sway * 0.5, r + 16), 12),
          Ring(at(12 + stroke * 0.7, 62 + sway, r + 19), 11),
          Ring(hand, 12),
        ], 18),
        tint: _untinted,
        texture: _greenSkin,
        up: out,
        segments: 12,
        outline: 2.2,
        inkTexture: _inkSpot,
      );
      for (var finger = 0; finger < 4; finger++) {
        final spread = (finger - 1.5) * 12;
        final thumb = finger == 0 ? -12.0 : 0.0;
        V3 reach(double f, double o, double k) =>
            hand + forward * (f + thumb) + up * (spread * k) + out * o;
        final knuckle = reach(18, 5, 1);
        final end = reach(34 - 9 * curl, 3 - 15 * curl, 1.5 - 0.4 * curl);
        _mesh.tube(
          smoothRings([Ring(hand, 8), Ring(knuckle, 6.5), Ring(end, 5)], 7),
          tint: (_, _) => _green,
          texture: _plain,
          up: out,
          segments: 8,
          outline: 1.8,
          inkTexture: _inkSpot,
        );
        _leaf(
          [
            end,
            end + forward * (9 - 6 * curl) - out * (3 + 4 * curl),
            end + forward * (14 - 16 * curl) - out * (10 + 2 * curl),
          ],
          4.4,
          flat: 1,
          ink: 1.2,
          tint: (_, _) => const V3(0.62, 0.3, 0.32),
        );
      }
    }
  }

  void _addHead() {
    final d = dragon;
    final up = d.headUp;
    const k = EternalDragon._headScale;
    Ring at(double x, double y, double w, double h) =>
        Ring(d.head(x, y, 0), w * k, h * k);
    void part(
      List<Ring> rings,
      int count,
      Tint tint, {
      Rect texture = _plain,
      V3? roll,
      int segments = 12,
      double outline = 2,
      double bias = 0,
    }) => _mesh.tube(
      smoothRings(rings, count),
      tint: tint,
      texture: texture,
      up: roll ?? up,
      segments: segments,
      outline: outline,
      inkTexture: _inkSpot,
      bias: bias,
    );

    part(
      [
        at(-20, -1, 17, 16),
        at(-4, 5, 22, 18),
        at(10, 8, 21, 16.5),
        at(24, 5, 16.5, 12),
        at(38, 2, 14, 9.5),
        at(52, 2, 14, 9.5),
        at(62, 3.5, 14.5, 10),
        at(69, 1.5, 11, 8),
        at(73, -0.5, 0.5, 0.5),
      ],
      32,
      (s, n) => n < -0.55 && s < 0.85 ? _mouthRed : _green,
      segments: 22,
    );

    final open = 0.16 + d.jaw * 0.75;
    V3 jaw(double x, double y, double z) => d.head(
      2 + x * math.cos(open) + y * math.sin(open),
      -9 - x * math.sin(open) + y * math.cos(open),
      z,
    );
    part(
      [
        Ring(jaw(-12, 0, 0), 15 * k, 8 * k),
        Ring(jaw(10, -2, 0), 16 * k, 7 * k),
        Ring(jaw(30, -1, 0), 13 * k, 5.5 * k),
        Ring(jaw(48, 0, 0), 12 * k, 5 * k),
        Ring(jaw(60, 1, 0), 0.5, 0.5),
      ],
      22,
      (s, n) => n > 0.5 ? _mouthRed : _cream,
      segments: 18,
    );
    part(
      [
        Ring(jaw(4, 5, 0), 9 * k, 3 * k),
        Ring(jaw(26, 6.5, 0), 8 * k, 2.6 * k),
        Ring(jaw(42, 8 + 2 * d.jaw, 0), 5.5 * k, 2 * k),
        Ring(jaw(50, 10 + 4 * d.jaw, 0), 0.5, 0.5),
      ],
      12,
      (_, _) => const V3(0.93, 0.42, 0.55),
      outline: 1.4,
      bias: 3,
    );

    final drag = d.headVelocity * -0.11 - d.headForward * (30 * d.roarPower);
    for (final side in const [1.0, -1.0]) {
      V3 p(double x, double y, double z) => d.head(x, y, z * side);
      void horn(List<(V3, double)> points) => part(
        [for (final (c, r) in points) Ring(c, r * k)],
        14,
        (s, _) => V3.lerp(_antlerBrown, _cream, s * 0.25),
        roll: d.headForward,
        segments: 10,
      );

      // Stout antlers that fork near the top.
      horn([
        (p(0, 19, 8), 5.6),
        (p(-4, 42, 13), 5),
        (p(-7, 64, 18), 4.6),
        (p(-6, 86, 13), 1.2),
      ]);
      horn([(p(-7, 60, 17), 4), (p(-5, 75, 28), 3.5), (p(-5, 93, 31), 1)]);
      horn([(p(-3, 36, 12), 3.2), (p(4, 46, 21), 2.6), (p(6, 56, 24), 0.8)]);

      // Heavy brows that slant down to the nose.
      part(
        [
          Ring(p(39, 10.5, 2.5), 2.4 * k),
          Ring(p(33, 15.5, 8), 3.6 * k),
          Ring(p(23, 21.5, 16), 4 * k),
          Ring(p(6, 27, 24), 0.4),
        ],
        14,
        (_, _) => _lightGreen,
        outline: 1.8,
        bias: 4,
      );
      // Cheekbone.
      part(
        [
          Ring(p(40, 1, 11), 1.5 * k),
          Ring(p(22, 4, 17), 4.5 * k),
          Ring(p(0, 4, 22), 1 * k),
        ],
        10,
        (_, _) => _green,
        outline: 1.6,
        bias: 2,
      );

      /// An ellipsoid facing forwards, rolled so that it slants like a glare.
      void ball(
        V3 c,
        double r,
        V3 color, {
        double height = 1,
        double slant = 0,
        double outline = 0,
        double bias = 0,
      }) => _mesh.tube(
        [
          for (var i = 0; i <= 8; i++)
            Ring(
              c - d.headForward * (math.cos(i / 8 * math.pi) * r * k),
              math.sin(i / 8 * math.pi) * r * k + 0.1,
              math.sin(i / 8 * math.pi) * r * k * height + 0.1,
            ),
        ],
        tint: (_, _) => color,
        texture: _plain,
        up: up * math.cos(slant) - d.headSide * (side * math.sin(slant)),
        segments: 12,
        outline: outline,
        inkTexture: _inkSpot,
        bias: bias,
      );
      final openness = d.eyeOpenness;
      final eye = p(28, 11.5, 9.8);
      ball(
        eye,
        5.4,
        const V3(0.93, 0.13, 0.09),
        height: 0.58 * openness,
        slant: 0.5,
        outline: 1.6,
        bias: 8,
      );
      ball(
        eye + V3.lerp(d.headForward, d.gaze, 0.6).unit * (4.8 * k),
        1.1,
        const V3(0.2, 0, 0),
        height: openness,
        bias: 13,
      );
      // Nose and nostrils.
      ball(p(62, 10.5, 6.5), 4.2, _green, outline: 1.4, bias: 2);
      ball(p(65.5, 10.5, 7), 1.6, const V3(0.04, 0.15, 0.08), bias: 7);

      // Ears that twitch now and then, and jagged fins behind the cheeks.
      final burst = math.max(0.0, math.sin(d.time * 1.1 + side * 2) - 0.8) * 5;
      final twitch = 9 * burst * math.sin(d.time * 27);
      _leaf(
        [
          p(-2, 14, 19),
          p(-8, 21 + twitch * 0.4, 33),
          p(-16, 27 + twitch, 47) + drag * 0.4,
        ],
        11,
        up: d.headForward,
        ink: 1.6,
        tint: (_, _) => _green,
      );
      for (var i = 0; i < 9; i++) {
        final angle = -1.15 + i * 0.25;
        final c = math.cos(angle);
        final n = math.sin(angle);
        final flutter = 3 * math.sin(d.time * 2.4 + i * 1.1 + side);
        final long = i.isEven ? 1.0 : 0.8;
        _leaf(
          [
            p(-6, n * 14, c * 17),
            p(-16, n * 29 * long + flutter * 0.4, c * 35 * long) + drag * 0.4,
            p(-32, n * 38 * long + flutter, c * 47 * long) + drag,
          ],
          15,
          up: d.headForward,
          ink: 1.5,
        );
      }

      // Long whiskers that trail in the wind.
      part(
        [
          for (final (i, point) in d.whiskers[side > 0 ? 0 : 1].indexed)
            Ring(point, (1.7 - i * 0.115) * k),
        ],
        36,
        (_, _) => _green,
        roll: d.headForward,
        segments: 7,
        outline: 1.2,
      );

      // Teeth along the sides and across the front, with one pair of fangs.
      for (var i = 0; i < 7; i++) {
        final x = i < 5 ? 22.0 + i * 8 : 62.0 + (i - 5) * 4;
        final z = i < 5 ? 12.0 : 9.0 - (i - 5) * 5.5;
        final long = i == 4 ? 11.0 : 6.5;
        _leaf(
          [p(x, -4, z), p(x, -4 - long * 0.5, z), p(x - 1, -4 - long, z - 0.5)],
          3.6,
          flat: 1,
          up: d.headForward,
          ink: 0.9,
          tint: (_, _) => _ivory,
        );
        final lower = i < 5 ? x - 6 : 47.0 + (i - 5) * 4;
        final rise = i == 4 ? 9.0 : 5.5;
        V3 tooth(double lift) => jaw(lower, 3 + lift, (z - 1.5) * side);
        _leaf(
          [tooth(0), tooth(rise * 0.5), tooth(rise)],
          3.2,
          flat: 1,
          up: d.headForward,
          ink: 0.9,
          tint: (_, _) => _ivory,
        );
      }
    }
  }

  /// The eyes light up in a roar.
  void _paintEyeGlow(Canvas canvas) {
    final power = dragon.roarPower;
    if (power <= 0 || dragon.headForward.dot(dragon.toViewer) < 0.3) return;
    for (final side in const [1.0, -1.0]) {
      // The snout hides the far eye.
      if ((dragon.headSide * side).dot(dragon.toViewer) < -0.12) continue;
      final (eye, k) = _mesh.project(dragon.head(30, 11.5, 10 * side));
      final r = 24 * k * power;
      canvas.drawCircle(
        eye,
        r,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(eye, r, const [
            Color(0xAAFF3A18),
            Color(0x00FF3A18),
          ]),
      );
    }
  }

  void _paintLightning(Canvas canvas, Size size) {
    final flash = dragon.flash;
    if (flash < 0.02) return;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFBFD4FF).withValues(alpha: flash * 0.28),
    );
    final random = math.Random(dragon.boltSeed);
    final path = Path();
    void bolt(Offset from, double angle, double length, int depth) {
      var p = from;
      path.moveTo(p.dx, p.dy);
      final steps = 14 - depth * 4;
      for (var i = 0; i < steps; i++) {
        final bend = angle + (random.nextDouble() - 0.5) * 1.5;
        p += Offset.fromDirection(bend, length / steps);
        path.lineTo(p.dx, p.dy);
        if (depth < 2 && random.nextDouble() < 0.2) {
          final turn = random.nextBool() ? 0.6 : -0.6;
          bolt(p, angle + turn, length * 0.35, depth + 1);
          path.moveTo(p.dx, p.dy);
        }
      }
    }

    for (var i = 0; i < 2; i++) {
      bolt(
        Offset(size.width * (0.1 + 0.8 * random.nextDouble()), -10),
        math.pi / 2 + (random.nextDouble() - 0.5) * 0.5,
        size.height * 0.8,
        0,
      );
    }
    Paint stroke(Color color, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = width
      ..color = color.withValues(alpha: color.a * math.min(1, flash * 1.5));
    canvas
      ..drawPath(path, stroke(const Color(0x335E8CFF), 14))
      ..drawPath(path, stroke(const Color(0x887FA8FF), 5))
      ..drawPath(path, stroke(const Color(0xFFFFFFFF), 1.8));
  }

  /// Seven glowing orange balls, marked with one to seven stars.
  void _paintBalls(Canvas canvas, Size size) {
    final r = size.shortestSide * 0.043;
    final pulse = 0.75 + 0.25 * math.sin(dragon.time * 3);
    final centers = [
      for (var i = 0; i < 7; i++)
        Offset(
          size.width * 0.5 +
              math.cos(i / 7 * 2 * math.pi + math.pi / 2) *
                  size.shortestSide *
                  0.33,
          size.height * 0.915 +
              math.sin(i / 7 * 2 * math.pi + math.pi / 2) * r * 2.4,
        ),
    ];
    for (final c in centers) {
      canvas.drawCircle(
        c,
        r * 3,
        Paint()
          ..shader = ui.Gradient.radial(c, r * 3, [
            const Color(0xFFFFFFE0).withValues(alpha: 0.8 * pulse),
            const Color(0x00FFFFE0),
          ]),
      );
    }
    for (final (i, c) in centers.indexed) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = ui.Gradient.radial(
            c - Offset(r * 0.35, r * 0.4),
            r * 1.5,
            const [Color(0xFFFFF0A8), Color(0xFFFFA51F), Color(0xFFC24A00)],
            const [0, 0.45, 1],
          ),
      );
      final stars = Path();
      final count = i + 1;
      for (var n = 0; n < count; n++) {
        final around = n / count * 2 * math.pi - math.pi / 2;
        final at = count == 1 ? c : c + Offset.fromDirection(around, r * 0.46);
        stars.addPolygon([
          for (var k = 0; k < 10; k++)
            at +
                Offset.fromDirection(
                  k * math.pi / 5 - math.pi / 2,
                  (k.isEven ? 0.24 : 0.1) * r * (count == 1 ? 1.7 : 1),
                ),
        ], true);
      }
      canvas.drawPath(stars, Paint()..color = const Color(0xFFCE1B12));
    }
  }

  /// An alien green sky over a pale desert, recorded once per size.
  void _recordScenery(Size size) {
    _size = size;
    ui.Image record(double scale, void Function(Canvas) paint) {
      final recorder = ui.PictureRecorder();
      paint(Canvas(recorder)..scale(scale));
      final picture = recorder.endRecording();
      final image = picture.toImageSync(
        (size.width * scale).ceil(),
        (size.height * scale).ceil(),
      );
      picture.dispose();
      return image;
    }

    _sky?.dispose();
    _clouds?.dispose();
    final random = math.Random(21);
    final w = size.width;
    final h = size.height;
    final horizon = h * 0.82;

    _sky = record(2, (canvas) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(0, horizon),
            const [
              Color(0xFF12907C),
              Color(0xFF35B588),
              Color(0xFF8FDC74),
              Color(0xFFEFF58A),
            ],
            const [0, 0.4, 0.75, 1],
          ),
      );
      // Rock plateaus, the far ones paler.
      for (final (x, width, height, color) in const [
        (0.3, 0.3, 0.05, 0xFFE3DC7C),
        (0.72, 0.36, 0.06, 0xFFE3DC7C),
        (0.04, 0.34, 0.1, 0xFFE0B85A),
        (0.98, 0.36, 0.12, 0xFFE0B85A),
      ]) {
        final left = w * (x - width / 2);
        final top = horizon - h * height;
        final path = Path()..moveTo(left, horizon + 2);
        for (var i = 0; i <= 8; i++) {
          final edge = i == 0 || i == 8 ? 0.5 : 0.0;
          path.lineTo(
            left + w * width * (0.08 + 0.84 * i / 8),
            top + h * height * (edge + 0.16 * random.nextDouble()),
          );
        }
        path
          ..lineTo(left + w * width, horizon + 2)
          ..close();
        canvas.drawPath(path, Paint()..color = Color(color));
        canvas.save();
        canvas.clipPath(path);
        for (var i = 0; i < 7; i++) {
          final crack = left + w * width * (0.15 + 0.7 * random.nextDouble());
          canvas.drawLine(
            Offset(crack, top + h * height * 0.3 * random.nextDouble()),
            Offset(crack + 5 * random.nextDouble(), horizon),
            Paint()
              ..color = const Color(0x44A06A28)
              ..strokeWidth = 1 + 4 * random.nextDouble(),
          );
        }
        canvas.restore();
      }
      canvas.drawRect(
        Rect.fromLTRB(0, horizon, w, h),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, horizon),
            Offset(0, h),
            const [Color(0xFFFBF6B4), Color(0xFFE5CB6C)],
          ),
      );
      for (var i = 0; i < 34; i++) {
        final depth = random.nextDouble();
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(
              w * random.nextDouble(),
              horizon + (h - horizon) * depth,
            ),
            width: 20 + 90 * depth,
            height: 1.5 + 5 * depth,
          ),
          Paint()..color = const Color(0x55C9A24C),
        );
      }
    });
    _clouds = record(0.5, (canvas) {
      for (var i = 0; i < 16; i++) {
        final y = h * (0.04 + 0.6 * random.nextDouble());
        final x = w * random.nextDouble();
        final width = w * (0.3 + 0.5 * random.nextDouble());
        final paint = Paint()
          ..color = i.isEven ? const Color(0x4DD4FFC8) : const Color(0x40087060)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
        for (var k = 0; k < 5; k++) {
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(
                x + width * 0.5 * (random.nextDouble() - 0.5),
                y + 14 * (random.nextDouble() - 0.5),
              ),
              width: width * (0.5 + 0.4 * random.nextDouble()),
              height: 8 + 14 * random.nextDouble(),
            ),
            paint,
          );
        }
      }
    });
  }

  @override
  bool shouldRepaint(EternalDragonPainter oldDelegate) =>
      oldDelegate.dragon != dragon;
}
