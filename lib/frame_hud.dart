import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Shows FPS plus average UI (build) and raster thread times.
///
/// FPS is only meaningful while something animates continuously, because
/// Flutter does not produce frames when idle.
class FrameHud extends StatefulWidget {
  const FrameHud({super.key});

  @override
  State<FrameHud> createState() => _FrameHudState();
}

class _FrameHudState extends State<FrameHud> {
  static const _window = Duration(milliseconds: 500);

  final List<FrameTiming> _frames = [];
  String _text = 'measuring…';

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    super.dispose();
  }

  void _onTimings(List<FrameTiming> timings) {
    _frames.addAll(timings);
    if (_frames.length < 2) return;

    final elapsed =
        _frames.last.timestampInMicroseconds(FramePhase.vsyncStart) -
        _frames.first.timestampInMicroseconds(FramePhase.vsyncStart);
    if (elapsed < _window.inMicroseconds) return;

    final fps = (_frames.length - 1) * 1e6 / elapsed;
    final ui = _averageMs((f) => f.buildDuration);
    final raster = _averageMs((f) => f.rasterDuration);
    _frames.clear();

    setState(() {
      _text =
          '${fps.toStringAsFixed(0)} fps\n'
          'ui     ${ui.toStringAsFixed(1)} ms\n'
          'raster ${raster.toStringAsFixed(1)} ms';
    });
  }

  double _averageMs(Duration Function(FrameTiming) pick) {
    final total = _frames.fold(0, (sum, f) => sum + pick(f).inMicroseconds);
    return total / _frames.length / 1000;
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.black87,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            _text,
            style: const TextStyle(
              color: Colors.greenAccent,
              fontFamily: 'Menlo',
              fontFamilyFallback: ['monospace'],
              fontSize: 12,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}
