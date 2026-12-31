import 'dart:math' as math;

import 'package:mandli/domain/models/ledger.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/utils/currency_format.dart';
import 'package:mandli/ui/core/widgets/mandli_pill_button.dart';
import 'package:mandli/ui/core/widgets/mandli_ring.dart';
import 'package:mandli/ui/features/ledger/view_models/fund_ledger_view_model.dart';
import 'package:material_ui/material_ui.dart';

/// Page 6 "The draw" screen: locked state, 3s spin animation, guarantor, payout, receipt.
class DrawTabView extends StatefulWidget {
  const DrawTabView({super.key, required this.viewModel});

  final FundLedgerViewModel viewModel;

  @override
  State<DrawTabView> createState() => _DrawTabViewState();
}

class _DrawTabViewState extends State<DrawTabView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinController;
  String? _lastAnimatedDrawId;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    );
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  void _triggerSpinIfNew(CycleDraw? draw) {
    if (draw == null || draw.id == _lastAnimatedDrawId) return;
    _lastAnimatedDrawId = draw.id;
    if (!MediaQuery.disableAnimationsOf(context)) {
      _spinController.forward(from: 0);
    }
  }

  void _openRecordPayoutSheet(BuildContext context, String cycleId) {
    final refController = TextEditingController();
    String? localError;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: MandliColors.cream,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                20,
                16,
                24 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Record payout',
                    style: MandliTheme.headingStyle(fontSize: 20),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Send the pot to the winner outside the app, then enter the transfer reference.',
                    style: MandliTheme.bodyStyle(
                      fontSize: 14,
                      color: MandliColors.mutedText,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: refController,
                    decoration: const InputDecoration(
                      labelText: 'Payout reference number',
                      hintText: 'e.g. UTR4821',
                    ),
                  ),
                  if (localError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      localError!,
                      style: MandliTheme.bodyStyle(
                        fontSize: 14,
                        color: MandliColors.red,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  ListenableBuilder(
                    listenable: widget.viewModel,
                    builder: (context, _) {
                      return MandliPillButton(
                        label: 'Record payout',
                        backgroundColor: MandliColors.jade,
                        isLoading: widget.viewModel.isBusy,
                        onPressed: () async {
                          final ref = refController.text.trim();
                          if (ref.isEmpty) {
                            setSheetState(
                              () => localError = 'Enter a payout reference.',
                            );
                            return;
                          }
                          final ok = await widget.viewModel.recordPayout(
                            cycleId,
                            ref,
                          );
                          if (ok && sheetContext.mounted) {
                            Navigator.of(sheetContext).pop();
                          } else if (widget.viewModel.errorMessage != null) {
                            setSheetState(
                              () => localError = widget.viewModel.errorMessage,
                            );
                          }
                        },
                      );
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    ).whenComplete(refController.dispose);
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final snapshot = vm.snapshot!;
    final cycle = snapshot.activeCycle;
    final fund = snapshot.detail.fund;

    if (cycle == null) {
      return Center(
        child: Text(
          'No active cycle.',
          style: MandliTheme.bodyStyle(color: MandliColors.mutedText),
        ),
      );
    }

    if (cycle.status == CycleStatus.closed &&
        cycle.number == fund.totalCycles) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.celebration_rounded,
                size: 48,
                color: MandliColors.jade,
              ),
              const SizedBox(height: 16),
              Text(
                'Fund completed!',
                style: MandliTheme.headingStyle(fontSize: 22),
              ),
              const SizedBox(height: 8),
              Text(
                'All ${fund.totalCycles} cycles have been drawn and paid out.',
                textAlign: TextAlign.center,
                style: MandliTheme.bodyStyle(color: MandliColors.mutedText),
              ),
            ],
          ),
        ),
      );
    }

    final draw = snapshot.activeDraw;
    final payout = snapshot.activePayout;
    _triggerSpinIfNew(draw);

    final isHost = snapshot.detail.isCurrentUserHost;
    final missingMembers = snapshot.payments
        .where((p) => !p.status.isPaidOrCovered)
        .map((p) => p.memberName)
        .toSet()
        .toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: Column(
        children: [
          const SizedBox(height: 12),
          AnimatedBuilder(
            animation: _spinController,
            builder: (context, child) {
              final angle = _spinController.value * 4 * math.pi;
              return Stack(
                alignment: Alignment.center,
                children: [
                  Transform.rotate(
                    angle: angle,
                    child: MandliRing(
                      size: 210,
                      strokeWidth: 20,
                      totalSegments: fund.totalShares,
                      paidSegments: snapshot.confirmedCount,
                      dueSegments: snapshot.claimedCount,
                    ),
                  ),
                  if (draw != null)
                    Container(
                      width: 128,
                      height: 128,
                      decoration: const BoxDecoration(
                        color: MandliColors.marigold,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        draw.winnerName,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: MandliTheme.headingStyle(
                          fontSize: 22,
                          color: MandliColors.surface,
                        ),
                      ),
                    )
                  else
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          snapshot.canRunDraw
                              ? Icons.casino_rounded
                              : Icons.lock_rounded,
                          size: 36,
                          color: snapshot.canRunDraw
                              ? MandliColors.jade
                              : MandliColors.mutedText,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          snapshot.canRunDraw ? 'Ready' : 'Locked',
                          style: MandliTheme.headingStyle(
                            fontSize: 18,
                            color: snapshot.canRunDraw
                                ? MandliColors.jade
                                : MandliColors.mutedText,
                          ),
                        ),
                      ],
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          if (draw == null) ...[
            Text(
              'Cycle ${cycle.number} draw',
              style: MandliTheme.headingStyle(fontSize: 20),
            ),
            const SizedBox(height: 8),
            if (!snapshot.canRunDraw)
              Text(
                'Waiting on ${missingMembers.join(', ')} before the draw unlocks.',
                textAlign: TextAlign.center,
                style: MandliTheme.bodyStyle(color: MandliColors.amber),
              )
            else
              Text(
                'All ${fund.totalShares} shares confirmed. '
                '${snapshot.eligibleSharesCount} eligible shares.',
                textAlign: TextAlign.center,
                style: MandliTheme.bodyStyle(color: MandliColors.jade),
              ),
            const SizedBox(height: 24),
            if (isHost)
              MandliPillButton(
                label: snapshot.canRunDraw ? 'Run draw' : 'Draw locked',
                backgroundColor: MandliColors.plum,
                isLoading: vm.isBusy,
                onPressed: snapshot.canRunDraw
                    ? () => vm.runDraw(cycle.id)
                    : null,
              ),
          ] else ...[
            Text(
              'Cycle ${cycle.number} winner',
              style: MandliTheme.headingStyle(fontSize: 20),
            ),
            const SizedBox(height: 4),
            Text(
              '${formatRupeesFromPaise(fund.potPaise)} · '
              'Picked from ${draw.eligibleCount} eligible shares',
              textAlign: TextAlign.center,
              style: MandliTheme.bodyStyle(
                fontSize: 14,
                color: MandliColors.mutedText,
              ),
            ),
            const SizedBox(height: 20),
            const Divider(),
            _PayoutStepRow(
              done: payout?.isGuarantorAccepted ?? false,
              title: 'Guarantor acceptance',
              subtitle: (payout?.isGuarantorAccepted ?? false)
                  ? 'Guarantor accepted'
                  : 'Another member must tap Accept before payout',
            ),
            const Divider(),
            _PayoutStepRow(
              done: payout?.isHostMarked ?? false,
              title: 'Payout sent',
              subtitle: (payout?.isHostMarked ?? false)
                  ? 'Recorded · ref ${payout?.reference ?? ''}'
                  : 'Host marks payout after sending ${formatRupeesFromPaise(fund.potPaise)}',
            ),
            const Divider(),
            _PayoutStepRow(
              done: payout?.isWinnerAcknowledged ?? false,
              title: 'Winner acknowledgement',
              subtitle: (payout?.isWinnerAcknowledged ?? false)
                  ? 'Receipt confirmed'
                  : 'Winner confirms receipt to open next cycle',
            ),
            const Divider(),
            const SizedBox(height: 20),
            if (vm.errorMessage != null) ...[
              Text(
                vm.errorMessage!,
                style: MandliTheme.bodyStyle(
                  fontSize: 14,
                  color: MandliColors.red,
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (!(payout?.isGuarantorAccepted ?? false)) ...[
              if (snapshot.detail.currentMember?.id != draw.winnerMembershipId)
                MandliPillButton(
                  label: 'Accept as guarantor',
                  backgroundColor: MandliColors.plum,
                  isLoading: vm.isBusy,
                  onPressed: () => vm.acceptGuarantor(cycle.id),
                )
              else
                Text(
                  'Ask another member to tap Accept as guarantor.',
                  textAlign: TextAlign.center,
                  style: MandliTheme.bodyStyle(color: MandliColors.amber),
                ),
            ] else if (cycle.status == CycleStatus.drawn && isHost) ...[
              MandliPillButton(
                label: 'Record payout',
                backgroundColor: MandliColors.jade,
                isLoading: vm.isBusy,
                onPressed: () => _openRecordPayoutSheet(context, cycle.id),
              ),
            ] else if (cycle.status == CycleStatus.paidOut &&
                ((!draw.winnerIsGuest &&
                        draw.winnerUserId == snapshot.detail.currentUserId) ||
                    (draw.winnerIsGuest && isHost))) ...[
              MandliPillButton(
                label: 'Confirm I received ${formatRupeesFromPaise(fund.potPaise)}',
                backgroundColor: MandliColors.jade,
                isLoading: vm.isBusy,
                onPressed: () => vm.acknowledgePayout(cycle.id),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _PayoutStepRow extends StatelessWidget {
  const _PayoutStepRow({
    required this.done,
    required this.title,
    required this.subtitle,
  });

  final bool done;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final color = done ? MandliColors.jade : MandliColors.amber;
    final icon = done ? Icons.check_circle_rounded : Icons.schedule_rounded;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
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
                Text(
                  subtitle,
                  style: MandliTheme.bodyStyle(
                    fontSize: 14,
                    color: done ? MandliColors.jade : MandliColors.mutedText,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
