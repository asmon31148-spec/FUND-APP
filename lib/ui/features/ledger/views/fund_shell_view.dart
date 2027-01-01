import 'package:mandli/domain/models/fund.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/utils/currency_format.dart';
import 'package:mandli/ui/core/widgets/mandli_state_view.dart';
import 'package:mandli/ui/features/ledger/view_models/fund_ledger_view_model.dart';
import 'package:mandli/ui/features/ledger/views/draw_tab_view.dart';
import 'package:mandli/ui/features/ledger/views/ledger_tab_view.dart';
import 'package:mandli/ui/features/ledger/views/people_tab_view.dart';
import 'package:mandli/ui/features/ledger/views/ring_tab_view.dart';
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
              final isLive = widget.viewModel.isRealtimeLive;
              return Padding(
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
                  return const MandliListSkeleton();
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
                            'Cycle ${snapshot.activeCycle!.number} not open yet',
                        message: 'This cycle opens automatically after the previous cycle payout is confirmed.',
                      )
                    : switch (_tabIndex) {
                        0 => RingTabView(viewModel: vm),
                        1 => PeopleTabView(viewModel: vm),
                        2 => LedgerTabView(
                          entries: snapshot.auditEntries,
                          deposits: vm.deposits,
                          canReturnDeposits:
                              snapshot.detail.isCurrentUserHost &&
                              snapshot.detail.fund.status ==
                                  FundStatus.completed,
                          onReturnDeposit: vm.returnDeposit,
                        ),
                        3 => DrawTabView(viewModel: vm),
                        _ => _RulesTabView(fund: snapshot.detail.fund),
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
                              label: Text('Cycle ${c.number}'),
                              selected: selected,
                              onSelected: (_) => vm.selectCycle(c.id),
                            );
                          },
                        ),
                      ),
                    Expanded(child: tabBody),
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
  const _RulesTabView({required this.fund});

  final Fund fund;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Icon(Icons.lock_rounded, size: 18, color: MandliColors.jade),
            const SizedBox(width: 6),
            Text(
              'Locked · ${formatRupeesFromPaise(fund.instalmentPaise)} × '
              '${fund.totalShares} shares · Due day ${fund.dueDay}',
              style: MandliTheme.bodyStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: MandliColors.jade,
              ),
            ),
          ],
        ),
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
