import 'package:mandli/domain/models/fund.dart';
import 'package:mandli/domain/models/ledger.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/utils/currency_format.dart';
import 'package:mandli/ui/core/widgets/mandli_pill_button.dart';
import 'package:mandli/ui/core/widgets/mandli_state_view.dart';
import 'package:mandli/ui/features/ledger/view_models/fund_ledger_view_model.dart';
import 'package:mandli/ui/features/ledger/views/draw_tab_view.dart';
import 'package:mandli/ui/features/ledger/views/ledger_tab_view.dart';
import 'package:mandli/ui/features/ledger/views/people_tab_view.dart';
import 'package:mandli/ui/features/ledger/views/ring_tab_view.dart';
import 'package:mandli/ui/features/ledger/views/upi_pay_bridge_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// Section 03 5-tab active fund shell: Ring · People · Ledger · Draw · Rules.
class FundShellView extends StatefulWidget {
  const FundShellView({super.key, required this.viewModel});

  final FundLedgerViewModel viewModel;

  @override
  State<FundShellView> createState() => _FundShellViewState();
}

class _FundShellViewState extends State<FundShellView>
    with WidgetsBindingObserver {
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.viewModel.startWatching();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.viewModel.reconnect();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: ListenableBuilder(
          listenable: widget.viewModel,
          builder: (context, _) {
            final name = widget.viewModel.snapshot?.detail.fund.name ?? 'Fund';
            return Text(name, style: MandliTheme.headingStyle(fontSize: 22));
          },
        ),
        actions: [
          ListenableBuilder(
            listenable: widget.viewModel,
            builder: (context, _) {
              final snap = widget.viewModel.snapshot;
              final canHostEdit =
                  snap != null &&
                  snap.detail.fund.status == FundStatus.active &&
                  snap.detail.currentMember?.role == FundRole.host;
              final canConfigUpi =
                  snap != null && snap.detail.isCurrentUserHost;
              final isLive = widget.viewModel.isRealtimeLive;
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (canConfigUpi)
                    IconButton(
                      tooltip: 'UPI Pay Bridge',
                      icon: Icon(
                        Icons.qr_code_2_rounded,
                        color: snap.detail.fund.hasUpiBridge
                            ? MandliColors.jade
                            : MandliColors.plum,
                      ),
                      onPressed: () => showHostUpiSetupSheet(
                        context: context,
                        vm: widget.viewModel,
                        fund: snap.detail.fund,
                      ),
                    ),
                  if (canHostEdit)
                    IconButton(
                      tooltip: 'Edit active fund',
                      icon: const Icon(
                        Icons.edit_outlined,
                        color: MandliColors.plum,
                      ),
                      onPressed: () => _openEditActiveFundSheet(
                        context,
                        widget.viewModel,
                        snap,
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: isLive
                                ? MandliColors.jade
                                : MandliColors.mutedText,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          isLive ? 'Live' : 'Reconnecting',
                          style: MandliTheme.bodyStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: isLive
                                ? MandliColors.jade
                                : MandliColors.mutedText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListenableBuilder(
              listenable: widget.viewModel,
              builder: (context, _) {
                final vm = widget.viewModel;
                if (vm.isLoading && vm.snapshot == null) {
                  return const FundLedgerSkeleton();
                }
                final snapshot = vm.snapshot;
                if (snapshot == null) {
                  return MandliListStateView.error(
                    message: vm.errorMessage ?? 'Could not load fund.',
                    onRetry: vm.startWatching,
                  );
                }

                final isUpcomingCycle =
                    snapshot.activeCycle != null &&
                    snapshot.payments.isEmpty &&
                    (_tabIndex == 0 || _tabIndex == 1 || _tabIndex == 3);

                final tabBody = isUpcomingCycle
                    ? MandliListStateView.empty(
                        icon: Icons.schedule_rounded,
                        title:
                            'Month ${snapshot.activeCycle!.number} not open yet',
                        message: 'This month opens automatically after the previous draw payout is confirmed.',
                      )
                    : switch (_tabIndex) {
                        0 => RingTabView(viewModel: vm),
                        1 => PeopleTabView(viewModel: vm),
                        2 => LedgerTabView(
                          entries: snapshot.auditEntries,
                          fund: snapshot.detail.fund,
                          snapshot: snapshot,
                          deposits: vm.deposits,
                          canReturnDeposits:
                              snapshot.detail.isCurrentUserHost &&
                              snapshot.detail.fund.status ==
                                  FundStatus.completed,
                          onReturnDeposit: vm.returnDeposit,
                        ),
                        3 => DrawTabView(viewModel: vm),
                        _ => _RulesTabView(
                          fund: snapshot.detail.fund,
                          canEdit:
                              snapshot.detail.fund.status ==
                                  FundStatus.active &&
                              snapshot.detail.currentMember?.role ==
                                  FundRole.host,
                          canConfigureUpi: snapshot.detail.isCurrentUserHost,
                          canDelete:
                              snapshot.detail.currentMember?.role ==
                              FundRole.host,
                          onEditTap: () =>
                              _openEditActiveFundSheet(context, vm, snapshot),
                          onUpiSetupTap: () => showHostUpiSetupSheet(
                            context: context,
                            vm: vm,
                            fund: snapshot.detail.fund,
                          ),
                          onDeleteTap: () async {
                            final confirmed = await showTwoStepDeleteFundDialog(
                              context,
                              fundName: snapshot.detail.fund.name,
                              isDraft: false,
                            );
                            if (confirmed && context.mounted) {
                              final deleted = await vm.deleteFund();
                              if (deleted && context.mounted) {
                                Navigator.of(context).pop();
                              }
                            }
                          },
                        ),
                      };

                final showCycleBar =
                    (_tabIndex == 0 || _tabIndex == 1 || _tabIndex == 3) &&
                    snapshot.cycles.length > 1;

                return Column(
                  children: [
                    if (vm.errorMessage != null)
                      MandliOfflineBanner(
                        message: vm.errorMessage!,
                        onRetry: () {
                          vm.clearError();
                          vm.startWatching();
                        },
                      ),
                    if (snapshot.pendingEditRequest != null)
                      _PendingEditBanner(
                        request: snapshot.pendingEditRequest!,
                        isCoHost:
                            snapshot.detail.currentMember?.role ==
                            FundRole.coHost,
                        isBusy: vm.isBusy,
                        onApprove: () => vm.respondFundEditRequest(
                          snapshot.pendingEditRequest!.id,
                          true,
                        ),
                        onReject: () => vm.respondFundEditRequest(
                          snapshot.pendingEditRequest!.id,
                          false,
                        ),
                      ),
                    if (showCycleBar)
                      SizedBox(
                        height: 46,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 6,
                          ),
                          itemCount: snapshot.cycles.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, idx) {
                            final c = snapshot.cycles[idx];
                            final selected = c.id == snapshot.activeCycle?.id;
                            return ChoiceChip(
                              label: Text('Month ${c.number}'),
                              selected: selected,
                              onSelected: (_) => vm.selectCycle(c.id),
                            );
                          },
                        ),
                      ),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 200),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.02),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        ),
                        child: KeyedSubtree(
                          key: ValueKey(
                            'tab-$_tabIndex-${snapshot.activeCycle?.id}',
                          ),
                          child: tabBody,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Divider(height: 1),
          NavigationBar(
            height: 66,
            backgroundColor: MandliColors.surface,
            indicatorColor: MandliColors.plum.withValues(alpha: 0.12),
            selectedIndex: _tabIndex,
            onDestinationSelected: (i) => setState(() => _tabIndex = i),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.donut_large_outlined),
                selectedIcon: Icon(Icons.donut_large_rounded),
                label: 'Ring',
              ),
              NavigationDestination(
                icon: Icon(Icons.group_outlined),
                selectedIcon: Icon(Icons.group_rounded),
                label: 'People',
              ),
              NavigationDestination(
                icon: Icon(Icons.receipt_long_outlined),
                selectedIcon: Icon(Icons.receipt_long_rounded),
                label: 'Ledger',
              ),
              NavigationDestination(
                icon: Icon(Icons.casino_outlined),
                selectedIcon: Icon(Icons.casino_rounded),
                label: 'Draw',
              ),
              NavigationDestination(
                icon: Icon(Icons.gavel_outlined),
                selectedIcon: Icon(Icons.gavel_rounded),
                label: 'Rules',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RulesTabView extends StatelessWidget {
  const _RulesTabView({
    required this.fund,
    this.canEdit = false,
    this.canConfigureUpi = false,
    this.canDelete = false,
    this.onEditTap,
    this.onUpiSetupTap,
    this.onDeleteTap,
  });

  final Fund fund;
  final bool canEdit;
  final bool canConfigureUpi;
  final bool canDelete;
  final VoidCallback? onEditTap;
  final VoidCallback? onUpiSetupTap;
  final VoidCallback? onDeleteTap;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Icon(Icons.lock_rounded, size: 18, color: MandliColors.jade),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '${formatRupeesFromPaise(fund.instalmentPaise)}/mo · '
                '${fund.totalShares} shares · ${fund.effectiveDurationDays}d · Due day ${fund.dueDay}',
                style: MandliTheme.bodyStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: MandliColors.jade,
                ),
              ),
            ),
          ],
        ),
        if (canEdit && onEditTap != null) ...[
          const SizedBox(height: 14),
          MandliPillButton(
            label: 'Edit active fund',
            icon: Icons.edit_outlined,
            backgroundColor: MandliColors.plum,
            onPressed: onEditTap,
          ),
        ],
        if (canConfigureUpi && onUpiSetupTap != null) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: onUpiSetupTap,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 48),
              shape: const StadiumBorder(),
            ),
            icon: const Icon(Icons.qr_code_2_rounded),
            label: Text(
              fund.hasUpiBridge
                  ? 'UPI Pay Bridge: ${fund.hostUpiId}'
                  : 'UPI Pay Bridge (Optional) · Off',
            ),
          ),
        ],
        if (canDelete && onDeleteTap != null) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: onDeleteTap,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 48),
              foregroundColor: MandliColors.red,
              side: const BorderSide(color: MandliColors.red),
              shape: const StadiumBorder(),
            ),
            icon: const Icon(Icons.delete_outline_rounded),
            label: const Text('Delete fund (2-step)'),
          ),
        ],
        const SizedBox(height: 16),
        for (final rule in MandliCoreRules.items) ...[
          Text(rule.title, style: MandliTheme.headingStyle(fontSize: 16)),
          const SizedBox(height: 2),
          Text(
            rule.detail,
            style: MandliTheme.bodyStyle(
              fontSize: 14,
              color: MandliColors.mutedText,
            ),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class _PendingEditBanner extends StatelessWidget {
  const _PendingEditBanner({
    required this.request,
    required this.isCoHost,
    required this.isBusy,
    required this.onApprove,
    required this.onReject,
  });

  final FundEditRequest request;
  final bool isCoHost;
  final bool isBusy;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: MandliColors.marigold.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: MandliColors.marigold.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.pending_actions_rounded,
                size: 18,
                color: MandliColors.amber,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isCoHost
                      ? 'Co-host approval needed for fund edit'
                      : 'Pending co-host approval',
                  style: MandliTheme.headingStyle(
                    fontSize: 14,
                    color: MandliColors.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${request.proposedName} · ${formatRupeesFromPaise(request.proposedInstalmentPaise)}/mo · '
            '${request.proposedTotalDurationDays}d · Due day ${request.proposedDueDay}',
            style: MandliTheme.bodyStyle(
              fontSize: 13,
              color: MandliColors.mutedText,
            ),
          ),
          if (isCoHost) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: isBusy ? null : onApprove,
                    style: FilledButton.styleFrom(
                      backgroundColor: MandliColors.jade,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Approve'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: isBusy ? null : onReject,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: MandliColors.red,
                      side: const BorderSide(color: MandliColors.red),
                    ),
                    child: const Text('Reject'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

Future<void> _openEditActiveFundSheet(
  BuildContext context,
  FundLedgerViewModel vm,
  FundLedgerSnapshot snapshot,
) async {
  final fund = snapshot.detail.fund;
  final hasCoHost = snapshot.detail.approvedMembers.any(
    (m) => m.role == FundRole.coHost && !m.isGuest,
  );
  final nameCtrl = TextEditingController(text: fund.name);
  final amountCtrl = TextEditingController(
    text: (fund.instalmentPaise ~/ 100).toString(),
  );
  final durationCtrl = TextEditingController(
    text: fund.effectiveDurationDays.toString(),
  );
  final dueDayCtrl = TextEditingController(text: fund.dueDay.toString());
  String? error;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: MandliColors.cream,
    builder: (sheetCtx) {
      return StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                20,
                16,
                20 + MediaQuery.viewInsetsOf(sheetCtx).bottom,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Edit active fund',
                      style: MandliTheme.headingStyle(fontSize: 20),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      hasCoHost
                          ? 'This fund has a co-host. Changes will apply once your co-host approves.'
                          : 'No co-host in this fund — changes will apply immediately.',
                      style: MandliTheme.bodyStyle(
                        fontSize: 13,
                        color: hasCoHost
                            ? MandliColors.amber
                            : MandliColors.jade,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Fund name'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Monthly deposit per share (₹)',
                        prefixText: '₹',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: durationCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Total duration (days)',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: dueDayCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Due day (1-28)',
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        error!,
                        style: MandliTheme.bodyStyle(
                          fontSize: 13,
                          color: MandliColors.red,
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    ListenableBuilder(
                      listenable: vm,
                      builder: (context, _) {
                        return MandliPillButton(
                          label: hasCoHost
                              ? 'Send for co-host approval'
                              : 'Save changes',
                          backgroundColor: MandliColors.plum,
                          isLoading: vm.isBusy,
                          onPressed: () async {
                            final name = nameCtrl.text.trim();
                            final rupees = int.tryParse(amountCtrl.text.trim());
                            final duration = int.tryParse(
                              durationCtrl.text.trim(),
                            );
                            final dueDay = int.tryParse(dueDayCtrl.text.trim());
                            if (name.isEmpty ||
                                rupees == null ||
                                rupees <= 0 ||
                                duration == null ||
                                duration < fund.totalShares ||
                                dueDay == null ||
                                dueDay < 1 ||
                                dueDay > 28) {
                              setSheetState(
                                () => error =
                                    'Enter valid name, amount (> ₹0), duration (>= ${fund.totalShares}d), and due day (1-28).',
                              );
                              return;
                            }
                            final result = await vm.requestActiveFundEdit(
                              name: name,
                              instalmentPaise: rupees * 100,
                              dueDay: dueDay,
                              totalDurationDays: duration,
                            );
                            if (!sheetCtx.mounted) return;
                            if (result == null) {
                              setSheetState(
                                () => error =
                                    vm.errorMessage ?? 'Could not save edit.',
                              );
                              return;
                            }
                            Navigator.of(sheetCtx).pop();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    result == 'pending_co_host'
                                        ? 'Edit sent to co-host for approval.'
                                        : 'Fund updated.',
                                  ),
                                ),
                              );
                            }
                          },
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );

  nameCtrl.dispose();
  amountCtrl.dispose();
  durationCtrl.dispose();
  dueDayCtrl.dispose();
}
