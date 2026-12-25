import 'package:mobile/app/theme/farm_motion.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../providers/auth_provider.dart';
import '../widgets/auth_widgets.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();

  final _identifierController = TextEditingController();
  final _passwordController = TextEditingController();

  final _identifierFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();

  bool _obscurePassword = true;
  bool _isSubmitting = false;
  bool _reduceMotion = false;

  // ─── Animation ────────────────────────────────────────────────────────

  AnimationController? _animationController;
  Animation<double>? _fadeAnimation;
  Animation<Offset>? _slideAnimation;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_reduceMotion) {
        // Animation started via didChangeDependencies
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    if (reduceMotion == _reduceMotion) {
      return;
    }

    _reduceMotion = reduceMotion;

    if (_reduceMotion) {
      // Skip animations when reduced motion is enabled
      return;
    }
  }

  @override
  void didUpdateWidget(covariant LoginScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Animation controller managed via didChangeDependencies
  }

  @override
  void dispose() {
    _animationController?.dispose();
    _identifierController.dispose();
    _passwordController.dispose();
    _identifierFocusNode.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  // ─── Actions ─────────────────────────────────────────────────────────

  Future<void> _handleLogin() async {
    if (_isSubmitting) {
      return;
    }

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    FocusScope.of(context).unfocus();

    final authProvider = context.read<AuthProvider>();

    try {
      await authProvider.login(
        identifier: _identifierController.text.trim(),
        password: _passwordController.text,
      );

      if (!mounted) return;

      // If email verification is required, route to the email
      // verification screen instead of the dashboard.
      // The email delivery destination comes from the server response,
      // never from the raw identifier the user typed (which may be a
      // mobile number). Fall back to a generic display if the server
      // did not supply a masked_email.
      if (authProvider.verificationRequired) {
        final maskedEmail = authProvider.maskedEmailFromLogin;
        final validMaskedEmail =
            maskedEmail != null &&
            maskedEmail.contains('@') &&
            maskedEmail.trim().isNotEmpty;
        context.go(
          '/verify-email-otp',
          extra: {
            'masked_email': validMaskedEmail ? maskedEmail : null,
            'login_identifier': _identifierController.text.trim(),
            'code_sent': false,
          },
        );
        return;
      }

      if (authProvider.hasFarmerProfile) {
        context.go('/dashboard');
      } else {
        context.go('/onboarding');
      }
    } catch (e) {
      if (!mounted) return;
      // AuthProvider handles error internally
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  void _togglePasswordVisibility() {
    if (!mounted) return;
    setState(() {
      _obscurePassword = !_obscurePassword;
    });
  }

  // Returns the identifier trimmed / lowercased only when it looks like an
  // email. Mobile numbers are deliberately not pre-filled.
  String? _extractEmail(String identifier) {
    final clean = identifier.trim();

    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(clean) ? clean : null;
  }

  // ─── Build ───────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final isLoading = _isSubmitting || authProvider.isLoading;
    final errorMessage = authProvider.errorMessage;
    final colors = context.colors;
    final l10n = context.l10n;

    // Build animation controller if not created
    if (_animationController == null) {
      _animationController = AnimationController(
        vsync: this,
        duration: FarmMotion.standard,
      );

      _fadeAnimation = CurvedAnimation(
        parent: _animationController!,
        curve: const Interval(0, 0.9, curve: Curves.easeOutCubic),
      );

      _slideAnimation =
          Tween<Offset>(
            begin: const Offset(0, 0.025),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(
              parent: _animationController!,
              curve: Curves.easeOutCubic,
            ),
          );
    }

    // Start animation if not in reduced motion
    if (!_reduceMotion && !_animationController!.isAnimating) {
      _animationController!.forward();
    }

    return AuthScaffold(
      child: FadeTransition(
        opacity: _fadeAnimation!,
        child: SlideTransition(
          position: _slideAnimation!,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Logo ──
              const SizedBox(height: FarmMateMetrics.s6),
              const Center(child: AuthBrandMark(size: 64)),

              const SizedBox(height: FarmMateMetrics.s4),

              // ── FarmMate AI brand text ──
              Center(
                child: Text(
                  'FarmMate AI',
                  style: TextStyle(
                    color: colors.primaryAction,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
              ),

              const SizedBox(height: FarmMateMetrics.s7),

              // ── Heading ──
              Center(child: AuthTitle(l10n.t('loginTitle'), center: true)),

              const SizedBox(height: FarmMateMetrics.s2),

              // ── Subtitle ──
              Center(
                child: AuthSubtitle(
                  l10n.t('loginSubtitle'),
                  center: true,
                  maxWidth: 320,
                ),
              ),

              const SizedBox(height: FarmMateMetrics.s7),

              // ── Form card ──
              AuthCard(
                child: AutofillGroup(
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (errorMessage != null) ...[
                          AuthErrorBanner(
                            message: errorMessage,
                            semanticPrefix: l10n.t('loginErrorSemantics'),
                          ),
                          const SizedBox(height: 16),
                        ],
                        _buildIdentifierField(authProvider, isLoading),
                        const SizedBox(height: 12),
                        _buildPasswordField(authProvider, isLoading),
                        const SizedBox(height: FarmMateMetrics.s1),
                        // ── Forgot Password ──
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: isLoading
                                ? null
                                : () {
                                    authProvider.clearError();
                                    final prefillEmail = _extractEmail(
                                      _identifierController.text,
                                    );
                                    context.go(
                                      '/forgot-password',
                                      extra: prefillEmail == null
                                          ? null
                                          : <String, String>{
                                              'email': prefillEmail,
                                            },
                                    );
                                  },
                            style: TextButton.styleFrom(
                              foregroundColor: colors.primaryAction,
                              textStyle: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            child: Text(l10n.t('loginForgotPassword')),
                          ),
                        ),
                        const SizedBox(height: FarmMateMetrics.s3),
                        AuthPrimaryButton(
                          label: l10n.t('authSignIn'),
                          loadingLabel: l10n.t('authSigningIn'),
                          isLoading: isLoading,
                          onPressed: _handleLogin,
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(height: FarmMateMetrics.s5),

              // ── Footer link ──
              AuthFooter(
                prompt: l10n.t('loginNoAccount'),
                actionLabel: l10n.t('registerCreateAccount'),
                onPressed: isLoading
                    ? null
                    : () {
                        authProvider.clearError();
                        context.go('/register');
                      },
              ),

              const SizedBox(height: FarmMateMetrics.s6),

              // ── Brand chips ──
              const Center(child: BrandChips()),

              const SizedBox(height: FarmMateMetrics.s7),
            ],
          ),
        ),
      ),
    );
  }

  // ─── Fields ─────────────────────────────────────────────────────────

  Widget _buildIdentifierField(AuthProvider authProvider, bool isLoading) {
    final colors = context.colors;
    final l10n = context.l10n;

    return TextFormField(
      controller: _identifierController,
      focusNode: _identifierFocusNode,
      enabled: !isLoading,
      keyboardType: TextInputType.text,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.email, AutofillHints.telephoneNumber],
      textCapitalization: TextCapitalization.none,
      autocorrect: false,
      enableSuggestions: false,
      maxLength: 255,
      onChanged: (_) => authProvider.clearError(),
      decoration: InputDecoration(
        labelText: l10n.t('authEmailOrMobile'),
        hintText: l10n.t('loginIdentifierHint'),
        prefixIcon: const Icon(Icons.person_outline_rounded),
        counterText: '',
        fillColor: colors.surfaceSecondary,
      ),
      validator: (value) {
        final identifier = value?.trim() ?? '';

        if (identifier.isEmpty) {
          return l10n.t('authIdentifierEmpty');
        }

        final isEmail = RegExp(
          r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
        ).hasMatch(identifier);

        final isMobile = RegExp(r'^\d{10}$').hasMatch(identifier);

        if (!isEmail && !isMobile) {
          return l10n.t('authIdentifierInvalid');
        }

        return null;
      },
      onFieldSubmitted: (_) {
        if (!isLoading) {
          _passwordFocusNode.requestFocus();
        }
      },
    );
  }

  Widget _buildPasswordField(AuthProvider authProvider, bool isLoading) {
    final colors = context.colors;
    final l10n = context.l10n;

    return TextFormField(
      controller: _passwordController,
      focusNode: _passwordFocusNode,
      enabled: !isLoading,
      obscureText: _obscurePassword,
      textInputAction: TextInputAction.done,
      autofillHints: const [AutofillHints.password],
      autocorrect: false,
      enableSuggestions: false,
      maxLength: 128,
      onChanged: (_) => authProvider.clearError(),
      decoration: InputDecoration(
        labelText: l10n.t('authPassword'),
        hintText: l10n.t('loginPasswordHint'),
        prefixIcon: const Icon(Icons.lock_outline_rounded),
        counterText: '',
        fillColor: colors.surfaceSecondary,
        suffixIcon: IconButton(
          onPressed: isLoading ? null : _togglePasswordVisibility,
          tooltip: _obscurePassword
              ? l10n.t('authShowPassword')
              : l10n.t('authHidePassword'),
          icon: Icon(
            _obscurePassword
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
          ),
        ),
      ),
      validator: (value) {
        if (value == null || value.isEmpty) {
          return l10n.t('authPasswordEmpty');
        }

        return null;
      },
      onFieldSubmitted: (_) {
        if (!isLoading) {
          _handleLogin();
        }
      },
    );
  }
}
