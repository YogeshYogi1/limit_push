import 'dart:math' as math;

import '../v3.dart';

/// Half the width between the walls, and of the tarmac between the lines.
const wallHalf = 6.9;
const tarmacHalf = 6.2;

/// A place on the middle of the road.
class TrackPoint {
  const TrackPoint(this.at, this.heading, this.bend, this.climb);

  final V3 at;

  /// About the y axis, to the left. 0 looks along x.
  final double heading;

  /// How fast the heading changes, in radians a metre.
  final double bend;

  /// The slope: metres up for each metre along.
  final double climb;

  V3 get ahead => V3(math.cos(heading), climb, -math.sin(heading)).unit;
  V3 get right => V3(math.sin(heading), 0, math.cos(heading));
}

/// A closed circuit, in metres.
class Track {
  Track() {
    _build();
  }

  static const step = 4.0;

  /// The corners: x, z and height. It runs from the first to the second.
  static const _corners = [
    (0.0, 0.0, 0.0),
    (130.0, 0.0, 0.0),
    (260.0, 0.0, 0.0),
    (370.0, -15.0, 0.5),
    (455.0, -75.0, 2.0),
    (470.0, -170.0, 5.0),
    (410.0, -240.0, 8.0),
    (310.0, -240.0, 9.0),
    (235.0, -290.0, 7.0),
    (250.0, -380.0, 6.0),
    (210.0, -470.0, 8.0),
    (110.0, -510.0, 10.0),
    (0.0, -480.0, 9.0),
    (-45.0, -390.0, 6.0),
    (-20.0, -295.0, 4.0),
    (-85.0, -225.0, 3.0),
    (-190.0, -235.0, 2.5),
    (-280.0, -185.0, 1.5),
    (-290.0, -80.0, 0.5),
    (-220.0, -10.0, 0.0),
    (-115.0, 0.0, 0.0),
  ];

  late final List<TrackPoint> points;
  late final double length;

  void _build() {
    V3 corner(int i) {
      final (x, z, y) = _corners[i % _corners.length];
      return V3(x, y, z);
    }

    // A smooth curve through the corners, then points at even distances.
    final fine = <V3>[];
    for (var i = 0; i < _corners.length; i++) {
      final n = _corners.length;
      final (a, b, c, d) = (
        corner(i + n - 1),
        corner(i),
        corner(i + 1),
        corner(i + 2),
      );
      for (var k = 0; k < 60; k++) {
        final t = k / 60;
        fine.add(
          b +
              ((c - a) +
                      (a * 2 - b * 5 + c * 4 - d + ((b - c) * 3 + d - a) * t) *
                          t) *
                  (t / 2),
        );
      }
    }
    var total = 0.0;
    for (var i = 0; i < fine.length; i++) {
      total += (fine[(i + 1) % fine.length] - fine[i]).length;
    }
    final count = (total / step).round();
    final gap = total / count;
    var even = <V3>[];
    var left = 0.0;
    for (var i = 0; i < fine.length && even.length < count; i++) {
      final (a, b) = (fine[i], fine[(i + 1) % fine.length]);
      final span = (b - a).length;
      while (left < span && even.length < count) {
        even.add(V3.lerp(a, b, left / span));
        left += gap;
      }
      left -= span;
    }
    // Rounds off the sharpest bends.
    for (var pass = 0; pass < 26; pass++) {
      even = [
        for (var i = 0; i < count; i++)
          even[i] * 0.5 +
              (even[(i + 1) % count] + even[(i + count - 1) % count]) * 0.25,
      ];
    }
    final spans = [
      for (var i = 0; i < count; i++) (even[(i + 1) % count] - even[i]).length,
    ];
    length = spans.fold(0.0, (a, b) => a + b);
    _gap = length / count;
    double heading(int i) {
      final d = even[(i + 1) % count] - even[(i + count - 1) % count];
      return math.atan2(-d.z, d.x);
    }

    points = [
      for (var i = 0; i < count; i++)
        () {
          final d = even[(i + 1) % count] - even[(i + count - 1) % count];
          final flat = math.sqrt(d.x * d.x + d.z * d.z);
          return TrackPoint(
            even[i],
            heading(i),
            wrapAngle(
                  heading((i + 1) % count) - heading((i + count - 1) % count),
                ) /
                (2 * _gap),
            d.y / flat,
          );
        }(),
    ];
  }

  late final double _gap;

  /// The distance between two [points].
  double get gap => _gap;

  /// [along] may be any number of laps.
  TrackPoint at(double along) {
    final i = along / _gap;
    final t = i - i.floor();
    final a = points[i.floor() % points.length];
    final b = points[(i.floor() + 1) % points.length];
    return TrackPoint(
      V3.lerp(a.at, b.at, t),
      a.heading + wrapAngle(b.heading - a.heading) * t,
      a.bend + (b.bend - a.bend) * t,
      a.climb + (b.climb - a.climb) * t,
    );
  }

  /// The place [across] metres to the right of the middle.
  V3 place(double along, double across, [double up = 0]) {
    final p = at(along);
    return p.at + p.right * across + V3(0, up, 0);
  }
}

double wrapAngle(double a) => a - 2 * math.pi * (a / (2 * math.pi)).round();
