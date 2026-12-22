// Generates bundled crop thumbnail PNGs into assets/crops/.
//
// Run with: flutter test tool/generate_crop_thumbnails_test.dart
//
// The images are flat vector glyphs drawn with dart:ui. They represent common
// crops plus a generic sprout fallback. Each PNG is 144x144 (renders at
// 72dp at 2x device pixel ratio).
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const int canvasSize = 144;
const String outDirectory = 'assets/crops';

class CropArt {
  const CropArt(this.paint);

  final void Function(Canvas canvas) paint;
}

const Map<String, CropArt> cropArts = {
  'rice': CropArt(_paintRice),
  'maize': CropArt(_paintMaize),
  'groundnut': CropArt(_paintGroundnut),
  'tomato': CropArt(_paintTomato),
  'cotton': CropArt(_paintCotton),
  'banana': CropArt(_paintBanana),
  'chili': CropArt(_paintChili),
  'sugarcane': CropArt(_paintSugarcane),
  'generic': CropArt(_paintGeneric),
};

void main() {
  testWidgets('generates crop thumbnail PNGs', (tester) async {
    await tester.runAsync(() async {
      Directory(outDirectory).createSync(recursive: true);

      for (final entry in cropArts.entries) {
        final bytes = await _renderPng(entry.value);
        final file = File('$outDirectory/${entry.key}.png');
        file.writeAsBytesSync(bytes);
        // ignore: avoid_print
        print('wrote ${file.path} (${bytes.length} bytes)');
      }
    });
  });
}

Future<Uint8List> _renderPng(CropArt art) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);

  final background = Paint()
    ..shader = ui.Gradient.linear(
      const Offset(0, 0),
      Offset(canvasSize.toDouble(), canvasSize.toDouble()),
      const [Color(0xFFE7F2E8), Color(0xFFD6E8D9)],
    );

  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, canvasSize.toDouble(), canvasSize.toDouble()),
      const Radius.circular(34),
    ),
    background,
  );

  art.paint(canvas);

  final picture = recorder.endRecording();
  final image = await picture.toImage(canvasSize, canvasSize);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);

  return data!.buffer.asUint8List();
}

Path _stalk(double x, double topY, double bottomY, double bend) {
  return Path()
    ..moveTo(x - bend, topY)
    ..quadraticBezierTo(x + bend * 0.6, (topY + bottomY) / 2, x, bottomY);
}

void _stroke(Canvas canvas, Path path, Color color, double width) {
  final paint = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  canvas.drawPath(path, paint);
}

void _fillCircle(Canvas canvas, Offset center, double radius, Color color) {
  canvas.drawCircle(center, radius, Paint()..color = color);
}

void _fillOval(
  Canvas canvas,
  Rect rect,
  Color color, {
  double angle = 0,
}) {
  canvas.save();
  canvas.translate(rect.center.dx, rect.center.dy);
  canvas.rotate(angle);
  canvas.translate(-rect.center.dx, -rect.center.dy);
  canvas.drawOval(rect, Paint()..color = color);
  canvas.restore();
}

const _stalkGreen = Color(0xFF2E7D46);
const _leafGreen = Color(0xFF1F6B3A);
const _amber = Color(0xFFE8B84B);
const _red = Color(0xFFD94E38);
const _brown = Color(0xFF9A6B3F);
const _white = Color(0xFFFFFFFF);
const _darkGreen = Color(0xFF16501F);

void _paintRice(Canvas canvas) {
  const stalks = [Offset(50, 0), Offset(72, 0), Offset(94, 0)];

  for (final stalk in stalks) {
    _stroke(
      canvas,
      _stalk(stalk.dx, 52, 132, 4),
      _stalkGreen,
      6,
    );

    for (var i = 0; i < 3; i++) {
      _fillCircle(
        canvas,
        Offset(stalk.dx - 10 + i * 10, 40 + (i.isEven ? 0 : 8)),
        5.5,
        _amber,
      );
    }
  }
}

void _paintMaize(Canvas canvas) {
  // Husks.
  _stroke(canvas, _stalk(66, 42, 130, 26), _leafGreen, 7);
  _stroke(canvas, _stalk(78, 42, 130, -26), _leafGreen, 7);

  // Cob.
  final cobRect = Rect.fromLTWH(58, 46, 28, 84);
  canvas.drawRRect(
    RRect.fromRectAndRadius(cobRect, const Radius.circular(12)),
    Paint()..color = _amber,
  );

  // Kernel grid.
  final gridPaint = Paint()
    ..color = const Color(0xFFB98A2E)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2;

  for (var i = 1; i < 5; i++) {
    final y = cobRect.top + (cobRect.height / 5) * i;
    canvas.drawLine(
      Offset(cobRect.left + 3, y),
      Offset(cobRect.right - 3, y),
      gridPaint,
    );
  }

  for (var i = 1; i < 4; i++) {
    final x = cobRect.left + (cobRect.width / 4) * i;
    canvas.drawLine(
      Offset(x, cobRect.top + 4),
      Offset(x, cobRect.bottom - 4),
      gridPaint,
    );
  }
}

void _paintGroundnut(Canvas canvas) {
  _fillOval(
    canvas,
    const Rect.fromLTWH(38, 58, 30, 16),
    _brown,
    angle: -0.6,
  );
  _fillOval(
    canvas,
    const Rect.fromLTWH(72, 76, 30, 16),
    _brown,
    angle: 0.5,
  );

  final seamPaint = Paint()
    ..color = const Color(0xFF7C4E26)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.5;

  canvas.drawLine(
    const Offset(50, 62),
    const Offset(58, 72),
    seamPaint,
  );
  canvas.drawLine(
    const Offset(76, 80),
    const Offset(84, 90),
    seamPaint,
  );
}

void _paintTomato(Canvas canvas) {
  _fillCircle(canvas, const Offset(72, 80), 34, _red);

  // Highlight.
  _fillCircle(canvas, const Offset(58, 68), 8, const Color(0xFFFF8A70));

  // Leaves.
  for (var i = 0; i < 5; i++) {
    final angle = -0.6 + i * 0.6;
    _fillOval(
      canvas,
      Rect.fromCenter(center: const Offset(72, 54), width: 16, height: 7),
      _leafGreen,
      angle: angle,
    );
  }
}

void _paintCotton(Canvas canvas) {
  _fillCircle(canvas, const Offset(72, 62), 22, _white);
  _fillCircle(canvas, const Offset(56, 74), 12, _white);
  _fillCircle(canvas, const Offset(88, 74), 12, _white);
  _fillCircle(canvas, const Offset(72, 80), 13, _white);

  _fillOval(
    canvas,
    const Rect.fromLTWH(48, 100, 18, 8),
    _leafGreen,
    angle: -0.4,
  );
  _fillOval(
    canvas,
    const Rect.fromLTWH(76, 102, 18, 8),
    _leafGreen,
    angle: 0.4,
  );
}

void _paintBanana(Canvas canvas) {
  final arc = Path()
    ..moveTo(104, 40)
    ..quadraticBezierTo(44, 42, 48, 108);

  _stroke(canvas, arc, _amber, 15);

  _fillCircle(canvas, const Offset(51, 110), 5, _brown);
  _fillCircle(canvas, const Offset(104, 40), 5, _darkGreen);
}

void _paintChili(Canvas canvas) {
  _stroke(
    canvas,
    Path()
      ..moveTo(98, 34)
      ..quadraticBezierTo(108, 64, 68, 74)
      ..quadraticBezierTo(46, 82, 50, 112),
    _red,
    13,
  );

  _stroke(
    canvas,
    Path()
      ..moveTo(98, 34)
      ..quadraticBezierTo(104, 24, 114, 22),
    _darkGreen,
    6,
  );
}

void _paintSugarcane(Canvas canvas) {
  for (final dx in [54.0, 72.0, 90.0]) {
    final stalk = Path()
      ..moveTo(dx + 12, 36)
      ..lineTo(dx - 12, 132);

    _stroke(canvas, stalk, _stalkGreen, 13);

    final nodePaint = Paint()
      ..color = _darkGreen
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;

    for (var y = 60.0; y <= 120; y += 20) {
      canvas.drawLine(
        Offset(dx + 12 - (y - 36) * 0.25, y),
        Offset(dx + 12 - (y - 36) * 0.25 + 6, y),
        nodePaint,
      );
    }
  }
}

void _paintGeneric(Canvas canvas) {
  _stroke(
    canvas,
    Path()
      ..moveTo(72, 132)
      ..quadraticBezierTo(70, 96, 72, 70),
    _stalkGreen,
    7,
  );

  _fillOval(
    canvas,
    const Rect.fromLTWH(44, 56, 30, 14),
    _leafGreen,
    angle: -0.5,
  );
  _fillOval(
    canvas,
    const Rect.fromLTWH(70, 50, 30, 14),
    _leafGreen,
    angle: 0.5,
  );
}
