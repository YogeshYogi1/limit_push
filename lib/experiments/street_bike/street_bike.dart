import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../mesh3d.dart' show V3;
import 'build.dart';
import 'camera.dart';
import 'detail.dart';
import 'effects.dart';
import 'livery.dart';
import 'renderer.dart';
import 'stunt.dart';
import 'transformation.dart';

/// A detailed street bike that transforms into a robot, drawn with Flutter GPU.
///
/// Drag to turn it. Pinch to zoom. Tap to transform, or drag the slider to look
/// at any moment of the change. The buttons work the lights and start a
/// [Stunt] of the bike.
class StreetBikeExperiment extends StatefulWidget {
  const StreetBikeExperiment({super.key});

  @override
  State<StreetBikeExperiment> createState() => _StreetBikeExperimentState();
}

class _StreetBikeExperimentState extends State<StreetBikeExperiment>
    with SingleTickerProviderStateMixin {
  final _view = BikeView();
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  ModelRenderer? _renderer;
  Transformation? _transformation;
  Object? _error;
  double _zoomAtStart = 1;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
      _lastTick = elapsed;
      _view.step(math.min(dt, 1 / 20));
    })..start();
    _load();
  }

  Future<void> _load() async {
    try {
      final model = await buildBike();
      final livery = await paintLivery();
      final detail = await paintDetail();
      final renderer = await ModelRenderer.create(
        model,
        livery: livery,
        detail: detail,
      );
      livery.dispose();
      detail.dispose();
      if (!mounted) return;
      setState(() {
        _renderer = renderer;
        _transformation = Transformation(model.parts);
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _view.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final renderer = _renderer;
    return Stack(
      fit: StackFit.expand,
      children: [
        _stage(renderer),
        if (renderer != null)
          Align(
            // Beside the bike if there is room.
            alignment: MediaQuery.sizeOf(context).width > 1000
                ? Alignment.bottomRight
                : Alignment.bottomCenter,
            child: SafeArea(
              minimum: const EdgeInsets.all(16),
              child: ListenableBuilder(
                listenable: _view,
                builder: (context, _) => _controls(),
              ),
            ),
          ),
      ],
    );
  }

  Widget _controls() {
    final toRobot = !_view.towardsRobot;
    final busy = _view.stunt != null;
    final night = _view.lights;
    Widget button(
      IconData icon,
      String label,
      VoidCallback? onPressed, {
      bool on = false,
    }) => FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: on ? const Color(0xFFFFD36B) : const Color(0xFF2A2C31),
        foregroundColor: on ? Colors.black : Colors.white,
        disabledBackgroundColor: on
            ? const Color(0xFFFFD36B)
            : Color(night ? 0x22FFFFFF : 0x332A2C31),
        disabledForegroundColor: on
            ? Colors.black
            : Color(night ? 0x66FFFFFF : 0x66000000),
        padding: const EdgeInsets.symmetric(vertical: 6),
      ),
      onPressed: onPressed,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20),
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
    Widget stunt(IconData icon, String label, Stunt stunt) => button(
      icon,
      label,
      _view.isBike ? () => _view.start(stunt) : null,
      on: _view.stunt == stunt,
    );
    final lights = button(
      night ? Icons.lightbulb : Icons.lightbulb_outline,
      switch (_view.headlamp) {
        Headlamp.off => 'Lights',
        Headlamp.low => 'Low',
        Headlamp.high => 'High',
      },
      _view.toggleLights,
      on: night,
    );
    final buttons = _view.change > 0.5
        ? [lights]
        : [
            lights,
            button(
              Icons.warning_amber,
              'Signals',
              _view.toggleSignals,
              on: _view.signals,
            ),
            button(
              Icons.zoom_in,
              'Zoom',
              _view.isBike ? _view.nextCloseUp : null,
              on: _view.closeUp != 0,
            ),
            stunt(Icons.speed, 'Ride', Stunt.ride),
            stunt(Icons.cyclone, 'Drift', Stunt.drift),
            stunt(Icons.trending_up, 'Wheelie', Stunt.wheelie),
            stunt(Icons.flip_camera_android, 'Flip', Stunt.flip),
            stunt(Icons.local_fire_department, 'Rev', Stunt.rev),
          ];
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final row in [
            buttons.take(4),
            if (buttons.length > 4) buttons.skip(4),
          ])
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                spacing: 8,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final child in row)
                    if (buttons.length > 1)
                      Expanded(child: child)
                    else
                      SizedBox(width: 92, child: child),
                ],
              ),
            ),
          Slider(
            value: _view.change,
            activeColor: const Color(0xFFB3131B),
            inactiveColor: Color(night ? 0x55FFFFFF : 0x33000000),
            semanticFormatterCallback: (v) => '${(v * 100).round()}% robot',
            onChanged: busy ? null : _view.scrub,
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFB3131B),
              foregroundColor: Colors.white,
              disabledBackgroundColor: const Color(0x55B3131B),
              disabledForegroundColor: Color(night ? 0x99FFFFFF : 0x66000000),
            ),
            onPressed: busy ? null : _view.transform,
            icon: Icon(toRobot ? Icons.smart_toy : Icons.two_wheeler),
            label: Text(toRobot ? 'Transform' : 'Back to bike'),
          ),
        ],
      ),
    );
  }

  Widget _stage(ModelRenderer? renderer) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: renderer == null ? null : _view.transform,
      onScaleStart: (_) {
        _zoomAtStart = _view.zoom;
        _view.held = true;
      },
      onScaleUpdate: (d) {
        _view.turn(d.focalPointDelta);
        if (d.pointerCount > 1) {
          _view.pinch((_zoomAtStart * d.scale).clamp(0.8, 5));
        }
      },
      onScaleEnd: (d) => _view.release(d.velocity.pixelsPerSecond.dx),
      child: renderer != null
          ? CustomPaint(
              size: Size.infinite,
              painter: StreetBikePainter(
                _view,
                renderer,
                _transformation!,
                MediaQuery.devicePixelRatioOf(context),
              ),
            )
          : ColoredBox(
              color: const Color(0xFFE9EAED),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    _error == null
                        ? 'Building the bike…'
                        : kIsWeb
                        ? 'This needs a browser with WebGL 2.\n\n$_error'
                        : 'This needs Flutter GPU. Stop the app and start it '
                              'again with flutter run.\n\n$_error',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFF55585F)),
                  ),
                ),
              ),
            ),
    );
  }
}

/// The running lamps are always on.
enum Headlamp {
  off,

  /// The wings light up.
  low,

  /// The lower reflector does too.
  high,
}

/// Where the camera is, and how far the bike has changed into a robot.
class BikeView extends ChangeNotifier {
  double yaw = 0.55;
  double pitch = 0.1;
  double zoom = 1;
  bool held = false;

  /// From 0, the bike, to 1, the robot.
  double change = 0;

  /// Where a running change is going.
  bool towardsRobot = false;
  bool _running = false;
  double time = 0;

  /// What is lit, how far the studio has gone dark for it, and how far the high
  /// beam has come up.
  Headlamp headlamp = Headlamp.off;
  double night = 0;
  double highBeam = 0;

  bool get lights => headlamp != Headlamp.off;

  /// What the bike is doing, and for how long.
  Stunt? stunt;
  double stuntTime = 0;

  /// Whether the turn signals blink.
  bool signals = false;

  /// Which of [_closeUps] the camera is at, and the way there.
  int closeUp = 0;
  bool _approaching = false;
  vm.Vector3 focus = _closeUps.first.$1.clone();

  /// What to look at, from which side, and how near.
  static final _closeUps = [
    (vm.Vector3(-25, 350, 0), 0.55, 1.0),
    (vm.Vector3(320, 470, 0), 1.1, 2.8),
    (vm.Vector3(40, 300, 0), 0.25, 2.6),
    (vm.Vector3(-330, 230, 0), -0.45, 2.6),
  ];

  /// Whether it is a bike at rest, ready for the next thing.
  bool get isBike => change == 0 && !_running && stunt == null;

  /// Seconds since a stunt landed. Negative before that.
  double get sinceLanding =>
      stunt?.landing == null ? -1 : stuntTime - stunt!.landing!;

  /// How the bike moves right now.
  BikeMotion get motion => motionBefore(0);

  /// How it moved [age] seconds ago.
  BikeMotion motionBefore(double age) => stunt == null
      ? BikeMotion.idle(time)
      : BikeMotion.during(stunt!, math.max(0, stuntTime - age));
  double _spin = _idleSpin;

  static const _idleSpin = 0.25;

  void turn(Offset delta) {
    yaw -= delta.dx * 0.008 / math.sqrt(zoom);
    pitch = (pitch + delta.dy * 0.005).clamp(0.01, 1.3);
  }

  void release(double velocity) {
    held = false;
    _spin = -velocity * 0.008;
  }

  void toggleLights() =>
      headlamp = Headlamp.values[(headlamp.index + 1) % Headlamp.values.length];

  void toggleSignals() => signals = !signals;

  void start(Stunt next) {
    if (!isBike) return;
    stunt = next;
    stuntTime = 0;
    _goTo(0);
  }

  void nextCloseUp() => _goTo((closeUp + 1) % _closeUps.length);

  void _goTo(int index) {
    closeUp = index;
    _approaching = true;
  }

  void pinch(double value) {
    zoom = value;
    _approaching = false;
  }

  /// Turns the camera towards [goal] the short way round.
  void _swing(double goal, double ease) {
    final turns = ((yaw - goal) / (2 * math.pi)).round();
    yaw += (goal + turns * 2 * math.pi - yaw) * ease;
  }

  void transform() {
    if (stunt != null) return;
    if (closeUp != 0) _goTo(0);
    towardsRobot = !towardsRobot;
    _running = true;
  }

  /// Stops at one moment of the change.
  void scrub(double value) {
    if (stunt != null) return;
    if (closeUp != 0) _goTo(0);
    change = value;
    _running = false;
    towardsRobot = value > 0.5;
    notifyListeners();
  }

  void step(double dt) {
    time += dt;
    night += ((lights ? 1 : 0) - night) * (1 - math.exp(-5 * dt));
    if ((night - (lights ? 1 : 0)).abs() < 0.002) night = lights ? 1 : 0;

    final high = headlamp == Headlamp.high ? 1.0 : 0.0;
    highBeam += (high - highBeam) * (1 - math.exp(-9 * dt));

    // The camera's way to a close-up.
    final (spot, side, near) = _closeUps[closeUp];
    final ease = 1 - math.exp(-3 * dt);
    focus += (spot - focus) * ease;
    if (_approaching) {
      zoom += (near - zoom) * ease;
      if (closeUp != 0 && !held) _swing(side, ease);
      if ((zoom - near).abs() < 0.005) _approaching = false;
    }

    if (stunt case final running?) {
      stuntTime += dt;
      if (stuntTime >= running.seconds) stunt = null;
      // It rides out of the picture sideways, so look from one side.
      if (running == Stunt.ride && !held) {
        _swing(math.cos(yaw) >= 0 ? 0.3 : math.pi + 0.3, ease);
      }
      _spin = 0;
      notifyListeners();
      return;
    }
    if (_running) {
      final step = dt / Transformation.seconds;
      change = (change + (towardsRobot ? step : -step)).clamp(0.0, 1.0);
      _running = change != (towardsRobot ? 1 : 0);
      if (!held) {
        // Come round to the front of the robot, or the side of the bike.
        final goal = towardsRobot ? 1.05 : 0.55;
        _swing(goal, 1 - math.exp(-0.9 * dt));
      }
      _spin = 0;
      notifyListeners();
      return;
    }
    if (!held) {
      // Coasts after a flick, then settles into a slow turn. It stays put
      // while zoomed in, so that details can be looked at.
      final rest = zoom > 1.3 || closeUp != 0 ? 0.0 : _idleSpin;
      _spin += (rest - _spin) * (1 - math.exp(-2.2 * dt));
      yaw += _spin * dt;
    }
    notifyListeners();
  }
}

class StreetBikePainter extends CustomPainter {
  StreetBikePainter(
    this.view,
    this.renderer,
    this.transformation,
    this.pixelRatio,
  ) : super(repaint: view);

  final BikeView view;
  final ModelRenderer renderer;
  final Transformation transformation;
  final double pixelRatio;

  static const _fieldOfView = 0.34;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final bounds = Offset.zero & size;
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, size.height),
          [
            for (final (day, night) in const [
              (Color(0xFFF7F8FA), Color(0xFF0B0D12)),
              (Color(0xFFEDEEF1), Color(0xFF14171E)),
              (Color(0xFFD9DBE0), Color(0xFF22262F)),
            ])
              Color.lerp(day, night, view.night)!,
          ],
          const [0, 0.55, 1],
        ),
    );

    // Far enough away for the model to fit across and up. The bike is long but
    // narrow, so the camera comes closer when it sees the front or the back.
    final t = view.change;
    final grown = Curves.easeInOut.transform(((t - 0.1) / 0.6).clamp(0, 1));
    double between(double bike, double robot) => bike + (robot - bike) * grown;
    final half = math.tan(_fieldOfView / 2);
    // It stays long until the front wheel has folded away.
    final folded = Curves.easeInOut.transform(((t - 0.4) / 0.35).clamp(0, 1));
    final long =
        (620 + 110 * grown * (1 - folded) - 190 * folded) * math.cos(view.yaw);
    final narrow = between(420, 470) * math.sin(view.yaw);
    final across = math.sqrt(long * long + narrow * narrow);
    final drifting = view.stunt == Stunt.drift
        ? smoothStep(view.stuntTime, 0.2, 1.4) *
              (1 - smoothStep(view.stuntTime, 5.8, 7))
        : 0.0;
    // Room for what goes up.
    final leaping = view.stunt == Stunt.flip || view.stunt == Stunt.wheelie
        ? smoothStep(view.stuntTime, 0, 0.8) *
              (1 -
                  smoothStep(
                    view.stuntTime,
                    view.stunt!.seconds - 1,
                    view.stunt!.seconds,
                  ))
        : 0.0;
    final away =
        math.max(
          across / (half * size.width / size.height),
          between(450, 800) / half,
        ) *
        (1 + 0.3 * drifting + 0.35 * leaping) /
        view.zoom;
    final motion = view.motion;
    final target = vm.Vector3(
      between(view.focus.x, 0),
      between(view.focus.y, 560),
      between(view.focus.z, 0),
    );
    // Follows the circle loosely.
    target.x += motion.at.x * (0.45 * drifting + 0.6 * leaping);
    target.z += motion.at.z * 0.6 * (drifting + leaping);
    target.y += 130 * leaping;
    // On a tall screen there is room to stay clear of the buttons.
    if (size.height > size.width * 1.4) target.y -= 0.16 * half * away;
    final eye =
        target +
        vm.Vector3(
              math.sin(view.yaw) * math.cos(view.pitch),
              math.sin(view.pitch),
              math.cos(view.yaw) * math.cos(view.pitch),
            ) *
            away;
    final poses = transformation.poses(t, view.time, motion);
    final image = renderer.render(
      width: (size.width * pixelRatio).round(),
      height: (size.height * pixelRatio).round(),
      eye: eye,
      target: target,
      fieldOfView: _fieldOfView,
      parts: transformation.uniforms(
        poses,
        t,
        view.time,
        lights: view.night,
        highBeam: view.highBeam,
      ),
      night: view.night,
    );
    if (image == null) return;
    final effects = StuntEffects(
      canvas,
      size,
      viewProjection(eye, target, _fieldOfView, size.aspectRatio),
    );
    final lamp = poses[transformation.lamp];
    final beamPower = view.night * (0.7 + 0.6 * view.highBeam);
    final beamInFront =
        lamp.turn
            .rotate(const V3(1, 0, 0))
            .dot(V3(eye.x - target.x, eye.y - target.y, eye.z - target.z)) >
        0;
    effects
      ..skidMarks(view)
      ..pool(lamp, beamPower);
    if (!beamInFront) effects.beam(lamp, beamPower);
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width * 1.0, image.height * 1.0),
      bounds,
      Paint(),
    );
    if (beamInFront) effects.beam(lamp, beamPower);
    effects
      ..smoke(view)
      ..dust(view.sinceLanding, view.night)
      ..sparks(view, transformation, poses);
    if (t == 0) {
      effects.flame(motion, view.time);
      if (view.signals) effects.signals(motion, view.time);
    }
  }

  @override
  bool shouldRepaint(StreetBikePainter old) =>
      old.renderer != renderer ||
      old.transformation != transformation ||
      old.pixelRatio != pixelRatio;
}
