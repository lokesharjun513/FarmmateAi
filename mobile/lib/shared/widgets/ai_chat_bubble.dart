// lib/shared/widgets/ai_chat_bubble.dart
import 'package:flutter/material.dart';

import '../../app/theme/farmmate_theme.dart';
import 'farm_mate_brand_tile.dart';

class AIChatBubble extends StatelessWidget {
  final String message;
  final bool isAI;
  final String? timestamp;

  const AIChatBubble({
    super.key,
    required this.message,
    required this.isAI,
    this.timestamp,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final bubbleColor = isAI ? colors.fillSubtle : colors.primaryAction;

    final textColor = isAI ? colors.textPrimary : colors.onAccent;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
      child: Row(
        mainAxisAlignment: isAI
            ? MainAxisAlignment.start
            : MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (isAI) ...[
            const Padding(
              padding: EdgeInsets.only(right: 8, bottom: 4),
              child: FarmMateBrandTile(size: 30),
            ),
          ],
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: bubbleColor,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: Radius.circular(isAI ? 4 : 16),
                  bottomRight: Radius.circular(isAI ? 16 : 4),
                ),
                border: isAI ? Border.all(color: colors.separator) : null,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    message,
                    style: TextStyle(
                      color: textColor,
                      fontSize: 15,
                      height: 1.4,
                    ),
                  ),
                  if (timestamp != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      timestamp!,
                      style: TextStyle(
                        color: textColor.withValues(alpha: 0.7),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
