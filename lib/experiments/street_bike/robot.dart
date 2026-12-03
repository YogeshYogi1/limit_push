import 'dart:math' as math;

import '../v3.dart';
import 'solid.dart';

// Colors are linear.
const _metal = Finish(V3(0.16, 0.165, 0.175), rough: 0.3, metal: 0.75);
const _dark = Finish(V3(0.03, 0.032, 0.036), rough: 0.4, metal: 0.4);
const _armor = Finish(V3(0.085, 0.088, 0.096), rough: 0.32, metal: 0.35);
const _white = Finish(V3(0.74, 0.75, 0.76), rough: 0.2);
const _red = Finish(V3(0.5, 0.012, 0.018), rough: 0.22);
const _steel = Finish(V3(0.62, 0.63, 0.65), rough: 0.22, metal: 1);
const _black = Finish(V3(0.01, 0.0105, 0.012), rough: 0.4);
const _hose = Finish(V3(0.018, 0.018, 0.019), rough: 0.7);
const _glow = Finish(V3(0.05, 0.42, 1), kind: Kind.lamp);

/// The joints of the standing robot. It faces +x, and +z is its right. Those
/// with a z are on the right, and have a twin on the left.
const joints = <String, V3>{
  'pelvis': V3(0, 640, 0),
  'chest': V3(0, 770, 0),
  'head': V3(0, 1050, 0),
  'upperArm': V3(0, 965, 205),
  'forearm': V3(0, 765, 232),
  'hand': V3(4, 556, 240),
  'fingers': V3(6, 494, 245),
  'fingertips': V3(6, 458, 245),
  'thigh': V3(0, 618, 82),
  'shin': V3(8, 352, 104),
  'foot': V3(-6, 84, 118),
};

/// Everything the robot has that the bike does not. Built where it is on the
/// standing robot with straight limbs.
void buildRobotParts(Modeler m) {
  void build(
    String name,
    V3 stretch,
    V3 center,
    void Function() body, [
    int side = 0,
  ]) {
    m
      ..part(name, robot: true, side: side)
      ..stretch = (stretch, center);
    body();
    m.stretch = null;
  }

  build('pelvis', const V3(1.2, 1, 1.12), joints['pelvis']!, () => _pelvis(m));
  build('chest', const V3(1, 1, 1), joints['chest']!, () => _chest(m));
  build('head', const V3(1.2, 1.16, 1.2), joints['head']!, () => _head(m));
  // The limbs are drawn slim, then thickened around their axis.
  const hand = V3(4, 556, 240);
  for (final s in [1, -1]) {
    for (final (name, stretch, axis, limb) in [
      ('thigh', const V3(1.4, 1, 1.4), const V3(0, 0, 92), _thigh),
      ('shin', const V3(1.4, 1, 1.35), const V3(0, 0, 112), _shin),
      ('foot', const V3(1.2, 1.05, 1.3), const V3(0, 0, 118), _foot),
      ('upperArm', const V3(1.3, 1, 1.25), const V3(0, 0, 216), _upperArm),
      ('forearm', const V3(1.4, 1, 1.35), const V3(0, 0, 238), _forearm),
      ('hand', const V3(1.2, 1.2, 1.2), hand, _hand),
      ('fingers', const V3(1.2, 1.2, 1.2), hand, _fingers),
      ('fingertips', const V3(1.2, 1.2, 1.2), hand, _fingertips),
    ]) {
      build(
        name,
        stretch,
        V3(axis.x, axis.y, axis.z * s),
        () => limb(m, s.toDouble()),
        s,
      );
    }
  }
}

/// A plate seen from the front, with its outline in (z, y). [x] is how far
/// forwards it lies.
void _front(
  Modeler m,
  double side,
  List<P2> outline,
  double Function(double z, double y) x,
  Finish finish, {
  double thickness = 8,
  double bevel = 2,
  double corner = 1.5,
  double detail = 14,
  List<List<P2>> holes = const [],
}) => m.panel(
  outline,
  (u, v, h) => V3(x(u, v) + h, v, u * side),
  thickness,
  finish,
  bevel: bevel,
  corner: corner,
  detail: detail,
  holes: holes,
);

/// A plate seen from the robot's outer side, with its outline in (x, y).
void _outer(
  Modeler m,
  double side,
  List<P2> outline,
  double Function(double x, double y) z,
  Finish finish, {
  double thickness = 8,
  double bevel = 2,
  double corner = 1.5,
  List<List<P2>> holes = const [],
}) => m.panel(
  outline,
  (u, v, h) => V3(u, v, (z(u, v) + h) * side),
  thickness,
  finish,
  bevel: bevel,
  corner: corner,
  detail: 16,
  holes: holes,
);

/// A block between two depths.
void _block(
  Modeler m,
  double side,
  List<P2> outline,
  double inner,
  double outer,
  Finish finish, {
  double bevel = 3,
}) => m.slab(
  outline,
  math.min(inner * side, outer * side),
  math.max(inner * side, outer * side),
  finish,
  bevel: bevel,
);

/// A hydraulic ram: a black barrel, a collar and a bright rod.
void _ram(Modeler m, V3 a, V3 b, double r) {
  final split = V3.lerp(a, b, 0.56);
  m.rod(a, split, r, _black);
  m.rod(V3.lerp(a, b, 0.5), V3.lerp(a, b, 0.585), r * 1.18, _metal);
  m.rod(split, b, r * 0.52, _steel);
  for (final p in [a, b]) {
    m.rod(p + V3(0, 0, -r * 1.1), p + V3(0, 0, r * 1.1), r * 1.05, _metal);
  }
}

/// A round joint that turns about z: a stack of rings, bolts and a hub.
void _hinge(Modeler m, V3 at, double r, double half) {
  final face = [
    (half, 0.0),
    (half, r * 0.34),
    (half - 4, r * 0.38),
    (half - 4, r * 0.66),
    (half, r * 0.7),
    (half, r * 0.9),
    (half - 3, r),
    (half * 0.45, r),
    (half * 0.4, r * 0.88),
  ];
  m.lathe(
    at,
    [...face, for (final (d, k) in face.reversed) (-d, k)],
    _metal,
    crease: 25,
  );
  for (var i = 0; i < 6; i++) {
    final a = i * math.pi / 3;
    final p = at + V3(math.cos(a), math.sin(a), 0) * (r * 0.52);
    for (final s in [1.0, -1.0]) {
      m.bolt(p.x, p.y, at.z + (half - 5) * s, s, _steel, r * 0.07);
    }
  }
}

void _pelvis(Modeler m) {
  m.box(const V3(0, 640, 0), const V3(38, 34, 46), _dark, bevel: 5);
  m.rod(const V3(0, 618, -78), const V3(0, 618, 78), 20, _metal);
  m.rod(const V3(0, 618, -62), const V3(0, 618, -54), 28, _steel);
  m.rod(const V3(0, 618, 54), const V3(0, 618, 62), 28, _steel);
  // Waist: a bearing with a ring of teeth.
  m.lathe(
    const V3(0, 668, 0),
    const [(0, 0), (0, 52), (8, 56), (20, 56), (24, 50), (30, 50), (30, 0)],
    _metal,
    axis: const V3(0, 1, 0),
    crease: 25,
  );
  for (var i = 0; i < 20; i++) {
    final a = i * math.pi / 10;
    m.box(
      V3(56 * math.cos(a), 682, 56 * math.sin(a)),
      const V3(3.4, 5, 3.4),
      _steel,
      bevel: 0.8,
    );
  }
  // Belt, and the armor hanging from it.
  _front(
    m,
    1,
    const [
      (-52, 676), (52, 676), (60, 660), (34, 622), (18, 560), //
      (-18, 560), (-34, 622), (-60, 660),
    ],
    (z, y) => 52 - z.abs() * 0.22 + (y - 620) * 0.04,
    _armor,
    thickness: 16,
    bevel: 4,
  );
  _front(
    m,
    1,
    const [(-24, 666), (24, 666), (16, 612), (0, 600), (-16, 612)],
    (z, y) => 58 - z.abs() * 0.22,
    _red,
    thickness: 6,
  );
  _front(
    m,
    1,
    const [(-11, 590), (11, 590), (8, 566), (-8, 566)],
    (z, y) => 54 - z.abs() * 0.2,
    _steel,
    thickness: 4,
  );
  m.both((s) {
    _front(
      m,
      s,
      const [
        (48, 668),
        (104, 658),
        (116, 590),
        (92, 548),
        (66, 566),
        (44, 626),
      ],
      (z, y) => 62 - (z - 50) * 0.28 - (y - 600) * 0.1,
      _white,
      thickness: 9,
      bevel: 3,
    );
    _front(
      m,
      s,
      const [(62, 650), (94, 643), (102, 594), (88, 572), (72, 584), (58, 624)],
      (z, y) => 66 - (z - 50) * 0.28 - (y - 600) * 0.1,
      _armor,
      thickness: 5,
      holes: const [
        [(70, 634), (88, 630), (88, 623), (70, 627)],
        [(72, 618), (91, 614), (92, 607), (73, 611)],
        [(76, 602), (92, 599), (91, 592), (78, 595)],
      ],
    );
    _ram(m, V3(-30, 668, 34 * s), V3(-26, 604, 66 * s), 7);
  });
}

void _chest(Modeler m) {
  // Spine: vertebrae on a core, with hoses either side.
  m.rod(const V3(-14, 690, 0), const V3(-14, 900, 0), 17, _dark);
  for (var i = 0; i < 6; i++) {
    m.box(V3(-18, 704 + i * 19.0, 0), V3(38, 6.5, 52 + i * 1.5), _metal);
    m.rod(V3(-46, 704 + i * 19.0, 0), V3(-38, 704 + i * 19.0, 0), 9, _steel);
  }
  // Abdomen: overlapping plates.
  for (var i = 0; i < 4; i++) {
    final y = 700 + i * 27.0;
    m.both((s) {
      _front(
        m,
        s,
        [
          (3, y + 24), (64 + i * 5, y + 28), (76 + i * 5, y + 14), //
          (58 + i * 4, y - 2), (3, y - 6),
        ],
        (z, yy) => 60 - z * z * 0.006 + (yy - y) * 0.16 + i * 4,
        i.isEven ? _armor : _metal,
        thickness: 8,
        bevel: 2.4,
      );
    });
  }
  // Rib cage.
  m.box(const V3(-12, 905, 0), const V3(58, 78, 108), _dark, bevel: 8);
  for (var i = 0; i < 5; i++) {
    final y = 838 + i * 27.0;
    m.both((s) {
      m.pipe(
        [
          V3(-72, y + 8, 22 * s),
          V3(-62, y + 5, 100 * s),
          V3(-5, y, 132 * s),
          V3(44, y - 8, 106 * s),
        ],
        6.5,
        i.isEven ? _metal : _hose,
      );
    });
  }
  m.both((s) {
    // Shoulder yoke.
    m.rod(V3(0, 965, 90 * s), V3(0, 965, 176 * s), 25, _metal);
    m.rod(V3(0, 965, 132 * s), V3(0, 965, 146 * s), 34, _steel);
    _ram(m, V3(-34, 880, 112 * s), V3(-22, 952, 160 * s), 9);
    _ram(m, V3(30, 880, 112 * s), V3(22, 952, 160 * s), 8);
    // Collar.
    _front(
      m,
      s,
      const [
        (20, 1022),
        (74, 1046),
        (148, 1026),
        (156, 1002),
        (70, 996),
        (26, 984),
      ],
      (z, y) => 70 - z * 0.24,
      _white,
      thickness: 22,
      bevel: 4,
    );
    _front(
      m,
      s,
      const [(38, 1018), (76, 1033), (132, 1019), (134, 1010), (74, 1010)],
      (z, y) => 74 - z * 0.24,
      _red,
      thickness: 5,
    );
    // Trapezius: a plate that slopes up to the neck.
    m.panel(
      [(-62, 30), (48, 30), (30, 148), (-50, 148)],
      (u, v, h) => V3(u, 1052 - v * 0.24 + h, v * s),
      12,
      _armor,
      bevel: 3,
      corner: 3,
      detail: 24,
    );
    for (var i = 0; i < 4; i++) {
      m.box(
        V3(-12, 1034 - i * 5.2, (68 + i * 20) * s),
        const V3(24, 2, 4),
        _black,
        bevel: 0.8,
      );
    }
    // Flanks.
    _outer(
      m,
      s,
      const [
        (-58, 900),
        (36, 890),
        (52, 830),
        (22, 752),
        (-28, 758),
        (-56, 830),
      ],
      (x, y) => 108 + (y - 850) * 0.28,
      _armor,
      thickness: 10,
      bevel: 3,
      holes: const [
        [(-36, 872), (18, 866), (22, 856), (-36, 861)],
        [(-38, 848), (26, 842), (28, 832), (-38, 837)],
        [(-38, 824), (26, 818), (22, 808), (-36, 813)],
      ],
    );
    m.pipe(
      [
        V3(-30, 690, 40 * s),
        V3(-48, 740, 62 * s),
        V3(-60, 810, 70 * s),
        V3(-50, 870, 50 * s),
      ],
      6,
      _hose,
    );
  });
  // Neck base.
  m.lathe(
    const V3(0, 1000, 0),
    const [(0, 0), (0, 48), (14, 48), (22, 40), (34, 38), (40, 30), (40, 0)],
    _metal,
    axis: const V3(0, 1, 0),
    crease: 25,
  );
}

void _head(Modeler m) {
  // Neck.
  m.rod(const V3(-4, 1030, 0), const V3(-4, 1090, 0), 20, _dark);
  for (var i = 0; i < 4; i++) {
    m.rod(V3(-4, 1040 + i * 11.0, 0), V3(-4, 1045 + i * 11.0, 0), 24, _metal);
  }
  m.both((s) {
    _ram(m, V3(22, 1036, 16 * s), V3(24, 1086, 20 * s), 4.5);
  });

  // Helmet: rows from the jaw to the crown, from the face round to the back.
  m.patch(
    [
      for (final (y, front, cheek, half, back) in const [
        (1078.0, 34.0, 26.0, 26.0, -24.0),
        (1094.0, 42.0, 30.0, 39.0, -40.0),
        (1122.0, 42.0, 30.0, 45.0, -50.0),
        (1150.0, 42.0, 34.0, 46.0, -54.0),
        (1172.0, 36.0, 28.0, 41.0, -48.0),
        (1188.0, 16.0, 12.0, 27.0, -32.0),
        (1193.0, 2.0, 0.0, 9.0, -14.0),
      ])
        [
          V3(front, y, 0),
          V3(front - 2, y, half * 0.6),
          V3(cheek - 4, y, half),
          V3(-14, y, half * 1.06),
          V3(back * 0.8, y, half * 0.74),
          V3(back, y, 0),
        ],
    ],
    _armor,
    mirror: true,
    closed: true,
    sharp: {1, 2, 4},
    along: 5,
    across: 4,
  );

  // The face, in a dark recess: eyes, nose and a layered mouth guard.
  _front(
    m,
    1,
    const [
      (-29, 1150), (29, 1150), (33, 1128), (24, 1090), //
      (12, 1080), (-12, 1080), (-24, 1090), (-33, 1128),
    ],
    (z, y) => 44 - z.abs() * 0.1,
    _black,
    thickness: 8,
  );
  m.both((s) {
    // Eye: a slanted slot with a bright core.
    _front(
      m,
      s,
      const [(6, 1131), (28, 1139), (30, 1131), (24, 1126), (8, 1124)],
      (z, y) => 47.5 - z * 0.16,
      _glow,
      thickness: 4,
      bevel: 0.6,
      corner: 0.6,
      detail: 0,
    );
    // Brow.
    _front(
      m,
      s,
      const [
        (0, 1140),
        (8, 1136),
        (31, 1146),
        (36, 1160),
        (14, 1158),
        (0, 1154),
      ],
      (z, y) => 56 - z * 0.3,
      _metal,
      thickness: 14,
      bevel: 2,
    );
    // Cheek guard.
    _front(
      m,
      s,
      const [
        (33, 1150),
        (44, 1156),
        (47, 1112),
        (33, 1078),
        (20, 1072),
        (26, 1096),
        (34, 1122),
      ],
      (z, y) => 60 - z * 0.55,
      _white,
      thickness: 18,
      bevel: 2.4,
    );
    // Below the eye.
    _front(
      m,
      s,
      const [(7, 1120), (25, 1122), (30, 1116), (24, 1106), (9, 1112)],
      (z, y) => 50 - z * 0.22,
      _metal,
      thickness: 6,
      bevel: 1.2,
    );
    // Mouth guard: three slats a side.
    for (var i = 0; i < 3; i++) {
      final y = 1104 - i * 9.5;
      _front(
        m,
        s,
        [
          (1, y + 3), (22.0 - i * 3, y + 6), (21.0 - i * 3.2, y - 1), //
          (1, y - 4.5),
        ],
        (z, yy) => 54 - z * 0.34 - i * 1.2,
        i == 1 ? _steel : _metal,
        thickness: 6,
        bevel: 1.2,
        corner: 0.8,
      );
    }
    // Ear: a drum with a swept fin.
    m.lathe(
      V3(-8, 1130, 40 * s),
      [
        (0, 21), (9 * s, 21), (12 * s, 18), (12 * s, 13), //
        (9 * s, 12), (9 * s, 7), (14 * s, 6), (14 * s, 0),
      ],
      _metal,
      crease: 25,
    );
    m.rod(V3(-8, 1130, 53 * s), V3(-8, 1130, 55.5 * s), 4.5, _glow);
    _outer(
      m,
      s,
      const [
        (-18, 1140),
        (2, 1144),
        (-10, 1180),
        (-34, 1236),
        (-36, 1228),
        (-28, 1176),
      ],
      (x, y) => 52 + (y - 1140) * 0.1,
      _white,
      thickness: 6,
      bevel: 1.6,
    );
    _outer(
      m,
      s,
      const [(-17, 1150), (-4, 1153), (-14, 1178), (-26, 1200), (-24, 1176)],
      (x, y) => 53.5 + (y - 1140) * 0.1,
      _red,
      thickness: 4,
      bevel: 0.8,
    );
    // Vents on the back of the helmet.
    for (var i = 0; i < 4; i++) {
      m.box(
        V3(-42, 1104 + i * 11.0, 20 * s),
        const V3(8, 2, 12),
        _black,
        bevel: 0.7,
      );
    }
  });
  // Nose and chin.
  _front(
    m,
    1,
    const [(-4, 1138), (4, 1138), (6, 1114), (0, 1109), (-6, 1114)],
    (z, y) => 57 - z.abs() * 1.1 - (y - 1110) * 0.1,
    _metal,
    thickness: 10,
    bevel: 1,
    detail: 4,
  );
  _front(
    m,
    1,
    const [(-12, 1081), (12, 1081), (9, 1069), (-9, 1069)],
    (z, y) => 52 - z.abs() * 0.3,
    _white,
    thickness: 10,
  );
  // Crest, over the top of the head.
  m.slab(
    const [
      (58, 1146), (66, 1166), (52, 1196), (20, 1208), (-30, 1202), //
      (-56, 1172), (-48, 1166), (-24, 1188), (14, 1192), (42, 1180), (50, 1158),
    ],
    -7,
    7,
    _red,
    bevel: 2.4,
  );
  m.both((s) {
    m.slab(
      const [
        (46, 1160), (50, 1172), (36, 1190), (10, 1199), (-34, 1192), //
        (-30, 1184), (8, 1188), (30, 1178),
      ],
      (9 * s) < 0 ? -17 : 9,
      (9 * s) < 0 ? -9 : 17,
      _white,
      bevel: 2,
    );
  });
}

void _thigh(Modeler m, double s) {
  final hip = joints['thigh']!;
  _hinge(m, V3(hip.x, hip.y, hip.z * s), 36, 22);
  _block(
    m,
    s,
    const [
      (-26, 600), (28, 600), (36, 520), (28, 420), (22, 372), //
      (-14, 372), (-30, 430), (-34, 520),
    ],
    68,
    112,
    _dark,
    bevel: 6,
  );
  _ram(m, V3(-40, 584, 78 * s), V3(-30, 386, 90 * s), 9);
  _ram(m, V3(-40, 584, 104 * s), V3(-30, 386, 112 * s), 9);
  // Front armor, in two layers.
  _front(
    m,
    s,
    const [
      (62, 574),
      (112, 574),
      (126, 520),
      (120, 432),
      (104, 400),
      (78, 400),
      (64, 440),
      (56, 520),
    ],
    (z, y) => 46 - math.pow((z - 90) * 0.06, 2) * 3 - (520 - y).abs() * 0.05,
    _armor,
    thickness: 14,
    bevel: 3.5,
  );
  _front(
    m,
    s,
    const [
      (72, 556),
      (106, 556),
      (115, 514),
      (108, 468),
      (92, 452),
      (74, 470),
      (66, 514),
    ],
    (z, y) => 52 - math.pow((z - 90) * 0.06, 2) * 3 - (520 - y).abs() * 0.05,
    _white,
    thickness: 7,
  );
  _front(
    m,
    s,
    const [(84, 544), (97, 544), (101, 506), (91, 490), (81, 506)],
    (z, y) => 56 - (520 - y).abs() * 0.05,
    _red,
    thickness: 5,
  );
  for (var i = 0; i < 3; i++) {
    m.box(
      V3(44, 440 - i * 12.0, 92 * s),
      V3(5, 3, 15.0 - i * 2),
      _steel,
      bevel: 1,
    );
  }
  m.pipe(
    [
      V3(-10, 600, 64 * s),
      V3(10, 540, 58 * s),
      V3(12, 450, 66 * s),
      V3(0, 378, 78 * s),
    ],
    5.5,
    _hose,
  );
}

void _shin(Modeler m, double s) {
  final knee = joints['shin']!;
  _hinge(m, V3(knee.x, knee.y, knee.z * s), 32, 34);
  _block(
    m,
    s,
    const [
      (-18, 336), (30, 336), (36, 260), (26, 150), (14, 98), //
      (-18, 98), (-34, 170), (-44, 262), (-36, 320),
    ],
    90,
    140,
    _dark,
    bevel: 6,
  );
  // Knee cap.
  _front(
    m,
    s,
    const [
      (84, 384),
      (124, 384),
      (136, 356),
      (122, 316),
      (104, 298),
      (86, 316),
      (74, 356),
    ],
    (z, y) => 60 - math.pow((z - 104) * 0.07, 2) * 3 - (y - 350).abs() * 0.14,
    _white,
    thickness: 16,
    bevel: 4,
  );
  _front(
    m,
    s,
    const [(94, 372), (114, 372), (120, 352), (104, 318), (88, 352)],
    (z, y) => 65 - math.pow((z - 104) * 0.07, 2) * 3 - (y - 350).abs() * 0.14,
    _red,
    thickness: 5,
  );
  // Shin guard, with a ridge down the middle.
  _front(
    m,
    s,
    const [
      (82, 300),
      (130, 300),
      (146, 262),
      (140, 168),
      (132, 104),
      (104, 104),
      (90, 168),
      (76, 262),
    ],
    (z, y) => 54 - (z - 112).abs() * 0.42 - (240 - y).abs() * 0.06,
    _armor,
    thickness: 14,
    bevel: 3.5,
    detail: 10,
  );
  for (final (a, b) in const [(92.0, 109.5), (114.5, 132.0)]) {
    _front(
      m,
      s,
      [(a, 284), (b, 284), (b, 190), (a + 6, 150), (a, 190)],
      (z, y) => 59 - (z - 112).abs() * 0.42 - (240 - y).abs() * 0.06,
      _white,
      thickness: 6,
      detail: 10,
    );
  }
  for (var i = 0; i < 4; i++) {
    m.box(
      V3(46 - i * 1.6, 140 - i * 9.0, 116 * s),
      V3(5, 2.4, 13.0 - i),
      _steel,
      bevel: 0.9,
    );
  }
  _ram(m, V3(-46, 310, 104 * s), V3(-34, 96, 112 * s), 10);
  _ram(m, V3(-44, 310, 128 * s), V3(-34, 96, 130 * s), 10);
  m.pipe(
    [
      V3(20, 330, 82 * s),
      V3(14, 260, 80 * s),
      V3(0, 180, 88 * s),
      V3(-6, 110, 98 * s),
    ],
    5,
    _hose,
  );
}

void _foot(Modeler m, double s) {
  final ankle = joints['foot']!;
  _hinge(m, V3(ankle.x, ankle.y, ankle.z * s), 25, 32);
  _block(
    m,
    s,
    const [
      (-78, 0), (46, 0), (50, 26), (40, 56), (14, 78), //
      (-34, 76), (-70, 46), (-82, 18),
    ],
    86,
    150,
    _dark,
    bevel: 5,
  );
  // Instep.
  _block(
    m,
    s,
    const [(-18, 82), (18, 84), (58, 54), (64, 34), (48, 30), (8, 60)],
    94,
    142,
    _white,
    bevel: 4,
  );
  _block(
    m,
    s,
    const [(16, 90), (24, 88), (62, 58), (64, 48), (56, 48)],
    110,
    126,
    _red,
    bevel: 2,
  );
  // Two toes and their pivots.
  m.rod(V3(52, 18, 84 * s), V3(52, 18, 152 * s), 13, _metal);
  for (final (a, b) in const [(84.0, 115.0), (121.0, 152.0)]) {
    _block(
      m,
      s,
      const [(50, 0), (118, 0), (132, 9), (126, 22), (96, 36), (56, 40)],
      a,
      b,
      _armor,
      bevel: 4,
    );
    _block(
      m,
      s,
      const [(72, 36), (96, 40), (122, 27), (122, 20), (94, 32), (72, 32)],
      a + 5,
      b - 5,
      _steel,
      bevel: 1.5,
    );
  }
  // Heel spur.
  _block(
    m,
    s,
    const [(-70, 0), (-112, 0), (-120, 10), (-104, 30), (-74, 44)],
    104,
    132,
    _armor,
    bevel: 4,
  );
  for (final x in const [-52.0, -24.0, 4.0]) {
    m.bolt(x, 20, 150 * s, s, _steel, 4);
  }
}

void _upperArm(Modeler m, double s) {
  final at = joints['upperArm']!;
  // Ball and socket.
  m.lathe(
    V3(at.x, at.y, at.z * s),
    [
      for (var i = 0; i <= 14; i++)
        (
          -40 * math.cos(i / 14 * math.pi),
          40 * math.sin(i / 14 * math.pi) + (i == 7 ? 2 : 0),
        ),
    ],
    _metal,
    crease: 25,
  );
  _block(
    m,
    s,
    const [
      (-26, 944), (28, 944), (34, 880), (26, 800), (18, 780), //
      (-20, 780), (-32, 840), (-34, 900),
    ],
    196,
    244,
    _dark,
    bevel: 6,
  );
  _front(
    m,
    s,
    const [
      (196, 930),
      (246, 930),
      (254, 880),
      (244, 820),
      (220, 800),
      (200, 822),
      (190, 880),
    ],
    (z, y) => 42 - (z - 221).abs() * 0.3,
    _armor,
    thickness: 12,
    bevel: 3,
    detail: 12,
  );
  _front(
    m,
    s,
    const [(206, 912), (237, 912), (243, 876), (220, 836), (200, 876)],
    (z, y) => 47 - (z - 221).abs() * 0.3,
    _white,
    thickness: 6,
    detail: 12,
  );
  // Pauldron: a thick shell over the ball, with a raised spine.
  V3 cap(double x, double a, double h) {
    final r = 58 + h - x * x * 0.006;
    return V3(
      x * (1 - a.abs() * 0.0012),
      at.y - 8 + r * math.cos(a * math.pi / 180),
      (at.z + 2 + r * math.sin(a * math.pi / 180)) * s,
    );
  }

  for (final (outline, lift, finish) in const [
    (
      [
        (-46, -38),
        (46, -38),
        (58, 20),
        (46, 84),
        (0, 102),
        (-46, 84),
        (-58, 20),
      ],
      0.0,
      _armor,
    ),
    (
      [
        (-30, -28),
        (30, -28),
        (40, 16),
        (30, 60),
        (0, 72),
        (-30, 60),
        (-40, 16),
      ],
      5.0,
      _white,
    ),
    ([(-9, -22), (9, -22), (14, 14), (0, 58), (-14, 14)], 10.0, _red),
  ]) {
    m.panel(
      [for (final (x, a) in outline) (x.toDouble(), a.toDouble())],
      (u, v, h) => cap(u, v, h + lift),
      lift == 0 ? 12 : 7,
      finish,
      bevel: 2.5,
      corner: 2,
      detail: 12,
    );
  }
  _ram(m, V3(-38, 930, 212 * s), V3(-24, 778, 220 * s), 8);
  _ram(m, V3(-36, 930, 234 * s), V3(-24, 778, 240 * s), 8);
  m.pipe(
    [
      V3(10, 936, 190 * s),
      V3(20, 880, 186 * s),
      V3(12, 820, 194 * s),
      V3(0, 776, 206 * s),
    ],
    5,
    _hose,
  );
}

void _forearm(Modeler m, double s) {
  final elbow = joints['forearm']!;
  _hinge(m, V3(elbow.x, elbow.y, elbow.z * s), 28, 30);
  _block(
    m,
    s,
    const [
      (-24, 752), (26, 752), (42, 700), (36, 620), (22, 574), //
      (-18, 574), (-34, 630), (-40, 704),
    ],
    212,
    264,
    _dark,
    bevel: 6,
  );
  _front(
    m,
    s,
    const [
      (210, 742),
      (266, 742),
      (278, 696),
      (268, 612),
      (250, 586),
      (226, 586),
      (210, 612),
      (200, 696),
    ],
    (z, y) => 50 - (z - 238).abs() * 0.36,
    _white,
    thickness: 14,
    bevel: 3.5,
    detail: 12,
  );
  _front(
    m,
    s,
    const [
      (222, 726),
      (254, 726),
      (262, 694),
      (254, 634),
      (238, 616),
      (222, 634),
      (214, 694),
    ],
    (z, y) => 55 - (z - 238).abs() * 0.36,
    _armor,
    thickness: 6,
    detail: 12,
    holes: const [
      [(226, 704), (250, 704), (251, 697), (225, 697)],
      [(226, 686), (250, 686), (250, 679), (226, 679)],
      [(228, 668), (248, 668), (247, 661), (229, 661)],
    ],
  );
  _ram(m, V3(-44, 730, 226 * s), V3(-26, 582, 234 * s), 7);
  _ram(m, V3(-44, 730, 250 * s), V3(-26, 582, 250 * s), 7);
  // Wrist.
  m.lathe(
    V3(4, 558, 240 * s),
    const [(0, 0), (0, 20), (4, 25), (12, 25), (15, 21), (24, 21), (24, 0)],
    _metal,
    axis: const V3(0, 1, 0),
    crease: 25,
  );
}

void _hand(Modeler m, double s) {
  _block(
    m,
    s,
    const [
      (-26, 552), (30, 552), (42, 538), (42, 508), (34, 502), //
      (-26, 502), (-32, 512), (-32, 540),
    ],
    230,
    254,
    _dark,
    bevel: 4,
  );
  _outer(
    m,
    s,
    const [(-24, 546), (28, 546), (36, 534), (34, 512), (-22, 512), (-27, 524)],
    (x, y) => 259,
    _armor,
    thickness: 7,
    bevel: 2.4,
  );
  for (var i = 0; i < 4; i++) {
    m.rod(
      V3(-27.0 + i * 18, 505, 244 * s),
      V3(-15.0 + i * 18, 505, 244 * s),
      11,
      _metal,
    );
  }
  // Thumb, folded towards the palm.
  m.rod(V3(34, 534, 238 * s), V3(52, 516, 226 * s), 10, _metal);
  m.rod(V3(52, 516, 226 * s), V3(50, 490, 212 * s), 8.5, _armor, r2: 7);
  m.rod(V3(52, 516, 219 * s), V3(52, 516, 233 * s), 10, _steel);
}

void _fingers(Modeler m, double s) {
  for (var i = 0; i < 4; i++) {
    final x = -21.0 + i * 18;
    m.box(V3(x, 489, 244 * s), const V3(7, 14, 8.5), _armor, bevel: 2.2);
    m.box(V3(x, 490, 252 * s), const V3(4.5, 10, 3), _steel, bevel: 1);
    m.rod(V3(x - 7.5, 474, 244 * s), V3(x + 7.5, 474, 244 * s), 8, _metal);
  }
}

void _fingertips(Modeler m, double s) {
  for (var i = 0; i < 4; i++) {
    final x = -21.0 + i * 18;
    m.slab(
      [(x - 6, 472), (x + 6, 472), (x + 5, 444), (x, 438), (x - 5, 444)],
      244 * s - 7,
      244 * s + 7,
      _dark,
      bevel: 2,
    );
  }
}
