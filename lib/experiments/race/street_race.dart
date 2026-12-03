import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../street_bike/bike.dart';
import 'picture.dart';
import 'race.dart';
import 'scene.dart';
import 'track.dart';

/// A game: race the street bike against five AI riders through a city at night.
///
/// Drag to steer, or use the arrow keys. Down brakes, and drifts while steering.
/// Space is for nitro.
class StreetRaceExperiment extends StatefulWidget {
  const StreetRaceExperiment({super.key, this.race});

  /// Starts a new one if null.
  final StreetRace? race;

  @override
  State<StreetRaceExperiment> createState() => _StreetRaceExperimentState();
}

class _StreetRaceExperimentState extends State<StreetRaceExperiment>
    with SingleTickerProviderStateMixin {
  late final _race = widget.race ?? StreetRace(Track());
  final _keys = FocusNode();
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  RaceScene? _scene;
  Object? _error;

  /// Pixels of the 3D image for each logical one. Falls if the device is slow.
  double _sharpness = 2;
  bool _sharpnessSettled = false;
  int _frames = 0;
  double _spent = 0;

  /// Seconds a frame took before it last fell.
  double? _slowPace;

  // What the fingers do.
  int? _finger;
  double _from = 0;
  double _wheel = 0;
  bool _brake = false;
  bool _nitro = false;
  double _steer = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      final gap = (elapsed - _lastTick).inMicroseconds / 1e6;
      final dt = math.min(gap, 1 / 20);
      _lastTick = elapsed;
      final scene = _scene;
      if (scene == null) return;
      _watchPace(gap);
      _control(dt);
      scene.step(dt);
      _race.step(dt);
    })..start();
    _load();
  }

  Future<void> _load() async {
    try {
      final models = await RaceModels.load(_race.track);
      if (mounted) setState(() => _scene = RaceScene(models, _race));
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  void _watchPace(double gap) {
    if (_sharpnessSettled) return;
    _frames++;
    _spent += math.min(gap, 0.06);
    if (_frames < 60) return;
    final pace = _spent / _frames;
    _frames = 0;
    _spent = 0;
    if (pace < 1 / 48) return;
    if (_slowPace case final before? when pace > before * 0.93) {
      // Fewer pixels do not help: something else holds it back, such as a
      // browser that saves energy.
      _sharpnessSettled = true;
      setState(() => _sharpness = 2);
      return;
    }
    _slowPace = pace;
    setState(() => _sharpness = math.max(1, _sharpness * 0.72));
    _sharpnessSettled = _sharpness <= 1;
  }

  void _control(double dt) {
    final player = _race.player;
    if (player.finished != null) return;
    final pressed = _keys.hasFocus
        ? HardwareKeyboard.instance.logicalKeysPressed
        : const <LogicalKeyboardKey>{};
    bool any(List<LogicalKeyboardKey> keys) => keys.any(pressed.contains);
    final side =
        (any([LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.keyD])
            ? 1
            : 0) -
        (any([LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.keyA]) ? 1 : 0);
    final goal = (_wheel + side).clamp(-1.0, 1.0);
    _steer += (goal - _steer) * (1 - math.exp(-12 * dt));
    player
      ..steer = _steer
      ..brake =
          _brake || any([LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.keyS])
      ..boost =
          _nitro || any([LogicalKeyboardKey.space, LogicalKeyboardKey.arrowUp]);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _race.dispose();
    _keys.dispose();
    super.dispose();
  }

  static final _used = {
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.keyA,
    LogicalKeyboardKey.keyD,
    LogicalKeyboardKey.keyS,
  };

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final enter = event.logicalKey == LogicalKeyboardKey.enter;
    if (event is KeyDownEvent &&
        (enter || event.logicalKey == LogicalKeyboardKey.space)) {
      _start();
    }
    return enter || _used.contains(event.logicalKey)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  /// When the race ended, so that a held button does not skip the results.
  bool get _mayRestart =>
      _race.phase == RacePhase.finished &&
      _race.clock > (_race.player.finished ?? 0) + 1.5;

  void _start() {
    _keys.requestFocus();
    if (_mayRestart) _race.reset();
    if (_race.phase != RacePhase.ready) return;
    _brake = _nitro = false;
    _race.start();
  }

  void _release(PointerEvent event) {
    if (event.pointer != _finger) return;
    _finger = null;
    _wheel = 0;
  }

  @override
  Widget build(BuildContext context) {
    final scene = _scene;
    if (scene == null) return BikePlaceholder(error: _error);
    return Focus(
      focusNode: _keys,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // A finger anywhere is a steering wheel.
          Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (event) {
              if (_finger != null) return;
              _finger = event.pointer;
              _from = event.localPosition.dx;
            },
            onPointerMove: (event) {
              if (event.pointer != _finger) return;
              const most = 64.0;
              final x = event.localPosition.dx;
              // The middle follows, so that turning back works at once.
              _from = _from.clamp(x - most, x + most);
              _wheel = (x - _from) / most;
            },
            onPointerUp: _release,
            onPointerCancel: _release,
            child: GestureDetector(
              onTap: _start,
              child: CustomPaint(
                size: Size.infinite,
                painter: _RacePainter(
                  scene,
                  math.min(_sharpness, MediaQuery.devicePixelRatioOf(context)),
                ),
              ),
            ),
          ),
          SafeArea(
            minimum: const EdgeInsets.all(14),
            child: ListenableBuilder(
              listenable: _race,
              builder: (context, _) => switch (_race.phase) {
                RacePhase.ready => const _Welcome(),
                RacePhase.finished => _Results(_race),
                _ => _Dashboard(
                  _race,
                  onBrake: (on) => _brake = on,
                  onNitro: (on) => _nitro = on,
                ),
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _RacePainter extends CustomPainter {
  _RacePainter(this.scene, this.pixelRatio) : super(repaint: scene.race);

  final RaceScene scene;
  final double pixelRatio;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final image = scene.render(
      (size.width * pixelRatio).round(),
      (size.height * pixelRatio).round(),
    );
    if (image != null) paintRace(canvas, size, scene, image);
  }

  @override
  bool shouldRepaint(_RacePainter old) =>
      old.scene != scene || old.pixelRatio != pixelRatio;
}

const _blue = Color(0xFF35C4FF);
const _yellow = Color(0xFFFFD33D);
const _red = Color(0xFFFF2D3D);

TextStyle _style(double size, [Color color = Colors.white]) => TextStyle(
  fontSize: size,
  height: 1.05,
  color: color,
  fontWeight: FontWeight.w900,
  fontStyle: FontStyle.italic,
  fontFeatures: const [FontFeature.tabularFigures()],
  shadows: const [Shadow(blurRadius: 8)],
);

String _time(double seconds) {
  final hundredths = (seconds * 100).round();
  String two(int n) => '$n'.padLeft(2, '0');
  return '${hundredths ~/ 6000}:${two(hundredths ~/ 100 % 60)}'
      '.${two(hundredths % 100)}';
}

/// Dark glass.
class _Plate extends StatelessWidget {
  const _Plate({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Smaller where the screen is too low for it.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
        width: 350,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xCC070A14),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _blue.withValues(alpha: 0.6)),
        ),
        child: child,
      ),
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: _Plate(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              FittedBox(child: Text('STREET RACE', style: _style(40, _yellow))),
              Text('3 laps · 5 rivals', style: _style(16, _blue)),
              for (final line in const [
                'Drag left and right to steer. The throttle is automatic.',
                'Hold BRAKE while you steer to drift, which fills the nitro.',
                'So does riding right behind a rival, or close past a car.',
                'Keyboard: arrows to steer, down to brake, space for nitro.',
              ])
                Text(
                  line,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              Text('Tap to race', style: _style(22)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Results extends StatelessWidget {
  const _Results(this.race);

  final StreetRace race;

  @override
  Widget build(BuildContext context) {
    final player = race.player;
    return IgnorePointer(
      child: Center(
        child: _Plate(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              FittedBox(
                child: Text(
                  race.position == 1 ? 'YOU WIN!' : _place(race.position),
                  style: _style(
                    44,
                    race.position <= 3 ? _yellow : Colors.white,
                  ),
                ),
              ),
              for (final (i, racer) in race.standings.indexed)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  color: racer == player
                      ? _blue.withValues(alpha: 0.25)
                      : Colors.transparent,
                  child: Row(
                    spacing: 10,
                    children: [
                      Text('${i + 1}', style: _style(17)),
                      _Swatch(racer),
                      Expanded(child: Text(racer.name, style: _style(17))),
                      Text(switch (racer.finished) {
                        null => 'racing',
                        final t => _time(t),
                      }, style: _style(15)),
                    ],
                  ),
                ),
              Text(
                'Best lap ${_time(player.bestLap)}',
                style: _style(15, _blue),
              ),
              Text('Tap to race again', style: _style(20)),
            ],
          ),
        ),
      ),
    );
  }
}

String _place(int n) => switch (n) {
  1 => '1ST',
  2 => '2ND',
  3 => '3RD',
  _ => '${n}TH',
};

Color _colorOf(Racer r) => r.color ?? _red;

class _Swatch extends StatelessWidget {
  const _Swatch(this.racer);

  final Racer racer;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        color: _colorOf(racer),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white70),
      ),
    );
  }
}

/// All there is to see and to press during the race.
class _Dashboard extends StatelessWidget {
  const _Dashboard(this.race, {required this.onBrake, required this.onNitro});

  final StreetRace race;
  final ValueChanged<bool> onBrake, onNitro;

  @override
  Widget build(BuildContext context) {
    final p = race.player;
    final since = race.time - race.messageAt;
    final counting = race.phase == RacePhase.countdown;
    final (word, size, color) = counting && race.countdown <= 3
        ? ('${race.countdown.ceil()}', 110.0, _yellow)
        : since < 1.3 && race.message.isNotEmpty
        ? (race.message, 46.0, race.message == 'WRECKED' ? _red : _yellow)
        : p.drifting
        ? ('DRIFT', 30.0, _blue)
        : p.drafting && p.speed > 30
        ? ('SLIPSTREAM', 22.0, _blue)
        : ('', 22.0, _blue);
    // In a wide window the buttons sit in the corners.
    return Stack(
      children: [
        Align(
          alignment: Alignment.topLeft,
          child: Padding(
            // Below the counter of the frames.
            padding: const EdgeInsets.only(top: 56),
            child: IgnorePointer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      text: '${race.position}',
                      style: _style(
                        58,
                        race.position == 1 ? _yellow : Colors.white,
                      ),
                      children: [
                        TextSpan(
                          text: '/${race.racers.length}',
                          style: _style(26),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    'LAP ${math.min(p.lap, StreetRace.laps)}'
                    '/${StreetRace.laps}',
                    style: _style(18),
                  ),
                  Text(_time(race.clock), style: _style(18, _blue)),
                ],
              ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.topRight,
          child: IgnorePointer(
            child: CustomPaint(
              size: const Size(112, 112),
              painter: _Minimap(race),
            ),
          ),
        ),
        if (word.isNotEmpty)
          Align(
            alignment: const Alignment(0, -0.42),
            child: IgnorePointer(
              child: FittedBox(child: Text(word, style: _style(size, color))),
            ),
          ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _Pedal(
                label: 'BRAKE\nDRIFT',
                color: _red,
                pressed: p.brake,
                onChanged: onBrake,
              ),
              Flexible(child: IgnorePointer(child: _Speed(race))),
              _Pedal(
                label: 'NITRO',
                color: _blue,
                pressed: p.boost && p.nitro > 0,
                full: p.nitro,
                onChanged: onNitro,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Speed extends StatelessWidget {
  const _Speed(this.race);

  final StreetRace race;

  @override
  Widget build(BuildContext context) {
    final p = race.player;
    final kmh = p.speed * 3.6;
    final gear = (1 + kmh / 38).floor().clamp(1, 6);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${kmh.round()}', style: _style(52)),
          Text('KM/H   GEAR $gear', style: _style(13, _blue)),
          const SizedBox(height: 6),
          SizedBox(
            width: 140,
            height: 10,
            child: CustomPaint(painter: _Bar(p.nitro)),
          ),
        ],
      ),
    );
  }
}

/// The nitro that is left, in slanted cells.
class _Bar extends CustomPainter {
  _Bar(this.value);

  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    const cells = 12;
    final wide = (size.width - 5) / cells;
    for (var i = 0; i < cells; i++) {
      final x = i * wide;
      canvas.drawPath(
        Path()..addPolygon([
          Offset(x + 5, 0),
          Offset(x + wide + 3, 0),
          Offset(x + wide - 2, size.height),
          Offset(x, size.height),
        ], true),
        Paint()
          ..color = value * cells > i + 0.2 ? _blue : const Color(0x66000000),
      );
    }
  }

  @override
  bool shouldRepaint(_Bar old) => old.value != value;
}

class _Pedal extends StatelessWidget {
  const _Pedal({
    required this.label,
    required this.color,
    required this.pressed,
    required this.onChanged,
    this.full = 1,
  });

  final String label;
  final Color color;
  final bool pressed;
  final double full;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => onChanged(true),
        onPointerUp: (_) => onChanged(false),
        onPointerCancel: (_) => onChanged(false),
        child: Container(
          width: 92,
          height: 92,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: pressed
                ? color.withValues(alpha: 0.75)
                : const Color(0x99070A14),
            border: Border.all(
              color: color.withValues(alpha: full > 0.05 ? 1 : 0.3),
              width: 3,
            ),
          ),
          child: Text(label, textAlign: TextAlign.center, style: _style(16)),
        ),
      ),
    );
  }
}

class _Minimap extends CustomPainter {
  _Minimap(this.race) : super(repaint: race);

  final StreetRace race;

  @override
  void paint(Canvas canvas, Size size) {
    final points = race.track.points;
    var all = Rect.fromLTWH(points.first.at.x, points.first.at.z, 0, 0);
    for (final p in points) {
      all = all.expandToInclude(Rect.fromLTWH(p.at.x, p.at.z, 0, 0));
    }
    final scale = (size.shortestSide - 12) / all.longestSide;
    Offset on(double x, double z) =>
        size.center(Offset.zero) + (Offset(x, z) - all.center) * scale;
    final path = Path()
      ..addPolygon([for (final p in points) on(p.at.x, p.at.z)], true);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    canvas
      ..drawPath(
        path,
        line
          ..strokeWidth = 7
          ..color = const Color(0xAA05070F),
      )
      ..drawPath(
        path,
        line
          ..strokeWidth = 3
          ..color = const Color(0xFFDDE6F5),
      );
    for (final r in race.racers) {
      final at = race.place(r);
      final player = r == race.player;
      canvas
        ..drawCircle(
          on(at.x, at.z),
          player ? 6 : 4.5,
          Paint()..color = Colors.white,
        )
        ..drawCircle(
          on(at.x, at.z),
          player ? 4.5 : 3.5,
          Paint()..color = _colorOf(r),
        );
    }
  }

  @override
  bool shouldRepaint(_Minimap old) => old.race != race;
}
