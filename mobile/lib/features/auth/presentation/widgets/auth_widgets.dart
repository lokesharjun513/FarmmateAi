import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';

/// Shared shell for every authentication screen.
///
/// Semantic background, safe area, a keyboard-dismissing scroll view and a
/// quiet brand glow that adapts to light and dark mode.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({super.key, required this.child, this.maxWidth = 430});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: colors.isDark
            ? Brightness.light
            : Brightness.dark,
        statusBarBrightness: colors.isDark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: colors.systemBackground,
        systemNavigationBarIconBrightness: colors.isDark
            ? Brightness.light
            : Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: colors.systemBackground,
        body: Stack(
          children: [
            const _AuthBackground(),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compactWidth = constraints.maxWidth < 380;
                  final compactHeight = constraints.maxHeight < 680;
                  final horizontalPadding = compactWidth
                      ? FarmMateMetrics.screenMargin
                      : FarmMateMetrics.s5;
                  final topPadding = compactHeight ? FarmMateMetrics.s6 : 36.0;

                  return SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(
                      horizontalPadding,
                      topPadding,
                      horizontalPadding,
                      FarmMateMetrics.s7,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: maxWidth),
                        child: child,
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AuthBackground extends StatelessWidget {
  const _AuthBackground();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = colors.primaryAction;

    return IgnorePointer(
      child: ExcludeSemantics(
        child: Stack(
          children: [
            Positioned(
              top: -150,
              right: -120,
              child: _Glow(
                size: 330,
                color: primary.withValues(alpha: colors.isDark ? 0.10 : 0.05),
              ),
            ),
            Positioned(
              bottom: -190,
              left: -130,
              child: _Glow(
                size: 350,
                color: primary.withValues(alpha: colors.isDark ? 0.08 : 0.04),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
      ),
    );
  }
}

/// FarmMate brand mark built from semantic tokens.
class AuthBrandMark extends StatelessWidget {
  const AuthBrandMark({super.key, this.size = 68});

  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Semantics(
      label: 'FarmMate AI',
      image: true,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(size * 0.3),
          border: Border.all(color: colors.separator),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: size * 0.7,
              height: size * 0.7,
              decoration: BoxDecoration(
                color: colors.primaryAction.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(size * 0.22),
              ),
            ),
            Icon(
              Icons.eco_rounded,
              size: size * 0.4,
              color: colors.primaryAction,
            ),
            Positioned(
              top: size * 0.17,
              right: size * 0.17,
              child: Container(
                width: size * 0.11,
                height: size * 0.11,
                decoration: BoxDecoration(
                  color: colors.orange,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.surface, width: 2),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact header used by the secondary auth flows: back chevron, brand mark
/// and brand name.
class AuthHeader extends StatelessWidget {
  const AuthHeader({super.key, this.onBack, this.showBack = true});

  final VoidCallback? onBack;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Row(
      children: [
        if (showBack) ...[
          AuthCircleBackButton(onPressed: onBack),
          const SizedBox(width: FarmMateMetrics.s3),
        ],
        AuthBrandMark(size: 40),
        const SizedBox(width: FarmMateMetrics.s2 + 2),
        Expanded(
          child: Text(
            'FarmMate AI',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.primaryAction,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
        ),
      ],
    );
  }
}

/// Circular back control with a hairline border.
class AuthCircleBackButton extends StatelessWidget {
  const AuthCircleBackButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled = onPressed != null;

    return Semantics(
      button: true,
      label: context.l10n.t('authGoBack'),
      child: Material(
        color: colors.surface,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: colors.separator),
            ),
            child: Icon(
              Icons.chevron_left_rounded,
              size: 26,
              color: enabled ? colors.textPrimary : colors.textTertiary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Large page title for auth screens (28-34 range from the design system).
class AuthTitle extends StatelessWidget {
  const AuthTitle(this.text, {super.key, this.center = false});

  final String text;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Text(
      text,
      textAlign: center ? TextAlign.center : TextAlign.start,
      style: TextStyle(
        color: colors.textPrimary,
        fontSize: 30,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.8,
        height: 1.15,
      ),
    );
  }
}

/// Supporting copy under an [AuthTitle].
class AuthSubtitle extends StatelessWidget {
  const AuthSubtitle(
    this.text, {
    super.key,
    this.center = false,
    this.maxWidth = 360,
  });

  final String text;
  final bool center;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Text(
        text,
        textAlign: center ? TextAlign.center : TextAlign.start,
        style: TextStyle(
          color: colors.textSecondary,
          fontSize: 15.5,
          height: 1.45,
        ),
      ),
    );
  }
}

/// Grouped content card: solid surface, generous radius, no heavy border.
class AuthCard extends StatelessWidget {
  const AuthCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// Inline error banner with a live-region announcement.
class AuthErrorBanner extends StatelessWidget {
  const AuthErrorBanner({
    super.key,
    required this.message,
    this.semanticPrefix,
  });

  final String message;
  final String? semanticPrefix;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final prefix = semanticPrefix ?? context.l10n.t('authErrorSemantics');

    return Semantics(
      liveRegion: true,
      label: '$prefix: $message',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: colors.critical.withValues(alpha: 0.09),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.critical.withValues(alpha: 0.22)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(
                Icons.error_outline_rounded,
                size: 20,
                color: colors.critical,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: (textTheme.bodySmall ?? const TextStyle()).copyWith(
                  color: colors.critical,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Primary auth action with a loading label.
///
/// Stays an [ElevatedButton] because the existing auth tests locate the
/// primary action by widget type; the styling is the semantic token set.
class AuthPrimaryButton extends StatelessWidget {
  const AuthPrimaryButton({
    super.key,
    required this.label,
    required this.loadingLabel,
    required this.isLoading,
    required this.onPressed,
  });

  final String label;
  final String loadingLabel;
  final bool isLoading;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return ElevatedButton(
      onPressed: isLoading ? null : onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: colors.primaryAction,
        foregroundColor: colors.onAccent,
        disabledBackgroundColor: colors.primaryAction.withValues(alpha: 0.55),
        disabledForegroundColor: colors.onAccent,
        elevation: 0,
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(FarmMateMetrics.buttonRadius),
        ),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        child: isLoading
            ? Row(
                key: const ValueKey('auth-loading'),
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 17,
                    height: 17,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.onAccent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      loadingLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colors.onAccent,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              )
            : Row(
                key: const ValueKey('auth-label'),
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colors.onAccent,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.arrow_forward_rounded,
                    color: colors.onAccent,
                    size: 20,
                  ),
                ],
              ),
      ),
    );
  }
}

/// "Prompt + action" footer used on sign-in and sign-up screens.
class AuthFooter extends StatelessWidget {
  const AuthFooter({
    super.key,
    required this.prompt,
    required this.actionLabel,
    required this.onPressed,
  });

  final String prompt;
  final String actionLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          prompt,
          style: (textTheme.bodyMedium ?? const TextStyle()).copyWith(
            color: colors.textSecondary,
            fontSize: 14.5,
          ),
        ),
        TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(
            foregroundColor: colors.primaryAction,
            textStyle: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          child: Text(actionLabel),
        ),
      ],
    );
  }
}

/// Quiet value chips under the auth forms.
class BrandChips extends StatelessWidget {
  const BrandChips({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return Wrap(
      spacing: FarmMateMetrics.s2,
      runSpacing: FarmMateMetrics.s1,
      alignment: WrapAlignment.center,
      children: [
        _BrandChip(label: l10n.t('authChipFarming')),
        _BrandChip(label: l10n.t('authChipIntelligence')),
        _BrandChip(label: l10n.t('authChipSimplicity')),
      ],
    );
  }
}

class _BrandChip extends StatelessWidget {
  const _BrandChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: colors.fillSubtle,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: colors.textTertiary,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}
