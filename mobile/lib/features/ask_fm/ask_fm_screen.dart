import 'package:flutter/material.dart';

import '../../app/localization/app_localizations.dart';
import '../../app/theme/dashboard_tokens.dart';
import '../../app/theme/farmmate_theme.dart';
import '../../core/session/auth_session.dart';
import '../../shared/widgets/ios/ios_layout.dart';
import '../../shared/widgets/selection/farmmate_select.dart';
import '../farm/data/farm_repository.dart';
import '../farm/data/models/farm_model.dart';
import 'data/ask_fm_repository.dart';

class AskFMScreen extends StatefulWidget {
  const AskFMScreen({
    super.key,
    this.embedded = false,
    this.repository,
    this.farmRepository,
  });

  final bool embedded;
  final AskFmRepository? repository;
  final FarmRepository? farmRepository;

  @override
  State<AskFMScreen> createState() => _AskFMScreenState();
}

class _AskFMScreenState extends State<AskFMScreen> {
  late final AskFmRepository _repository;
  late final FarmRepository _farmRepository;

  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<_AskFmMessage> _messages = [];

  List<FarmModel> _farms = [];
  FarmModel? _selectedFarm;
  String _selectedLanguage = 'English';
  bool _isLoadingFarms = true;
  bool _isSending = false;
  String? _errorMessage;
  String? _failedMessage;
  String? _farmsError;
  int _sessionToken = 0;

  @override
  void initState() {
    super.initState();

    _repository = widget.repository ?? AskFmRepository();
    _farmRepository = widget.farmRepository ?? FarmRepository();
    AuthSession.instance.addListener(_onSessionInvalidated);
    _loadFarms();
  }

  void _onSessionInvalidated() {
    _sessionToken++;
    if (!mounted) return;
    _controller.clear();
    setState(() {
      _farms = [];
      _selectedFarm = null;
      _messages.clear();
      _selectedLanguage = 'English';
      _isLoadingFarms = false;
      _isSending = false;
      _errorMessage = null;
      _failedMessage = null;
      _farmsError = null;
    });
  }

  bool _isSessionCurrent(int generation, int sessionToken) {
    return sessionToken == _sessionToken &&
        AuthSession.isCurrentGeneration(generation);
  }

  Future<void> _loadFarms() async {
    final generation = AuthSession.currentGeneration;
    final sessionToken = _sessionToken;

    try {
      final farms = await _farmRepository.getFarms();
      if (!mounted || !_isSessionCurrent(generation, sessionToken)) return;
      setState(() {
        _farms = farms;
        _isLoadingFarms = false;
        _farmsError = null;
        if (farms.isNotEmpty) _selectedFarm = farms.first;
      });
    } catch (e) {
      if (!mounted || !_isSessionCurrent(generation, sessionToken)) return;
      setState(() {
        _isLoadingFarms = false;
        _farmsError = _friendlyError(e);
      });
    }
  }

  void _retryLoadFarms() {
    setState(() {
      _isLoadingFarms = true;
      _farmsError = null;
    });

    _loadFarms();
  }

  void _retry() {
    if (_failedMessage == null) return;
    _sendMessage(retryText: _failedMessage);
  }

  @override
  void dispose() {
    _sessionToken++;
    AuthSession.instance.removeListener(_onSessionInvalidated);
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _sendMessage({String? retryText}) async {
    if (_isSending) {
      return;
    }

    if (_selectedFarm == null) {
      setState(() {
        _errorMessage = context.l10n.t('selectFarmFirst');
      });
      return;
    }

    final message = (retryText ?? _controller.text).trim();

    if (message.isEmpty) {
      return;
    }

    final generation = AuthSession.currentGeneration;
    final sessionToken = _sessionToken;
    final farmId = _selectedFarm!.id;
    final language = _selectedLanguage;

    setState(() {
      _isSending = true;
      _errorMessage = null;

      if (retryText == null) {
        _messages.add(_AskFmMessage(text: message, isUser: true));
        _failedMessage = null;
        _controller.clear();
      }
    });

    _scrollToBottom();

    try {
      final answer = await _repository.sendMessage(
        message,
        farmId,
        language: language,
      );

      if (!mounted || !_isSessionCurrent(generation, sessionToken)) {
        return;
      }

      setState(() {
        _messages.add(_AskFmMessage(text: answer, isUser: false));
        _isSending = false;
        _failedMessage = null;
      });
    } catch (error) {
      if (!mounted || !_isSessionCurrent(generation, sessionToken)) {
        return;
      }

      final isTransportFailure = _isTransportError(error);

      setState(() {
        _isSending = false;
        _errorMessage = isTransportFailure
            ? context.l10n.t('askAiOffline')
            : _friendlyError(error);
        _failedMessage = message;

        // Preserve the unsent question across a connectivity failure.
        if (isTransportFailure && _controller.text.trim().isEmpty) {
          _controller.text = message;
        }
      });
    }

    _scrollToBottom();
  }

  /// Transport failures are the only errors that may indicate a connectivity
  /// problem. Auth/validation/rate-limit messages stay as they are.
  bool _isTransportError(Object error) {
    final lower = error.toString().toLowerCase();

    return lower.contains('dioexception') ||
        lower.contains('socketexception') ||
        lower.contains('connection') ||
        lower.contains('timeout') ||
        lower.contains('timed out') ||
        lower.contains('unreachable') ||
        lower.contains('network');
  }

  void _onFarmChanged(FarmModel newFarm) {
    if (_selectedFarm?.id == newFarm.id) return;

    if (_messages.isEmpty) {
      setState(() => _selectedFarm = newFarm);
      return;
    }

    final l10n = context.l10n;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.t('switchFarm')),
        content: Text(l10n.t('switchFarmQuestion', {'farm': newFarm.farmName})),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              setState(() => _selectedFarm = newFarm);
            },
            child: Text(l10n.t('continueConversation')),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              setState(() {
                _selectedFarm = newFarm;
                _messages.clear();
              });
            },
            child: Text(l10n.t('startNewConversation')),
          ),
        ],
      ),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) {
        return;
      }

      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  String _friendlyError(Object error) {
    final fallback = context.l10n.t('aiCouldNotAnswer');

    final message = error.toString().replaceFirst('Exception: ', '').trim();

    if (message.isEmpty) {
      return fallback;
    }

    final lower = message.toLowerCase();

    if (lower.contains('dioexception') ||
        lower.contains('socketexception') ||
        lower.contains('httpexception') ||
        lower.contains('formatexception') ||
        lower.contains('stacktrace') ||
        lower.contains('<html')) {
      return fallback;
    }

    return message;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) {
      return _buildBody(context);
    }

    return IOSPage(
      title: context.l10n.t('askFarmMate'),
      bottomSafeArea: false,
      actions: [
        Icon(
          Icons.auto_awesome_rounded,
          color: context.colors.primaryAction,
          size: 22,
        ),
        const SizedBox(width: 12),
      ],
      child: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    // The floating navigation pill overlays the bottom of the shell body.
    // Lift the composer above it; with the keyboard open the shell hides the
    // pill and the composer already sits on the keyboard inset.
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final bottomClearance = keyboardOpen
        ? 0.0
        : DashboardMetrics.dashboardBottomClearance(
            safeAreaBottom: MediaQuery.paddingOf(context).bottom,
            textScale: MediaQuery.textScalerOf(context).scale(1),
          );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          children: [
            if (widget.embedded) _buildEmbeddedHeader(),
            if (_farmsError != null) _buildFarmsErrorBanner(),
            if (!_isLoadingFarms && _farms.isEmpty && _farmsError == null)
              _buildNoFarmsBanner(),
            if (!_isLoadingFarms && _farms.isNotEmpty) _buildFarmSelector(),
            Expanded(
              child: _messages.isEmpty && !_isSending
                  ? _buildEmptyState()
                  : _buildMessageList(),
            ),
            if (_errorMessage != null) _buildErrorBanner(),
            _buildComposer(),
            SizedBox(height: bottomClearance),
          ],
        ),
      ),
    );
  }

  Widget _buildFarmsErrorBanner() {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, color: colors.warning, size: 21),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              '${l10n.t('couldNotLoadFarms')} ${_farmsError ?? ''}'.trim(),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 13.5,
                height: 1.35,
              ),
            ),
          ),
          TextButton(
            key: const Key('ask_fm_farms_retry'),
            onPressed: _retryLoadFarms,
            style: TextButton.styleFrom(foregroundColor: colors.primaryAction),
            child: Text(l10n.t('retry')),
          ),
        ],
      ),
    );
  }

  Widget _buildNoFarmsBanner() {
    final colors = context.colors;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.primaryAction.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(
            Icons.agriculture_outlined,
            color: colors.primaryAction,
            size: 22,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              context.l10n.t('addFarmFirstGuidance'),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 13.5,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFarmSelector() {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(bottom: BorderSide(color: colors.separator, width: 0.6)),
      ),
      child: Row(
        children: [
          Icon(Icons.grass_rounded, color: colors.primaryAction, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              key: const Key('ask_fm_farm_selector'),
              borderRadius: BorderRadius.circular(12),
              onTap: _pickFarm,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _selectedFarm?.farmName ?? l10n.t('selectFarm'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: colors.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 132,
            child: FarmMateSelectField<String>(
              value: _selectedLanguage,
              hint: l10n.t('language'),
              menuMaxHeight: 220,
              options: const [
                FarmMateSelectOption(value: 'English', label: 'English'),
                FarmMateSelectOption(value: 'Hindi', label: 'Hindi'),
                FarmMateSelectOption(value: 'Telugu', label: 'Telugu'),
              ],
              onChanged: (lang) {
                if (lang != null) {
                  setState(() => _selectedLanguage = lang);
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickFarm() async {
    if (_farms.isEmpty) {
      return;
    }

    final l10n = context.l10n;

    final chosen = await showFarmMateSearchableSheet<FarmModel>(
      context,
      title: l10n.t('selectFarmTitle'),
      searchHint: l10n.t('searchFarms'),
      selected: _selectedFarm,
      options: [
        for (final farm in _farms)
          FarmMateSelectOption(
            value: farm,
            label: farm.farmName,
            description: farm.locationLabel,
            icon: farm.isPrimary
                ? Icons.star_rounded
                : Icons.agriculture_outlined,
          ),
      ],
    );

    if (chosen != null) {
      _onFarmChanged(chosen);
    }
  }

  Widget _buildEmbeddedHeader() {
    final colors = context.colors;
    final l10n = context.l10n;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.primaryAction.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.auto_awesome_rounded,
              color: colors.primaryAction,
              size: 24,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.t('askFarmMate'),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  l10n.t('aiGuidanceForFarm'),
                  style: TextStyle(color: colors.textSecondary, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    final colors = context.colors;
    final l10n = context.l10n;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: colors.primaryAction.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.auto_awesome_rounded,
                color: colors.primaryAction,
                size: 36,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              l10n.t('askAboutFarm'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.t('askAboutFarmHint'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 15,
                height: 1.45,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageList() {
    final itemCount = _messages.length + (_isSending ? 1 : 0);

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(vertical: 14),
      itemCount: itemCount,
      itemBuilder: (context, index) {
        if (_isSending && index == _messages.length) {
          return _ChatBubble(message: context.l10n.t('aiThinking'), isAI: true);
        }

        final message = _messages[index];

        return _ChatBubble(message: message.text, isAI: !message.isUser);
      },
    );
  }

  Widget _buildErrorBanner() {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        color: colors.critical.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, color: colors.critical),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _errorMessage ?? l10n.t('aiCouldNotAnswerShort'),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 13.5,
                height: 1.35,
              ),
            ),
          ),
          TextButton(
            key: const Key('ask_fm_retry_button'),
            onPressed: _isSending ? null : _retry,
            style: TextButton.styleFrom(
              foregroundColor: colors.primaryAction,
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            child: Text(
              l10n.t('tryAgain'),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildComposer() {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.separator, width: 0.6)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                key: const Key('ask_fm_input'),
                controller: _controller,
                enabled: !_isSending,
                minLines: 1,
                maxLines: 4,
                maxLength: 2000,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) {
                  if (!_isSending) {
                    _sendMessage();
                  }
                },
                style: TextStyle(color: colors.textPrimary, fontSize: 16),
                decoration: InputDecoration(
                  hintText: l10n.t('askInputHint'),
                  counterText: '',
                  filled: true,
                  fillColor: colors.fillSubtle,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              key: const Key('ask_fm_send_button'),
              style: IconButton.styleFrom(
                backgroundColor: colors.primaryAction,
                foregroundColor: colors.onAccent,
              ),
              onPressed: _isSending
                  ? null
                  : () {
                      _sendMessage();
                    },
              icon: _isSending
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.onAccent,
                      ),
                    )
                  : const Icon(Icons.send_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

/// Token-aware chat bubble: AI answers sit on the raised surface, the
/// farmer's questions use the primary action colour.
class _ChatBubble extends StatelessWidget {
  const _ChatBubble({required this.message, required this.isAI});

  final String message;
  final bool isAI;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
      child: Row(
        mainAxisAlignment: isAI
            ? MainAxisAlignment.start
            : MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (isAI) ...[
            Container(
              margin: const EdgeInsets.only(right: 8, bottom: 4),
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: colors.primaryAction.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.psychology,
                color: colors.primaryAction,
                size: 20,
              ),
            ),
          ],
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: isAI ? colors.surface : colors.primaryAction,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: Radius.circular(isAI ? 4 : 16),
                  bottomRight: Radius.circular(isAI ? 16 : 4),
                ),
                border: isAI
                    ? Border.all(color: colors.separator, width: 0.6)
                    : null,
              ),
              child: Text(
                message,
                style: TextStyle(
                  color: isAI ? colors.textPrimary : colors.onAccent,
                  fontSize: 16,
                  height: 1.4,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AskFmMessage {
  final String text;
  final bool isUser;

  const _AskFmMessage({required this.text, required this.isUser});
}
