import 'dart:math' as math;
import 'dart:typed_data';

import '../v3.dart';
import 'robot.dart';
import 'solid.dart';

// Every position comes from the reference photos. P takes the pixel of the
// side view, which is also the unit of length: about 1.75 mm on the real bike.
// +x is forwards, +y is up and +z is the rider's right.
V3 _p(double x, double y, [double z = 0]) => V3(x - 655, 765 - y, z);

// Colors are linear.
const _paint = Finish(V3(0.9, 0.9, 0.9), rough: 0.16, kind: Kind.livery);
const _satin = Finish(V3(0.9, 0.9, 0.9), rough: 0.36, kind: Kind.livery);
const _slate = Finish(V3(0.05, 0.053, 0.059), rough: 0.4);
const _frame = Finish(V3(0.105, 0.108, 0.115), rough: 0.36, metal: 0.25);
const _black = Finish(V3(0.009, 0.0095, 0.011), rough: 0.36);
const _engine = Finish(
  V3(0.015, 0.016, 0.018),
  rough: 0.42,
  metal: 0.2,
  kind: Kind.detail,
);
const _seat = Finish(V3(0.02, 0.02, 0.022), rough: 0.72);
const _rubber = Finish(V3(0.018, 0.018, 0.019), rough: 0.8);
const _tread = Finish(V3(0.024, 0.024, 0.026), rough: 0.78, kind: Kind.tread);
const _gray = Finish(V3(0.12, 0.124, 0.132), rough: 0.3, metal: 0.35);
const _steel = Finish(V3(0.62, 0.63, 0.65), rough: 0.24, metal: 1);
const _chrome = Finish(V3(0.85, 0.86, 0.88), rough: 0.08, metal: 1);
const _mirror = Finish(V3(0.75, 0.77, 0.8), rough: 0.06, metal: 0.45);
const _red = Finish(V3(0.62, 0.012, 0.018), rough: 0.3);
const _amber = Finish(V3(0.85, 0.22, 0.02), rough: 0.2);
const _lens = Finish(
  V3(0.55, 0.57, 0.6),
  rough: 0.14,
  metal: 0.8,
  kind: Kind.lens,
);
const _drl = Finish(V3(0.95, 0.98, 1), kind: Kind.lamp);
const _tailLamp = Finish(V3(0.9, 0.05, 0.02), rough: 0.2, kind: Kind.lens);

const _rear = (270.0, 593.0);
const _front = (1037.0, 604.0);

double _clamp0(double x) => math.max(0, x);

/// Puts the baked light of the [bike] and of the [robot] on the [model].
ModelData withLight(ModelData model, Float32List bike, Float32List robot) {
  _evenOutWheels(model, bike);
  return model
    ..setLight(bike, robot: false)
    ..setLight(robot, robot: true);
}

/// Wheels turn, so a shadow must not stick to one side of them. Gives each ring
/// of a wheel the same [light] all round.
void _evenOutWheels(ModelData model, Float32List light) {
  const stride = ModelData.floatsPerVertex;
  final rings = <(int, int, int), List<int>>{};
  for (var i = 0; i < light.length ~/ 2; i++) {
    final v = i * stride;
    final part = model.vertices[v + 16].toInt();
    final name = model.parts[part].name;
    if (name != 'frontWheel' && name != 'rearWheel') continue;
    final hub = name == 'frontWheel'
        ? _p(_front.$1, _front.$2)
        : _p(_rear.$1, _rear.$2);
    final x = model.vertices[v] - hub.x;
    final y = model.vertices[v + 1] - hub.y;
    final key = (
      part,
      (math.sqrt(x * x + y * y) / 2).round(),
      (model.vertices[v + 2] / 2).round(),
    );
    rings.putIfAbsent(key, () => []).add(i);
  }
  for (final ring in rings.values) {
    for (final slot in const [0, 1]) {
      var sum = 0.0;
      for (final i in ring) {
        sum += light[i * 2 + slot];
      }
      for (final i in ring) {
        light[i * 2 + slot] = sum / ring.length;
      }
    }
  }
}

ModelData buildMesh() {
  final m = Modeler();
  m.part('frontWheel');
  _wheel(m, _front, 161, 30, front: true);
  m.part('rearWheel');
  _wheel(m, _rear, 172, 43, front: false);
  _fork(m);
  _frontMudguard(m);
  _headlamp(m);
  _handlebar(m);
  _tank(m);
  _sidePanels(m);
  _seats(m);
  _tail(m);
  _plateHanger(m);
  _frameBeams(m);
  _engineParts(m);
  _bellyAndExhaust(m);
  _rearEnd(m);
  buildRobotParts(m);
  _floor(m);
  return m.finish(
    cuts: {
      // In front of the name, so that it stays in one piece.
      'tank': (_p(786, 0).x, 'tankBack'),
      'tail': (_p(330, 0).x, 'tailTip'),
    },
  );
}

/// [finish] with the creases and relief of the photos.
Finish _detailed(Finish finish) => finish.kind == Kind.plain
    ? Finish(
        finish.color,
        rough: finish.rough,
        metal: finish.metal,
        kind: Kind.detail,
      )
    : finish;

/// A plate seen from the side, on one or both sides of the bike.
void _side(
  Modeler m,
  double side,
  List<P2> outline,
  double Function(double x, double y) z,
  Finish finish, {
  double thickness = 5,
  double bevel = 1.5,
  double corner = 3,
  double detail = 0,
  List<List<P2>> holes = const [],
}) => m.panel(
  outline,
  (u, v, h) => _p(u, v, side * (z(u, v) + h)),
  thickness,
  _detailed(finish),
  bevel: bevel,
  corner: corner,
  detail: detail,
  holes: holes,
);

void _wheel(
  Modeler m,
  P2 at,
  double radius,
  double half, {
  required bool front,
}) {
  final hub = _p(at.$1, at.$2);

  // Tyre: a round crown, then the sidewalls down to the bead.
  const crown = 22;
  final tyre = <P2>[];
  final across = <double>[];
  for (var i = 0; i <= crown; i++) {
    final a = (i / crown * 2 - 1) * 1.62;
    tyre.add((
      half * math.sin(a).clamp(-1, 1) * (a.abs() > 1.57 ? 0.998 : 1),
      radius - 33 * (1 - math.cos(a)),
    ));
    across.add(a / 1.25);
  }
  m.lathe(
    hub,
    tyre,
    _tread,
    segments: 120,
    uvs: (a) => [
      // Grooves only repeat cleanly a whole number of times round the tyre.
      for (final v in across) (a / (2 * math.pi) * 30 * 34, v),
    ],
  );
  m.lathe(
    hub,
    [
      (half * 0.998, radius - 34.5),
      (half * 0.97, radius - 40),
      (half * 0.86, 128),
      (half * 0.78, 122),
      (0, 118),
      (-half * 0.78, 122),
      (-half * 0.86, 128),
      (-half * 0.97, radius - 40),
      (-half * 0.998, radius - 34.5),
    ],
    _rubber,
    segments: 96,
  );

  // Rim.
  final w = half * 0.8;
  m.lathe(
    hub,
    [
      (w - 7, 109), (w, 112), (w + 1.5, 120), (w + 1.5, 126), (w - 2, 127), //
      (w - 4, 119), (-w + 4, 119), (-w + 2, 127), (-w - 1.5, 126),
      (-w - 1.5, 120), (-w, 112), (-w + 7, 109), (w - 7, 109),
    ],
    _gray,
    segments: 96,
    crease: 30,
  );
  m.both((s) {
    for (final start in front ? const [0.02, 3.12] : const [1.25, 4.4]) {
      // A red blade that thins out towards one end.
      P2 on(double r, double a) => (r * math.cos(a), r * math.sin(a));
      double wide(double t) => 6.5 * math.sin(math.pi * math.pow(t, 1.6)) + 0.3;
      m.panel(
        [
          for (var i = 0; i <= 24; i++) on(125.5, start + i / 24 * 0.9),
          for (var i = 24; i >= 0; i--)
            on(125.5 - wide(i / 24), start + i / 24 * 0.9),
        ],
        (u, v, h) => hub + V3(u, v, s * (w + 2.2 + h)),
        1.5,
        _red,
        bevel: 0.1,
        corner: 0,
      );
    }
  });

  // Five pairs of spokes.
  for (var i = 0; i < 5; i++) {
    for (final pair in const [-1.0, 1.0]) {
      final a = i / 5 * 2 * math.pi + (front ? 0.02 : 0.35);
      V3 at(double r, double turn, double z) =>
          hub + V3(r * math.cos(a + turn), r * math.sin(a + turn), z);
      m.pipe(
        [
          at(26, pair * 0.34 - 0.1, 0),
          at(52, pair * 0.24 - 0.07, 0),
          at(86, pair * 0.17, 0),
          at(112, pair * 0.155, 0),
        ],
        5,
        _gray,
        flat: 2,
        taper: (t) => 1.25 - 0.45 * t + 0.5 * math.pow(t, 8),
        segments: 10,
      );
    }
  }
  m.lathe(hub, [
    (-30, 0), (-30, 19), (-22, 24), (-12, 30), (12, 30), (22, 24), (30, 19), //
    (30, 0),
  ], _gray);

  // Brake disc, its carrier and the toothed ABS ring.
  final z = front ? 38.0 : 47.0;
  final size = front ? 82.0 : 62.0;
  m.lathe(
    hub,
    [
      (z - 1.4, size * 0.79), (z - 1.4, size), (z + 1.4, size), //
      (z + 1.4, size * 0.79), (z - 1.4, size * 0.79),
    ],
    Finish(_steel.color, rough: 0.3, metal: 0.45, kind: Kind.disc),
    segments: 90,
    crease: 25,
    uvs: (a) => [
      (a, 0.865), (a, 1.1), (a, 1.1), (a, 0.865), (a, 0.865), //
    ],
  );
  for (var i = 0; i < 8; i++) {
    final a = i / 8 * 2 * math.pi;
    V3 at(double r, double turn) =>
        hub + V3(r * math.cos(a + turn), r * math.sin(a + turn), z);
    m.pipe(
      [
        at(size * 0.34, 0),
        at(size * 0.55, 0.12),
        at(size * 0.72, 0.36),
        at(size * 0.84, 0.6),
      ],
      3.2,
      _engine,
      flat: 0.6,
      segments: 8,
    );
  }
  final ring = front ? 44.0 : 34.0;
  m.lathe(
    hub,
    [
      (z + 4, ring * 0.74),
      (z + 4, ring),
      (z + 5.5, ring),
      (z + 5.5, ring * 0.74),
      (z + 4, ring * 0.74),
    ],
    Finish(_steel.color, rough: 0.35, metal: 0.9, kind: Kind.chain),
    segments: 72,
    crease: 25,
    uvs: (a) => [for (var i = 0; i < 5; i++) (a / (2 * math.pi) * 48 * 9, 0)],
  );
  m.lathe(hub, [
    (z - 8, 0),
    (z - 8, ring * 0.7),
    (z + 6, ring * 0.66),
    (z + 8, ring * 0.5),
    (z + 8, 0),
  ], _black);
  for (var i = 0; i < 5; i++) {
    final a = i / 5 * 2 * math.pi + 0.4;
    m.bolt(
      hub.x + ring * 0.56 * math.cos(a),
      hub.y + ring * 0.56 * math.sin(a),
      z + 7,
      1,
      _steel,
      2.4,
    );
  }
  // Tyre valve.
  m.rod(hub + V3(-96, -46, 0), hub + V3(-84, -40, 8), 2, _black);
}

void _fork(Modeler m) {
  m.part('fork');
  // The leg leans back along this line.
  double x(double y) => 984 - 0.38 * (470 - y);
  m.both((s) {
    final z = 57 * s;
    m.rod(
      _p(x(186), 186, z),
      _p(x(475), 475, z),
      15.5,
      _gray,
      r2: 16.5,
      segments: 32,
    );
    m.rod(_p(x(182), 182, z), _p(x(196), 196, z), 12, _black);
    m.rod(_p(x(462), 462, z), _p(x(492), 492, z), 19, _black, segments: 32);
    m.rod(_p(x(488), 488, z), _p(1014, 556, z), 8.5, _chrome, segments: 28);
    m.rod(_p(1008, 544, z), _p(1034, 598, z), 12.5, _black, r2: 11);
    m.rod(_p(1042, 605, z - 13 * s), _p(1042, 605, z + 13 * s), 16, _black);
    m.rod(
      _p(1042, 605, z + 10 * s),
      _p(1042, 605, z + 17 * s),
      8,
      _steel,
      segments: 6,
    );
    m.rod(_p(x(232), 232, z), _p(x(256), 256, z), 19.5, _black);
    m.rod(_p(x(330), 330, z), _p(x(356), 356, z), 20, _black);
    m.bolt(_p(x(244) + 2, 0).x, _p(0, 244).y, z + 18 * s, s, _steel, 2.6);
  });
  // Triple clamps and the steering stem.
  for (final y in const [220.0, 343.0]) {
    m.panel(
      const [(-74, -14), (74, -14), (74, 12), (40, 22), (-40, 22), (-74, 12)],
      (u, v, h) => _p(x(y) - v, y - h - v * 0.38, u),
      13,
      _black,
      bevel: 2,
    );
  }
  m.rod(_p(x(220) - 18, 214), _p(x(343) - 18, 350), 16, _black);
  m.rod(_p(1042, 605, -70), _p(1042, 605, 70), 5, _steel);

  // Front caliper on its bracket, and its hose.
  _side(
    m,
    1,
    const [
      (985, 535),
      (1000, 560),
      (1030, 585),
      (1012, 608),
      (985, 600),
      (968, 566),
    ],
    (_, _) => 52,
    _engine,
    thickness: 7,
  );
  _side(
    m,
    1,
    const [
      (948, 572),
      (962, 566),
      (992, 574),
      (998, 600),
      (985, 614),
      (950, 612),
      (944, 600),
    ],
    (_, _) => 62,
    _engine,
    thickness: 34,
    bevel: 4,
    corner: 6,
  );
  m.rod(_p(976, 584, 58), _p(976, 584, 66), 11, _black);
  m.rod(_p(969, 601, 58), _p(969, 601, 66), 9.5, _black);
  for (final (bx, by) in const [(994.0, 563.0), (1006.0, 596.0)]) {
    m.bolt(_p(bx, 0).x, _p(0, by).y, 53, 1, _steel, 5);
  }
  m.pipe(
    [
      _p(905, 330, 50),
      _p(914, 400, 66),
      _p(924, 450, 74),
      _p(926, 500, 76),
      _p(938, 545, 72),
      _p(955, 568, 58),
    ],
    2.6,
    _rubber,
  );
  m.pipe(
    [
      _p(900, 330, 44),
      _p(920, 400, 62),
      _p(930, 450, 70),
      _p(932, 505, 72),
      _p(960, 560, 66),
      _p(1000, 575, 62),
      _p(1020, 590, 56),
    ],
    2,
    _rubber,
  );
  m.box(_p(927, 452, 74), const V3(7, 3.4, 4), _black);
}

void _frontMudguard(Modeler m) {
  m.part('frontGuard');
  final hub = _p(_front.$1, _front.$2);
  // Angle, radius, half width, drop of the sides.
  final rows = [
    for (final (degrees, r, half, drop) in const [
      (194.0, 177.0, 8.0, 1.0),
      (192.5, 178.5, 24.0, 4.0),
      (188.0, 181.0, 33.0, 9.0),
      (172.0, 182.0, 41.0, 15.0),
      (150.0, 181.0, 46.0, 19.0),
      (125.0, 179.0, 49.0, 23.0),
      (100.0, 177.0, 49.0, 24.0),
      (82.0, 177.0, 45.0, 22.0),
      (69.0, 176.0, 36.0, 14.0),
      (61.0, 175.0, 21.0, 5.0),
      (57.0, 174.0, 5.0, 1.0),
    ])
      () {
        final a = degrees * math.pi / 180;
        V3 at(double radius, double z) =>
            hub + V3(radius * math.cos(a), radius * math.sin(a), z);
        return [
          at(r, 0),
          at(r - drop * 0.06, half * 0.45),
          at(r - drop * 0.35, half * 0.84),
          at(r - drop, half),
          at(r - drop - 2, half - 2),
          at(r - drop * 0.4 - 4, half * 0.78),
          at(r - 4, 0),
        ];
      }(),
  ];
  m.patch(rows, _slate, mirror: true, along: 6, sharp: {0, 2, 3});
  m.both((s) {
    // The plates that reach down over the fork legs.
    double z(double x, double y) => 50 + _clamp0(y - 440) * 0.1;
    _side(
      m,
      s,
      const [
        (980, 442),
        (1030, 432),
        (1062, 452),
        (1058, 476),
        (1052, 500),
        (1060, 560),
        (1045, 582),
        (1030, 590),
        (1004, 520),
        (1013, 480),
        (1000, 462),
      ],
      z,
      _slate,
      detail: 18,
      thickness: 13,
    );
    _side(
      m,
      s,
      const [
        (892, 500),
        (930, 503),
        (960, 510),
        (990, 530),
        (986, 546),
        (945, 531),
        (912, 528),
        (896, 520),
      ],
      (x, y) => 43 + _clamp0(x - 900) * 0.18,
      _slate,
      detail: 18,
      thickness: 4,
    );
    for (final (x, y) in const [
      (1034.0, 517.0),
      (1046.0, 547.0),
      (984.0, 538.0),
    ]) {
      m.bolt(
        _p(x, 0).x,
        _p(0, y).y,
        s * (z(x, y) - (x < 1000 ? 8 : 0)),
        s,
        _black,
        4,
      );
    }
    // A pale flash near the top.
    _side(
      m,
      s,
      const [(1024, 456), (1080, 461), (1076, 467), (1060, 466)],
      (x, y) => 51,
      _gray,
      thickness: 3,
      corner: 1,
      bevel: 0.6,
    );
  });
}

/// Sections of the headlamp mask: height, then (x, half width) from the middle
/// of the front round to the rear edge.
const List<(double, List<P2>)> _mask = [
  (182, [(946, 0), (943, 24), (926, 46), (904, 50)]),
  (205, [(970, 0), (963, 36), (933, 72), (897, 70)]),
  (232, [(995, 0), (984, 48), (948, 90), (900, 80)]),
  (258, [(1012, 0), (999, 50), (964, 88), (906, 78)]),
  (285, [(1024, 0), (1011, 45), (980, 73), (918, 70)]),
  (310, [(1026, 0), (1014, 36), (992, 57), (932, 58)]),
  (335, [(1022, 0), (1014, 25), (1000, 40), (950, 47)]),
  (354, [(1013, 0), (1008, 14), (998, 22), (972, 30)]),
];

/// The x of the mask's front surface at a height and half width.
double _maskX(double y, double z) {
  double on(List<P2> row) {
    final w = z.abs();
    for (var i = 0; i < 2; i++) {
      final (x0, z0) = row[i];
      final (x1, z1) = row[i + 1];
      if (w <= z1 || i == 1) {
        final t = (w - z0) / (z1 - z0);
        return i == 0 ? x0 + (x1 - x0) * t * t : x0 + (x1 - x0) * t;
      }
    }
    return row[2].$1;
  }

  for (var i = 0; i < _mask.length - 1; i++) {
    final (y0, a) = _mask[i];
    final (y1, b) = _mask[i + 1];
    if (y <= y1 || i == _mask.length - 2) {
      return on(a) + (on(b) - on(a)) * (y - y0) / (y1 - y0);
    }
  }
  return 0;
}

void _headlamp(Modeler m) {
  m.part('lamp', whole: true);
  m.patch(
    [
      for (final (y, row) in _mask)
        [
          for (final (x, z) in row) _p(x, y, z),
          _p(row.last.$1 - 2, y, row.last.$2 * 0.8),
        ],
    ],
    _paint,
    mirror: true,
    sharp: {2},
    across: 6,
  );
  // The dark back of the lamp unit.
  m.slab(
    [
      for (final (x, y) in const [
        (900, 200),
        (955, 205),
        (995, 260),
        (1004, 330),
        (985, 350),
        (955, 345),
        (920, 300),
      ])
        (x - 655.0, 765.0 - y),
    ],
    -56,
    56,
    _black,
  );

  V3 front(double z, double y, double h) =>
      _p(_maskX(y, z) + h + 4, y - h * 0.2, z);
  void face(
    List<P2> outline,
    Finish finish,
    double lift, {
    double corner = 2,
  }) => m.panel(
    outline,
    (u, v, h) => front(u, v, h + lift),
    7,
    finish,
    bevel: 1,
    corner: corner,
    detail: 9,
  );

  // One dark glossy face holds everything.
  face(
    const [
      (-64, 230),
      (-18, 243),
      (0, 252),
      (18, 243),
      (64, 230),
      (67, 240),
      (62, 264),
      (49, 290),
      (38, 312),
      (23, 337),
      (-23, 337),
      (-38, 312),
      (-49, 290),
      (-62, 264),
      (-67, 240),
    ],
    const Finish(V3(0.008, 0.0085, 0.01), rough: 0.1),
    2,
  );
  // The lower reflector.
  face(
    const [(-16, 289), (16, 289), (18, 298), (10, 331), (-10, 331), (-18, 298)],
    _lens,
    4,
  );
  m.both((s) {
    List<P2> on(List<P2> outline) => [for (final (z, y) in outline) (z * s, y)];
    // A wing-shaped reflector under the brow.
    face(
      on(const [
        (61, 234),
        (20, 246),
        (4, 252.5),
        (4, 262),
        (16, 269),
        (24, 270),
        (58, 247),
      ]),
      _lens,
      4,
    );
    // The running lamp: a bright blade with a step in it, and a thin line that
    // follows its inner edge.
    face(
      on(const [
        (63, 257),
        (25, 287),
        (29, 298),
        (17, 333),
        (21, 333),
        (33, 314),
        (43, 298),
        (42, 294),
        (47, 290),
        (60, 266),
      ]),
      _drl,
      4.5,
      corner: 1,
    );
    m.pipe(
      [
        for (final (z, y) in const [
          (64.0, 251.0),
          (43.0, 266.0),
          (22.5, 282.0),
          (21.5, 286.0),
          (24.0, 297.0),
          (18.5, 315.0),
          (13.0, 333.0),
        ])
          front(z * s, y, 5),
      ],
      0.9,
      _drl,
    );
    // Turn signal.
    m.rod(_p(978, 306, 50 * s), _p(976, 306, 82 * s), 4, _black);
    m.pipe(
      [
        _p(974, 306, 80 * s),
        _p(972, 305, 92 * s),
        _p(970, 305, 108 * s),
        _p(969, 306, 120 * s),
      ],
      9,
      _lens,
      taper: (t) =>
          math.sqrt(math.max(0.02, 1 - math.pow(2 * t - 0.8, 2) * 0.68)) * 0.9,
      flat: 0.75,
    );
    for (final (x, y) in const [(910.0, 264.0), (931.0, 307.0)]) {
      m.bolt(_p(x, 0).x, _p(0, y).y, 72 * s, s, _steel, 2.8);
    }
  });

  // Visor: a raised centre piece and a smoked screen above it.
  V3 visor(double z, double y, double h) =>
      _p(928 + (y - 168) * 1.13 - z * z * 0.011 + h, y - h * 0.5, z);
  m.panel(
    const [
      (-44, 186),
      (-30, 183),
      (30, 183),
      (44, 186),
      (30, 222),
      (17, 243),
      (-17, 243),
      (-30, 222),
    ],
    (u, v, h) => visor(u, v, h + 7),
    7,
    _slate,
    detail: 10,
  );
  m.panel(
    const [
      (-36, 178),
      (-22, 168),
      (0, 165),
      (22, 168),
      (36, 178),
      (42, 187),
      (-42, 187),
    ],
    (u, v, h) => visor(u, v, h + 9),
    3,
    const Finish(V3(0.2, 0.21, 0.23), rough: 0.08),
    detail: 9,
  );
  m.both((s) {
    m.panel(
      [
        for (final (z, y) in const [
          (47, 187),
          (62, 197),
          (84, 226),
          (60, 232),
          (34, 226),
        ])
          (z * s, y.toDouble()),
      ],
      (u, v, h) => _p(_maskX(v, u) + h + 5, v - h * 0.6, u),
      5,
      _slate,
      detail: 9,
    );
  });

  // Instrument cluster.
  m.panel(
    const [(-42, -20), (42, -20), (36, 20), (-36, 20)],
    (u, v, h) => _p(906 + v * 0.75 - h * 0.6, 190 - v * 0.5 - h * 0.7, u),
    16,
    _black,
    bevel: 3,
  );
  m.panel(
    const [(-33, -14), (33, -14), (28, 14), (-28, 14)],
    (u, v, h) => _p(905.5 + v * 0.75 - h * 0.6, 189 - v * 0.5 - h * 0.7, u),
    1,
    const Finish(V3(0.05, 0.07, 0.09), rough: 0.06),
  );
  // The small number plate bracket under the chin.
  m.panel(
    const [(-38, 985), (38, 985), (30, 1050), (-30, 1050)],
    (u, v, h) => _p(v, 356 - h, u),
    4,
    _black,
    bevel: 1,
  );
  _numberPlate(m, _p(1055, 357), const V3(0, 1, 0), 1, 0.92);
}

/// The letters of the number plate, 16 high. Each has an outline and any hole.
final _plateText = <(double, List<P2>, List<List<P2>>)>[
  (
    0,
    [(0, 0), (10, 0), (10, 3), (3, 3), (3, 13), (10, 13), (10, 16), (0, 16)],
    [],
  ),
  (13, [(0, 0), (3, 0), (3, 13), (9.5, 13), (9.5, 16), (0, 16)], []),
  (31, [(0, 0), (10, 0), (10, 3), (5.4, 16), (2.2, 16), (6.8, 3), (0, 3)], []),
  (
    44,
    [
      (5.5, 0),
      (8.7, 0),
      (8.7, 9.6),
      (11, 9.6),
      (11, 12.4),
      (8.7, 12.4),
      (8.7, 16),
      (5.7, 16),
      (5.7, 12.4),
      (0, 12.4),
      (0, 9.6),
    ],
    [
      [(5.7, 4.6), (5.7, 9.6), (3, 9.6)],
    ],
  ),
  for (final x in [58.0, 71.0])
    (
      x,
      [(2, 0), (8, 0), (10, 2), (10, 14), (8, 16), (2, 16), (0, 14), (0, 2)],
      [
        [(3, 3), (7, 3), (7, 13), (3, 13)],
      ],
    ),
];

/// The plate with the number, in the middle of the bike. [ahead] is 1 if it
/// faces forwards and -1 if it faces back, and [up] runs along it.
void _numberPlate(Modeler m, V3 middle, V3 up, int ahead, double scale) {
  final across = V3(0, 0, -ahead.toDouble());
  final out = across.cross(up);
  // u to the right, v down, as it is read.
  V3 at(double u, double v, double h) =>
      middle + across * (u * scale) - up * (v * scale) + out * h;
  void plate(double w, double tall, double h, double thick, Finish finish) =>
      m.panel(
        [(-w, -tall), (w, -tall), (w, tall), (-w, tall)],
        (u, v, k) => at(u, v, k + h),
        thick,
        finish,
        bevel: 0.6,
        corner: 3,
      );
  plate(57, 19, 0, 3, _black);
  plate(54.5, 16.5, 0.8, 1, const Finish(V3(0.8, 0.8, 0.78), rough: 0.35));
  for (final (x, outline, holes) in _plateText) {
    List<P2> move(List<P2> points) => [
      for (final (u, v) in points) ((x + u - 40.5) * 1.2, (v - 8) * 1.4),
    ];
    m.panel(
      move(outline),
      (u, v, k) => at(u, v, k + 1.8),
      1.2,
      _black,
      bevel: 0.3,
      corner: 0.3,
      holes: [for (final hole in holes) move(hole)],
    );
  }
}

void _handlebar(Modeler m) {
  m.part('bars');
  m.both((s) {
    m.pipe(
      [
        _p(872, 200, 34 * s),
        _p(868, 192, 52 * s),
        _p(856, 184, 84 * s),
        _p(838, 181, 120 * s),
        _p(800, 180, 222 * s),
      ],
      6.5,
      _black,
    );
    V3 bar(double z) => _p(838 - (z - 120) * 0.373, 181, z * s);
    // Grip with its flange and bar end.
    m.pipe(
      [bar(148), bar(170), bar(192), bar(212)],
      11,
      Finish(_rubber.color, rough: 0.75, kind: Kind.grip),
      segments: 18,
    );
    m.rod(bar(145), bar(149), 14.5, _rubber);
    m.rod(bar(207), bar(211), 14, _rubber);
    m.rod(bar(211), bar(224), 11, _black);
    // Switch box, with a red kill switch on the right.
    m.box(bar(130), const V3(15, 17, 14), _black, bevel: 4);
    m.box(bar(128) + V3(-8, 17, 0), const V3(5, 3, 5), s > 0 ? _red : _gray);
    m.box(bar(122) + V3(-15, 4, 0), const V3(2, 5, 6), _gray);
    // Lever on its perch.
    m.rod(_p(856, 183, 92 * s), _p(850, 183, 108 * s), 10, _black);
    m.pipe(
      [
        _p(866, 186, 98 * s),
        _p(868, 190, 115 * s),
        _p(858, 197, 140 * s),
        _p(846, 198, 175 * s),
        _p(836, 202, 208 * s),
        _p(833, 203, 214 * s),
      ],
      4.4,
      _black,
      flat: 0.7,
      taper: (t) => t > 0.93 ? 1.35 : 1.1 - 0.2 * t,
    );
    // Riser clamps.
    m.rod(_p(876, 212, 34 * s), _p(872, 186, 34 * s), 12, _black);
    // Mirror: a bent stem, a shell and the glass.
    m.pipe(
      [
        _p(852, 182, 94 * s),
        _p(850, 150, 95 * s),
        _p(847, 132, 99 * s),
        _p(838, 115, 124 * s),
        _p(826, 96, 150 * s),
      ],
      6,
      _black,
      taper: (t) => 0.85 + 0.5 * t,
    );
    const glass = [
      (143.0, 74.0),
      (151.0, 57.0),
      (170.0, 47.0),
      (205.0, 49.0),
      (222.0, 80.0),
      (214.0, 86.0),
      (162.0, 101.0),
      (148.0, 92.0),
    ];
    // The glass faces back and a little up, towards the rider.
    V3 mirror(double z, double y, double h) =>
        _p(806 + (z - 180) * -0.14 + (y - 75) * 0.12 - h, y - h * 0.1, z * s);
    m.panel(
      glass,
      (u, v, h) {
        // The back of the shell bulges forwards.
        final d = math.sqrt(
          math.pow((u - 182) / 48, 2) + math.pow((v - 74) / 32, 2),
        );
        return mirror(
          u,
          v,
          h < -1 ? h * (0.35 + 0.65 * _clamp0(1 - d * d)) : h,
        );
      },
      24,
      _black,
      detail: 9,
      corner: 7,
      bevel: 1.5,
    );
    m.panel(
      [
        for (final (z, y) in glass)
          (182 + (z - 182) * 0.93, 74 + (y - 74) * 0.91),
      ],
      (u, v, h) => mirror(u, v, h + 0.6),
      1,
      _mirror,
      corner: 7,
      bevel: 0.4,
    );
  });
  // Brake fluid reservoir and its cap.
  m.box(_p(864, 172, 84), const V3(13, 13, 13), _black, bevel: 2);
  m.box(_p(864, 157, 84), const V3(14, 3, 14), _black, bevel: 1);
  m.pipe(
    [_p(868, 186, 78), _p(890, 205, 66), _p(900, 260, 50), _p(905, 330, 50)],
    2.6,
    _rubber,
  );
  m.pipe(
    [
      _p(860, 190, -95),
      _p(890, 200, -60),
      _p(890, 250, -30),
      _p(860, 300, -30),
    ],
    2.6,
    _rubber,
  );
}

/// Sections of the tank at each x: (y, half width) from the middle down.
const List<(double, List<P2>)> _tankRows = [
  (585, [(274, 0), (274, 20), (277, 36), (281, 46), (286, 52)]),
  (598, [(242, 0), (244, 28), (254, 46), (270, 58), (290, 64)]),
  (628, [(221, 0), (224, 40), (237, 66), (268, 81), (301, 84)]),
  (665, [(213, 0), (217, 48), (239, 82), (270, 95), (303, 97)]),
  (720, [(212, 0), (217, 52), (248, 92), (274, 104), (298, 106)]),
  (770, [(219, 0), (225, 54), (264, 100), (287, 109), (308, 113)]),
  (815, [(238, 0), (245, 52), (283, 104), (302, 114), (319, 118)]),
  (850, [(262, 0), (268, 52), (303, 108), (318, 116), (331, 119)]),
];

/// The point on the tank at section [u] and column [v] of [_tankRows].
V3 _onTank(double u, double v) => curveAt([
  for (final (x, row) in _tankRows)
    // The tank is creased along column 2.
    v < 2
        ? curveAt([
            for (final (y, z) in row.take(3).toList().reversed) _p(x, y, -z),
            for (final (y, z) in row.skip(1).take(2)) _p(x, y, z),
          ], v + 2)
        : curveAt([for (final (y, z) in row.skip(2)) _p(x, y, z)], v - 2),
], u);

/// Strokes of the name on the tank, traced from the side view in its pixels.
const _name = <List<P2>>[
  // P: the top bar with its bowl, then the long stem.
  [
    (676, 218.6),
    (684, 218.5),
    (694, 218.6),
    (702, 219.6),
    (703, 221.2),
    (697, 222.8),
    (688, 223.3),
  ],
  [(693, 219.4), (685, 221.6), (677, 224.6), (670.5, 228.6)],
  // u
  [
    (706.5, 221.2),
    (700, 223.4),
    (696.8, 225.4),
    (699.5, 226.3),
    (706, 224.6),
    (712, 222),
  ],
  [(716.5, 222.2), (710, 224.8), (706.3, 227), (709.5, 227.8), (714.5, 226.6)],
  // l
  [
    (738, 223.6),
    (729, 223.8),
    (721, 226),
    (715.5, 228.8),
    (718, 229.8),
    (723, 229),
  ],
  // s
  [
    (738.5, 226.8),
    (732.5, 226.7),
    (728.5, 228),
    (731, 229.4),
    (730, 231),
    (725, 231.6),
    (720.5, 230.8),
  ],
  // a
  [
    (750, 229.8),
    (743, 229.8),
    (737.6, 231.8),
    (737.4, 233.4),
    (742, 233.6),
    (748.5, 231.6),
  ],
  [
    (755.5, 231.4),
    (750, 233.6),
    (746.6, 235.8),
    (749.5, 236.8),
    (754.5, 235.8),
  ],
  // r, and the flick that ends it.
  [(766, 234.4), (761, 236.4), (757.4, 238.6)],
  [(758.5, 237), (764, 235.2), (770, 236)],
  [(757.4, 238.7), (766, 238.7), (776, 239.8)],
];

/// Where the letters stand, from the back to the front.
const _nameLine = <P2>[
  (660, 225.5),
  (695, 226),
  (715, 229.6),
  (735, 233.4),
  (757, 238.8),
  (785, 242),
];

/// The raised name on the shoulder of the tank. It reads from back to front on
/// the right, and from front to back on the left.
void _nameBadge(Modeler m, double s) {
  double line(double x) {
    var i = 0;
    while (i < _nameLine.length - 2 && _nameLine[i + 1].$1 < x) {
      i++;
    }
    final (a, b) = (_nameLine[i], _nameLine[i + 1]);
    return a.$2 + (b.$2 - a.$2) * (x - a.$1) / (b.$1 - a.$1);
  }

  /// The point [h] above the tank at pixel ([x], [y]) of the side view.
  V3 on(double x, double y, double h) {
    if (s < 0) {
      final across = 669 + 777 - x;
      y += line(across) - line(x);
      x = across;
    }
    var i = 0;
    while (i < _tankRows.length - 2 && _tankRows[i + 1].$1 < x) {
      i++;
    }
    final (from, to) = (_tankRows[i].$1, _tankRows[i + 1].$1);
    final u = i + (x - from) / (to - from);
    // The tank falls away steadily from its top to the crease.
    var (low, high) = (0.3, 2.0);
    for (var k = 0; k < 24; k++) {
      final v = (low + high) / 2;
      _onTank(u, v).y > 765 - y ? low = v : high = v;
    }
    final p = _onTank(u, low);
    final out = (_onTank(u + 0.02, low) - p)
        .cross(_onTank(u, math.min(low + 0.02, 1.999)) - p)
        .unit;
    final q = p + out * (out.y < 0 ? -h : h);
    return V3(q.x, q.y, q.z * s);
  }

  for (final (n, stroke) in _name.indexed) {
    // A broad pen held at one angle: thick down the slant, thin across it.
    final path = curve([for (final (x, y) in stroke) V3(x, y, 0)], steps: 5);
    final top = 2.9 + n % 3 * 0.12;
    m.patch(
      [
        for (final (i, p) in path.indexed)
          () {
            final t = i / (path.length - 1);
            final wide =
                0.5 + 0.5 * math.sqrt(math.sin((0.12 + 0.76 * t) * math.pi));
            final (dx, dy) = (2.5 * wide, 0.95 * wide);
            return [
              on(p.x - dx, p.y - dy, -0.6),
              on(p.x - dx, p.y - dy, top - 0.7),
              on(p.x - dx * 0.6, p.y - dy * 0.6, top),
              on(p.x + dx * 0.6, p.y + dy * 0.6, top),
              on(p.x + dx, p.y + dy, top - 0.7),
              on(p.x + dx, p.y + dy, -0.6),
            ];
          }(),
      ],
      const Finish(V3(0.065, 0.066, 0.07), rough: 0.34, metal: 0.35),
      sharp: {1, 2, 3, 4},
      along: 1,
      across: 1,
      closed: true,
    );
  }
}

void _tank(Modeler m) {
  m.part('tank');
  m.patch(
    [
      for (final (x, row) in _tankRows) [for (final (y, z) in row) _p(x, y, z)],
    ],
    _paint,
    mirror: true,
    sharp: {2},
    along: 8,
    across: 7,
  );
  m.both((s) {
    m.part('tank');
    // The blades that reach forward past the fork.
    m.patch(
      [
        for (final (x, row) in [
          (815.0, _tankRows[6].$2.sublist(1)),
          (850.0, _tankRows[7].$2.sublist(1)),
          (
            885.0,
            const [
              (301.0, 70.0),
              (308.0, 88.0),
              (326.0, 110.0),
              (343.0, 115.0),
            ],
          ),
          (
            915.0,
            const [
              (332.0, 76.0),
              (336.0, 88.0),
              (345.0, 102.0),
              (354.0, 107.0),
            ],
          ),
          (
            944.0,
            const [(363.0, 82.0), (364.0, 85.0), (366.0, 89.0), (369.0, 92.0)],
          ),
        ])
          [
            // The first rows overlap the tank, so lift them off it a little.
            for (final (y, z) in row)
              _p(x, y - (x < 860 ? 0.5 : 0), (z + (x < 860 ? 0.7 : 0)) * s),
          ],
      ],
      _paint,
      sharp: {1},
      along: 8,
      across: 7,
    );
    // The fin by the rider's knee, laid on the curve of the tank.
    V3 knee(double u, double v, double h) {
      final p = _onTank(u, v);
      final normal = (_onTank(u + 0.02, v) - p)
          .cross(_onTank(u, v + 0.02) - p)
          .unit;
      final out = p + normal * (normal.z < 0 ? -h : h);
      return V3(out.x, out.y, out.z * s);
    }

    // The outline is in sections and columns, so scale it up for the bevels.
    const k = 20.0;
    for (final (outline, lift, finish) in const [
      (
        [(1.05, 1.75), (1.85, 1.85), (1.2, 2.95), (0.55, 3.1), (0.65, 2.3)],
        1.6,
        _slate,
      ),
      (
        [(1.12, 1.98), (1.6, 2.03), (1.08, 2.78), (0.72, 2.84), (0.8, 2.4)],
        2.1,
        _black,
      ),
    ]) {
      m.panel(
        [for (final (u, v) in outline) (u * k, v * k)],
        (u, v, h) => knee(u / k, v / k, h + lift),
        4,
        finish,
        bevel: 0.8,
        corner: 1.5,
        detail: 3,
      );
    }

    _nameBadge(m, s);
    m.part('shroud');
    // Shroud with the number.
    double z(double x, double y) =>
        121 -
        _clamp0(y - 345) * 0.3 -
        math.pow(_clamp0(x - 830), 2) * 0.0021 -
        _clamp0(800 - x) * 0.2;
    _side(
      m,
      s,
      const [
        (740, 352),
        (790, 332),
        (800, 331),
        (892, 347),
        (943, 362),
        (944, 375),
        (905, 403),
        (895, 409),
        (818, 413),
        (805, 395),
        (790, 383),
      ],
      z,
      _paint,
      thickness: 14,
      bevel: 3,
      corner: 4,
      detail: 12,
    );
    // The dark gap above it.
    _side(
      m,
      s,
      const [
        (775, 305),
        (820, 312),
        (900, 345),
        (930, 358),
        (890, 360),
        (790, 345),
        (760, 340),
      ],
      (x, y) => z(x, y) - 8,
      _black,
      thickness: 10,
      detail: 14,
    );
  });
  m.part('tank');
  // Filler cap.
  m.lathe(
    _p(728, 214),
    const [(0, 0), (4, 0), (4, 17), (2.5, 21), (-2, 22)],
    _gray,
    axis: const V3(0.02, 1, 0),
    crease: 30,
  );
  m.lathe(
    _p(728, 214),
    const [(4.6, 0), (4.6, 11), (3.8, 12)],
    _black,
    axis: const V3(0.02, 1, 0),
    crease: 30,
  );
}

void _sidePanels(Modeler m) {
  m.part('core', whole: true);
  // The core that fills the space under the tank and the seat.
  m.slab(
    [
      for (final (x, y) in const [
        (590, 285),
        (850, 290),
        (880, 350),
        (800, 390),
        (700, 380),
        (600, 430),
        (545, 440),
        (470, 400),
        (410, 365),
        (450, 345),
        (570, 340),
      ])
        (x - 655.0, 765.0 - y),
    ],
    -56,
    56,
    _black,
    bevel: 4,
  );
  m.both((s) {
    m.part('upper');
    double upper(double x, double y) => 98 + (x - 700) * 0.13;
    _side(
      m,
      s,
      const [
        (648, 310),
        (705, 296),
        (782, 311),
        (796, 324),
        (742, 352),
        (728, 352),
      ],
      upper,
      _slate,
      detail: 16,
      thickness: 9,
      bevel: 2,
    );
    m.bolt(_p(708, 0).x, _p(0, 310).y, s * 99, s, _black, 5);
    _side(
      m,
      s,
      const [
        (650, 317),
        (728, 354),
        (735, 356),
        (665, 388),
        (597, 364),
        (641, 345),
      ],
      (x, y) => 91 + (x - 650) * 0.1,
      const Finish(V3(0.009, 0.0095, 0.011), rough: 0.2),
      detail: 16,
      thickness: 9,
      bevel: 2,
    );
    m.part('cover');
    double cover(double x, double y) =>
        86 + (x - 560) * 0.05 - _clamp0(y - 385) * 0.25;
    _side(
      m,
      s,
      const [
        (424, 365),
        (500, 361),
        (590, 363),
        (668, 388),
        (560, 449),
        (530, 445),
        (470, 407),
        (446, 388),
      ],
      cover,
      _satin,
      detail: 16,
      thickness: 9,
      bevel: 2.5,
    );
    _side(
      m,
      s,
      const [
        (378, 371),
        (432, 366),
        (452, 395),
        (472, 418),
        (446, 408),
        (410, 392),
      ],
      (x, y) => 78,
      _slate,
      thickness: 6,
    );
  });
}

void _seats(Modeler m) {
  m.part('seat');
  m.patch(
    [
      for (final (x, row) in const [
        (
          386.0,
          [
            (284.0, 0.0),
            (285.0, 30.0),
            (290.0, 46.0),
            (296.0, 50.0),
            (298.0, 44.0),
          ],
        ),
        (
          420.0,
          [
            (291.0, 0.0),
            (292.0, 44.0),
            (302.0, 58.0),
            (326.0, 59.0),
            (330.0, 50.0),
          ],
        ),
        (
          460.0,
          [
            (299.0, 0.0),
            (300.0, 52.0),
            (314.0, 73.0),
            (352.0, 72.0),
            (356.0, 64.0),
          ],
        ),
        (
          500.0,
          [
            (303.0, 0.0),
            (304.0, 55.0),
            (320.0, 79.0),
            (356.0, 82.0),
            (359.0, 68.0),
          ],
        ),
        (
          540.0,
          [
            (297.0, 0.0),
            (298.0, 52.0),
            (318.0, 80.0),
            (358.0, 86.0),
            (361.0, 70.0),
          ],
        ),
        (
          582.0,
          [
            (283.0, 0.0),
            (285.0, 44.0),
            (308.0, 74.0),
            (359.0, 90.0),
            (362.0, 74.0),
          ],
        ),
        (
          622.0,
          [
            (290.0, 0.0),
            (291.0, 44.0),
            (312.0, 76.0),
            (350.0, 93.0),
            (354.0, 76.0),
          ],
        ),
        (
          648.0,
          [
            (305.0, 0.0),
            (306.0, 42.0),
            (316.0, 74.0),
            (328.0, 92.0),
            (330.0, 76.0),
          ],
        ),
      ])
        [for (final (y, z) in row) _p(x, y, z)],
    ],
    _seat,
    mirror: true,
    sharp: {3},
    along: 8,
    across: 6,
    closed: true,
  );
  m.part('pillion');
  m.patch(
    [
      for (final (x, row) in const [
        (
          214.0,
          [
            (230.0, 0.0),
            (231.0, 24.0),
            (234.0, 34.0),
            (243.0, 37.0),
            (245.0, 30.0),
          ],
        ),
        (
          260.0,
          [
            (232.0, 0.0),
            (234.0, 32.0),
            (239.0, 45.0),
            (257.0, 49.0),
            (260.0, 40.0),
          ],
        ),
        (
          310.0,
          [
            (236.0, 0.0),
            (238.0, 40.0),
            (245.0, 54.0),
            (265.0, 58.0),
            (268.0, 46.0),
          ],
        ),
        (
          350.0,
          [
            (240.0, 0.0),
            (242.0, 44.0),
            (250.0, 59.0),
            (273.0, 63.0),
            (276.0, 50.0),
          ],
        ),
        (
          381.0,
          [
            (243.0, 0.0),
            (245.0, 42.0),
            (254.0, 57.0),
            (283.0, 62.0),
            (287.0, 50.0),
          ],
        ),
        (
          398.0,
          [
            (262.0, 0.0),
            (264.0, 40.0),
            (270.0, 54.0),
            (287.0, 58.0),
            (292.0, 46.0),
          ],
        ),
        (
          407.0,
          [
            (286.0, 0.0),
            (286.0, 38.0),
            (288.0, 50.0),
            (292.0, 53.0),
            (294.0, 42.0),
          ],
        ),
      ])
        [for (final (y, z) in row) _p(x, y, z)],
    ],
    _seat,
    mirror: true,
    sharp: {3},
    along: 8,
    across: 6,
    closed: true,
  );
  m.both((s) {
    // Grab rail.
    _side(
      m,
      s,
      const [
        (149, 215),
        (225, 230),
        (262, 251),
        (272, 262),
        (245, 256),
        (205, 239),
        (158, 222),
      ],
      (x, y) => 40 + (x - 150) * 0.17,
      _black,
      thickness: 11,
      bevel: 3,
      detail: 20,
    );
  });
  m.pipe(
    [_p(152, 217, 36), _p(149, 216, 18), _p(149, 216, -18), _p(152, 217, -36)],
    5,
    _black,
    flat: 0.8,
  );
}

void _tail(Modeler m) {
  m.part('tail');
  m.patch(
    [
      for (final (x, row) in const [
        (
          155.0,
          [
            (239.0, 0.0),
            (239.0, 22.0),
            (241.0, 29.0),
            (244.0, 26.0),
            (246.0, 0.0),
          ],
        ),
        (
          180.0,
          [
            (241.0, 0.0),
            (242.0, 32.0),
            (247.0, 39.0),
            (258.0, 33.0),
            (262.0, 0.0),
          ],
        ),
        (
          215.0,
          [
            (245.0, 0.0),
            (247.0, 41.0),
            (258.0, 50.0),
            (278.0, 41.0),
            (284.0, 0.0),
          ],
        ),
        (
          260.0,
          [
            (256.0, 0.0),
            (257.0, 49.0),
            (275.0, 60.0),
            (302.0, 48.0),
            (308.0, 0.0),
          ],
        ),
        (
          310.0,
          [
            (264.0, 0.0),
            (265.0, 58.0),
            (291.0, 69.0),
            (330.0, 54.0),
            (337.0, 0.0),
          ],
        ),
        (
          350.0,
          [
            (271.0, 0.0),
            (273.0, 62.0),
            (307.0, 76.0),
            (353.0, 60.0),
            (360.0, 0.0),
          ],
        ),
        (
          382.0,
          [
            (286.0, 0.0),
            (288.0, 64.0),
            (326.0, 80.0),
            (369.0, 66.0),
            (374.0, 0.0),
          ],
        ),
        (
          420.0,
          [
            (316.0, 0.0),
            (317.0, 68.0),
            (341.0, 84.0),
            (366.0, 74.0),
            (370.0, 0.0),
          ],
        ),
        (
          461.0,
          [
            (351.0, 0.0),
            (352.0, 76.0),
            (356.0, 86.0),
            (361.0, 82.0),
            (362.0, 0.0),
          ],
        ),
      ])
        [for (final (y, z) in row) _p(x, y, z)],
    ],
    _paint,
    mirror: true,
    sharp: {1, 2, 3},
    along: 7,
    across: 6,
    closed: true,
  );
  m.both((s) {
    // Tail lamps on the sloping rear face.
    V3 face(double z, double t, double h) =>
        _p(160 + t * 50 - h * 0.6, 249 + t * 33 - z.abs() * 0.06 + h * 0.8, z);
    m.panel(
      [
        (9 * s, 0.02),
        (28 * s, 0.03),
        (39 * s, 0.99),
        (21 * s, 0.99),
        (17 * s, 0.64),
        (11 * s, 0.52),
      ],
      (u, v, h) => face(u, v, h + 2.5),
      7,
      _black,
      corner: 0,
      bevel: 0.01,
    );
    m.panel(
      [
        (11 * s, 0.08),
        (27 * s, 0.09),
        (36.5 * s, 0.93),
        (22.5 * s, 0.93),
        (19 * s, 0.6),
        (13 * s, 0.48),
      ],
      (u, v, h) => face(u, v, h + 3.3),
      7,
      _tailLamp,
      corner: 0,
      bevel: 0.01,
    );
  });
}

void _plateHanger(Modeler m) {
  m.part('plate');
  m.both((s) {
    _side(
      m,
      s,
      const [
        (140, 300),
        (215, 295),
        (222, 291),
        (266, 315),
        (212, 316),
        (165, 316),
        (135, 330),
      ],
      (_, _) => 20,
      _black,
      thickness: 5,
      holes: const [
        [(172, 309), (180, 303), (190, 309)],
        [(193, 303), (203, 302), (198, 309)],
        [(206, 309), (214, 300), (226, 303), (232, 309)],
      ],
    );
    // Turn signal.
    m.rod(_p(128, 312, 18 * s), _p(128, 312, 54 * s), 4.5, _black);
    m.pipe(
      [
        _p(128, 312, 52 * s),
        _p(128, 311, 66 * s),
        _p(128, 311, 84 * s),
        _p(128, 312, 98 * s),
      ],
      9,
      _lens,
      taper: (t) =>
          math.sqrt(math.max(0.02, 1 - math.pow(2 * t - 0.8, 2) * 0.68)) * 0.9,
      flat: 1,
    );
    // Side reflector.
    m.rod(_p(114, 346, 34 * s), _p(114, 346, 38 * s), 16, _black);
    m.rod(_p(114, 346, 37 * s), _p(114, 346, 40 * s), 14, _amber);
  });
  m.slab(
    [
      for (final (x, y) in const [
        (72, 296),
        (140, 298),
        (166, 303),
        (166, 315),
        (135, 322),
        (130, 332),
        (96, 328),
        (96, 310),
        (72, 308),
      ])
        (x - 655.0, 765.0 - y),
    ],
    -19,
    19,
    _black,
    bevel: 3,
  );
  m.slab(
    [
      for (final (x, y) in const [
        (100, 325),
        (126, 330),
        (124, 342),
        (84, 378),
        (72, 382),
        (74, 372),
        (94, 348),
      ])
        (x - 655.0, 765.0 - y),
    ],
    -15,
    15,
    _black,
  );
  m.box(_p(107, 338), const V3(6, 5, 38), _black);
  // Rear reflector.
  m.box(_p(70, 316), const V3(3, 8, 22), _red, bevel: 1);
  m.part('number', whole: true);
  _numberPlate(m, _p(76, 353), const V3(22, 40, 0).unit, -1, 1);
}

void _frameBeams(Modeler m) {
  m.both((s) {
    m.part('beam');
    double z(double x, double y) =>
        84 - _clamp0(y - 480) * 0.06 + _clamp0(x - 640) * 0.06;
    _side(
      m,
      s,
      const [
        (738, 358),
        (792, 385),
        (802, 395),
        (794, 406),
        (700, 446),
        (640, 480),
        (616, 494),
        (611, 530),
        (603, 560),
        (600, 592),
        (560, 592),
        (552, 555),
        (550, 470),
        (570, 450),
        (655, 405),
        (700, 378),
      ],
      z,
      _frame,
      thickness: 22,
      bevel: 3,
      corner: 4,
      detail: 20,
    );
    _side(
      m,
      s,
      const [
        (620, 438),
        (632, 428),
        (662, 412),
        (692, 419),
        (684, 428),
        (630, 446),
      ],
      (x, y) => z(x, y) + 1.4,
      _black,
      thickness: 3,
      bevel: 1.2,
      corner: 4,
    );
    // Pivot plug, set in a ring.
    m.lathe(
      _p(593, 548),
      [
        (76 * s, 16), (84 * s, 15), (85.5 * s, 13.5), (85.5 * s, 11), //
        (83 * s, 10), (83 * s, 4), (85 * s, 3.4), (85 * s, 0),
      ],
      _black,
      crease: 28,
    );
    m.rod(_p(530, 594, 88 * s), _p(528, 593, 104 * s), 6, _black);
    m.pipe(
      [_p(528, 592, 100 * s), _p(526, 590, 118 * s), _p(524, 589, 138 * s)],
      8.5,
      Finish(_rubber.color, rough: 0.75, kind: Kind.grip),
      flat: 1,
      segments: 10,
    );
    // Rear brake pedal.
    if (s < 0) return;
    m.pipe(
      [
        _p(535, 604, 92 * s),
        _p(570, 607, 98 * s),
        _p(605, 602, 100 * s),
        _p(618, 601, 100 * s),
      ],
      3.6,
      _black,
    );
    m.rod(_p(618, 601, 98 * s), _p(618, 601, 122 * s), 4.6, _rubber);
  });
  _pivotArea(m);
}

void _engineParts(Modeler m) {
  m.part('crankcase');
  List<P2> flat(List<P2> p) => [for (final (x, y) in p) (x - 655, 765 - y)];
  // Crankcase.
  m.slab(
    flat(const [
      (602, 520),
      (640, 505),
      (710, 505),
      (755, 545),
      (765, 590),
      (735, 618),
      (625, 618),
      (600, 600),
    ]),
    -64,
    64,
    _engine,
    bevel: 6,
    corner: 10,
  );
  m.part('cylinder', whole: true);
  // Cylinder, head and head cover, leaning forwards.
  m.slab(
    flat(const [(688, 458), (760, 440), (770, 520), (702, 526)]),
    -46,
    46,
    _engine,
    bevel: 4,
  );
  for (var i = 0; i < 5; i++) {
    m.box(
      _p(734 + i * 1.5, 512 - i * 11.0),
      const V3(38, 2, 50),
      _engine,
      turn: 0.2,
      bevel: 0.8,
    );
  }
  m.slab(
    flat(const [(680, 420), (775, 398), (788, 438), (690, 462)]),
    -54,
    54,
    _engine,
    bevel: 5,
  );
  m.both((s) {
    m.part('cylinder', whole: true);
    // Ribs and bolts on the side of the cylinder.
    _side(
      m,
      s,
      const [(700, 448), (748, 436), (756, 512), (712, 518)],
      (_, _) => 56,
      _engine,
      thickness: 12,
      bevel: 3,
      holes: const [
        [(714, 458), (730, 454), (722, 474)],
        [(735, 454), (743, 452), (746, 474), (728, 480)],
        [(712, 468), (722, 484), (716, 502)],
        [(728, 490), (744, 484), (746, 504), (722, 508)],
      ],
    );
    for (final (x, y) in const [
      (755.0, 438.0),
      (772.0, 423.0),
      (791.0, 418.0),
      (679.0, 505.0),
      (750.0, 520.0),
      (683.0, 513.0),
    ]) {
      m.bolt(_p(x, 0).x, _p(0, y).y, 60 * s, s, _steel, 4);
    }
    // Throttle body, starter motor and their cables, above the crankcase.
    m.rod(_p(640, 470, 18 * s), _p(690, 452, 18 * s), 17, _engine);
    m.rod(_p(656, 486, 20 * s), _p(656, 486, 54 * s), 15, _black);
    m.rod(_p(656, 486, 54 * s), _p(656, 486, 57 * s), 5, _amber);
    m.box(_p(628, 506, 40 * s), const V3(14, 6, 10), _gray, turn: 0.35);
    m.pipe(
      [
        _p(615, 530, 60 * s),
        _p(622, 505, 62 * s),
        _p(645, 496, 60 * s),
        _p(676, 500, 56 * s),
        _p(690, 480, 52 * s),
      ],
      2.4,
      _rubber,
    );
    m.pipe(
      [
        _p(600, 470, 40 * s),
        _p(630, 452, 46 * s),
        _p(672, 458, 50 * s),
        _p(700, 430, 50 * s),
      ],
      3,
      _rubber,
    );

    m.part('crankcase');
    if (s > 0) {
      // Clutch and generator covers, in steps.
      m.lathe(
        _p(658, 553),
        [
          (55 * s, 60),
          (66 * s, 58),
          (76 * s, 52),
          (80 * s, 48),
          (81 * s, 40),
          (78.5 * s, 37),
          (78.5 * s, 30),
          (81 * s, 27),
          (82 * s, 22),
          (82 * s, 0),
        ],
        _engine,
        segments: 56,
        crease: 28,
      );
      m.lathe(
        _p(658, 553),
        [(81 * s, 10.5), (83.2 * s, 11), (83.2 * s, 14.5), (81 * s, 15)],
        _steel,
        segments: 40,
        crease: 28,
      );
      _side(
        m,
        s,
        const [
          (600, 590),
          (610, 545),
          (640, 600),
          (690, 606),
          (712, 560),
          (700, 512),
          (735, 545),
          (748, 580),
          (728, 618),
          (622, 616),
        ],
        (_, _) => 70,
        _engine,
        thickness: 12,
        bevel: 3,
        corner: 6,
      );
      m.lathe(
        _p(722, 598),
        [
          (60 * s, 15),
          (74 * s, 14),
          (76 * s, 12),
          (76 * s, 9),
          (73 * s, 8),
          (73 * s, 0),
        ],
        _engine,
        crease: 28,
      );
      m.lathe(
        _p(746, 558),
        [(58 * s, 18), (74 * s, 16), (77 * s, 13), (77 * s, 0)],
        _black,
        crease: 28,
      );
      for (final (x, y) in const [
        (713.0, 533.0),
        (724.0, 553.0),
        (726.0, 571.0),
        (712.0, 583.0),
        (731.0, 588.0),
        (700.0, 608.0),
        (713.0, 615.0),
        (610.0, 569.0),
        (742.0, 543.0),
        (758.0, 577.0),
        (762.0, 545.0),
        (640.0, 611.0),
      ]) {
        m.bolt(_p(x, 0).x, _p(0, y).y, 69 * s, s, _steel, 3.2);
      }
      for (var i = 0; i < 3; i++) {
        m.box(
          _p(662, 598 + i * 6.0, 72 * s),
          V3(24.0 - i * 2, 1.6, 4),
          _black,
          turn: -0.06,
          bevel: 0.6,
        );
      }
      m.rod(_p(627, 598, 64 * s), _p(627, 598, 76 * s), 7, _gray);
    } else {
      _leftCases(m);
    }
    m.part('cylinder', whole: true);
    // Coolant hose.
    m.pipe(
      [
        _p(764, 430, 44 * s),
        _p(785, 440, 60 * s),
        _p(792, 470, 64 * s),
        _p(784, 505, 62 * s),
        _p(776, 530, 56 * s),
        _p(760, 552, 56 * s),
      ],
      8,
      _rubber,
    );

    m.part('cowl');
    // Radiator cowl.
    _side(
      m,
      s,
      const [
        (800, 400),
        (820, 412),
        (897, 411),
        (892, 424),
        (880, 450),
        (830, 512),
        (800, 508),
        (792, 480),
        (798, 440),
      ],
      (x, y) => 78 - _clamp0(y - 440) * 0.12,
      _black,
      thickness: 14,
      bevel: 3,
      detail: 20,
    );
    _side(
      m,
      s,
      const [(822, 416), (893, 416), (878, 449), (852, 444)],
      (x, y) => 81,
      _slate,
      thickness: 6,
      bevel: 1.5,
    );
    _side(
      m,
      s,
      const [(832, 425), (850, 428), (846, 444), (828, 440)],
      (_, _) => 83.5,
      _gray,
      thickness: 5,
    );
    m.bolt(_p(810, 0).x, _p(0, 492).y, 72 * s, s, _steel, 4);
  });
  // Coolant tank level window.
  _side(
    m,
    1,
    const [(812, 434), (822, 436), (816, 452), (806, 450)],
    (_, _) => 79.5,
    const Finish(V3(0.03, 0.3, 0.1), rough: 0.2),
    thickness: 2,
    bevel: 0.6,
    corner: 2,
  );
  m.part('radiator', whole: true);
  // Radiator core.
  m.slab(
    flat(const [(826, 415), (856, 415), (846, 505), (816, 505)]),
    -62,
    62,
    const Finish(
      V3(0.05, 0.05, 0.055),
      rough: 0.5,
      metal: 0.5,
      kind: Kind.mesh,
    ),
  );
}

void _bellyAndExhaust(Modeler m) {
  m.part('header', whole: true);
  // Header pipe, down the front of the engine into the box below it.
  m.pipe(
    [
      _p(776, 455),
      _p(806, 478, 10),
      _p(815, 520, 18),
      _p(812, 570, 20),
      _p(798, 615, 14),
      _p(760, 640, 6),
      _p(690, 648),
      _p(600, 640),
    ],
    12,
    const Finish(V3(0.12, 0.11, 0.105), rough: 0.35, metal: 0.8),
    segments: 18,
  );
  m.part('exhaust', whole: true);
  m.slab(
    [
      for (final (x, y) in const [
        (464, 590),
        (500, 580),
        (598, 588),
        (604, 640),
        (592, 660),
        (500, 657),
        (486, 650),
        (470, 616),
      ])
        (x - 655.0, 765.0 - y),
    ],
    -50,
    62,
    _black,
    bevel: 9,
    corner: 10,
  );
  // The outlet on the right, with its shield.
  m.rod(_p(570, 615, 66), _p(594, 660, 74), 14, _black);
  m.lathe(
    _p(594, 660, 74),
    const [(-6, 14.5), (3, 14.5), (3, 11), (-14, 10)],
    _gray,
    axis: const V3(24, -45, 8),
    crease: 28,
  );
  _side(
    m,
    1,
    const [(556, 606), (584, 602), (592, 630), (566, 634)],
    (_, _) => 78,
    _frame,
    thickness: 8,
  );
  m.bolt(_p(565, 0).x, _p(0, 624).y, 78, 1, _steel, 5);
  m.part('belly');
  m.both((s) {
    _side(
      m,
      s,
      const [
        (608, 612),
        (655, 622),
        (712, 630),
        (742, 606),
        (763, 588),
        (797, 632),
        (760, 644),
        (735, 655),
        (718, 664),
        (690, 656),
        (640, 650),
        (615, 632),
      ],
      (x, y) => 74 - _clamp0(y - 625) * 0.55 - _clamp0(x - 720) * 0.12,
      _paint,
      thickness: 7,
      bevel: 2,
      detail: 12,
    );
    m.bolt(_p(646, 0).x, _p(0, 633).y, 70 * s, s, _steel, 4);
    m.bolt(_p(772, 0).x, _p(0, 598).y, 68 * s, s, _steel, 4);
  });
}

void _rearEnd(Modeler m) {
  m.part('swingarm');
  final hub = _p(_rear.$1, _rear.$2);
  m.both((s) {
    // Swingarm, axle plate and chain adjuster.
    _side(
      m,
      s,
      const [
        (236, 586),
        (262, 578),
        (440, 550),
        (585, 545),
        (600, 570),
        (590, 588),
        (440, 592),
        (290, 612),
        (262, 622),
        (238, 612),
      ],
      (x, y) => 64 + _clamp0(x - 300) * 0.03,
      _black,
      thickness: 13,
      bevel: 4,
      corner: 5,
      detail: 40,
    );
    m.rod(_p(266, 600, 60 * s), _p(266, 600, 69 * s), 15, _black);
    m.rod(_p(266, 600, 68 * s), _p(266, 600, 76 * s), 9, _steel, segments: 6);
    // The struts that carry the tyre hugger.
    _side(
      m,
      s,
      const [
        (140, 498),
        (152, 488),
        (244, 572),
        (258, 592),
        (240, 612),
        (222, 596),
        (214, 574),
      ],
      (_, _) => 66,
      _slate,
      thickness: 8,
      bevel: 2.5,
    );
    _side(
      m,
      s,
      const [
        (172, 480),
        (184, 468),
        (286, 538),
        (300, 560),
        (262, 586),
        (246, 576),
        (268, 552),
      ],
      (_, _) => 63,
      _slate,
      thickness: 8,
      bevel: 2.5,
    );
    // The raised shape over the swingarm. The left has a chain guard instead.
    if (s > 0) {
      _side(
        m,
        s,
        const [
          (320, 575),
          (385, 508),
          (400, 492),
          (440, 512),
          (470, 545),
          (440, 556),
        ],
        (_, _) => 60,
        _black,
        thickness: 8,
        bevel: 2,
      );
    }
  });
  m.part('pivot', whole: true);
  m.slab(
    [
      for (final (x, y) in const [
        (440, 552),
        (590, 545),
        (598, 586),
        (440, 590),
      ])
        (x - 655.0, 765.0 - y),
    ],
    -60,
    60,
    _black,
    bevel: 4,
  );

  void hugger(List<(double, double, double, double)> rows) => m.patch(
    [
      for (final (degrees, r, half, drop) in rows)
        () {
          final a = degrees * math.pi / 180;
          V3 at(double radius, double z) =>
              hub + V3(radius * math.cos(a), radius * math.sin(a), z);
          return [
            at(r, 0),
            at(r - 1, half * 0.5),
            at(r - drop * 0.3, half * 0.88),
            at(r - drop, half),
            at(r - drop - 2, half - 2.5),
            at(r - drop * 0.35 - 4, half * 0.8),
            at(r - 4, 0),
          ];
        }(),
    ],
    _slate,
    mirror: true,
    sharp: {0, 2, 3},
    along: 7,
  );
  m.part('hugger');
  hugger(const [
    (181.0, 192.0, 34.0, 5.0),
    (175.0, 193.0, 46.0, 12.0),
    (160.0, 193.0, 54.0, 24.0),
    (142.0, 190.0, 58.0, 30.0),
    (125.0, 186.0, 56.0, 26.0),
    (110.0, 182.0, 46.0, 14.0),
    (101.0, 180.0, 22.0, 4.0),
  ]);
  m.part('rearGuard');
  hugger(const [
    (95.0, 202.0, 10.0, 3.0),
    (88.0, 198.0, 32.0, 14.0),
    (75.0, 194.0, 48.0, 28.0),
    (58.0, 194.0, 52.0, 34.0),
    (42.0, 198.0, 52.0, 32.0),
    (28.0, 204.0, 48.0, 22.0),
  ]);

  m.part('hugger');
  // Raised panels and a bolt on the back of the hugger.
  V3 onHugger(double z, double degrees, double h) {
    final a = degrees * math.pi / 180;
    final t = (degrees - 125) / 50;
    final r = 187.5 + 6.5 * (t * 1.6).clamp(0, 1) - 0.0042 * z * z + h;
    return hub + V3(r * math.cos(a), r * math.sin(a), z);
  }

  m.panel(
    const [(-37, 122), (37, 122), (33, 133), (-33, 133)],
    (u, v, h) => onHugger(u, v, h + 4),
    5,
    _slate,
    bevel: 0.8,
    corner: 2,
    detail: 7,
  );
  m.panel(
    const [(-30, 138), (0, 135), (30, 138), (26, 178), (-26, 178)],
    (u, v, h) => onHugger(u, v, h + 4),
    5,
    _slate,
    bevel: 0.8,
    corner: 2,
    detail: 7,
  );
  m.rod(onHugger(0, 127.5, 2), onHugger(0, 127.5, 6), 5, _black);

  m.part('swingarm');
  // Rear caliper on the right.
  _side(
    m,
    1,
    const [(292, 528), (330, 520), (346, 540), (330, 566), (298, 560)],
    (_, _) => 60,
    _engine,
    thickness: 26,
    bevel: 4,
    corner: 6,
  );
  m.rod(_p(318, 543, 58), _p(318, 543, 64), 11, _black);

  _chainSide(m);
}

// The area around the swingarm pivot comes from a close-up of the left side.
// These turn its pixels into those of the main side view.
P2 _l(double x, double y) => (680 - 1.03 * x, 336.5 + 1.045 * y);
List<P2> _ls(List<P2> points) => [for (final (x, y) in points) _l(x, y)];
V3 _lp(double x, double y, double z) {
  final (a, b) = _l(x, y);
  return _p(a, b, z);
}

/// A bolt sunk in a round boss.
void _boss(Modeler m, double x, double y, double z, double s, double r) {
  final at = _lp(x, y, 0);
  m.lathe(
    at,
    [
      ((z - 10) * s, r), (z * s, r), ((z + 1.5) * s, r - 1.5), //
      ((z + 1.5) * s, r * 0.62), ((z - 1) * s, r * 0.58), ((z - 1) * s, 0),
    ],
    _black,
    segments: 28,
    crease: 28,
  );
  m.bolt(at.x, at.y, (z - 1) * s, s, _steel, r * 0.42);
}

/// What sits round the swingarm pivot on both sides: the passenger's foot peg
/// hanger, the rider's bracket with its heel guard, and the shock absorber.
void _pivotArea(Modeler m) {
  m.part('hanger');
  m.both((s) {
    // Cast hanger: two arms that meet at the foot peg.
    double hang(double x, double y) => 78 + _clamp0(y - 430) * 0.1;
    final hanger = _ls(const [
      (200, 70), (210, 78), (262, 137), (280, 150), (268, 174), (252, 162), //
      (232, 147), (148, 115), (140, 106), (148, 97), (157, 101), (215, 126),
      (229, 128), (234, 122), (192, 84), (191, 75),
    ]);
    _side(
      m,
      s,
      hanger,
      hang,
      _black,
      thickness: 11,
      bevel: 3,
      corner: 4,
      detail: 14,
    );
    // Raised ribs along both arms.
    for (final rib in [
      [(206.0, 84.0), (254.0, 138.0), (266.0, 152.0)],
      [(158.0, 113.0), (232.0, 142.0), (250.0, 152.0)],
    ]) {
      m.pipe(
        [for (final (x, y) in rib) _lp(x, y, s * (hang(0, _l(x, y).$2) + 0.5))],
        2,
        _slate,
        smooth: false,
        segments: 8,
      );
    }
    _boss(m, 200, 78, 81, s, 9);
    _boss(m, 148, 106, 83, s, 9);
    // Folded foot peg: a channel with a ribbed rubber pad and an end cap.
    _side(
      m,
      s,
      _ls(const [
        (258, 160),
        (296, 117),
        (306, 112),
        (311, 119),
        (308, 129),
        (276, 173),
        (264, 172),
      ]),
      (_, _) => 98,
      _black,
      thickness: 11,
      bevel: 2.5,
      corner: 3,
    );
    m.pipe(
      [_lp(270, 162, 99 * s), _lp(302, 122, 99 * s)],
      5,
      Finish(_rubber.color, rough: 0.75, kind: Kind.grip),
      smooth: false,
    );
    for (var i = 0; i < 6; i++) {
      m.box(
        _lp(272 + i * 5.2, 158 - i * 6.6, 103 * s),
        const V3(1.1, 5, 2),
        _slate,
        turn: -0.9 * 1,
        bevel: 0.5,
      );
    }
    m.rod(_lp(305, 118, 88 * s), _lp(305, 118, 102 * s), 6, _black);
    m.rod(_lp(264, 164, 78 * s), _lp(264, 164, 102 * s), 7, _black);
    m.bolt(_lp(264, 164, 0).x, _lp(264, 164, 0).y, 102 * s, s, _steel, 3.4);

    // The plate under the tail, with the grab point.
    _side(
      m,
      s,
      _ls(const [
        (240, 34),
        (292, 33),
        (270, 49),
        (266, 58),
        (252, 62),
        (228, 68),
        (219, 83),
        (208, 80),
        (212, 60),
      ]),
      (_, _) => 80,
      _black,
      thickness: 6,
      bevel: 1.5,
    );
    m.rod(_lp(252, 45, 76 * s), _lp(252, 45, 85 * s), 8.5, _gray);

    // Rider's foot peg bracket, with a triangular window.
    _side(
      m,
      s,
      _ls(const [
        (119, 166),
        (129, 172),
        (128, 210),
        (139, 221),
        (142, 229),
        (129, 237),
        (128, 246),
        (118, 252),
        (109, 246),
        (100, 235),
        (88, 233),
        (85, 224),
        (92, 215),
        (101, 204),
        (110, 174),
      ]),
      (_, _) => 91,
      _black,
      thickness: 9,
      bevel: 2.5,
      corner: 4,
      holes: [
        _ls(const [(116, 192), (117, 226), (105, 217), (106, 209)]),
      ],
    );
    _boss(m, 119, 176, 92.5, s, 9);
    _boss(m, 94, 226, 92.5, s, 9);
    _boss(m, 118, 242, 92.5, s, 9.5);
    // Cast lug behind it.
    _side(
      m,
      s,
      _ls(const [(124, 208), (137, 220), (134, 229), (124, 233)]),
      (_, _) => 93,
      _gray,
      thickness: 5,
      bevel: 1.2,
      corner: 2,
    );
    // Heel guard: a swept blade with a slot, curling away from the boot.
    double heel(double x, double y) => 90 - _clamp0(525 - x) * 0.13;
    _side(
      m,
      s,
      _ls(const [
        (138, 230),
        (140, 214),
        (149, 199),
        (165, 190),
        (192, 189),
        (201, 195),
        (198, 204),
        (184, 217),
        (170, 227),
        (148, 232),
      ]),
      heel,
      _slate,
      thickness: 8,
      bevel: 3,
      corner: 2.5,
      detail: 10,
      holes: [
        _ls(const [
          (154, 220),
          (161, 208),
          (172, 203),
          (189, 202),
          (172, 217),
          (159, 222),
        ]),
      ],
    );
    _side(
      m,
      s,
      _ls(const [(150, 223), (159, 204), (192, 198), (175, 221)]),
      (x, y) => heel(x, y) - 5,
      _black,
      thickness: 3,
      bevel: 0.6,
    );

    // Lug and hose where the subframe meets the frame.
    _side(
      m,
      s,
      _ls(const [(104, 109), (142, 97), (152, 112), (148, 123), (126, 121)]),
      (_, _) => 70,
      _black,
      thickness: 14,
      bevel: 2,
    );
    m.bolt(_lp(125, 109, 0).x, _lp(125, 109, 0).y, 70 * s, s, _slate, 4.5);
    m.pipe(
      [_lp(134, 118, 62 * s), _lp(142, 130, 64 * s), _lp(149, 143, 60 * s)],
      5,
      _rubber,
    );
  });

  m.part('shock', whole: true);
  // Shock absorber: damper, collars, a thick red spring and the lower clevis.
  final top = _p(514, 408);
  final bottom = _p(478, 535);
  V3 on(double t) => V3.lerp(top, bottom, t);
  m.rod(on(0), on(0.2), 17, _black);
  m.rod(on(0.15), on(0.5), 8, _chrome);
  m.rod(on(0.4), on(0.78), 12.5, _gray);
  m.rod(on(0.72), on(0.77), 21, _black);
  m.rod(on(0.78), on(0.82), 20, _steel);
  for (var i = 0; i < 5; i++) {
    m.rod(on(0.83 + i * 0.022), on(0.838 + i * 0.022), 16, _engine);
  }
  m.rod(on(0.82), on(1), 14, _black);
  m.rod(on(1) + const V3(0, 0, -24), on(1) + const V3(0, 0, 24), 10, _engine);
  final along = (bottom - top).unit;
  final across = along.cross(const V3(0, 0, 1));
  m.pipe(
    [
      for (var i = 0; i <= 90; i++)
        V3.lerp(top, bottom, 0.16 + 0.56 * i / 90) +
            across * (20 * math.cos(i / 18 * 2 * math.pi)) +
            const V3(0, 0, 1) * (20 * math.sin(i / 18 * 2 * math.pi)),
    ],
    4.8,
    _red,
    steps: 2,
    segments: 10,
  );
  // The rear brake fluid bottle, half full, and its hose.
  m.rod(
    _p(478, 440, 48),
    _p(462, 452, 48),
    11,
    const Finish(V3(0.62, 0.42, 0.4), rough: 0.18),
  );
  m.rod(_p(484, 435.5, 48), _p(477, 441, 48), 12, _black);
  m.pipe(
    [_p(462, 452, 48), _p(452, 470, 50), _p(456, 500, 54), _p(480, 540, 60)],
    2.6,
    _rubber,
  );
  // Rubber flap that keeps spray off the shock.
  m.slab(
    [
      for (final (x, y) in _ls(const [
        (122, 140),
        (134, 146),
        (152, 186),
        (130, 190),
      ]))
        (x - 655, 765 - y),
    ],
    -34,
    34,
    _rubber,
  );
}

/// The left of the engine: generator cover, and the cover of the front
/// sprocket behind it.
void _leftCases(Modeler m) {
  double plate(double x, double y) => 69;
  _side(
    m,
    -1,
    const [
      (604, 520),
      (640, 504),
      (715, 498),
      (752, 520),
      (768, 575),
      (738, 618),
      (625, 618),
      (602, 600),
    ],
    plate,
    _engine,
    thickness: 14,
    bevel: 4,
    corner: 8,
  );
  m.lathe(
    _p(710, 552),
    const [
      (-55, 54), (-70, 53), (-78, 49), (-82, 44), (-83, 38), //
      (-80.5, 35), (-80.5, 29), (-83, 26), (-84, 20), (-84, 0),
    ],
    _engine,
    segments: 56,
    crease: 28,
  );
  m.lathe(
    _p(710, 552),
    const [(-83, 10), (-85.2, 10.5), (-85.2, 13.5), (-83, 14)],
    _steel,
    segments: 40,
    crease: 28,
  );
  // Sprocket cover: a raised horseshoe round a sunken panel.
  _side(
    m,
    -1,
    _ls(const [
      (62, 160),
      (30, 169),
      (16, 184),
      (13, 204),
      (25, 222),
      (46, 232),
      (72, 241),
      (66, 215),
      (64, 190),
    ]),
    (_, _) => 80,
    _slate,
    thickness: 14,
    bevel: 1.4,
    corner: 5,
    holes: [
      _ls(const [(58, 178), (38, 184), (30, 197), (37, 211), (59, 217)]),
    ],
  );
  _side(
    m,
    -1,
    _ls(const [(63, 175), (36, 181), (27, 197), (35, 214), (64, 220)]),
    (_, _) => 74.5,
    _engine,
    thickness: 5,
    bevel: 1,
  );
  for (final (x0, y0, x1, y1) in const [
    (36.0, 188.0, 42.0, 183.0),
    (46.0, 182.0, 54.0, 180.0),
    (34.0, 201.0, 39.0, 209.0),
    (44.0, 212.0, 54.0, 215.0),
  ]) {
    m.pipe(
      [_lp(x0, y0, -75), _lp(x1, y1, -75)],
      0.9,
      _black,
      smooth: false,
      segments: 6,
    );
  }
  for (final (x, y) in const [
    (26.0, 168.0),
    (10.0, 195.0),
    (20.0, 220.0),
    (48.0, 234.0),
    (20.0, 253.0),
    (-25.0, 250.0),
    (-62.0, 170.0),
    (-80.0, 215.0),
    (-30.0, 155.0),
    (-62.0, 252.0),
  ]) {
    final at = _lp(x, y, 0);
    m.rod(V3(at.x, at.y, -62), V3(at.x, at.y, -73), 7, _engine);
    m.bolt(at.x, at.y, -73, -1, _steel, 3.6);
  }
  // Wires above the cover.
  m.pipe(
    [
      _lp(28, 132, -50),
      _lp(34, 148, -58),
      _lp(30, 160, -62),
      _lp(12, 166, -60),
    ],
    2,
    _rubber,
  );
  m.pipe(
    [_lp(50, 140, -48), _lp(44, 150, -56), _lp(48, 160, -62)],
    2.4,
    _rubber,
  );
  m.rod(_lp(35, 154, -50), _lp(35, 154, -60), 4, _steel);
}

/// [count] points round a circle, as the outline of a hole.
List<P2> _ring(double r, int count, [double x = 0, double y = 0]) => [
  for (var i = 0; i < count; i++)
    (
      x + r * math.cos(i / count * 2 * math.pi),
      y + r * math.sin(i / count * 2 * math.pi),
    ),
];

/// Everything on the chain side: sprockets, chain, guard, gear linkage, side
/// stand, and the label on the swingarm.
void _chainSide(Modeler m) {
  const z = -54.0;
  const big = 58.0;
  const small = 21.0;
  final hub = _p(_rear.$1, _rear.$2, z);
  final drive = _p(590, 565, z);

  // It turns with the wheel.
  m.part('rearWheel');
  // Rear sprocket: 40 teeth and lightening holes.
  m.panel(
    [
      for (var i = 0; i < 40; i++)
        for (final (turn, r) in const [
          (0.0, -3.5),
          (0.3, -2.5),
          (0.45, 3.0),
          (0.6, 3.0),
          (0.75, -2.5),
        ])
          (
            (big + r) * math.cos((i + turn) / 40 * 2 * math.pi),
            (big + r) * math.sin((i + turn) / 40 * 2 * math.pi),
          ),
    ],
    (u, v, h) => hub + V3(u, v, -h - 1.5),
    3,
    _gray,
    bevel: 0.3,
    corner: 0,
    holes: [
      _ring(22, 20).reversed.toList(),
      for (var i = 0; i < 10; i++)
        _ring(
          i.isEven ? 6.5 : 3.6,
          8,
          40 * math.cos(i / 10 * 2 * math.pi),
          40 * math.sin(i / 10 * 2 * math.pi),
        ),
    ],
  );
  m.lathe(hub, const [(4, 0), (4, 26), (-4, 25), (-6, 22), (-6, 0)], _gray);
  m.part('swingarm');
  m.rod(
    drive + const V3(0, 0, 3),
    drive + const V3(0, 0, -3),
    small - 3,
    _steel,
  );

  // The chain, link by link. Two straight runs and two arcs.
  final path = <V3>[];
  final ahead = drive - hub;
  final tilt = math.atan2(ahead.y, ahead.x);
  final splay = math.acos((big - small) / ahead.length);
  V3 rim(V3 c, double r, double a) =>
      c + V3(r * math.cos(a), r * math.sin(a), 0);
  for (var i = 0; i <= 40; i++) {
    path.add(rim(hub, big, tilt + splay + (2 * math.pi - 2 * splay) * i / 40));
  }
  for (var i = 0; i <= 20; i++) {
    path.add(rim(drive, small, tilt - splay + 2 * splay * i / 20));
  }
  path.add(path.first);
  final lengths = <double>[0];
  for (var i = 1; i < path.length; i++) {
    lengths.add(lengths.last + (path[i] - path[i - 1]).length);
  }
  final count = (lengths.last / 9.1 / 2).round() * 2;
  V3 along(double d) {
    final t = d % lengths.last;
    var i = 1;
    while (lengths[i] < t) {
      i++;
    }
    return V3.lerp(
      path[i - 1],
      path[i],
      (t - lengths[i - 1]) / math.max(lengths[i] - lengths[i - 1], 1e-6),
    );
  }

  const chain = Finish(V3(0.36, 0.35, 0.33), rough: 0.34, metal: 0.6);
  final pitch = lengths.last / count;
  for (var i = 0; i < count; i++) {
    final a = along(i * pitch);
    final b = along((i + 1) * pitch);
    final x = (b - a).unit;
    final y = V3(-x.y, x.x, 0);
    // A plate with a waist, on each side of the rollers.
    const half = [(-4.1, 0.0), (-2.6, 3.4), (0.4, 3.9), (3.0, 2.9)];
    final outline = <P2>[
      for (final (u, v) in half) (u, v),
      (pitch / 2, 2.5),
      for (final (u, v) in half.reversed) (pitch - u, v),
      for (final (u, v) in half.skip(1)) (pitch - u, -v),
      (pitch / 2, -2.5),
      for (final (u, v) in half.reversed.take(3)) (u, -v),
    ];
    for (final side in const [-1.0, 1.0]) {
      final out = i.isEven ? 4.6 : 3.2;
      m.panel(
        outline,
        (u, v, h) => a + x * u + y * v + V3(0, 0, side * (out + h)),
        1.2,
        chain,
        bevel: 0.25,
        corner: 0,
      );
    }
    m.rod(
      a + const V3(0, 0, -5.6),
      a + const V3(0, 0, 5.6),
      1.7,
      _steel,
      segments: 8,
    );
    m.rod(
      a + const V3(0, 0, -3),
      a + const V3(0, 0, 3),
      2.9,
      chain,
      segments: 8,
    );
  }

  // Chain guard, with two windows.
  double guard(double x, double y) => 72 - _clamp0(x - 470) * 0.12;
  _side(
    m,
    -1,
    _ls(const [
      (160, 160),
      (230, 163),
      (290, 167),
      (360, 175),
      (415, 186),
      (436, 200),
      (428, 221),
      (360, 227),
      (300, 219),
      (243, 209),
      (200, 203),
      (186, 197),
      (178, 186),
      (161, 168),
    ]),
    guard,
    _slate,
    thickness: 5,
    bevel: 2,
    corner: 3,
    detail: 14,
    holes: [
      _ls(const [(240, 184), (281, 195), (293, 214), (243, 206)]),
      _ls(const [(303, 197), (320, 186), (394, 190), (402, 203), (330, 203)]),
    ],
  );
  // The fold line that runs along it, and its top edge.
  _side(
    m,
    -1,
    _ls(const [
      (208, 174),
      (240, 180),
      (284, 191),
      (298, 198),
      (284, 194),
      (240, 183),
    ]),
    (x, y) => guard(x, y) + 1.2,
    _black,
    thickness: 3,
    bevel: 0.4,
    corner: 1,
    detail: 14,
  );
  m.panel(
    _ls(const [
      (160, 158),
      (230, 161),
      (290, 165),
      (360, 173),
      (415, 184),
      (415, 188),
      (360, 177),
      (290, 169),
      (230, 165),
      (160, 162),
    ]),
    (u, v, h) => _p(u, v, -48 - h),
    1,
    _slate,
    bevel: 0.3,
    corner: 0,
  );
  m.patch(
    [
      for (final (x, y) in const [
        (160.0, 160.5),
        (230.0, 163.5),
        (290.0, 167.5),
        (360.0, 175.5),
        (415.0, 186.5),
      ])
        [_lp(x, y, -70), _lp(x, y - 1, -62), _lp(x, y, -48)],
    ],
    _slate,
    along: 3,
    across: 3,
  );
  for (final (x, y) in const [(308.0, 212.0), (355.0, 220.0)]) {
    final at = _lp(x, y, 0);
    m.rod(V3(at.x, at.y, -66), V3(at.x, at.y, -74), 5.5, _black);
    m.bolt(at.x, at.y, -74, -1, _slate, 3);
  }
  // Chain slider on top of the swingarm.
  m.box(_p(500, 548, z), const V3(60, 3, 8), _rubber, turn: 0.03);

  // Tyre pressure label: a thin frame with lines of print.
  const print = Finish(V3(0.3, 0.31, 0.33), rough: 0.5);
  double arm(double x, double y) => 64.5 + _clamp0(x - 300) * 0.03;
  P2 label(double u, double v) =>
      _l(296 + u * 40 - v * 2, 229 + u * 7 + v * 14);
  void mark(
    double u0,
    double v0,
    double u1,
    double v1, [
    List<List<P2>> holes = const [],
  ]) => _side(
    m,
    -1,
    [label(u0, v0), label(u1, v0), label(u1, v1), label(u0, v1)],
    arm,
    print,
    thickness: 1,
    bevel: 0.05,
    corner: 0,
    holes: holes,
  );
  mark(0, 0, 1, 1, [
    [
      label(0.025, 0.06),
      label(0.975, 0.06),
      label(0.975, 0.94),
      label(0.025, 0.94),
    ],
  ]);
  mark(0.18, 0.16, 0.82, 0.23);
  for (var row = 0; row < 3; row++) {
    for (final u in const [0.1, 0.42, 0.74]) {
      mark(u, 0.38 + row * 0.18, u + 0.16, 0.45 + row * 0.18);
    }
  }

  m.part('stand');
  // Gear lever: the arm, the knuckle, the adjustable rod and the toe piece.
  m.pipe(
    [_lp(118, 242, -96), _lp(92, 256, -96), _lp(67, 271, -95)],
    4.2,
    _slate,
    smooth: false,
    flat: 0.7,
  );
  m.rod(_lp(67, 271, -90), _lp(67, 271, -101), 6, _black);
  _side(
    m,
    -1,
    _ls(const [
      (46, 248),
      (56, 246),
      (62, 262),
      (68, 288),
      (62, 297),
      (54, 292),
      (54, 274),
      (46, 260),
    ]),
    (_, _) => 84,
    _black,
    thickness: 6,
  );
  for (final (x, y, r) in const [
    (55.0, 250.0, 3.0),
    (53.5, 259.0, 4.4),
    (62.0, 290.0, 4.0),
  ]) {
    m.bolt(_lp(x, y, 0).x, _lp(x, y, 0).y, -84, -1, _steel, r);
  }
  m.pipe([_lp(62, 290, -90), _lp(126, 264, -92)], 2, _steel, smooth: false);
  m.rod(_lp(64, 289, -90), _lp(80, 282.5, -90.6), 3.4, _black);
  m.rod(_lp(108, 271, -91.4), _lp(126, 264, -92), 3.4, _black);
  m.pipe(
    [_lp(50, 254, -86), _lp(38, 256, -92), _lp(2, 265, -96)],
    4,
    _steel,
    flat: 0.6,
  );
  m.rod(_lp(2, 265, -92), _lp(2, 265, -122), 5.5, _rubber);

  // Lower bracket, and the folded side stand with its spring and foot.
  _side(
    m,
    -1,
    _ls(const [
      (112, 246),
      (124, 247),
      (130, 266),
      (147, 276),
      (147, 290),
      (136, 290),
      (122, 276),
    ]),
    (_, _) => 86,
    _black,
    thickness: 8,
    bevel: 2,
  );
  _side(
    m,
    -1,
    _ls(const [(76, 268), (112, 268), (122, 284), (112, 304), (82, 304)]),
    (_, _) => 74,
    _frame,
    thickness: 10,
    bevel: 2.5,
  );
  for (final (x, y) in const [(88.0, 275.0), (110.0, 277.0), (100.0, 295.0)]) {
    _boss(m, x, y, 76, -1, 6.5);
  }
  m.pipe(
    [
      _lp(100, 296, -83),
      _lp(140, 296, -84),
      _lp(182, 294, -85),
      _lp(222, 290, -86),
    ],
    5,
    _black,
  );
  m.pipe([_lp(112, 290, -90), _lp(180, 290, -91)], 2.6, _gray, smooth: false);
  _side(
    m,
    -1,
    _ls(const [(210, 288), (224, 283), (228, 290), (222, 304), (212, 304)]),
    (_, _) => 92,
    _black,
    thickness: 14,
    bevel: 2,
  );
  m.pipe(
    [_lp(196, 292, -86), _lp(197, 280, -84), _lp(196, 270, -80)],
    1.6,
    _steel,
  );
}

/// A fine grid that only shows the baked shadow.
void _floor(Modeler m) {
  m.part('floor', whole: true);
  const nx = 90, nz = 60;
  m.add(
    [
      for (var i = 0; i <= nx; i++)
        for (var k = 0; k <= nz; k++)
          V3(-900 + 1800 * i / nx, 0, -600 + 1200 * k / nz),
    ],
    [
      for (var i = 0; i < nx; i++)
        for (var k = 0; k < nz; k++) ...[
          i * (nz + 1) + k,
          i * (nz + 1) + k + 1,
          (i + 1) * (nz + 1) + k,
          (i + 1) * (nz + 1) + k,
          i * (nz + 1) + k + 1,
          (i + 1) * (nz + 1) + k + 1,
        ],
    ],
    const Finish(V3.zero, kind: Kind.floor),
  );
}
