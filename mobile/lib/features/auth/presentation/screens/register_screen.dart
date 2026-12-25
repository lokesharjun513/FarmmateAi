import 'package:mobile/app/theme/farm_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../providers/auth_provider.dart';
import '../widgets/auth_widgets.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();

  final _fullNameController = TextEditingController();
  final _mobileController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  final _fullNameFocusNode = FocusNode();
  final _mobileFocusNode = FocusNode();
  final _emailFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();
  final _confirmPasswordFocusNode = FocusNode();

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  final bool _isSubmitting = false;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();

    final draft = context.read<AuthProvider>().registrationDraft;
    if (draft != null) {
      _fullNameController.text = draft.fullName;
      _mobileController.text = draft.mobile;
      _emailController.text = draft.email;
      _passwordController.text = draft.password;
      _confirmPasswordController.text = draft.password;
      _passwordController.addListener(_onPasswordChanged);
      _confirmPasswordController.addListener(_onConfirmPasswordChanged);

      if (draft.focusEmail) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _emailFocusNode.requestFocus();
          _emailController.selection = TextSelection.collapsed(
            offset: _emailController.text.length,
          );
        });
      }
    } else {
      _passwordController.addListener(_onPasswordChanged);
      _confirmPasswordController.addListener(_onConfirmPasswordChanged);
    }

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
  void dispose() {
    _passwordController.removeListener(_onPasswordChanged);
    _confirmPasswordController.removeListener(_onConfirmPasswordChanged);

    _animationController?.dispose();

    _fullNameController.dispose();
    _mobileController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();

    _fullNameFocusNode.dispose();
    _mobileFocusNode.dispose();
    _emailFocusNode.dispose();
    _passwordFocusNode.dispose();
    _confirmPasswordFocusNode.dispose();

    super.dispose();
  }

  void _onPasswordChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _onConfirmPasswordChanged() {
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _handleRegister() async {
    if (_isSubmitting) {
      return;
    }

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    FocusScope.of(context).unfocus();

    final authProvider = context.read<AuthProvider>();
    authProvider.saveRegistrationDraft(
      fullName: _fullNameController.text.trim(),
      mobile: _mobileController.text.trim(),
      email: _emailController.text.trim(),
      password: _passwordController.text,
    );

    context.go('/confirm-email');
  }

  void _goToLoginClearingDraft() {
    final authProvider = context.read<AuthProvider>();
    authProvider.clearError();
    authProvider.clearRegistrationDraft();
    context.go('/login');
  }

  void _togglePasswordVisibility() {
    if (!mounted) return;
    setState(() {
      _obscurePassword = !_obscurePassword;
    });
  }

  void _toggleConfirmPasswordVisibility() {
    if (!mounted) return;
    setState(() {
      _obscureConfirmPassword = !_obscureConfirmPassword;
    });
  }

  // Animation controller for subtle entrance
  AnimationController? _animationController;
  Animation<double>? _headerFade;
  Animation<Offset>? _headerSlide;
  Animation<double>? _formFade;
  Animation<Offset>? _formSlide;
  Animation<double>? _footerFade;

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final isLoading = _isSubmitting || authProvider.isLoading;
    final l10n = context.l10n;
    final isCompact = MediaQuery.sizeOf(context).width < 380;

    // Build animation controller if not created
    if (_animationController == null) {
      _animationController = AnimationController(
        vsync: this,
        duration: FarmMotion.standard,
      );

      _headerFade = CurvedAnimation(
        parent: _animationController!,
        curve: const Interval(0, 0.6, curve: Curves.easeOutCubic),
      );

      _headerSlide =
          Tween<Offset>(begin: const Offset(0, 0.04), end: Offset.zero).animate(
            CurvedAnimation(
              parent: _animationController!,
              curve: const Interval(0, 0.7, curve: Curves.easeOutCubic),
            ),
          );

      _formFade = CurvedAnimation(
        parent: _animationController!,
        curve: const Interval(0.12, 0.9, curve: Curves.easeOutCubic),
      );

      _formSlide =
          Tween<Offset>(
            begin: const Offset(0, 0.035),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(
              parent: _animationController!,
              curve: const Interval(0.1, 0.9, curve: Curves.easeOutCubic),
            ),
          );

      _footerFade = CurvedAnimation(
        parent: _animationController!,
        curve: const Interval(0.26, 1, curve: Curves.easeOutCubic),
      );

      _animationController!.forward();
    }

    // Start animation if not in reduced motion
    if (!_reduceMotion && !_animationController!.isAnimating) {
      _animationController!.forward();
    }

    return AuthScaffold(
      maxWidth: 460,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Header: back button + branding + title ──
          FadeTransition(
            opacity: _headerFade!,
            child: SlideTransition(
              position: _headerSlide!,
              child: _buildHeader(context, authProvider),
            ),
          ),

          const SizedBox(height: FarmMateMetrics.s6),

          // ── Form card ──
          FadeTransition(
            opacity: _formFade!,
            child: SlideTransition(
              position: _formSlide!,
              child: AuthCard(
                padding: EdgeInsets.all(
                  isCompact ? FarmMateMetrics.s5 : FarmMateMetrics.s6,
                ),
                child: AutofillGroup(
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Error banner
                        if (authProvider.errorMessage != null) ...[
                          AuthErrorBanner(
                            message: authProvider.errorMessage!,
                            semanticPrefix: l10n.t('registerErrorSemantics'),
                          ),
                          const SizedBox(height: FarmMateMetrics.s5),
                        ],

                        // Section: Your details
                        _buildSectionLabel(l10n.t('registerSectionDetails')),
                        const SizedBox(height: 12),
                        _buildFullNameField(authProvider, isLoading),
                        const SizedBox(height: 12),
                        _buildMobileField(authProvider, isLoading),
                        const SizedBox(height: 12),
                        _buildEmailField(authProvider, isLoading),

                        const SizedBox(height: FarmMateMetrics.s6),
                        Divider(height: 1, color: context.colors.separator),
                        const SizedBox(height: FarmMateMetrics.s6),

                        // Section: Secure your account
                        _buildSectionLabel(l10n.t('registerSectionSecurity')),
                        const SizedBox(height: 12),
                        _buildPasswordField(authProvider, isLoading),

                        if (_passwordController.text.isNotEmpty) ...[
                          const SizedBox(height: FarmMateMetrics.s3),
                          _buildPasswordStrength(),
                        ],

                        const SizedBox(height: 12),
                        _buildConfirmPasswordField(authProvider, isLoading),

                        if (_confirmPasswordController.text.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          _buildPasswordMatchFeedback(),
                        ],

                        const SizedBox(height: FarmMateMetrics.s6),

                        AuthPrimaryButton(
                          label: l10n.t('registerCreateAccount'),
                          loadingLabel: l10n.t('registerCreatingAccount'),
                          isLoading: isLoading,
                          onPressed: _handleRegister,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(height: FarmMateMetrics.s5),

          // ── Footer ──
          FadeTransition(
            opacity: _footerFade!,
            child: AuthFooter(
              prompt: l10n.t('registerHaveAccount'),
              actionLabel: l10n.t('authSignIn'),
              onPressed: isLoading ? null : _goToLoginClearingDraft,
            ),
          ),

          const SizedBox(height: FarmMateMetrics.s7),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, AuthProvider authProvider) {
    final isLoading = _isSubmitting || authProvider.isLoading;
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AuthHeader(onBack: isLoading ? null : _goToLoginClearingDraft),

        const SizedBox(height: FarmMateMetrics.s6),

        // ── Heading ──
        AuthTitle(l10n.t('registerTitle')),

        const SizedBox(height: FarmMateMetrics.s2),

        AuthSubtitle(l10n.t('registerSubtitle')),
      ],
    );
  }

  Widget _buildSectionLabel(String label) {
    final colors = context.colors;

    return Text(
      label,
      style: TextStyle(
        color: colors.textSecondary,
        fontSize: 13,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.1,
      ),
    );
  }

  Widget _buildFullNameField(AuthProvider authProvider, bool isLoading) {
    final colors = context.colors;
    final l10n = context.l10n;

    return TextFormField(
      controller: _fullNameController,
      focusNode: _fullNameFocusNode,
      enabled: !isLoading,
      keyboardType: TextInputType.name,
      textInputAction: TextInputAction.next,
      textCapitalization: TextCapitalization.words,
      autofillHints: const [AutofillHints.name],
      maxLength: 100,
      onChanged: (_) => authProvider.clearError(),
      decoration: InputDecoration(
        labelText: l10n.t('authFullName'),
        hintText: l10n.t('registerFullNameHint'),
        prefixIcon: const Icon(Icons.person_outline_rounded),
        counterText: '',
        fillColor: colors.surfaceSecondary,
      ),
      validator: (value) {
        final name = value?.trim() ?? '';

        if (name.length < 3) {
          return l10n.t('registerFullNameShort');
        }

        return null;
      },
      onFieldSubmitted: (_) {
        if (!isLoading) {
          _mobileFocusNode.requestFocus();
        }
      },
    );
  }

  Widget _buildMobileField(AuthProvider authProvider, bool isLoading) {
    final colors = context.colors;
    final l10n = context.l10n;

    return TextFormField(
      controller: _mobileController,
      focusNode: _mobileFocusNode,
      enabled: !isLoading,
      keyboardType: TextInputType.phone,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.telephoneNumber],
      maxLength: 10,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onChanged: (_) => authProvider.clearError(),
      decoration: InputDecoration(
        labelText: l10n.t('authMobileNumber'),
        hintText: l10n.t('registerMobileHint'),
        prefixIcon: const Icon(Icons.phone_outlined),
        counterText: '',
        fillColor: colors.surfaceSecondary,
      ),
      validator: (value) {
        final mobile = value?.trim() ?? '';

        if (!RegExp(r'^\d{10}$').hasMatch(mobile)) {
          return l10n.t('registerMobileInvalid');
        }

        return null;
      },
      onFieldSubmitted: (_) {
        if (!isLoading) {
          _emailFocusNode.requestFocus();
        }
      },
    );
  }

  Widget _buildEmailField(AuthProvider authProvider, bool isLoading) {
    final colors = context.colors;
    final l10n = context.l10n;

    return TextFormField(
      controller: _emailController,
      focusNode: _emailFocusNode,
      enabled: !isLoading,
      keyboardType: TextInputType.emailAddress,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.email],
      autocorrect: false,
      enableSuggestions: false,
      onChanged: (_) => authProvider.clearError(),
      decoration: InputDecoration(
        labelText: l10n.t('authEmailAddress'),
        hintText: l10n.t('registerEmailHint'),
        prefixIcon: const Icon(Icons.email_outlined),
        fillColor: colors.surfaceSecondary,
      ),
      validator: (value) {
        final email = value?.trim() ?? '';

        if (email.isEmpty) {
          return l10n.t('registerEmailEmpty');
        }

        final emailValid = RegExp(
          r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
        ).hasMatch(email);

        if (!emailValid) {
          return l10n.t('registerEmailInvalid');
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
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.newPassword],
      autocorrect: false,
      enableSuggestions: false,
      maxLength: 128,
      onChanged: (_) => authProvider.clearError(),
      decoration: InputDecoration(
        labelText: l10n.t('authPassword'),
        hintText: l10n.t('registerPasswordHint'),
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
        final text = value ?? '';

        if (text.length < 8) {
          return l10n.t('authPasswordMinLength');
        }

        return null;
      },
      onFieldSubmitted: (_) {
        if (!isLoading) {
          _confirmPasswordFocusNode.requestFocus();
        }
      },
    );
  }

  Widget _buildConfirmPasswordField(AuthProvider authProvider, bool isLoading) {
    final colors = context.colors;
    final l10n = context.l10n;

    return TextFormField(
      controller: _confirmPasswordController,
      focusNode: _confirmPasswordFocusNode,
      enabled: !isLoading,
      obscureText: _obscureConfirmPassword,
      textInputAction: TextInputAction.done,
      autofillHints: const [AutofillHints.newPassword],
      autocorrect: false,
      enableSuggestions: false,
      maxLength: 128,
      onChanged: (_) => authProvider.clearError(),
      decoration: InputDecoration(
        labelText: l10n.t('registerConfirmLabel'),
        hintText: l10n.t('registerConfirmHint'),
        prefixIcon: const Icon(Icons.lock_reset_outlined),
        counterText: '',
        fillColor: colors.surfaceSecondary,
        suffixIcon: IconButton(
          onPressed: isLoading ? null : _toggleConfirmPasswordVisibility,
          tooltip: _obscureConfirmPassword
              ? l10n.t('registerShowConfirmPassword')
              : l10n.t('registerHideConfirmPassword'),
          icon: Icon(
            _obscureConfirmPassword
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
          ),
        ),
      ),
      validator: (value) {
        if (value == null || value.isEmpty) {
          return l10n.t('authConfirmPasswordEmpty');
        }

        if (value != _passwordController.text) {
          return l10n.t('authPasswordsMismatch');
        }

        return null;
      },
      onFieldSubmitted: (_) {
        if (!isLoading) {
          _handleRegister();
        }
      },
    );
  }

  Widget _buildPasswordStrength() {
    final colors = context.colors;
    final l10n = context.l10n;
    final password = _passwordController.text;
    if (password.isEmpty) return const SizedBox.shrink();

    var score = 0;

    if (password.length >= 8) {
      score++;
    }

    if (RegExp(r'[a-z]').hasMatch(password)) {
      score++;
    }

    if (RegExp(r'[A-Z]').hasMatch(password)) {
      score++;
    }

    if (RegExp(r'\d').hasMatch(password)) {
      score++;
    }

    if (RegExp(r'[^\w\s]').hasMatch(password)) {
      score++;
    }

    final strengthColor = score <= 1
        ? colors.critical
        : score <= 3
        ? colors.warning
        : colors.green;

    final label = score <= 1
        ? l10n.t('registerStrengthWeak')
        : score <= 3
        ? l10n.t('registerStrengthGood')
        : l10n.t('registerStrengthStrong');

    return Semantics(
      liveRegion: true,
      label: l10n.t('registerStrengthSemantics', {'strength': label}),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l10n.t('registerPasswordStrength'),
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 24,
            height: 4,
            decoration: BoxDecoration(
              color: colors.separator,
              borderRadius: BorderRadius.circular(4),
            ),
            child: AnimatedContainer(
              duration: FarmMotion.duration(context),
              curve: Curves.easeOutCubic,
              width: score * 4.8, // 5 bars * ~4.8px each with slight gap
              decoration: BoxDecoration(
                color: strengthColor,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPasswordMatchFeedback() {
    final colors = context.colors;
    final l10n = context.l10n;
    final matches =
        _passwordController.text == _confirmPasswordController.text &&
        _confirmPasswordController.text.isNotEmpty;

    return Row(
      children: [
        Icon(
          matches
              ? Icons.check_circle_outline_rounded
              : Icons.info_outline_rounded,
          size: 19,
          color: matches ? colors.green : colors.critical,
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            matches
                ? l10n.t('registerPasswordsMatch')
                : l10n.t('authPasswordsMismatch'),
            style: TextStyle(
              color: matches ? colors.green : colors.critical,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
