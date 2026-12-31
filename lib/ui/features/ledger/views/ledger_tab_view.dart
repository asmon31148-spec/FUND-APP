import 'package:mandli/domain/models/ledger.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Page 7 Ledger screen: append-only history of confirmations, reversals, draws, rules.
class LedgerTabView extends StatelessWidget {
  const LedgerTabView({super.key, required this.entries});

  final List<AuditEntry> entries;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return Center(
        child: Text(
          'No ledger entries yet.',
          style: MandliTheme.bodyStyle(color: MandliColors.mutedText),
        ),
      );
    }

    return ListView.separated(
      itemCount: entries.length,
      separatorBuilder: (_, _) => const Divider(),
      itemBuilder: (context, index) {
        final entry = entries[index];
        final (IconData icon, Color color, String title) = _describe(entry);
        final subtitleParts = <String>[
          if (entry.actorName != null) entry.actorName!,
          if (entry.summary != null) entry.summary!,
        ];

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(icon, size: 22, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: MandliTheme.bodyStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (subtitleParts.isNotEmpty)
                      Text(
                        subtitleParts.join(' · '),
                        style: MandliTheme.bodyStyle(
                          fontSize: 14,
                          color: color == MandliColors.red
                              ? MandliColors.red
                              : MandliColors.mutedText,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  (IconData, Color, String) _describe(AuditEntry entry) {
    return switch (entry.action) {
      'payment_confirmed' => (
          Icons.check_circle_rounded,
          MandliColors.jade,
          'Payment confirmed',
        ),
      'payment_claimed' => (
          Icons.more_horiz_rounded,
          MandliColors.amber,
          'Payment claimed',
        ),
      'payment_rejected' => (
          Icons.cancel_rounded,
          MandliColors.red,
          'Claim rejected',
        ),
      'payment_reversed' => (
          Icons.undo_rounded,
          MandliColors.red,
          'Entry reversed',
        ),
      'fund_started' => (
          Icons.lock_rounded,
          MandliColors.plum,
          'Fund started',
        ),
      'draw_completed' => (
          Icons.casino_rounded,
          MandliColors.plum,
          'Draw completed',
        ),
      'guarantor_accepted' => (
          Icons.verified_user_rounded,
          MandliColors.jade,
          'Guarantor accepted',
        ),
      'payout_recorded' => (
          Icons.payments_rounded,
          MandliColors.jade,
          'Payout recorded',
        ),
      'payout_acknowledged' => (
          Icons.check_circle_rounded,
          MandliColors.jade,
          'Payout acknowledged',
        ),
      _ => (
          Icons.receipt_long_rounded,
          MandliColors.plum,
          entry.action.replaceAll('_', ' '),
        ),
    };
  }
}
