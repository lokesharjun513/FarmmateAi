import 'dart:math' show cos, sin;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/dashboard_tokens.dart';
import 'package:mobile/features/dashboard/presentation/liquid/notched_nav_bar.dart';

void main() {
  group('buildNotchedNavPath', () {
    const size = Size(360, DashboardMetrics.navHeight);
    final centerX = size.width / 2;
    final path = buildNotchedNavPath(size);

    test('the notch is a genuine transparent cutout', () {
      // Just below the raised button's bottom edge the surface is open.
      expect(
        path.contains(Offset(centerX, DashboardMetrics.navNotchCenterY + 30)),
        isFalse,
      );
      // Far below the notch the surface is solid.
      expect(path.contains(Offset(centerX, 60)), isTrue);
    });

    test('the notch stays clear of the raised button', () {
      // Every point on the button's circle plus the required clearance must
      // be outside the white surface.
      const buttonRadius = DashboardMetrics.navRaisedSize / 2;
      for (var degrees = 0; degrees <= 180; degrees += 10) {
        final radians = degrees * 3.141592653589793 / 180;
        final point = Offset(
          centerX + buttonRadius * 1.05 * -cos(radians),
          DashboardMetrics.navNotchCenterY + buttonRadius * 1.05 * sin(radians),
        );
        expect(path.contains(point), isFalse, reason: 'angle $degrees');
      }
    });

    test('the notch is symmetric', () {
      expect(
        path.contains(const Offset(40, 30)),
        path.contains(const Offset(360 - 40, 30)),
      );
    });

    test('the outer corners are rounded', () {
      expect(path.contains(const Offset(2, 2)), isFalse);
      expect(path.contains(const Offset(358, 2)), isFalse);
      expect(path.contains(const Offset(2, 66)), isFalse);
      expect(path.contains(const Offset(358, 66)), isFalse);
    });

    test('the surface is solid away from the notch', () {
      expect(path.contains(const Offset(30, 34)), isTrue);
      expect(path.contains(const Offset(330, 34)), isTrue);
    });
  });
}
