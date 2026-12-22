import 'package:flutter/material.dart';

import '../../../app/theme/farmmate_theme.dart';

/// Centered empty state with an optional action.
class IOSEmptyState extends StatelessWidget {
  const IOSEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: colors.fillSubtle,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 30, color: colors.textTertiary),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
          if ((message ?? '').isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12.5,
                height: 1.45,
              ),
            ),
          ],
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}

/// Inline error with retry.
class IOSErrorState extends StatelessWidget {
  const IOSErrorState({
    super.key,
    required this.message,
    required this.onRetry,
    this.title,
    this.retryLabel = 'Try again',
  });

  final String message;
  final VoidCallback onRetry;
  final String? title;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
      ),
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, color: colors.critical, size: 30),
          const SizedBox(height: 10),
          if ((title ?? '').isNotEmpty) ...[
            Text(
              title!,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
          ],
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12.5,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 14),
          OutlinedButton(onPressed: onRetry, child: Text(retryLabel)),
        ],
      ),
    );
  }
}

/// Shimmer-less skeleton list (calm, no continuous glow).
class IOSLoadingList extends StatelessWidget {
  const IOSLoadingList({super.key, this.count = 4, this.height = 76});

  final int count;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Column(
      children: List.generate(
        count,
        (index) => Container(
          height: height,
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                height: 12,
                width: 140,
                decoration: BoxDecoration(
                  color: colors.fillSubtle,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                height: 10,
                width: 90,
                decoration: BoxDecoration(
                  color: colors.fillSubtle.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small inline notice (info / warning / critical / success).
class IOSNotice extends StatelessWidget {
  const IOSNotice({
    super.key,
    required this.text,
    this.icon = Icons.info_outline_rounded,
    this.color,
  });

  final String text;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final effective = color ?? colors.blue;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: effective.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: effective),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 11.5,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
