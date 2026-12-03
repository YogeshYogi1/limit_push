import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../simulation/step.dart';
import '../simulation/step_pigeon.dart';

enum _Simulator { dart, ffi, pigeon }

/// Particles simulated on the CPU and drawn with one [Canvas.drawRawAtlas] call.
///
/// The simulation runs in Dart, in C through FFI, or in Swift/Kotlin through
/// Pigeon. Drag to attract the particles.
class ParticlesExperiment extends StatefulWidget {
  const ParticlesExperiment({super.key});

  @override
  State<ParticlesExperiment> createState() => _ParticlesExperimentState();
}

class _ParticlesExperimentState extends State<ParticlesExperiment>
    with SingleTickerProviderStateMixin {
  static const _counts = [1000, 5000, 10000, 25000, 50000, 100000, 200000];

  final _field = _ParticleField(_counts.last);
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  int _countIndex = 2;

  @override
  void initState() {
    super.initState();
    _field.count = _counts[_countIndex];
    _ticker = createTicker(_onTick)..start();
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    // Clamp so a long stall doesn't fling everything across the screen.
    _field.step(math.min(dt, 1 / 20));
  }

  @override
  void dispose() {
    _ticker.dispose();
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (d) => _field.attractor = d.localPosition,
            onPanUpdate: (d) => _field.attractor = d.localPosition,
            onPanEnd: (_) => _field.attractor = null,
            onPanCancel: () => _field.attractor = null,
            child: LayoutBuilder(
              builder: (context, constraints) {
                _field.resize(constraints.biggest);
                return RepaintBoundary(
                  child: ClipRect(
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _ParticlePainter(_field),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (nativeStepSupported)
                      SegmentedButton<_Simulator>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: _Simulator.dart,
                            label: Text('Dart'),
                          ),
                          ButtonSegment(
                            value: _Simulator.ffi,
                            label: Text('FFI'),
                          ),
                          ButtonSegment(
                            value: _Simulator.pigeon,
                            label: Text('Pigeon'),
                          ),
                        ],
                        selected: {_field.simulator},
                        onSelectionChanged: (selection) =>
                            setState(() => _field.simulator = selection.single),
                      ),
                    ValueListenableBuilder(
                      valueListenable: _field.stepMs,
                      builder: (_, ms, _) =>
                          Text('step ${ms.toStringAsFixed(2)} ms'),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Slider(
                        value: _countIndex.toDouble(),
                        max: _counts.length - 1,
                        divisions: _counts.length - 1,
                        onChanged: (v) => setState(() {
                          _countIndex = v.round();
                          _field.count = _counts[_countIndex];
                        }),
                      ),
                    ),
                    SizedBox(
                      width: 72,
                      child: Text(
                        '${_counts[_countIndex]}',
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ParticleField extends ChangeNotifier {
  _ParticleField(this.capacity)
    : _velocities = Float32List(capacity * 2),
      transforms = Float32List(capacity * 4),
      rects = Float32List(capacity * 4),
      colors = Int32List(capacity),
      sprite = _createSprite() {
    final random = math.Random(42);
    for (var i = 0; i < capacity; i++) {
      final angle = random.nextDouble() * 2 * math.pi;
      final speed = 20 + random.nextDouble() * 120;
      _velocities[i * 2] = math.cos(angle) * speed;
      _velocities[i * 2 + 1] = math.sin(angle) * speed;

      // RSTransform: scaled cos, scaled sin, x, y. Positions start in 0..1 and
      // are scaled up by the first resize().
      transforms[i * 4] = _scale;
      transforms[i * 4 + 2] = random.nextDouble();
      transforms[i * 4 + 3] = random.nextDouble();

      rects[i * 4 + 2] = _spriteSize;
      rects[i * 4 + 3] = _spriteSize;

      colors[i] = HSVColor.fromAHSV(
        1,
        random.nextDouble() * 60,
        0.9,
        1,
      ).toColor().toARGB32();
    }
  }

  static const _spriteSize = 8.0;
  static const _scale = 0.4;
  static const _attraction = 900.0;

  final int capacity;
  final Float32List _velocities;
  final Float32List transforms;
  final Float32List rects;
  final Int32List colors;
  final ui.Image sprite;

  int get count => _count;
  int _count = 0;
  set count(int value) {
    _count = value;
    _resetTiming();
  }

  /// Average wall-clock time of a simulation step, including any copying.
  final ValueNotifier<double> stepMs = ValueNotifier(0);
  final Stopwatch _watch = Stopwatch();
  int _measuredSteps = 0;

  _Simulator get simulator => _simulator;
  _Simulator _simulator = _Simulator.dart;
  set simulator(_Simulator value) {
    _simulator = value;
    _resetTiming();
  }

  Offset? attractor;
  Size _size = const Size(1, 1);

  static ui.Image _createSprite() {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawCircle(
      const Offset(_spriteSize / 2, _spriteSize / 2),
      _spriteSize / 2,
      Paint()..color = Colors.white,
    );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(_spriteSize.toInt(), _spriteSize.toInt());
    picture.dispose();
    return image;
  }

  void resize(Size size) {
    if (size == _size || size.isEmpty) return;
    final sx = size.width / _size.width;
    final sy = size.height / _size.height;
    for (var i = 0; i < capacity; i++) {
      transforms[i * 4 + 2] *= sx;
      transforms[i * 4 + 3] *= sy;
    }
    _size = size;
  }

  void step(double dt) {
    final target = attractor;
    final stepParticles = switch (simulator) {
      _Simulator.dart => stepParticlesDart,
      _Simulator.ffi => stepParticlesNative,
      _Simulator.pigeon => stepParticlesPigeon,
    };
    _watch.start();
    stepParticles(
      transforms,
      _velocities,
      count,
      dt,
      _size.width,
      _size.height,
      target?.dx ?? 0,
      target?.dy ?? 0,
      target == null ? 0 : _attraction,
    );
    _recordStep();
    notifyListeners();
  }

  void _recordStep() {
    _watch.stop();
    if (++_measuredSteps < 30) return;
    final average = _watch.elapsedMicroseconds / _measuredSteps / 1000;
    _resetTiming();
    stepMs.value = average;
  }

  void _resetTiming() {
    _watch
      ..stop()
      ..reset();
    _measuredSteps = 0;
  }

  @override
  void dispose() {
    stepMs.dispose();
    sprite.dispose();
    super.dispose();
  }
}

class _ParticlePainter extends CustomPainter {
  _ParticlePainter(this.field) : super(repaint: field);

  final _ParticleField field;
  final Paint _paint = Paint()..filterQuality = FilterQuality.low;

  @override
  void paint(Canvas canvas, Size size) {
    final n = field.count;
    canvas.drawRawAtlas(
      field.sprite,
      Float32List.sublistView(field.transforms, 0, n * 4),
      Float32List.sublistView(field.rects, 0, n * 4),
      Int32List.sublistView(field.colors, 0, n),
      BlendMode.modulate,
      null,
      _paint,
    );
  }

  @override
  bool shouldRepaint(_ParticlePainter oldDelegate) =>
      oldDelegate.field != field;
}
