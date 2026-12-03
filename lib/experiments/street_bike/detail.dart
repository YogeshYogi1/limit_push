import 'dart:ui';

import 'package:flutter/services.dart';

/// Creases and relief for the side of the bike, laid out like the livery.
///
/// Red and green tilt the surface forwards and up. Blue is fine relief taken
/// from the reference photos: brightness relative to the surroundings, with
/// each facet's shade, ridge highlight or seam on top.
Future<Image> paintDetail() async {
  final data = await rootBundle.load('assets/bike_relief.png');
  final codec = await instantiateImageCodec(Uint8List.sublistView(data));
  final relief = (await codec.getNextFrame()).image;
  const scale = 3.0;
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawColor(const Color(0xFF808000), BlendMode.src);
  void creases({required bool shade}) {
    canvas
      ..save()
      ..scale(scale);
    for (final y in const [0.0, 512.0]) {
      canvas
        ..save()
        ..clipRect(Rect.fromLTWH(0, y, 1024, 512))
        ..translate(-130, y - 150);
      _paintCreases(canvas, shade: shade);
      canvas.restore();
    }
    canvas.restore();
  }

  creases(shade: false);
  canvas.drawImageRect(
    relief,
    Offset.zero & Size(relief.width * 1.0, relief.height * 1.0),
    Offset.zero & const Size(1024 * scale, 1024 * scale),
    Paint()
      ..filterQuality = FilterQuality.medium
      ..blendMode = BlendMode.plus
      // Only the blue channel.
      ..colorFilter = const ColorFilter.matrix([
        0, 0, 0, 0, 0, //
        0, 0, 0, 0, 0,
        0, 0, 1, 0, 0,
        0, 0, 0, 1, 0,
      ]),
  );
  creases(shade: true);
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    (1024 * scale).round(),
    (1024 * scale).round(),
  );
  picture.dispose();
  relief.dispose();
  codec.dispose();
  return image;
}

/// Paints the tilts, or with [shade] their effect on the brightness.
void _paintCreases(Canvas canvas, {required bool shade}) {
  Path shape(List<double> p, {bool close = true}) {
    final path = Path()..moveTo(p[0], p[1]);
    for (var i = 2; i < p.length; i += 2) {
      path.lineTo(p[i], p[i + 1]);
    }
    return close ? (path..close()) : path;
  }

  Color tilt(double x, double y) =>
      Color.fromARGB(255, (128 + 127 * x).round(), (128 + 127 * y).round(), 0);

  /// A flat facet, leaning forwards by [x] and up by [y].
  void facet(List<double> p, double x, double y) => canvas.drawPath(
    shape(p),
    !shade
        ? (Paint()..color = tilt(x, y))
        : y < 0
        ? (Paint()
            ..color = Color.fromARGB(
              255,
              255,
              255,
              (255 * (1 + 0.5 * y)).round(),
            )
            ..blendMode = BlendMode.multiply)
        : (Paint()
            ..color = Color.fromARGB(255, 0, 0, (50 * y).round())
            ..blendMode = BlendMode.plus),
  );

  /// A thin highlight along a sharp edge.
  void ridge(List<double> p, [int light = 70]) {
    if (!shade) return;
    canvas.drawPath(
      shape(p, close: false),
      Paint()
        ..color = Color.fromARGB(255, 0, 0, light)
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 1.1,
    );
  }

  /// A facet whose lean fades out from one point to another.
  void fade(List<double> p, double x, double y, Offset from, Offset to) {
    if (shade) return;
    canvas.drawPath(
      shape(p),
      Paint()..shader = Gradient.linear(from, to, [tilt(x, y), tilt(0, 0)]),
    );
  }

  /// A groove: its upper side faces down, and its lower side up.
  void groove(List<double> p, [double width = 1.1]) {
    if (shade) {
      canvas.drawPath(
        shape(p, close: false),
        Paint()
          ..color = const Color(0xFFFFFF80)
          ..blendMode = BlendMode.multiply
          ..style = PaintingStyle.stroke
          ..strokeWidth = width,
      );
      return;
    }
    for (final (shift, lean) in [(-width / 2, -0.8), (width / 2, 0.8)]) {
      canvas.drawPath(
        shape(p, close: false).shift(Offset(0, shift)),
        Paint()
          ..color = tilt(0, lean)
          ..style = PaintingStyle.stroke
          ..strokeWidth = width,
      );
    }
  }

  // Tank: a lit shoulder, then a shelf that turns under.
  fade(
    [
      612,
      239,
      640,
      237,
      690,
      247,
      770,
      265,
      815,
      283,
      850,
      303,
      900,
      336,
      940,
      364,
      900,
      318,
      850,
      280,
      800,
      258,
      700,
      230,
      630,
      222,
    ],
    0.1,
    0.4,
    const Offset(740, 260),
    const Offset(750, 234),
  );
  facet(
    [
      612,
      239,
      640,
      237,
      690,
      247,
      770,
      265,
      765,
      271,
      783,
      310,
      772,
      293,
      683,
      267,
      655,
      270,
      612,
      281,
      601,
      288,
      590,
      281,
      601,
      271,
    ],
    0,
    -0.34,
  );
  facet(
    [
      770,
      265,
      815,
      283,
      850,
      303,
      900,
      336,
      940,
      364,
      892,
      346,
      817,
      319,
      785,
      279,
    ],
    0,
    -0.36,
  );
  // The red band bends at its peak.
  facet(
    [601, 288, 612, 281, 655, 270, 683, 267, 690, 298, 645, 308],
    -0.16,
    -0.05,
  );
  facet([683, 267, 772, 293, 783, 310, 705, 295, 690, 298], 0.16, -0.2);
  groove([803, 236, 822, 250, 868, 288, 905, 318, 938, 352]);
  groove([601, 288, 645, 308, 705, 295, 783, 310], 0.8);

  // Shroud: a bevel along the top, and one that folds under below.
  facet(
    [
      740,
      352,
      790,
      331,
      800,
      330,
      892,
      346,
      944,
      361,
      944,
      367,
      892,
      353,
      800,
      338,
      791,
      339,
      752,
      355,
    ],
    0,
    0.6,
  );
  facet(
    [
      738,
      352,
      790,
      384,
      806,
      396,
      818,
      414,
      905,
      410,
      945,
      376,
      940,
      372,
      900,
      399,
      822,
      402,
      812,
      390,
      792,
      377,
      750,
      352,
    ],
    0,
    -0.6,
  );
  facet([895, 347, 944, 361, 944, 376, 905, 404, 915, 375], 0.28, 0);

  // Tail: a ridge above the stripes, and a long facet underneath.
  facet(
    [
      215,
      245,
      262,
      256,
      350,
      270,
      376,
      285,
      400,
      300,
      462,
      352,
      455,
      356,
      426,
      330,
      388,
      303,
      350,
      285,
      262,
      266,
    ],
    0.05,
    0.42,
  );
  facet(
    [
      160,
      247,
      215,
      270,
      262,
      296,
      318,
      318,
      350,
      341,
      372,
      354,
      400,
      360,
      455,
      358,
      462,
      362,
      378,
      372,
      300,
      334,
      255,
      306,
      212,
      284,
    ],
    0,
    -0.5,
  );
  facet(
    [
      281,
      290,
      340,
      318,
      388,
      332,
      426,
      331,
      455,
      356,
      440,
      359,
      400,
      359,
      372,
      352,
      350,
      339,
      318,
      316,
    ],
    0,
    -0.16,
  );
  groove([376, 286, 400, 300, 462, 353], 0.9);

  // Covers below the seat.
  facet(
    [425, 364, 500, 361, 590, 364, 668, 387, 610, 394, 520, 374, 440, 374],
    0,
    0.42,
  );
  facet(
    [440, 374, 520, 374, 610, 394, 668, 387, 560, 450, 530, 446, 470, 407],
    0,
    -0.16,
  );
  facet([742, 352, 750, 334, 783, 311, 796, 324], 0.34, 0.1);
  facet([597, 364, 641, 350, 728, 354, 665, 388], 0, 0.2);

  // Frame: a chamfer on each edge, and the folds at the elbow.
  facet(
    [
      738,
      357,
      792,
      384,
      802,
      395,
      794,
      396,
      735,
      368,
      704,
      385,
      660,
      412,
      576,
      458,
      560,
      474,
      561,
      590,
      552,
      590,
      549,
      470,
      570,
      449,
      655,
      404,
      700,
      377,
    ],
    -0.12,
    0.45,
  );
  facet(
    [
      802,
      394,
      795,
      407,
      700,
      447,
      640,
      481,
      617,
      495,
      612,
      530,
      603,
      562,
      600,
      593,
      592,
      592,
      595,
      558,
      603,
      526,
      608,
      490,
      634,
      472,
      694,
      438,
      788,
      400,
    ],
    0.12,
    -0.5,
  );
  facet(
    [576, 462, 618, 446, 690, 440, 634, 472, 608, 490, 585, 478],
    0.05,
    0.16,
  );
  facet([561, 474, 576, 462, 585, 478, 608, 490, 603, 526, 561, 520], -0.18, 0);

  // Radiator cowl and belly pan.
  facet([800, 440, 852, 444, 878, 449, 830, 512, 800, 508], 0, -0.18);
  facet([648, 621, 700, 627, 722, 634, 734, 650, 690, 636], 0, 0.42);
  facet([715, 631, 763, 611, 797, 633, 760, 634], 0, 0.16);
  facet([722, 634, 797, 633, 735, 655, 718, 664, 690, 656], 0, -0.4);

  // Headlamp cowl: the brow, the cheek and the jaw.
  facet(
    [910, 217, 965, 240, 1000, 300, 1040, 300, 1010, 190, 925, 190],
    0.1,
    0.28,
  );
  facet(
    [934, 229, 958, 236, 975, 250, 987, 268, 993, 281, 978, 273, 963, 254],
    0.3,
    0.1,
  );
  facet(
    [905, 300, 960, 318, 1010, 322, 1030, 345, 1010, 360, 960, 360, 930, 335],
    0,
    -0.4,
  );
  groove([905, 222, 945, 246, 975, 296, 1004, 330]);
  groove([903, 262, 930, 268, 958, 300], 0.9);

  // The edges that catch the light.
  ridge([612, 239, 640, 237, 690, 247, 770, 265, 815, 283, 850, 303, 900, 336]);
  ridge([752, 355, 791, 339, 800, 338, 892, 353, 944, 367]);
  ridge([750, 352, 792, 377, 812, 390, 822, 402, 900, 399, 940, 372]);
  ridge([215, 245, 262, 266, 350, 285, 388, 303, 426, 330, 455, 356]);
  ridge([160, 247, 215, 270, 262, 296, 318, 318, 350, 341, 372, 354, 400, 360]);
  ridge([440, 374, 520, 374, 610, 394, 668, 387], 60);
  ridge([735, 368, 704, 385, 660, 412, 576, 458, 561, 474, 561, 590], 60);
  ridge([788, 400, 694, 438, 634, 472, 608, 490, 603, 526, 595, 558], 45);
  ridge([648, 621, 690, 636, 734, 650]);
  ridge([934, 229, 963, 254, 978, 273, 993, 281], 60);
}
