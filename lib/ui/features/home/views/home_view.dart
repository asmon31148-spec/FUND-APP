import 'package:mandli/data/repositories/fund_repository.dart';
import 'package:mandli/data/repositories/ledger_repository.dart';
import 'package:mandli/data/repositories/protection_repository.dart';
import 'package:mandli/data/services/update_service.dart';
import 'package:mandli/domain/models/fund.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/utils/currency_format.dart';
import 'package:mandli/ui/core/widgets/mandli_pill_button.dart';
import 'package:mandli/ui/core/widgets/mandli_ring.dart';
import 'package:mandli/ui/core/widgets/mandli_state_view.dart';
import 'package:mandli/ui/core/widgets/update_dialog.dart';
import 'package:mandli/ui/features/alerts/views/alerts_view.dart';
import 'package:mandli/ui/features/auth/view_models/auth_view_model.dart';
import 'package:mandli/ui/features/funds/view_models/fund_list_view_model.dart';
import 'package:mandli/ui/features/funds/view_models/fund_lobby_view_model.dart';
import 'package:mandli/ui/features/funds/views/create_fund_view.dart';
import 'package:mandli/ui/features/funds/views/fund_lobby_view.dart';
import 'package:mandli/ui/features/funds/views/join_fund_view.dart';
import 'package:mandli/ui/features/ledger/view_models/fund_ledger_view_model.dart';
import 'package:mandli/ui/features/ledger/views/fund_shell_view.dart';
import 'package:mandli/ui/features/profile/views/account_view.dart';
import 'package:material_ui/material_ui.dart';

/// Home ("My funds") screen wired to Phase 3 create, join, and fund lobby flows.
class HomeView extends StatefulWidget {
  const HomeView({
    super.key,
    required this.authViewModel,
    required this.fundRepository,
    required this.ledgerRepository,
    required this.protectionRepository,
  });

  final AuthViewModel authViewModel;
  final FundRepository fundRepository;
  final LedgerRepository ledgerRepository;
  final ProtectionRepository protectionRepository;

  @override
  State<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<HomeView> {
  late final FundListViewModel _fundListViewModel;

  @override
  void initState() {
    super.initState();
    _fundListViewModel = FundListViewModel(
      fundRepository: widget.fundRepository,
    )..loadFunds();
    _checkUpdateSilently();
  }

  Future<void> _checkUpdateSilently() async {
    final update = await AppUpdateService.checkForUpdate();
    if (update == null || !mounted) return;
    await showOrbitUpdateDialog(context, update);
  }

  @override
  void dispose() {
    _fundListViewModel.dispose();
    super.dispose();
  }

  Future<void> _openCreateFund() async {
    final result = await Navigator.of(context)
        .push<({String fundId, String inviteCode})>(
          MaterialPageRoute<({String fundId, String inviteCode})>(
            builder: (_) => CreateFundView(viewModel: _fundListViewModel),
          ),
        );
    if (result != null && mounted) {
      await _openFundLobby(result.fundId, initialInviteCode: result.inviteCode);
    }
  }

  Future<void> _openJoinFund() async {
    final fundId = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => JoinFundView(viewModel: _fundListViewModel),
      ),
    );
    if (fundId != null && mounted) {
      await _openFundLobby(fundId);
    }
  }

  Future<void> _openFund(Fund fund) async {
    if (fund.isLocked) {
      final ledgerVm = FundLedgerViewModel(
        ledgerRepository: widget.ledgerRepository,
        protectionRepository: widget.protectionRepository,
        fundRepository: widget.fundRepository,
        fundId: fund.id,
      );
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => FundShellView(viewModel: ledgerVm),
        ),
      );
      ledgerVm.dispose();
      if (mounted) {
        await _fundListViewModel.loadFunds();
      }
    } else {
      await _openFundLobby(fund.id);
    }
  }

  Future<void> _openFundLobby(
    String fundId, {
    String? initialInviteCode,
  }) async {
    final lobbyVm = FundLobbyViewModel(
      fundRepository: widget.fundRepository,
      fundId: fundId,
      initialInviteCode: initialInviteCode,
    );
    final started = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => FundLobbyView(viewModel: lobbyVm),
      ),
    );
    lobbyVm.dispose();
    if (!mounted) return;
    await _fundListViewModel.loadFunds();
    if (started == true && mounted) {
      final ledgerVm = FundLedgerViewModel(
        ledgerRepository: widget.ledgerRepository,
        protectionRepository: widget.protectionRepository,
        fundRepository: widget.fundRepository,
        fundId: fundId,
      );
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => FundShellView(viewModel: ledgerVm),
        ),
      );
      ledgerVm.dispose();
      if (mounted) {
        await _fundListViewModel.loadFunds();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListenableBuilder(
              listenable: Listenable.merge([
                widget.authViewModel,
                _fundListViewModel,
              ]),
              builder: (context, _) {
                final name = widget.authViewModel.user?.displayName ?? 'Friend';
                final funds = _fundListViewModel.funds;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 12, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'My funds',
                              style: MandliTheme.headingStyle(fontSize: 26),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Alerts',
                            icon: const Icon(
                              Icons.notifications_none_rounded,
                              color: MandliColors.plum,
                            ),
                            onPressed: () {
                              Navigator.of(context).push<void>(
                                MaterialPageRoute<void>(
                                  builder: (_) => AlertsView(
                                    protectionRepository:
                                        widget.protectionRepository,
                                  ),
                                ),
                              );
                            },
                          ),
                          const SizedBox(width: 4),
                          Semantics(
                            label: name,
                            button: true,
                            child: Tooltip(
                              message: name,
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () {
                                  Navigator.of(context).push<void>(
                                    MaterialPageRoute<void>(
                                      builder: (_) => AccountView(
                                        authViewModel: widget.authViewModel,
                                      ),
                                    ),
                                  );
                                },
                                child: CircleAvatar(
                                  radius: 18,
                                  backgroundColor: MandliColors.plum,
                                  child: Text(
                                    name.trim().isNotEmpty
                                        ? name.trim()[0].toUpperCase()
                                        : 'O',
                                    style: MandliTheme.headingStyle(
                                      fontSize: 15,
                                      color: MandliColors.surface,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(),
                    if (_fundListViewModel.errorMessage != null &&
                        funds.isNotEmpty)
                      MandliOfflineBanner(
                        message: _fundListViewModel.errorMessage!,
                        onRetry: _fundListViewModel.loadFunds,
                      ),
                    Expanded(
                      child: _fundListViewModel.isLoading
                          ? const MandliListStateView.loading(
                              message: 'Loading your funds...',
                            )
                          : _fundListViewModel.errorMessage != null &&
                                funds.isEmpty
                          ? MandliListStateView.error(
                              message: _fundListViewModel.errorMessage!,
                              onRetry: _fundListViewModel.loadFunds,
                            )
                          : funds.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 24,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const MandliRing(
                                    size: 132,
                                    strokeWidth: 14,
                                    totalSegments: 10,
                                    paidSegments: 0,
                                    dueSegments: 0,
                                    centerChild: Icon(
                                      Icons.group_outlined,
                                      size: 34,
                                      color: MandliColors.mutedText,
                                    ),
                                  ),
                                  const SizedBox(height: 24),
                                  Text(
                                    'No funds yet',
                                    style: MandliTheme.headingStyle(
                                      fontSize: 22,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Start a new fund with friends or join one with an 8-character invite code.',
                                    textAlign: TextAlign.center,
                                    style: MandliTheme.bodyStyle(
                                      color: MandliColors.mutedText,
                                    ),
                                  ),
                                  const Spacer(),
                                  MandliPillButton(
                                    label: 'Create fund',
                                    backgroundColor: MandliColors.plum,
                                    onPressed: _openCreateFund,
                                  ),
                                  const SizedBox(height: 12),
                                  MandliPillButton(
                                    label: 'Join with code',
                                    backgroundColor: MandliColors.ink,
                                    onPressed: _openJoinFund,
                                  ),
                                ],
                              ),
                            )
                          : Column(
                              children: [
                                _FundsOverview(funds: funds),
                                Expanded(
                                  child: RefreshIndicator(
                                    onRefresh: _fundListViewModel.loadFunds,
                                    child: ListView.separated(
                                      itemCount: funds.length,
                                      separatorBuilder: (_, _) =>
                                          const Divider(),
                                      itemBuilder: (context, index) {
                                        final fund = funds[index];
                                        return _FundRow(
                                          fund: fund,
                                          onTap: () => _openFund(fund),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    12,
                                    16,
                                    16,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: MandliPillButton(
                                          label: 'Create fund',
                                          backgroundColor: MandliColors.plum,
                                          onPressed: _openCreateFund,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: MandliPillButton(
                                          label: 'Join code',
                                          backgroundColor: MandliColors.ink,
                                          onPressed: _openJoinFund,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _FundsOverview extends StatelessWidget {
  const _FundsOverview({required this.funds});
  final List<Fund> funds;

  @override
  Widget build(BuildContext context) {
    final active = funds.where((fund) => fund.status == FundStatus.active).length;
    final drafts = funds.where((fund) => fund.status == FundStatus.draft).length;
    final combinedPotPaise = funds.fold<int>(0, (sum, fund) => sum + fund.potPaise);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [MandliColors.ink, MandliColors.plum],
          ),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('YOUR FUND OVERVIEW',
            style: MandliTheme.bodyStyle(color: MandliColors.surface.withValues(alpha: 0.72), fontSize: 10, fontWeight: FontWeight.w700)),
          const SizedBox(height: 7),
          Text(formatRupeesFromPaise(combinedPotPaise),
            style: MandliTheme.headingStyle(color: MandliColors.surface, fontSize: 25)),
          Text('Combined pot value',
            style: MandliTheme.bodyStyle(color: MandliColors.surface.withValues(alpha: 0.76), fontSize: 12)),
          const SizedBox(height: 15),
          Row(children: [
            _OverviewMetric(label: 'Active', value: '$active', color: const Color(0xFF9BE2C5)),
            const SizedBox(width: 22),
            _OverviewMetric(label: 'Drafts', value: '$drafts', color: const Color(0xFFFFD58A)),
            const SizedBox(width: 22),
            _OverviewMetric(label: 'Total funds', value: '\${funds.length}', color: MandliColors.surface),
          ]),
        ]),
      ),
    );
  }
}

class _OverviewMetric extends StatelessWidget {
  const _OverviewMetric({required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(value, style: MandliTheme.headingStyle(color: color, fontSize: 18)),
      Text(label, style: MandliTheme.bodyStyle(color: MandliColors.surface.withValues(alpha: 0.72), fontSize: 11)),
    ]),
  );
}

class _FundRow extends StatelessWidget {
  const _FundRow({required this.fund, required this.onTap});
  final Fund fund;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (Color accent, IconData icon, String statusText) = switch (fund.status) {
      FundStatus.active => (MandliColors.jade, Icons.autorenew_rounded, 'Active'),
      FundStatus.completed => (MandliColors.plum, Icons.check_circle_rounded, 'Completed'),
      FundStatus.draft => (MandliColors.marigold, Icons.schedule_rounded, 'Draft'),
    };
    final cycleLabel = fund.cycleFrequency == CycleFrequency.custom
        ? 'Every \${fund.cycleIntervalDays ?? 30} days'
        : fund.cycleFrequency.label;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Material(
        color: MandliColors.surface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18), onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: MandliColors.divider.withValues(alpha: 0.8)),
            ),
            child: Row(children: [
              Container(
                width: 48, height: 48,
                decoration: BoxDecoration(color: accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(15)),
                child: Icon(icon, size: 23, color: accent),
              ),
              const SizedBox(width: 13),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(fund.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: MandliTheme.headingStyle(fontSize: 16))),
                  const SizedBox(width: 7),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(color: accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                    child: Text(statusText, style: MandliTheme.bodyStyle(fontSize: 11, fontWeight: FontWeight.w700,
                      color: accent == MandliColors.marigold ? MandliColors.amber : accent)),
                  ),
                ]),
                const SizedBox(height: 7),
                Text(formatRupeesFromPaise(fund.potPaise),
                  style: MandliTheme.headingStyle(fontSize: 18, color: MandliColors.ink)),
                const SizedBox(height: 2),
                Text('\${fund.totalCycles} cycles  ·  $cycleLabel',
                  style: MandliTheme.bodyStyle(fontSize: 12, color: MandliColors.mutedText)),
              ])),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right_rounded, color: MandliColors.mutedText),
            ]),
          ),
        ),
      ),
    );
  }
}
