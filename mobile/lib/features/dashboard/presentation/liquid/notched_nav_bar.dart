import 'package:mobile/app/theme/farm_motion.dart';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../../../app/theme/dashboard_tokens.dart';
import '../widgets/dashboard_icons.dart';
import 'press_scale.dart';

/// One destination rendered by [NotchedNavBar].
class NotchedNavItem {
  const NotchedNavItem({
    required this.id,
    required this.label,
    required this.icon,
    required this.activeIcon,
  });

  final String id;
  final String label;
  final DashboardIconRole icon;
  final DashboardIconRole activeIcon;
}

/// The genuine transparent notch cut into the top edge of the navigation
/// surface, symmetric around the horizontal centre of [size].
///
/// The cutout follows a circle of [DashboardMetrics.navNotchRadius] around the
/// raised button's centre and joins the flat top edge through cubic shoulders,
/// so the curve is smooth where it meets the bar. Because the path is used to
/// clip the surface, the area inside the notch stays transparent and the
/// screen behind the bar remains visible around the button.
Path buildNotchedNavPath(Size size) {
  final width = size.width;
  final height = size.height;
  final centerX = width / 2;
  const cornerRadius = DashboardMetrics.navRadius;
  const notchRadius = DashboardMetrics.navNotchRadius;
  const notchCenterY = DashboardMetrics.navNotchCenterY;

  final circleCenter = Offset(centerX, notchCenterY);
  final tangentOrigin = Offset(centerX - notchRadius - 5, 0);
  final shoulder = tangentOrigin.dx - 21;
  const inset = cornerRadius * .34;

  // Tangent from the top edge to the clearance circle.
  final toOrigin = tangentOrigin - circleCenter;
  final distance = toOrigin.distance;
  final halfAngle = math.acos((notchRadius / distance).clamp(-1.0, 1.0));
  final originAngle = math.atan2(toOrigin.dy, toOrigin.dx);
  final firstCandidate = originAngle + halfAngle;
  final secondCandidate = originAngle - halfAngle;
  // Of the two tangent points pick the lower one (screen y grows downwards).
  final leftAngle = math.sin(firstCandidate) >= math.sin(secondCandidate)
      ? firstCandidate
      : secondCandidate;
  final leftTangent = Offset(
    circleCenter.dx + notchRadius * math.cos(leftAngle),
    circleCenter.dy + notchRadius * math.sin(leftAngle),
  );
  final rightTangent = Offset(2 * centerX - leftTangent.dx, leftTangent.dy);
  final rightAngle = math.atan2(
    rightTangent.dy - circleCenter.dy,
    rightTangent.dx - circleCenter.dx,
  );
  // Left tangent sits below-left of the circle and the right one below-right;
  // normalize to the negative sweep that passes through the notch bottom.
  var sweep = rightAngle - leftAngle;
  if (sweep > 0) sweep -= 2 * math.pi;

  return Path()
    ..moveTo(cornerRadius, 0)
    ..lineTo(shoulder, 0)
    ..cubicTo(
      shoulder + 12,
      0,
      tangentOrigin.dx,
      0,
      leftTangent.dx,
      leftTangent.dy,
    )
    ..arcTo(
      Rect.fromCircle(center: circleCenter, radius: notchRadius),
      leftAngle,
      sweep,
      false,
    )
    ..cubicTo(
      width - tangentOrigin.dx,
      0,
      width - shoulder - 12,
      0,
      width - shoulder,
      0,
    )
    ..lineTo(width - cornerRadius, 0)
    ..cubicTo(width - inset, 0, width, inset, width, cornerRadius)
    ..lineTo(width, height - cornerRadius)
    ..cubicTo(
      width,
      height - inset,
      width - inset,
      height,
      width - cornerRadius,
      height,
    )
    ..lineTo(cornerRadius, height)
    ..cubicTo(inset, height, 0, height - inset, 0, height - cornerRadius)
    ..lineTo(0, cornerRadius)
    ..cubicTo(0, inset, inset, 0, cornerRadius, 0)
    ..close();
}

/// Floating white navigation surface with a raised, always-green Ask AI
/// button sitting in a real transparent notch.
class NotchedNavBar extends StatelessWidget {
  const NotchedNavBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.centerIndex = 2,
  });

  final List<NotchedNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final int centerIndex;

  static const Duration animationDuration = Duration(milliseconds: 220);

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final barHeight = DashboardMetrics.navBarHeight(textScale);
    final centerItem = items[centerIndex];

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(
        DashboardMetrics.navSideMargin,
        0,
        DashboardMetrics.navSideMargin,
        DashboardMetrics.navBottomOffset,
      ),
      child: Center(
        heightFactor: 1,
        widthFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SizedBox(
            // The extra top space keeps the raised button hit-testable.
            height: barHeight + DashboardMetrics.navRaisedProtrusion,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.bottomCenter,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: barHeight,
                  child: _NavSurface(
                    key: const Key('bottom_navigation_bar'),
                    child: Row(
                      children: [
                        for (var i = 0; i < items.length; i++)
                          Expanded(
                            child: _NavDestination(
                              key: Key('bottom_nav_${items[i].id}'),
                              item: items[i],
                              selected: selectedIndex == i,
                              center: i == centerIndex,
                              onTap: () => onSelected(i),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  child: PressScale(
                    child: _CenterButton(
                      key: Key('bottom_nav_${centerItem.id}_raised'),
                      label: centerItem.label,
                      selected: selectedIndex == centerIndex,
                      onTap: () => onSelected(centerIndex),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavSurface extends StatelessWidget {
  const _NavSurface({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: const _NavSurfacePainter(),
      child: ClipPath(
        clipper: const _NotchedNavClipper(),
        clipBehavior: Clip.antiAlias,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
          child: Material(
            color: DashboardNavTokens.surface.withValues(alpha: .91),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _NotchedNavClipper extends CustomClipper<Path> {
  const _NotchedNavClipper();

  @override
  Path getClip(Size size) => buildNotchedNavPath(size);

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _NavSurfacePainter extends CustomPainter {
  const _NavSurfacePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final path = buildNotchedNavPath(size);
    canvas.drawShadow(path, DashboardNavTokens.shadow, 5, true);
  }

  @override
  bool shouldRepaint(covariant _NavSurfacePainter oldDelegate) => false;
}

class _NavDestination extends StatelessWidget {
  const _NavDestination({
    super.key,
    required this.item,
    required this.selected,
    required this.center,
    required this.onTap,
  });

  final NotchedNavItem item;
  final bool selected;
  final bool center;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? DashboardNavTokens.active
        : DashboardNavTokens.inactive;

    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : NotchedNavBar.animationDuration;
    return PressScale(
      child: Semantics(
        onTap: onTap,
        excludeSemantics: true,
        hidden: center,
        button: true,
        selected: selected,
        label: item.label,
        child: ExcludeSemantics(
          child: InkWell(
            onTap: onTap,
            customBorder: const StadiumBorder(),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Column(
                children: [
                  const SizedBox(height: DashboardMetrics.navItemTopPadding),
                  SizedBox(
                    height: 24,
                    width: 24,
                    child: center
                        ? null
                        : AnimatedSwitcher(
                            switchInCurve: FarmMotion.enter,
                            switchOutCurve: FarmMotion.exit.flipped,
                            duration: duration,
                            transitionBuilder:
                                (Widget child, Animation<double> animation) {
                                  return ScaleTransition(
                                    scale: animation,
                                    child: FadeTransition(
                                      opacity: animation,
                                      child: child,
                                    ),
                                  );
                                },
                            child: DashboardGlyph(
                              selected ? item.activeIcon : item.icon,
                              key: ValueKey(selected),
                              size: 24,
                              color: color,
                            ),
                          ),
                  ),
                  const SizedBox(height: 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: AnimatedDefaultTextStyle(
                      curve: FarmMotion.enter,
                      duration: duration,
                      style: TextStyle(
                        color: color,
                        fontSize: 11,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        letterSpacing: 0,
                        height: 1.15,
                      ),
                      child: Text(item.label, maxLines: 1, softWrap: false),
                    ),
                  ),
                  const SizedBox(height: 4),
                  AnimatedContainer(
                    duration: duration,
                    curve: selected ? FarmMotion.enter : FarmMotion.exit,
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected
                          ? DashboardNavTokens.active
                          : Colors.transparent,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CenterButton extends StatelessWidget {
  const _CenterButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: SizedBox(
          width: DashboardMetrics.navRaisedSize,
          height: DashboardMetrics.navRaisedSize,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: DashboardNavTokens.centerButton,
              boxShadow: [
                BoxShadow(
                  color: DashboardNavTokens.centerButton.withValues(
                    alpha: 0.20,
                  ),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onTap,
                child: const Center(
                  child: DashboardGlyph(
                    DashboardIconRole.navAskAiFilled,
                    color: Colors.white,
                    size: 26,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
