import 'package:mobile/app/theme/farm_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:share_plus/share_plus.dart';
import '../../app/theme/intelligence_tokens.dart';
import '../dashboard/presentation/liquid/press_scale.dart';
import 'intelligence_orb.dart';
import 'read_aloud.dart';

class Suggestions extends StatelessWidget {
  const Suggestions({super.key, required this.onTap});
  final ValueChanged<String> onTap;
  static const prompts = [
    (
      Icons.eco_outlined,
      'Crop health',
      'My crop has yellowing leaves. What should I check first?',
    ),
    (
      Icons.wb_cloudy_outlined,
      'Weather insights',
      'How will this week’s weather affect my farm work?',
    ),
    (
      Icons.grass_rounded,
      'Crop guidance',
      'What should I do next for my crop at its current growth stage?',
    ),
    (
      Icons.water_drop_outlined,
      'Water and nutrients',
      'How much water and fertilizer does my crop need this week?',
    ),
  ];
  @override
  Widget build(BuildContext context) {
    final c = context.intelligence;
    return LayoutBuilder(
      builder: (context, box) {
        final narrow = box.maxWidth < 320;
        final single =
            box.maxWidth < 280 ||
            MediaQuery.textScalerOf(context).scale(14) > 18;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final (icon, title, question) in prompts)
              SizedBox(
                width: single ? box.maxWidth : (box.maxWidth - 10) / 2,
                child: PressScale(
                  child: Material(
                    color: c.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(color: c.border),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => onTap(question),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: narrow ? 10 : 13,
                          vertical: narrow ? 10 : 14,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(icon, color: c.accent, size: 24),
                                const Spacer(),
                                Icon(
                                  Icons.north_east_rounded,
                                  color: c.secondary,
                                  size: 16,
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              title,
                              style: TextStyle(
                                color: c.text,
                                fontSize: narrow ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class Composer extends StatelessWidget {
  const Composer({
    super.key,
    required this.controller,
    required this.focus,
    required this.onVoice,
    required this.onSend,
    required this.onTap,
    required this.compact,
  });
  final TextEditingController controller;
  final FocusNode focus;
  final VoidCallback onVoice, onTap;
  final VoidCallback? onSend;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final c = context.intelligence;
    final input = Container(
      key: const Key('ai_composer'),
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
      decoration: BoxDecoration(
        color: c.elevated,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: c.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x09102d25),
            blurRadius: 10,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              key: const Key('ask_fm_input'),
              controller: controller,
              focusNode: focus,
              onTap: onTap,
              minLines: 1,
              maxLines: compact ? 2 : 5,
              maxLength: 2000,
              textInputAction: TextInputAction.newline,
              keyboardType: TextInputType.multiline,
              style: TextStyle(fontSize: 16, height: 1.4, color: c.text),
              cursorColor: c.accent,
              decoration: InputDecoration(
                hintText: 'Ask anything about your farm...',
                hintMaxLines: 2,
                hintStyle: TextStyle(color: c.caption, fontSize: 15),
                counterText: '',
                filled: false,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Dictate a question',
            onPressed: onVoice,
            color: c.accent,
            icon: const Icon(Icons.mic_none_rounded),
          ),
          ValueListenableBuilder(
            valueListenable: controller,
            builder: (_, value, _) {
              final tooLong = value.text.trim().length > 2000;
              return IconButton.filled(
                key: const Key('ask_fm_send_button'),
                tooltip: tooLong
                    ? 'Shorten to 2,000 characters'
                    : 'Send question',
                style: IconButton.styleFrom(
                  backgroundColor: c.accent,
                  foregroundColor: c.dark
                      ? IntelligenceTokens.forest
                      : Colors.white,
                  disabledBackgroundColor: c.tint,
                  disabledForegroundColor: c.caption,
                  minimumSize: const Size.square(48),
                ),
                onPressed: value.text.trim().isEmpty || tooLong ? null : onSend,
                icon: const Icon(Icons.arrow_upward_rounded),
              );
            },
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
      child: MediaQuery.disableAnimationsOf(context)
          ? input
          : AnimatedSize(
              duration: FarmMotion.standard,
              alignment: Alignment.bottomCenter,
              curve: Curves.easeOutCubic,
              child: input,
            ),
    );
  }
}

class Answer extends StatelessWidget {
  const Answer({
    super.key,
    required this.message,
    required this.text,
    required this.reader,
    required this.regenerate,
  });
  final Object message;
  final String text;
  final ReadAloud reader;
  final VoidCallback? regenerate;
  Future<void> _share(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox;
    try {
      final result = await SharePlus.instance.share(
        ShareParams(
          text: text,
          sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
        ),
      );
      if (result.status != ShareResultStatus.unavailable) return;
    } catch (_) {
      /* Display a platform-independent error below. */
    }
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Sharing is unavailable.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.intelligence;
    final body = TextStyle(color: c.text, fontSize: 16, height: 1.55);
    return ListenableBuilder(
      listenable: reader,
      child: MarkdownBody(
        data: text,
        imageBuilder: (_, _, alt) => Text(alt ?? ''),
        styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
          p: body,
          listBullet: body,
          h1: body.copyWith(fontWeight: FontWeight.bold, fontSize: 23),
          h2: body.copyWith(fontWeight: FontWeight.bold, fontSize: 20),
          h3: body.copyWith(fontWeight: FontWeight.w700, fontSize: 18),
          blockSpacing: 12,
          listIndent: 22,
          tableBorder: TableBorder.all(color: c.border),
          tableBody: body.copyWith(fontSize: 14),
          codeblockDecoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      builder: (context, content) {
        final active = reader.active == message;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (active && !reader.paused)
                  IntelligenceOrb(
                    size: 46,
                    state: reader.preparing
                        ? IntelligenceState.processing
                        : IntelligenceState.speaking,
                  )
                else
                  const BrandMark(28),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    'FarmMate AI',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: active ? c.accent : c.text,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                border: active
                    ? Border(left: BorderSide(color: c.accent, width: 3))
                    : null,
              ),
              padding: EdgeInsets.only(left: active ? 10 : 0),
              child: content,
            ),
            const SizedBox(height: 6),
            IconTheme(
              data: IconThemeData(color: c.caption, size: 20),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (active && reader.preparing)
                    Text('Preparing voice…', style: TextStyle(color: c.caption))
                  else
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: c.caption,
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: active
                          ? reader.togglePause
                          : () => reader.play(message, text),
                      icon: Icon(
                        active
                            ? (reader.paused
                                  ? Icons.play_arrow_rounded
                                  : Icons.pause_rounded)
                            : Icons.volume_up_outlined,
                      ),
                      label: Text(
                        active
                            ? (reader.paused ? 'Resume' : 'Pause')
                            : 'Read aloud',
                      ),
                    ),
                  if (active)
                    IconButton(
                      tooltip: 'Stop reading',
                      onPressed: reader.stop,
                      icon: const Icon(Icons.stop_rounded),
                    ),
                  IconButton(
                    tooltip: 'Copy response',
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: text));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Response copied')),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy_rounded),
                  ),
                  IconButton(
                    tooltip: 'Share response',
                    onPressed: () => _share(context),
                    icon: const Icon(Icons.ios_share_rounded),
                  ),
                  if (regenerate != null)
                    IconButton(
                      tooltip: 'Regenerate response',
                      onPressed: regenerate,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
