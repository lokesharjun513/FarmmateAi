import 'package:mobile/app/theme/farmmate_theme.dart';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../../../app/theme/dashboard_tokens.dart';

/// Reusable Liquid Glass surface.
///
/// The blur is clipped to the rounded region and the layer is cheap to
/// reuse: one BackdropFilter, no nested blurs. A 0.5px translucent border and
/// a top-edge highlight give the glass its edge.
class GlassContainer extends StatelessWidget {
  const GlassContainer({
    super.key,
    required this.child,
    this.borderRadius,
    this.padding = const EdgeInsets.all(16),
    this.blurSigma = FarmMateMetrics.glassSigma,
    this.fill,
    this.borderColor,
    this.gradient,
    this.shadows = true,
    this.width,
    this.height,
    this.onTap,
  });

  final Widget child;
  final BorderRadius? borderRadius;
  final EdgeInsets padding;
  final double blurSigma;
  final Color? fill;
  final Color? borderColor;
  final Gradient? gradient;
  final bool shadows;
  final double? width;
  final double? height;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    final radius =
        borderRadius ?? BorderRadius.circular(DashboardMetrics.cardRadius);

    final fillColor = fill ?? tokens.glassFill;

    Widget inner = Container(
      width: width,
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient:
            gradient ??
            LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                fillColor,
                fillColor.withValues(alpha: fillColor.a * 0.86),
              ],
            ),
        border: Border.all(
          color: borderColor ?? tokens.glassBorder,
          width: 0.5,
        ),
      ),
      child: child,
    );

    // Inner top-edge highlight.
    inner = Stack(
      children: [
        inner,
        Positioned(
          top: 0.4,
          left: 18,
          right: 18,
          child: IgnorePointer(
            child: Container(
              height: 0.8,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.transparent,
                    tokens.glassHighlight,
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );

    if (onTap != null) {
      inner = Material(
        color: Colors.transparent,
        child: InkWell(onTap: onTap, borderRadius: radius, child: inner),
      );
    }

    if (blurSigma > 0) {
      inner = ClipRRect(
        borderRadius: radius,
        child: BackdropFilter.grouped(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: inner,
        ),
      );
    } else {
      inner = ClipRRect(borderRadius: radius, child: inner);
    }

    return RepaintBoundary(
      child: Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: shadows
              ? [
                  BoxShadow(
                    color: tokens.contactShadow,
                    blurRadius: 2,
                    offset: const Offset(0, 1),
                  ),
                  BoxShadow(
                    color: tokens.ambientShadow,
                    blurRadius: 30,
                    spreadRadius: -16,
                    offset: const Offset(0, 16),
                  ),
                ]
              : null,
        ),
        child: inner,
      ),
    );
  }
}
