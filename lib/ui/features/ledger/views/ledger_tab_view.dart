import 'package:mandli/domain/models/ledger.dart';
import 'package:mandli/domain/models/protection.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/utils/currency_format.dart';
import 'package:mandli/ui/core/widgets/mandli_state_view.dart';
import 'package:material_ui/material_ui.dart';

/// Page 7 Ledger screen: append-only history + separate security deposit ledger.
class LedgerTabView extends StatelessWidget {
  const LedgerTabView({
    super.key,
    required this.entries,
    this.deposits = const [],
    this.canReturnDeposits = false,
    this.onReturnDeposit,
  });

  final List<AuditEntry> entries;
  final List<SecurityDeposit> deposits;
  final bool canReturnDeposits;
  final Future<bool> Function(String depositId)? onReturnDeposit;

  void _showDepositsSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: MandliColors.cream,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Security deposits',
                  style: MandliTheme.headingStyle(fontSize: 20),
                ),
                const SizedBox(height: 4),
                Text(
                  'Separate from the pot · held by host until fund ends.',
                  style: MandliTheme.bodyStyle(
                    fontSize: 14,
                    color: MandliColors.mutedText,
                  ),
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: deposits.length,
                    separatorBuilder: (_, _) => const Divider(),
                    itemBuilder: (context, idx) {
                      final d = deposits[idx];
                      final (IconData icon, Color color, String label) =
                          switch (d.state) {
                        DepositState.held => (
                            Icons.shield_outlined,
                            MandliColors.plum,
                            'Held',
                          ),
                        DepositState.applied => (
                            Icons.shield_rounded,
                            MandliColors.amber,
                            'Applied to late share',
                          ),
                        DepositState.returned => (
                            Icons.check_circle_rounded,
                            MandliColors.jade,
                            'Returned',
                          ),
                      };
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            Icon(icon, size: 20, color: color),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    d.memberName,
                                    style: MandliTheme.bodyStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    '$label · ${formatRupeesFromPaise(d.amountPaise)}',
                                    style: MandliTheme.bodyStyle(
                                      fontSize: 13,
                                      color: color,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (canReturnDeposits &&
                                d.state == DepositState.held &&
                                onReturnDeposit != null)
                              TextButton(
                                onPressed: () async {
                                  await onReturnDeposit!(d.id);
                                  if (sheetContext.mounted) {
                                    Navigator.of(sheetContext).pop();
                                  }
                                },
                                child: const Text('Return'),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return const MandliListStateView.empty(
        icon: Icons.receipt_long_outlined,
        title: 'No ledger entries yet',
        message: 'Every payment, draw, and payout will be recorded here.',
      );
    }

    final heldCount =
        deposits.where((d) => d.state == DepositState.held).length;
    final heldTotalPaise = deposits
        .where((d) => d.state == DepositState.held)
        .fold<int>(0, (sum, d) => sum + d.amountPaise);

    return ListView.separated(
      itemCount: entries.length + (deposits.isNotEmpty ? 1 : 0),
      separatorBuilder: (_, _) => const Divider(),
      itemBuilder: (context, index) {
        if (deposits.isNotEmpty && index == 0) {
          return InkWell(
            onTap: () => _showDepositsSheet(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  const Icon(
                    Icons.shield_outlined,
                    size: 22,
                    color: MandliColors.plum,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Security deposits (separate ledger)',
                          style: MandliTheme.bodyStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '$heldCount of ${deposits.length} held · '
                          '${formatRupeesFromPaise(heldTotalPaise)} · Tap for list',
                          style: MandliTheme.bodyStyle(
                            fontSize: 14,
                            color: MandliColors.mutedText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (canReturnDeposits &&
                      heldCount > 0 &&
                      onReturnDeposit != null)
                    TextButton(
                      onPressed: () async {
                        for (final d in deposits) {
                          if (d.state == DepositState.held) {
                            await onReturnDeposit!(d.id);
                          }
                        }
                      },
                      child: const Text('Return all'),
                    )
                  else
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: MandliColors.mutedText,
                    ),
                ],
              ),
            ),
          );
        }

        final entry = entries[deposits.isNotEmpty ? index - 1 : index];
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
      'payment_covered_deposit' => (
          Icons.shield_rounded,
          MandliColors.amber,
          'Covered by deposit',
        ),
      'payment_covered_guarantor' => (
          Icons.verified_user_rounded,
          MandliColors.plum,
          'Covered by guarantor',
        ),
      'deposit_returned' => (
          Icons.assignment_return_rounded,
          MandliColors.jade,
          'Deposit returned',
        ),
      _ => (
          Icons.receipt_long_rounded,
          MandliColors.plum,
          entry.action.replaceAll('_', ' '),
        ),
    };
  }
}
