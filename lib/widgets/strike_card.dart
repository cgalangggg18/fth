import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:farmm/theme/app_theme.dart';
import '../localization/app_phrases.dart';
import '../models/account_strike.dart';

/// One Violation of a buyer or a logistics company: why, what to do now, and
/// its review ("Ask for a review", or what Staff answered). [accent] is the
/// role's colour.
class StrikeCard extends StatelessWidget {
  final AccountStrike strike;
  final Color accent;

  /// Asks Staff to look at it again; the button shows only while the server
  /// allows it.
  final VoidCallback? onAskReview;

  /// True while the request is being sent.
  final bool sending;

  const StrikeCard({super.key, required this.strike, required this.accent, this.onAskReview, this.sending = false});

  static final DateFormat _date = DateFormat('MMM d, y');

  @override
  Widget build(BuildContext context) {
    final s = strike;
    final review = s.review;
    final until = s.reviewUntil;
    final small = TextStyle(fontSize: 13, color: AppColors.textMuted);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.cardBox(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                s.removed ? Icons.check_circle_outline : Icons.flag_outlined,
                size: 22,
                color: s.removed ? AppColors.textMuted : AppColors.ink(Colors.red.shade600),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TrText(
                      s.reasonLabel,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        decoration: s.removed ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (s.orderId != null) context.trf('Order #{id}', {'id': s.orderId}),
                        if (s.createdAt != null) _date.format(s.createdAt!),
                        ?s.note,
                      ].join(' • '),
                      style: small,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (s.removed) ...[
            const SizedBox(height: 8),
            TrText(
              'Removed after review. It no longer counts.',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: accent),
            ),
          ] else if (s.nextStep != null) ...[
            const SizedBox(height: 8),
            TrText('What to do now', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: accent)),
            const SizedBox(height: 2),
            TrText(s.nextStep!, style: const TextStyle(fontSize: 13)),
          ],
          if (review != null && !s.removed) ...[
            const SizedBox(height: 8),
            TrText(
              review.state == 'kept' ? 'Review: Staff kept this Violation.' : 'Review asked. Waiting for Staff.',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ],
          if (review?.reply != null) ...[
            const SizedBox(height: 2),
            Text('${context.tr('Staff reply')}: ${review!.reply}', style: small),
          ],
          if (s.canAskReview && onAskReview != null) ...[
            const SizedBox(height: 10),
            if (until != null)
              Text(
                context.trf('Is this a mistake? You can ask until {date}.', {'date': _date.format(until)}),
                style: small,
              ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: sending ? null : onAskReview,
                style: OutlinedButton.styleFrom(
                  foregroundColor: accent,
                  side: BorderSide(color: accent),
                  minimumSize: const Size(48, 46),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: sending
                    ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: accent))
                    : const TrText('Ask for a review', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
