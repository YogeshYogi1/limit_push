import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../street_bike/bike.dart';
import '../street_bike/camera.dart';
import '../street_bike/effects.dart';
import '../street_bike/solid.dart';
import '../street_bike/stunt.dart';
import '../v3.dart';
import 'ride.dart';
import 'scene.dart';

/// A game: ride the street bike through traffic, and become the robot.
///
/// Drag or use the arrow keys to steer. Hold up, or the button, for a wheelie.
class HighwayExperiment extends StatefulWidget {
  const HighwayExperiment({super.key, this.ride});

  /// Starts a new one if null.
  final HighwayRide? ride;

  @override
  State<HighwayExperiment> createState() => _HighwayExperimentState();
}

class _HighwayExperimentState extends State<HighwayExperiment>
    with SingleTickerProviderStateMixin {
  late final _ride = widget.ride ?? HighwayRide();
  final _keys = FocusNode();
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  Bike? _bike;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      final dt = math.min((elapsed - _lastTick).inMicroseconds / 1e6, 1 / 20);
      _lastTick = elapsed;
      if (_bike == null) return;
      final pressed = HardwareKeyboard.instance.logicalKeysPressed;
      if (_keys.hasFocus) {
        var side = 0;
        if (pressed.contains(LogicalKeyboardKey.arrowLeft)) side--;
        if (pressed.contains(LogicalKeyboardKey.arrowRight)) side++;
        _ride.steerBy(side * 3600 * dt);
      }
      _ride.step(dt);
    })..start();
    _load();
  }

  Future<void> _load() async {
    try {
      final bike = await Bike.load();
      if (mounted) setState(() => _bike = bike);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _ride.dispose();
    _keys.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp) {
      _ride.wheelieHeld = event is! KeyUpEvent;
    } else if (key == LogicalKeyboardKey.space) {
      if (event is KeyDownEvent) {
        _ride.phase == RidePhase.riding ? _ride.transform() : _start();
      }
    } else if (key != LogicalKeyboardKey.arrowLeft &&
        key != LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _start() {
    if (_ride.phase == RidePhase.ready || _ride.phase == RidePhase.over) {
      _ride.start();
      _keys.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bike = _bike;
    if (bike == null) return BikePlaceholder(error: _error);
    return Focus(
      focusNode: _keys,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _start,
            // Across the screen is a bit more than across the road.
            onHorizontalDragUpdate: (d) => _ride.steerBy(
              d.delta.dx *
                  4200 /
                  math.min(MediaQuery.sizeOf(context).width, 600),
            ),
            child: ClipRect(
              child: CustomPaint(
                size: Size.infinite,
                painter: _HighwayPainter(
                  _ride,
                  bike,
                  MediaQuery.devicePixelRatioOf(context),
                ),
              ),
            ),
          ),
          SafeArea(
            minimum: const EdgeInsets.all(16),
            child: ListenableBuilder(
              listenable: _ride,
              builder: (context, _) => switch (_ride.phase) {
                RidePhase.ready => const _Message(
                  title: 'HIGHWAY RUSH',
                  lines: [
                    'Drag left and right to weave through the traffic.',
                    'Pass close for a combo. Hold Wheelie for double points.',
                    'Ride up a ramp to backflip over everything.',
                    'Collect energy, then transform and smash.',
                    'Keyboard: arrows and space.',
                  ],
                  action: 'Tap to ride',
                ),
                RidePhase.over => _Message(
                  title: '${_ride.score.round()}',
                  lines: [
                    if (_ride.score >= _ride.best)
                      'New best!'
                    else
                      'Best ${_ride.best.round()}',
                    '${(_ride.distance / unitsPerMetre / 1000).toStringAsFixed(1)} km',
                  ],
                  action: 'Tap to ride again',
                ),
                _ => _Dashboard(_ride),
              },
            ),
          ),
        ],
      ),
    );
  }
}

const _shadow = [Shadow(blurRadius: 8)];

class _Message extends StatelessWidget {
  const _Message({
    required this.title,
    required this.lines,
    required this.action,
  });

  final String title;
  final List<String> lines;
  final String action;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 380),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xB3100A20),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              FittedBox(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.w900,
                    fontStyle: FontStyle.italic,
                    color: Color(0xFFFFD36B),
                  ),
                ),
              ),
              for (final line in lines)
                Text(
                  line,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white),
                ),
              const SizedBox(height: 4),
              Text(
                action,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF5CE9FF),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The score, the speed and the buttons.
class _Dashboard extends StatelessWidget {
  const _Dashboard(this.ride);

  final HighwayRide ride;

  @override
  Widget build(BuildContext context) {
    final ready = ride.canTransform;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          '${ride.score.round()}',
          style: const TextStyle(
            fontSize: 34,
            fontWeight: FontWeight.w900,
            fontStyle: FontStyle.italic,
            color: Colors.white,
            shadows: _shadow,
          ),
        ),
        Text(
          '${ride.kmh.round()} km/h'
          '${ride.wheelie > 0.5 ? '   x2' : ''}',
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Color(0xFFFFD36B),
            shadows: _shadow,
          ),
        ),
        const Spacer(),
        Row(
          spacing: 12,
          children: [
            Listener(
              onPointerDown: (_) => ride.wheelieHeld = true,
              onPointerUp: (_) => ride.wheelieHeld = false,
              onPointerCancel: (_) => ride.wheelieHeld = false,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 16,
                ),
                decoration: BoxDecoration(
                  color: ride.wheelieHeld
                      ? const Color(0xFFFFD36B)
                      : const Color(0xCC2A2C31),
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Text(
                  'Wheelie',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: ride.wheelieHeld ? Colors.black : Colors.white,
                  ),
                ),
              ),
            ),
            Expanded(
              child: Semantics(
                button: true,
                enabled: ready,
                child: GestureDetector(
                  onTap: ride.transform,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(28),
                        child: LinearProgressIndicator(
                          minHeight: 52,
                          value: ride.isRobot ? ride.robotLeft : ride.energy,
                          backgroundColor: const Color(0xCC2A2C31),
                          color: ready || ride.isRobot
                              ? const Color(0xFFE0202C)
                              : const Color(0xFF1C9FB8),
                        ),
                      ),
                      Text(
                        ride.isRobot
                            ? 'SMASH!'
                            : ready
                            ? 'TRANSFORM'
                            : 'Energy',
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          shadows: _shadow,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _HighwayPainter extends CustomPainter {
  _HighwayPainter(this.ride, this.bike, this.pixelRatio) : super(repaint: ride);

  final HighwayRide ride;
  final Bike bike;
  final double pixelRatio;

  static const _night = 0.08;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final tall = size.height > size.width;
    final fieldOfView = tall ? 0.95 : 0.8;
    final robot = smoothStep(ride.change, 0, 1);
    final up = ride.up;

    // Blows shake the camera.
    var shake = 0.0;
    for (final event in ride.events) {
      if (event.blast) {
        shake = math.max(shake, 1 - (ride.time - event.time) / 0.5);
      }
    }
    final jolt = V3(
      0,
      math.sin(ride.time * 71) * 70 * shake,
      math.sin(ride.time * 57) * 70 * shake,
    );
    final eye = vm.Vector3(
      -3000 - 900 * robot - 0.25 * up,
      1500 + 650 * robot + 0.55 * up + jolt.y,
      ride.z * 0.82 + jolt.z,
    );
    final target = vm.Vector3(
      1700,
      330 + 330 * robot + 0.6 * up + jolt.y,
      ride.z * 0.88 + jolt.z,
    );
    final matrix = viewProjection(eye, target, fieldOfView, size.aspectRatio);
    final scene = HighwayScene(canvas, size, ride, matrix)
      ..sky()
      ..road()
      ..roadside()
      ..traffic(ahead: true);

    final transformation = bike.transformation;
    final motion = ride.motion;
    var poses = transformation.poses(ride.change, ride.time, motion);
    if (ride.isRobot) {
      // It skates on its wheels, and leans into the turns.
      final turn =
          Q.about(const V3(0, 1, 0), motion.heading) *
          Q.about(const V3(1, 0, 0), -motion.lean * 0.6);
      poses = [
        for (final pose in poses)
          Pose(turn * pose.turn, turn.rotate(pose.at) + motion.at, pose.scale),
      ];
    }
    final image = bike.renderer.render(
      width: (size.width * pixelRatio).round(),
      height: (size.height * pixelRatio).round(),
      eye: eye,
      target: target,
      fieldOfView: fieldOfView,
      parts: transformation.uniforms(poses, ride.change, ride.time),
      night: _night,
    );
    // It blinks while nothing can hurt it.
    final ghost =
        ride.phase == RidePhase.riding &&
        ride.isSafe &&
        !ride.isRobot &&
        ride.air == null &&
        ride.time % 0.2 < 0.09;
    if (image != null && !ghost) {
      canvas.drawImageRect(
        image,
        Offset.zero & Size(image.width * 1.0, image.height * 1.0),
        Offset.zero & size,
        Paint(),
      );
    }
    if (!ride.isRobot) {
      StuntEffects(canvas, size, matrix).flame(motion, ride.time);
    }
    scene
      ..traffic(ahead: false)
      ..events()
      ..speedLines();
  }

  @override
  bool shouldRepaint(_HighwayPainter old) =>
      old.bike != bike || old.pixelRatio != pixelRatio;
}
