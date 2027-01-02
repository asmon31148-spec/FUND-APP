import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:mandli/domain/models/fund.dart';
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
  late Animation<double> _spinCurve;
  final Set<String> _seenDrawIds = {};
  bool _initializedDraws = false;
  int _extraTurns = 6;
  int _lastTickBucket = -1;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    );
    _spinCurve = CurvedAnimation(
      parent: _spinController,
      curve: Curves.easeOutQuint,
    );
    _spinController.addListener(() {
      final bucket = (_spinController.value * 16).floor();
      if (_spinController.isAnimating && bucket != _lastTickBucket) {
        _lastTickBucket = bucket;
        if (_spinController.value >= 0.88) {
          HapticFeedback.heavyImpact();
        } else if (bucket.isEven) {
          HapticFeedback.selectionClick();
        }
      }
    });
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  void _handleDrawState(CycleDraw? draw) {
    if (!_initializedDraws) {
      _initializedDraws = true;
      if (draw != null) {
        _seenDrawIds.add(draw.id);
        _spinController.value = 1.0;
      }
      return;
    }
    if (draw == null || _seenDrawIds.contains(draw.id)) return;
    _seenDrawIds.add(draw.id);
    _extraTurns = 5 + (draw.id.hashCode.abs() % 4);
    _lastTickBucket = -1;
    if (!MediaQuery.disableAnimationsOf(context)) {
      _spinController.forward(from: 0);
    } else {
      _spinController.value = 1.0;
    }
  }

  Future<void> _confirmRedraw(
    BuildContext context,
    FundLedgerViewModel vm,
    String cycleId,
    String winnerName,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Redraw this cycle?',
          style: MandliTheme.headingStyle(fontSize: 20),
        ),
        content: Text(
          '$winnerName will be marked as declined for this cycle and excluded from the redraw, but remains eligible in later cycles.',
          style: MandliTheme.bodyStyle(fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: MandliColors.amber),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Redraw now'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await vm.redrawCycle(cycleId, reason: '$winnerName declined');
    }
  }

  static String _formatShortDate(DateTime date) {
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
    return '${date.day} ${months[date.month - 1]}';
  }

  void _openRecordPayoutSheet(
    BuildContext context,
    String cycleId,
    int cycleNumber,
  ) {
    final autoRef = UpiPayBridgeHelper.generatePayoutRef(cycleNumber);
    final refController = TextEditingController(text: autoRef);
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
                    'Send the pot to the winner outside the app. Orbit generated a trackable reference below (you can edit or add your bank UTR).',
                    style: MandliTheme.bodyStyle(
                      fontSize: 14,
                      color: MandliColors.mutedText,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: refController,
                    decoration: InputDecoration(
                      labelText: 'Trackable payout reference',
                      hintText: autoRef,
                      suffixIcon: IconButton(
                        tooltip: 'Copy reference',
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(text: refController.text.trim()),
                          );
                          ScaffoldMessenger.of(sheetContext).showSnackBar(
                            const SnackBar(
                              content: Text('Payout reference copied'),
                              duration: Duration(seconds: 1),
                            ),
                          );
                        },
                      ),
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
                          final typed = refController.text.trim();
                          final ref = typed.isEmpty ? autoRef : typed;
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
    _handleDrawState(draw);

    final isHost = snapshot.detail.isCurrentUserHost;
    final missingMembers = snapshot.payments
        .where((p) => !p.status.isPaidOrCovered)
        .map((p) => p.memberName)
        .toSet()
        .toList();
    final candidateNames = snapshot.payments
        .map((p) => p.memberName)
        .toSet()
        .toList(growable: false);

    final drawCycles = snapshot.cycles.take(fund.totalShares).toList();
    final startIst = (fund.startedAt ?? DateTime.now()).toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    final cycleRange = fund.computeDrawCycleRange(startIst, cycle.number);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Column(
        children: [
          if (drawCycles.length > 1)
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: drawCycles.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, idx) {
                  final c = drawCycles[idx];
                  final selected = c.id == cycle.id;
                  return ChoiceChip(
                    label: Text('Cycle ${c.number}'),
                    selected: selected,
                    onSelected: (_) => vm.selectCycle(c.id),
                  );
                },
              ),
            ),
          const SizedBox(height: 6),
          Text(
            'Cycle ${cycle.number} of ${fund.totalShares} · '
            '${_formatShortDate(cycleRange.start)} – ${_formatShortDate(cycleRange.end)}',
            style: MandliTheme.bodyStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: MandliColors.mutedText,
            ),
          ),
          const SizedBox(height: 4),
          const Icon(
            Icons.arrow_drop_down_rounded,
            size: 32,
            color: MandliColors.plum,
          ),
          AnimatedBuilder(
            animation: _spinController,
            builder: (context, child) {
              final angle = _spinCurve.value * _extraTurns * 2 * math.pi;
              final isSpinning =
                  draw != null &&
                  _spinController.isAnimating &&
                  _spinController.value < 0.88;
              final revealProgress = draw == null
                  ? 0.0
                  : ((_spinController.value - 0.88) / 0.12).clamp(0.0, 1.0);
              final badgeScale = draw == null
                  ? 1.0
                  : isSpinning
                  ? 0.92 + 0.05 * math.sin(_spinController.value * 28)
                  : 0.92 + 0.08 * Curves.elasticOut.transform(revealProgress);
              final slotIndex = candidateNames.isEmpty
                  ? 0
                  : (_spinCurve.value * 30).floor() % candidateNames.length;
              final displayName = isSpinning && candidateNames.isNotEmpty
                  ? candidateNames[slotIndex]
                  : (draw?.winnerName ?? '');
              final spinColors = [
                MandliColors.plum,
                MandliColors.jade,
                MandliColors.ink,
              ];
              final badgeColor = isSpinning
                  ? spinColors[slotIndex % spinColors.length]
                  : MandliColors.marigold;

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
                    Transform.scale(
                      scale: badgeScale,
                      child: Container(
                        width: 128,
                        height: 128,
                        decoration: BoxDecoration(
                          color: badgeColor,
                          shape: BoxShape.circle,
                          boxShadow: isSpinning
                              ? null
                              : [
                                  BoxShadow(
                                    color: MandliColors.marigold.withValues(
                                      alpha: 0.48,
                                    ),
                                    blurRadius: 20,
                                    spreadRadius: 3,
                                  ),
                                ],
                        ),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!isSpinning)
                              const Icon(
                                Icons.emoji_events_rounded,
                                size: 22,
                                color: Colors.white,
                              ),
                            Text(
                              displayName,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: MandliTheme.headingStyle(
                                fontSize: isSpinning ? 17 : 20,
                                color: MandliColors.surface,
                              ),
                            ),
                          ],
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
          const SizedBox(height: 20),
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
            if (snapshot.declinedDraws.isNotEmpty) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: MandliColors.marigold.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Declined in this cycle: '
                  '${snapshot.declinedDraws.map((d) => d.memberName).join(', ')}',
                  style: MandliTheme.bodyStyle(
                    fontSize: 12.5,
                    color: MandliColors.amber,
                  ),
                ),
              ),
            ],
            if (cycle.status == CycleStatus.drawn && isHost) ...[
              MandliPillButton(
                label: 'Record payout',
                backgroundColor: MandliColors.jade,
                isLoading: vm.isBusy,
                onPressed: () =>
                    _openRecordPayoutSheet(context, cycle.id, cycle.number),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: vm.isBusy
                    ? null
                    : () => _confirmRedraw(
                        context,
                        vm,
                        cycle.id,
                        draw.winnerName,
                      ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                  foregroundColor: MandliColors.amber,
                  side: const BorderSide(color: MandliColors.amber),
                  shape: const StadiumBorder(),
                ),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Winner declined · Redraw'),
              ),
            ] else if (cycle.status == CycleStatus.paidOut &&
                ((!draw.winnerIsGuest &&
                        draw.winnerUserId == snapshot.detail.currentUserId) ||
                    (draw.winnerIsGuest && isHost))) ...[
              MandliPillButton(
                label:
                    'Confirm I received ${formatRupeesFromPaise(fund.potPaise)}',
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
