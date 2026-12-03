import 'dart:typed_data';
import 'dart:ui';

/// The painted graphics of one side of the bike, seen from that side.
///
/// Drawn in the pixel coordinates of the reference photo, from (130, 150) to
/// (1154, 662). The right side is the top half of the image.
Future<Image> paintLivery() async {
  const scale = 3.0;
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder)..scale(scale);
  for (final right in [true, false]) {
    canvas
      ..save()
      ..translate(0, right ? 0 : 512)
      ..clipRect(const Rect.fromLTWH(0, 0, 1024, 512))
      ..translate(-130, -150);
    _paintSide(canvas, right: right);
    canvas.restore();
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    (1024 * scale).round(),
    (1024 * scale).round(),
  );
  picture.dispose();
  return image;
}

const _white = Color(0xFFF1F2F4);
const _silver = Color(0xFFB9BCC1);
const _red = Color(0xFFD3121C);
const _ink = Color(0xFF2B2C30);
const _slate = Color(0xFF4A4C51);
const _black = Color(0xFF1B1C1F);

void _paintSide(Canvas canvas, {required bool right}) {
  Path shape(List<double> p) {
    final path = Path()..moveTo(p[0], p[1]);
    for (var i = 2; i < p.length; i += 2) {
      path.lineTo(p[i], p[i + 1]);
    }
    return path..close();
  }

  void fill(List<double> p, Color color) =>
      canvas.drawPath(shape(p), Paint()..color = color);
  void line(List<double> p, Color color, double width) {
    final path = Path()..moveTo(p[0], p[1]);
    for (var i = 2; i < p.length; i += 2) {
      path.lineTo(p[i], p[i + 1]);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width,
    );
  }

  /// A woven mesh, clipped to a shape.
  void grille(List<double> p) {
    fill(p, _black);
    canvas
      ..save()
      ..clipPath(shape(p));
    final bounds = shape(p).getBounds();
    final dot = Paint()..color = const Color(0xFF55575D);
    for (var y = bounds.top; y < bounds.bottom; y += 2.6) {
      final shift = ((y - bounds.top) / 2.6).round().isOdd ? 1.7 : 0.0;
      for (var x = bounds.left + shift; x < bounds.right; x += 3.4) {
        canvas.drawCircle(Offset(x, y), 0.75, dot);
      }
    }
    canvas.restore();
    line([...p, p[0], p[1]], const Color(0xFF606268), 1.2);
  }

  canvas.drawColor(_white, BlendMode.src);

  // Tail: a red sweep under a dark one, and the model name.
  fill([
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
  ], _red);
  fill([332, 309, 365, 318, 409, 317, 425, 329, 388, 330, 362, 320], _ink);
  canvas
    ..save()
    ..translate(right ? 254 : 322, right ? 266 : 285);
  if (right) {
    canvas.transform(_matrix(1, 0.27, 0.3, 1));
  } else {
    canvas.transform(_matrix(-1, -0.27, 0.3, 1));
  }
  _word(canvas, 'NS', 0, _red);
  _word(canvas, '200', 25, _ink);
  canvas.restore();

  // Tank: the red band and the vent.
  fill([
    601,
    288,
    612,
    281,
    655,
    270,
    683,
    267,
    772,
    293,
    783,
    310,
    705,
    295,
    645,
    308,
  ], _red);
  line([612, 238, 640, 237, 690, 246, 770, 266, 800, 283], _silver, 0.9);

  grille([765, 271, 785, 279, 800, 297, 817, 318, 783, 310]);
  fill([878, 321, 905, 335, 933, 359, 903, 345, 890, 338], _red);
  // The shadow gap between the tank and the shroud.
  fill([783, 311, 817, 319, 892, 346, 884, 350, 790, 332, 780, 320], _black);

  // Shroud: a large, sliced "200".
  canvas
    ..save()
    ..clipPath(
      shape([
        738,
        352,
        790,
        329,
        800,
        327,
        895,
        344,
        950,
        360,
        950,
        380,
        905,
        403,
        895,
        408,
        818,
        413,
        805,
        395,
        790,
        383,
      ]),
    );
  fill([820, 400, 900, 399, 905, 412, 818, 414], _silver);
  for (final (n, x, y) in const [
    (0, 754.0, 357.0),
    (1, 812.0, 373.0),
    (2, 873.0, 391.0),
  ]) {
    canvas
      ..save()
      ..translate(x, y)
      ..transform(_matrix(1, 0.25, 0.92, -0.52));
    // Read from the left side, the number runs the other way.
    final digit = right ? n : 2 - n;
    if (!right) {
      canvas
        ..translate(51, 0)
        ..scale(-1, 1);
    }
    final path = Path();
    if (digit == 0) {
      path
        ..moveTo(5, 46)
        ..lineTo(43, 46)
        ..lineTo(46, 43)
        ..lineTo(46, 25)
        ..lineTo(4, 25)
        ..lineTo(4, 5)
        ..lineTo(48, 5);
    } else {
      path
        ..moveTo(8, 5)
        ..lineTo(42, 5)
        ..lineTo(46, 9)
        ..lineTo(46, 42)
        ..lineTo(42, 46)
        ..lineTo(8, 46)
        ..lineTo(4, 42)
        ..lineTo(4, 9)
        ..close();
    }
    Paint ink(Color color, double width) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.bevel
      ..strokeWidth = width;
    canvas
      ..drawPath(path.shift(const Offset(1.6, -1.2)), ink(_red, 13.5))
      ..drawPath(path, ink(_ink, 12.5));
    canvas.restore();
  }
  canvas.restore();

  // The black side cover below the seat. The first shape reaches past its edge.
  fill([415, 364, 590, 360, 700, 388, 600, 470, 500, 470, 430, 400], _black);
  fill([
    425,
    364,
    500,
    362,
    590,
    366,
    668,
    386,
    610,
    394,
    520,
    374,
    440,
    374,
  ], _slate);
  grille([
    465,
    377,
    515,
    378,
    565,
    384,
    612,
    395,
    600,
    403,
    556,
    424,
    558,
    412,
  ]);

  // Belly pan.
  fill([600, 585, 800, 585, 800, 670, 600, 670], _black);
  fill([648, 621, 700, 627, 722, 634, 734, 650, 690, 636], _white);
  fill([715, 631, 763, 611, 797, 633, 760, 634], _red);
  fill([722, 634, 797, 633, 735, 649], _silver);

  // Headlamp cowl: gloss black, with a red blade.
  fill([888, 150, 1154, 150, 1154, 380, 955, 380, 888, 300], _black);
  fill([925, 190, 1010, 190, 1040, 300, 1000, 300, 965, 240, 910, 217], _slate);
  fill([
    934,
    229,
    958,
    236,
    975,
    250,
    987,
    268,
    993,
    281,
    978,
    273,
    963,
    254,
  ], _red);
}

/// The 2D linear map taking (1, 0) to (a, b) and (0, 1) to (c, d).
Float64List _matrix(double a, double b, double c, double d) =>
    Float64List.fromList([a, b, 0, 0, c, d, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);

/// Squared-off lettering, like the decals on the tail.
void _word(Canvas canvas, String word, double x, Color color) {
  const strokes = {
    'N': [0.0, 7.0, 0.0, 0.0, 7.0, 7.0, 7.0, 0.0],
    'S': [8.0, 0.0, 0.0, 0.0, 0.0, 3.5, 7.0, 3.5, 7.0, 7.0, -1.0, 7.0],
    '2': [-1.0, 0.0, 7.0, 0.0, 7.0, 3.5, 0.0, 3.5, 0.0, 7.0, 8.0, 7.0],
    '0': [0.0, 0.0, 7.0, 0.0, 7.0, 7.0, 0.0, 7.0, 0.0, -1.0],
  };
  for (final (i, letter) in word.split('').indexed) {
    final p = strokes[letter]!;
    final path = Path()..moveTo(x + i * 12 + p[0], p[1]);
    for (var k = 2; k < p.length; k += 2) {
      path.lineTo(x + i * 12 + p[k], p[k + 1]);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
  }
}
