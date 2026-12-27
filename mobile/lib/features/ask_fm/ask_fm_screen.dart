import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app/localization/app_localizations.dart';
import '../../app/theme/intelligence_tokens.dart';
import '../../app/theme/farm_motion.dart';
import '../../core/session/auth_session.dart';
import '../../shared/widgets/selection/farmmate_select.dart';
import '../farm/data/farm_repository.dart';
import '../farm/data/models/farm_model.dart';
import '../farm/providers/farm_provider.dart';
import 'conversation.dart';
import 'data/ask_fm_repository.dart';
import 'intelligence_orb.dart';
import 'read_aloud.dart';
import 'voice_screen.dart';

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

class _Question {
  _Question(this.text, this.farmId, this.language);
  final String text, farmId, language;
  String? answer;
}

String preferredLanguage(String text, String fallback) {
  final request = RegExp(
    r'\b(?:reply|answer|respond|explain|write|say|tell me|translate)(?:\s+(?:it|this|that|me|only|please))*\s+(?:in|into)\s+(english|hindi|telugu)\b',
    caseSensitive: false,
  ).firstMatch(text);
  final tag = request?.group(1)?.toLowerCase();
  if (tag != null) return '${tag[0].toUpperCase()}${tag.substring(1)}';
  if (RegExp('తెలుగులో|तेलुगु में').hasMatch(text)) return 'Telugu';
  if (RegExp('हिंदी में|हिन्दी में|హిందీలో').hasMatch(text)) return 'Hindi';
  if (RegExp('अंग्रेजी में|अंग्रेज़ी में|ఇంగ్లీషులో').hasMatch(text)) {
    return 'English';
  }
  return fallback;
}

class _AskFMScreenState extends State<AskFMScreen> {
  late final _repository = widget.repository ?? AskFmRepository();
  final _controller = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _questions = <_Question>[];
  late final _reader = ReadAloud(_notice);
  late final AppLifecycleListener _lifecycle;
  FarmProvider? _ownedFarms;
  late FarmProvider _farmProvider;
  String? _selectedFarmId;
  List<FarmModel> get _farms => _farmProvider.farms;
  FarmModel? get _farm =>
      _farms.where((farm) => farm.id == _selectedFarmId).firstOrNull ??
      _farms.firstOrNull;
  bool get _loading => _farmProvider.isInitialLoading;
  String? get _farmsError => _farms.isEmpty ? _farmProvider.errorMessage : null;
  String _language = 'English';
  bool _sending = false;
  String? _error;
  _Question? _failed;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onInactive: _reader.stop);
    _focus.addListener(_onFocusChange);
    AuthSession.instance.addListener(_reset);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shared = context.watch<FarmProvider?>();
    _farmProvider =
        shared ??
        (_ownedFarms ??= FarmProvider(repository: widget.farmRepository)
          ..addListener(_ownedFarmsChanged));
    if (!_farmProvider.hasLoaded &&
        !_farmProvider.isLoading &&
        !_farmProvider.hasError) {
      final provider = _farmProvider;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(provider, _farmProvider)) {
          provider.loadFarms();
        }
      });
    }
    if (!TickerMode.valuesOf(context).enabled ||
        ModalRoute.isCurrentOf(context) == false) {
      _reader.stop();
      _focus.unfocus();
    }
  }

  @override
  void dispose() {
    AuthSession.instance.removeListener(_reset);
    _ownedFarms?.dispose();
    _focus.removeListener(_onFocusChange);
    _lifecycle.dispose();
    _reader.dispose();
    _focus.dispose();
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _clear() {
    _reader.stop();
    _questions.clear();
    _failed = null;
    _error = null;
  }

  void _reset() {
    _controller.clear();
    setState(() {
      _clear();
      _selectedFarmId = null;
      _language = 'English';
      _sending = false;
    });
  }

  void _notice(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  bool _current(int generation) =>
      mounted && AuthSession.isCurrentGeneration(generation);
  void _ownedFarmsChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadFarms() => _farmProvider.refreshFarms();

  String _friendlyError(Object e) {
    final text = e.toString().replaceFirst('Exception: ', '').trim();
    if (text.isEmpty ||
        RegExp(
          'dioexception|socketexception|httpexception|formatexception|stacktrace|<html',
          caseSensitive: false,
        ).hasMatch(text)) {
      return context.l10n.t('aiCouldNotAnswer');
    }
    return text;
  }

  Future<void> _send([_Question? retry]) async {
    if (_sending ||
        _farm == null ||
        (retry != null && !_farms.any((farm) => farm.id == retry.farmId))) {
      return;
    }
    final text = retry?.text ?? _controller.text.trim();
    if (text.isEmpty || text.length > 2000) return;
    final generation = AuthSession.currentGeneration;
    final question =
        retry ?? _Question(text, _farm!.id, preferredLanguage(text, _language));
    HapticFeedback.selectionClick();
    _reader.stop();
    setState(() {
      _sending = true;
      _error = null;
      _failed = null;
      if (retry == null) {
        _questions.add(question);
        _controller.clear();
      }
    });
    _latest();
    try {
      final answer = await _repository.sendMessage(
        text,
        question.farmId,
        language: question.language,
      );
      if (!_current(generation)) return;
      setState(() {
        question.answer = answer;
        _sending = false;
      });
    } catch (error) {
      if (!_current(generation)) return;
      final offline = RegExp(
        'dioexception|socketexception|connection|timeout|timed out|unreachable|network',
        caseSensitive: false,
      ).hasMatch(error.toString());
      setState(() {
        _sending = false;
        _error = offline
            ? context.l10n.t('askAiOffline')
            : _friendlyError(error);
        _failed = question;
        if (offline &&
            question.answer == null &&
            _controller.text.trim().isEmpty) {
          _controller.text = text;
        }
      });
    }
    _latest();
  }

  void _onFocusChange() {
    // Snap to the newest message as the keyboard opens; no 220 ms delay
    // between focus and the latest conversation becoming visible.
    if (_focus.hasFocus) _latest(immediate: true);
  }

  void _latest({bool immediate = false}) {
    if (!_scroll.hasClients) return;
    if (immediate || MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
      return;
    }
    _scroll.animateTo(
      0,
      duration: FarmMotion.standard,
      curve: FarmMotion.enter,
    );
  }

  void _draft(String text) {
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focus.requestFocus();
    _latest();
  }

  Future<void> _voice() async {
    final generation = AuthSession.currentGeneration;
    _focus.unfocus();
    HapticFeedback.selectionClick();
    await _reader.stop();
    if (!mounted ||
        !_current(generation) ||
        !TickerMode.valuesOf(context).enabled) {
      return;
    }
    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => VoiceScreen(
          language: _language,
          farm: _farm?.farmName ?? 'FarmMate AI',
          draft: _controller.text,
        ),
      ),
    );
    if (_current(generation) && result != null) _draft(result);
  }

  Future<void> _pickFarm() async {
    final generation = AuthSession.currentGeneration;
    final l = context.l10n;
    final chosen = await showFarmMateSearchableSheet<FarmModel>(
      context,
      title: l.t('selectFarmTitle'),
      searchHint: l.t('searchFarms'),
      selected: _farm,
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
    if (!mounted ||
        !_current(generation) ||
        chosen == null ||
        chosen.id == _farm?.id) {
      return;
    }
    bool? fresh = false;
    if (_questions.isNotEmpty) {
      fresh = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l.t('switchFarm')),
          content: Text(l.t('switchFarmQuestion', {'farm': chosen.farmName})),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l.t('continueConversation')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(l.t('startNewConversation')),
            ),
          ],
        ),
      );
    }
    if (!_current(generation) || fresh == null) return;
    setState(() {
      _selectedFarmId = chosen.id;
      if (fresh == true) _clear();
      _error = null;
      _failed = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.intelligence;
    final content = Material(
      color: c.background,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: LayoutBuilder(
              builder: (context, box) {
                // extendBody supplies the actual dock height via SafeArea. Scaffold
                // removes that inset and resizes the viewport when the keyboard opens.
                final compact = box.maxHeight < 380;
                // The resizing Scaffold consumes MediaQuery's bottom inset.
                final keyboardOpen = View.of(context).viewInsets.bottom > 0;
                return Column(
                  children: [
                    if (!compact && !keyboardOpen) _header(),
                    Expanded(
                      child: _questions.isEmpty
                          ? _welcome(compact && !keyboardOpen)
                          : _conversation(compact && !keyboardOpen),
                    ),
                    // Fixed cap keeps the composer from resizing itself as the
                    // viewport shrinks around the keyboard.
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: compact ? 112 : 176,
                      ),
                      child: SingleChildScrollView(
                        reverse: true,
                        child: Composer(
                          controller: _controller,
                          focus: _focus,
                          onVoice: _voice,
                          onTap: _latest,
                          onSend: _farm == null || _sending ? null : _send,
                          compact: compact,
                        ),
                      ),
                    ),
                    SizedBox(height: compact ? 6 : 14),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    return widget.embedded
        ? content
        : Scaffold(backgroundColor: c.background, body: content);
  }

  Widget _header() {
    final c = context.intelligence;
    final l = context.l10n;
    Widget selector(
      String id,
      IconData icon,
      String text,
      VoidCallback action,
    ) => Expanded(
      child: OutlinedButton(
        key: Key(id),
        onPressed: _sending ? null : action,
        style: OutlinedButton.styleFrom(
          foregroundColor: c.text,
          backgroundColor: c.surface,
          side: BorderSide(color: c.border),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          minimumSize: const Size(48, 48),
        ),
        child: Row(
          children: [
            Icon(icon, size: 19, color: c.accent),
            const SizedBox(width: 7),
            Expanded(
              child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            Icon(Icons.expand_more_rounded, size: 19, color: c.caption),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (!widget.embedded && Navigator.canPop(context))
                const BackButton(),
              const BrandMark(32),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  'FarmMate Intelligence',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.text,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.45,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              if (_farm != null) ...[
                selector(
                  'ask_fm_farm_selector',
                  Icons.grass_rounded,
                  _farm!.farmName,
                  _pickFarm,
                ),
                const SizedBox(width: 10),
              ],
              selector(
                'ask_fm_language',
                Icons.translate_rounded,
                _language,
                () async {
                  final generation = AuthSession.currentGeneration;
                  final language = await showFarmMateSearchableSheet<String>(
                    context,
                    title: l.t('language'),
                    searchHint: l.t('language'),
                    selected: _language,
                    options: [
                      for (final name in ['English', 'Hindi', 'Telugu'])
                        FarmMateSelectOption(value: name, label: name),
                    ],
                  );
                  if (_current(generation) && language != null) {
                    setState(() => _language = language);
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _welcome(bool inlineHeader) {
    final c = context.intelligence;
    final l = context.l10n;
    final short = MediaQuery.sizeOf(context).height < 760;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
        child: Column(
          children: [
            if (inlineHeader) _header(),
            IntelligenceOrb(
              size: short ? 86 : 126,
              state: _loading
                  ? IntelligenceState.processing
                  : _farmsError != null
                  ? IntelligenceState.error
                  : IntelligenceState.idle,
            ),
            const SizedBox(height: 10),
            Text(
              'How can I help your farm?',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: c.text,
                fontSize: short ? 23 : 26,
                height: 1.2,
                letterSpacing: -.85,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Your intelligent farming companion.',
              textAlign: TextAlign.center,
              style: TextStyle(color: c.caption, fontSize: 15),
            ),
            if (_farmsError != null) ...[
              Text(
                '${l.t('couldNotLoadFarms')} $_farmsError',
                style: TextStyle(color: c.text),
              ),
              TextButton(
                key: const Key('ask_fm_farms_retry'),
                onPressed: _loadFarms,
                child: Text(l.t('retry')),
              ),
            ] else if (!_loading && _farms.isEmpty)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  l.t('addFarmFirstGuidance'),
                  style: TextStyle(color: c.text),
                ),
              ),
            SizedBox(height: short ? 16 : 28),
            Suggestions(onTap: _draft),
          ],
        ),
      ),
    );
  }

  Widget _conversation(bool inlineHeader) {
    final c = context.intelligence;
    return ListView.builder(
      controller: _scroll,
      reverse: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
      itemCount: _questions.length,
      itemBuilder: (context, index) {
        final question = _questions[_questions.length - 1 - index];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (inlineHeader && index == _questions.length - 1) _header(),
            Align(
              alignment: Alignment.centerRight,
              child: Container(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .79,
                ),
                margin: const EdgeInsets.symmetric(vertical: 16),
                padding: const EdgeInsets.symmetric(
                  horizontal: 17,
                  vertical: 13,
                ),
                decoration: ShapeDecoration(
                  color: c.tint,
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(38),
                  ),
                ),
                child: Text(
                  question.text,
                  style: TextStyle(fontSize: 16, height: 1.44, color: c.text),
                ),
              ),
            ),
            if (question.answer != null)
              Answer(
                key: ObjectKey(question),
                message: question,
                text: question.answer!,
                reader: _reader,
                regenerate:
                    index == 0 && !_sending && question.farmId == _farm?.id
                    ? () => _send(question)
                    : null,
              ),
            if (index == 0 && _sending)
              Semantics(
                liveRegion: true,
                child: Row(
                  children: [
                    const IntelligenceOrb(
                      size: 56,
                      state: IntelligenceState.thinking,
                    ),
                    Expanded(
                      child: Text(
                        context.l10n.t('aiThinking'),
                        style: TextStyle(color: c.caption),
                      ),
                    ),
                  ],
                ),
              ),
            if (index == 0 && _error != null) ...[
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              TextButton(
                key: const Key('ask_fm_retry_button'),
                onPressed: () => _send(_failed),
                child: Text(context.l10n.t('tryAgain')),
              ),
            ],
          ],
        );
      },
    );
  }
}
