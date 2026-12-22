import 'package:flutter/material.dart';

/// Shared "seedling growing from soil" illustration, custom-painted with
/// Flutter so no external asset or license is needed.

/// Originally defined privately inside the Crops Dashboard
/// (`crops_tab.dart`) and reused here so the crop plan generation screen shows
/// the same approved artwork.

class SeedlingIllustration extends StatelessWidget {
  const SeedlingIllustration({super.key, this.width = 210, this.height = 200});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: _SeedlingPainter(),
      ),
    );
  }
}

class _SeedlingPainter extends CustomPainter {
  static const Color _mintBackground = Color(0xFFE7F4E3);
  static const Color _leafGreen = Color(0xFF3D8B4A);
  static const Color _leafDarkGreen = Color(0xFF2A6B35);
  static const Color _stemGreen = Color(0xFF5A8F60);
  static const Color _soilBrown = Color(0xFF8B6B4A);
  static const Color _soilDarkBrown = Color(0xFF6B4E35);
  static const Color _rootColor = Color(0xFF7A5A3A);

  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width / 2;
    final centerY = size.height / 2;

    // --- Soft mint organic background blob ---
    final bgPaint = Paint()
      ..color = _mintBackground
      ..style = PaintingStyle.fill;

    final bgPath = Path();
    bgPath.addOval(Rect.fromCenter(
      center: Offset(centerX, centerY + 10),
      width: size.width * 0.85,
      height: size.height * 0.80,
    ));
    canvas.drawPath(bgPath, bgPaint);

    // --- Decorative small circle accents ---
    final accentPaint = Paint()
      ..color = const Color(0xFFD0E8D0)
      ..style = PaintingStyle.fill;

    canvas.drawCircle(Offset(centerX - 55, centerY - 50), 12, accentPaint);
    canvas.drawCircle(Offset(centerX + 65, centerY - 35), 8, accentPaint);
    canvas.drawCircle(Offset(centerX + 50, centerY + 55), 10, accentPaint);
    canvas.drawCircle(Offset(centerX - 45, centerY + 60), 7, accentPaint);

    // --- Soil mound (organic mound shape) ---
    final soilPath = Path();
    soilPath.moveTo(centerX - 55, centerY + 55);
    soilPath.quadraticBezierTo(
      centerX - 30,
      centerY + 40,
      centerX,
      centerY + 38,
    );
    soilPath.quadraticBezierTo(
      centerX + 30,
      centerY + 40,
      centerX + 55,
      centerY + 55,
    );
    soilPath.lineTo(centerX + 55, centerY + 62);
    soilPath.lineTo(centerX - 55, centerY + 62);
    soilPath.close();

    final soilPaint = Paint()
      ..color = _soilBrown
      ..style = PaintingStyle.fill;
    canvas.drawPath(soilPath, soilPaint);

    // Soil texture dots
    final soilDotPaint = Paint()
      ..color = _soilDarkBrown
      ..style = PaintingStyle.fill;

    canvas.drawCircle(Offset(centerX - 20, centerY + 52), 3, soilDotPaint);
    canvas.drawCircle(Offset(centerX + 15, centerY + 48), 2.5, soilDotPaint);
    canvas.drawCircle(Offset(centerX + 30, centerY + 53), 2, soilDotPaint);
    canvas.drawCircle(Offset(centerX - 35, centerY + 56), 2, soilDotPaint);
    canvas.drawCircle(Offset(centerX + 5, centerY + 54), 2.5, soilDotPaint);

    // --- Small visible roots ---
    final rootPaint = Paint()
      ..color = _rootColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

    final rootPath1 = Path();
    rootPath1.moveTo(centerX - 8, centerY + 48);
    rootPath1.quadraticBezierTo(
      centerX - 15,
      centerY + 58,
      centerX - 20,
      centerY + 65,
    );
    canvas.drawPath(rootPath1, rootPaint);

    final rootPath2 = Path();
    rootPath2.moveTo(centerX + 8, centerY + 46);
    rootPath2.quadraticBezierTo(
      centerX + 15,
      centerY + 55,
      centerX + 22,
      centerY + 62,
    );
    canvas.drawPath(rootPath2, rootPaint);

    final rootPath3 = Path();
    rootPath3.moveTo(centerX, centerY + 44);
    rootPath3.quadraticBezierTo(
      centerX,
      centerY + 56,
      centerX + 3,
      centerY + 64,
    );
    canvas.drawPath(rootPath3, rootPaint);

    // --- Stem ---
    final stemPaint = Paint()
      ..color = _stemGreen
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;

    final stemPath = Path();
    stemPath.moveTo(centerX, centerY + 45);
    stemPath.quadraticBezierTo(
      centerX + 2,
      centerY + 15,
      centerX - 5,
      centerY - 15,
    );
    canvas.drawPath(stemPath, stemPaint);

    // --- Left leaf ---
    _drawLeaf(
      canvas,
      centerX: centerX - 2,
      centerY: centerY - 5,
      width: 52,
      height: 30,
      rotation: -2.5,
      color: _leafGreen,
      darkColor: _leafDarkGreen,
      veinColor: const Color(0xFF2D7A3A),
    );

    // --- Right leaf ---
    _drawLeaf(
      canvas,
      centerX: centerX + 3,
      centerY: centerY - 18,
      width: 58,
      height: 33,
      rotation: 2.8,
      color: _leafGreen,
      darkColor: _leafDarkGreen,
      veinColor: const Color(0xFF2D7A3A),
    );

    // --- Top small leaf (new growth) ---
    _drawLeaf(
      canvas,
      centerX: centerX - 8,
      centerY: centerY - 30,
      width: 35,
      height: 20,
      rotation: -2.8,
      color: _leafGreen,
      darkColor: _leafDarkGreen,
      veinColor: const Color(0xFF2D7A3A),
    );
  }

  void _drawLeaf(
    Canvas canvas, {
    required double centerX,
    required double centerY,
    required double width,
    required double height,
    required double rotation,
    required Color color,
    required Color darkColor,
    required Color veinColor,
  }) {
    canvas.save();
    canvas.translate(centerX, centerY);
    canvas.rotate(rotation);

    // Leaf shape using quadratic bezier curves
    final leafPath = Path();
    leafPath.moveTo(0, -height / 2);
    leafPath.quadraticBezierTo(
      width / 2,
      -height / 4,
      width / 2,
      height / 4,
    );
    leafPath.quadraticBezierTo(
      width / 2,
      height / 2,
      0,
      height / 2,
    );
    leafPath.quadraticBezierTo(
      -width / 2,
      height / 2,
      -width / 2,
      height / 4,
    );
    leafPath.quadraticBezierTo(
      -width / 2,
      -height / 4,
      0,
      -height / 2,
    );
    leafPath.close();

    // Shadow/depth
    final shadowPaint = Paint()
      ..color = darkColor.withValues(alpha: 0.25)
      ..style = PaintingStyle.fill;
    canvas.drawPath(
      (Path()..addPath(leafPath, const Offset(2, 2))),
      shadowPaint,
    );

    // Main leaf fill
    final leafPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawPath(leafPath, leafPaint);

    // Leaf edge highlight
    final highlightPaint = Paint()
      ..color = color.withValues(alpha: 0.4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(leafPath, highlightPaint);

    // Central vein
    final veinPaint = Paint()
      ..color = veinColor.withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    final veinPath = Path();
    veinPath.moveTo(0, -height / 2 + 3);
    veinPath.lineTo(0, height / 2 - 3);
    canvas.drawPath(veinPath, veinPaint);

    // Side veins
    for (var i = 0; i < 3; i++) {
      final y = -height / 2 + 6 + i * (height / 4);
      final xOffset = (width / 3) * (1 - i * 0.2);

      final leftVein = Path();
      leftVein.moveTo(0, y);
      leftVein.quadraticBezierTo(
        -xOffset / 2,
        y + 2,
        -xOffset,
        y + 4,
      );
      canvas.drawPath(leftVein, veinPaint);

      final rightVein = Path();
      rightVein.moveTo(0, y);
      rightVein.quadraticBezierTo(
        xOffset / 2,
        y + 2,
        xOffset,
        y + 4,
      );
      canvas.drawPath(rightVein, veinPaint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}