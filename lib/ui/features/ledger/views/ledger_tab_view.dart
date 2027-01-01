import 'package:mandli/domain/models/fund.dart';
import 'package:mandli/domain/models/ledger.dart';
import 'package:mandli/domain/models/protection.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/utils/currency_format.dart';
import 'package:mandli/ui/core/widgets/mandli_state_view.dart';
import 'package:material_ui/material_ui.dart';

enum _LedgerCategory { all, payments, draws, fundChanges }

/// Organized Ledger tab: Fund Details & Progress + Deposits + Categorized Records.
class LedgerTabView extends StatefulWidget {
  const LedgerTabView({
    super.key,
    required this.entries,
    this.fund,
    this.snapshot,
    this.deposits = const [],
    this.canReturnDeposits = false,
    this.onReturnDeposit,
  });

  final List<AuditEntry> entries;
  final Fund? fund;
  final FundLedgerSnapshot? snapshot;
  final List<SecurityDeposit> deposits;
  final bool canReturnDeposits;
  final Future<bool> Function(String depositId)? onReturnDeposit;

  @override
  State<LedgerTabView> createState() => _LedgerTabViewState();
}

class _LedgerTabViewState extends State<LedgerTabView> {
  _LedgerCategory _category = _LedgerCategory.all;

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
                    itemCount: widget.deposits.length,
                    separatorBuilder: (_, _) => const Divider(),
                    itemBuilder: (context, idx) {
                      final d = widget.deposits[idx];
                      final (
                        IconData icon,
                        Color color,
                        String label,
                      ) = switch (d.state) {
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
                            if (widget.canReturnDeposits &&
                                d.state == DepositState.held &&
                                widget.onReturnDeposit != null)
                              TextButton(
                                onPressed: () async {
                                  await widget.onReturnDeposit!(d.id);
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

  _LedgerCategory _classify(String action) {
    return switch (action) {
      'payment_claimed' ||
      'payment_confirmed' ||
      'payment_rejected' ||
      'payment_reversed' ||
      'deposit_covered' ||
      'guarantor_covered' ||
      'deposit_returned' => _LedgerCategory.payments,
      'draw_completed' ||
      'payout_recorded' ||
      'payout_acknowledged' => _LedgerCategory.draws,
      _ => _LedgerCategory.fundChanges,
    };
  }

  @override
  Widget build(BuildContext context) {
    if (widget.entries.isEmpty && widget.deposits.isEmpty) {
      return const MandliListStateView.empty(
        icon: Icons.receipt_long_outlined,
        title: 'No ledger entries yet',
        message: 'Every payment, draw, and payout will be recorded here.',
      );
    }

    final heldCount = widget.deposits
        .where((d) => d.state == DepositState.held)
        .length;
    final heldTotalPaise = widget.deposits
        .where((d) => d.state == DepositState.held)
        .fold<int>(0, (sum, d) => sum + d.amountPaise);

    final filtered = _category == _LedgerCategory.all
        ? widget.entries
        : widget.entries
              .where((e) => _classify(e.action) == _category)
              .toList(growable: false);

    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Column(
      children: [
        if (widget.fund != null)
          _FundOverviewCard(fund: widget.fund!, snapshot: widget.snapshot),
        if (widget.deposits.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: _SummaryMiniCard(
              icon: Icons.shield_outlined,
              accent: MandliColors.plum,
              title: 'Security deposits (separate ledger)',
              value: formatRupeesFromPaise(heldTotalPaise),
              subtitle:
                  '$heldCount of ${widget.deposits.length} held · Tap to view',
              onTap: () => _showDepositsSheet(context),
            ),
          ),
        SizedBox(
          height: 46,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            children: [
              _FilterPill(
                label: 'All (${widget.entries.length})',
                selected: _category == _LedgerCategory.all,
                onTap: () => setState(() => _category = _LedgerCategory.all),
              ),
              const SizedBox(width: 8),
              _FilterPill(
                label: 'Payments',
                selected: _category == _LedgerCategory.payments,
                onTap: () =>
                    setState(() => _category = _LedgerCategory.payments),
              ),
              const SizedBox(width: 8),
              _FilterPill(
                label: 'Draws & Payouts',
                selected: _category == _LedgerCategory.draws,
                onTap: () => setState(() => _category = _LedgerCategory.draws),
              ),
              const SizedBox(width: 8),
              _FilterPill(
                label: 'Fund Changes',
                selected: _category == _LedgerCategory.fundChanges,
                onTap: () =>
                    setState(() => _category = _LedgerCategory.fundChanges),
              ),
            ],
          ),
        ),
        Expanded(
          child: AnimatedSwitcher(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 220),
            child: filtered.isEmpty
                ? Center(
                    key: ValueKey('empty-$_category'),
                    child: Text(
                      'No records in this category yet.',
                      style: MandliTheme.bodyStyle(
                        color: MandliColors.mutedText,
                      ),
                    ),
                  )
                : ListView.separated(
                    key: ValueKey('list-$_category-${filtered.length}'),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final entry = filtered[index];
                      final (IconData icon, Color color, String title) =
                          _describe(entry);
                      final subtitleParts = <String>[
                        if (entry.actorName != null) entry.actorName!,
                        if (entry.summary != null) entry.summary!,
                      ];

                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: MandliColors.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: MandliColors.divider),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(icon, size: 18, color: color),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          title,
                                          style: MandliTheme.bodyStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        _formatTimestamp(entry.createdAt),
                                        style: MandliTheme.bodyStyle(
                                          fontSize: 11.5,
                                          color: MandliColors.mutedText,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (subtitleParts.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      subtitleParts.join(' · '),
                                      style: MandliTheme.bodyStyle(
                                        fontSize: 13.5,
                                        color: color == MandliColors.red
                                            ? MandliColors.red
                                            : MandliColors.mutedText,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  static String _formatTimestamp(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final local = dt.toLocal();
    final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final min = local.minute.toString().padLeft(2, '0');
    final ampm = local.hour >= 12 ? 'PM' : 'AM';
    return '${local.day} ${months[local.month - 1]}, $hour12:$min $ampm';
  }

  (IconData, Color, String) _describe(AuditEntry entry) {
    return switch (entry.action) {
      'payment_confirmed' => (
        Icons.check_circle_rounded,
        MandliColors.jade,
        'Payment confirmed',
      ),
      'payment_claimed' => (
        Icons.schedule_rounded,
        MandliColors.amber,
        'Payment marked paid',
      ),
      'payment_rejected' => (
        Icons.cancel_rounded,
        MandliColors.red,
        'Payment rejected',
      ),
      'payment_reversed' => (
        Icons.undo_rounded,
        MandliColors.red,
        'Payment reversed',
      ),
      'draw_completed' => (
        Icons.emoji_events_rounded,
        MandliColors.marigold,
        'Draw completed',
      ),
      'payout_recorded' => (
        Icons.payments_rounded,
        MandliColors.jade,
        'Payout sent',
      ),
      'payout_acknowledged' => (
        Icons.verified_rounded,
        MandliColors.jade,
        'Payout received',
      ),
      'deposit_covered' => (
        Icons.shield_rounded,
        MandliColors.amber,
        'Late share covered by deposit',
      ),
      'guarantor_covered' => (
        Icons.handshake_rounded,
        MandliColors.plum,
        'Late share covered by guarantor',
      ),
      'deposit_returned' => (
        Icons.keyboard_return_rounded,
        MandliColors.jade,
        'Security deposit returned',
      ),
      'fund_started' => (
        Icons.play_circle_filled_rounded,
        MandliColors.plum,
        'Fund started',
      ),
      'active_fund_edited' => (
        Icons.edit_rounded,
        MandliColors.plum,
        'Fund details updated',
      ),
      'active_fund_edit_requested' => (
        Icons.pending_actions_rounded,
        MandliColors.amber,
        'Fund edit requested',
      ),
      'active_fund_edit_approved' => (
        Icons.check_circle_outline_rounded,
        MandliColors.jade,
        'Fund edit approved by co-host',
      ),
      'active_fund_edit_rejected' => (
        Icons.cancel_outlined,
        MandliColors.red,
        'Fund edit rejected by co-host',
      ),
      'co_host_named' => (
        Icons.admin_panel_settings_rounded,
        MandliColors.plum,
        'Co-host named',
      ),
      'co_host_removed' => (
        Icons.person_remove_rounded,
        MandliColors.mutedText,
        'Co-host removed',
      ),
      'host_transferred' => (
        Icons.swap_horiz_rounded,
        MandliColors.plum,
        'Host transferred',
      ),
      _ => (
        Icons.history_rounded,
        MandliColors.mutedText,
        entry.action.replaceAll('_', ' '),
      ),
    };
  }
}

class _SummaryMiniCard extends StatelessWidget {
  const _SummaryMiniCard({
    required this.icon,
    required this.accent,
    required this.title,
    required this.value,
    required this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String value;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: MandliColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: MandliColors.divider),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 16, color: accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MandliTheme.bodyStyle(
                        fontSize: 12,
                        color: MandliColors.mutedText,
                      ),
                    ),
                  ),
                  if (onTap != null)
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: MandliColors.mutedText,
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MandliTheme.headingStyle(fontSize: 17),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MandliTheme.bodyStyle(
                  fontSize: 11.5,
                  color: MandliColors.mutedText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: MandliColors.plum,
      labelStyle: MandliTheme.bodyStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: selected ? MandliColors.surface : MandliColors.ink,
      ),
    );
  }
}

class _FundOverviewCard extends StatelessWidget {
  const _FundOverviewCard({required this.fund, this.snapshot});

  final Fund fund;
  final FundLedgerSnapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    final activeCycle = snapshot?.activeCycle;
    final confirmedCount = snapshot?.confirmedCount ?? 0;
    final collectedPaise = snapshot?.collectedPaise ?? 0;
    final monthlyTarget = fund.monthlyCollectionPaise;
    final progress = monthlyTarget > 0
        ? (collectedPaise / monthlyTarget).clamp(0.0, 1.0)
        : 0.0;
    final draw = snapshot?.activeDraw;
    final payout = snapshot?.activePayout;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: MandliColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: MandliColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  fund.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MandliTheme.headingStyle(fontSize: 17),
                ),
              ),
              if (activeCycle != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: MandliColors.plum.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Month ${activeCycle.number}/${fund.totalCollectionPeriods}',
                    style: MandliTheme.bodyStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: MandliColors.plum,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _MetricCell(
                  label: 'Total Pool',
                  value: formatRupeesFromPaise(fund.totalPoolPaise),
                ),
              ),
              Expanded(
                child: _MetricCell(
                  label: 'Winner Pot',
                  value: formatRupeesFromPaise(fund.potPaise),
                ),
              ),
              Expanded(
                child: _MetricCell(
                  label: 'Monthly / Share',
                  value: formatRupeesFromPaise(fund.instalmentPaise),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _MetricCell(
                  label: 'Duration',
                  value:
                      '${fund.effectiveDurationDays}d (${fund.durationMonths} mo)',
                ),
              ),
              Expanded(
                child: _MetricCell(
                  label: 'Draws',
                  value:
                      '${fund.totalShares} (every ${fund.drawIntervalDays}d)',
                ),
              ),
              Expanded(
                child: _MetricCell(
                  label: 'Due Day',
                  value: 'Day ${fund.dueDay}',
                ),
              ),
            ],
          ),
          if (activeCycle != null) ...[
            const SizedBox(height: 10),
            const Divider(height: 1),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Month ${activeCycle.number} collected',
                  style: MandliTheme.bodyStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: MandliColors.jade,
                  ),
                ),
                Text(
                  '${formatRupeesFromPaise(collectedPaise)} / ${formatRupeesFromPaise(monthlyTarget)} ($confirmedCount/${fund.totalShares})',
                  style: MandliTheme.bodyStyle(
                    fontSize: 12,
                    color: MandliColors.mutedText,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: MandliColors.ringTrack,
                valueColor: const AlwaysStoppedAnimation<Color>(
                  MandliColors.jade,
                ),
              ),
            ),
            if (draw != null) ...[
              const SizedBox(height: 8),
              Text(
                payout?.reference != null
                    ? 'Winner: ${draw.winnerName} · Payout Ref: ${payout!.reference}'
                    : 'Winner: ${draw.winnerName} · Payout pending',
                style: MandliTheme.bodyStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: MandliColors.plum,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _MetricCell extends StatelessWidget {
  const _MetricCell({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: MandliTheme.bodyStyle(
            fontSize: 11,
            color: MandliColors.mutedText,
          ),
        ),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: MandliTheme.bodyStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: MandliColors.ink,
          ),
        ),
      ],
    );
  }
}
