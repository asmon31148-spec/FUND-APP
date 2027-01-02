import 'dart:convert';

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

/// Home ("My funds") screen with emerald hero header, summary card, and fund cards.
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

class _HomeViewState extends State<HomeView> with WidgetsBindingObserver {
  static const Color _heroDark = Color(0xFF042B1D);
  static const Color _heroMid = Color(0xFF0B4D34);
  static const Color _heroLight = Color(0xFF13734E);
  static const Color _cardDark = Color(0xFF053322);
  static const Color _emeraldBright = Color(0xFF34D399);

  late final FundListViewModel _fundListViewModel;
  bool _updateDialogOpen = false;
  DateTime? _lastUpdateCheck;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _fundListViewModel = FundListViewModel(
      fundRepository: widget.fundRepository,
    )..startWatching();
    _checkUpdateSilently();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _fundListViewModel.reconnect();
      final now = DateTime.now();
      if (_lastUpdateCheck == null ||
          now.difference(_lastUpdateCheck!) > const Duration(minutes: 5)) {
        _checkUpdateSilently();
      }
    }
  }

  Future<void> _checkUpdateSilently() async {
    if (_updateDialogOpen) return;
    _lastUpdateCheck = DateTime.now();
    final update = await AppUpdateService.checkForUpdate();
    if (update == null || !mounted || _updateDialogOpen) return;
    _updateDialogOpen = true;
    try {
      await showOrbitUpdateDialog(context, update);
    } finally {
      _updateDialogOpen = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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
      backgroundColor: MandliColors.cream,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: ListenableBuilder(
            listenable: Listenable.merge([
              widget.authViewModel,
              _fundListViewModel,
            ]),
            builder: (context, _) {
              final name = widget.authViewModel.user?.displayName ?? 'Friend';
              final funds = _fundListViewModel.funds;
              final totalPotPaise = funds.fold<int>(
                0,
                (sum, f) => sum + f.potPaise,
              );
              final activeCount = funds
                  .where((f) => f.status == FundStatus.active)
                  .length;
              final draftCount = funds
                  .where((f) => f.status == FundStatus.draft)
                  .length;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _HeroHeader(
                    userName: name,
                    avatarUrl: widget.authViewModel.user?.avatarUrl,
                    totalPotPaise: totalPotPaise,
                    activeCount: activeCount,
                    draftCount: draftCount,
                    onAlertsTap: () {
                      Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => AlertsView(
                            protectionRepository: widget.protectionRepository,
                          ),
                        ),
                      );
                    },
                    onAccountTap: () {
                      Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              AccountView(authViewModel: widget.authViewModel),
                        ),
                      );
                    },
                  ),
                  if (_fundListViewModel.errorMessage != null &&
                      funds.isNotEmpty)
                    MandliOfflineBanner(
                      message: _fundListViewModel.errorMessage!,
                      onRetry: _fundListViewModel.loadFunds,
                    ),
                  Expanded(
                    child: _fundListViewModel.isLoading
                        ? const MandliListSkeleton()
                        : _fundListViewModel.errorMessage != null &&
                              funds.isEmpty
                        ? MandliListStateView.error(
                            message: _fundListViewModel.errorMessage!,
                            onRetry: _fundListViewModel.loadFunds,
                          )
                        : funds.isEmpty
                        ? _EmptyFundsBody(
                            onCreateFund: _openCreateFund,
                            onJoinFund: _openJoinFund,
                          )
                        : RefreshIndicator(
                            color: _heroMid,
                            onRefresh: _fundListViewModel.loadFunds,
                            child: ListView.separated(
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                16,
                                16,
                                16,
                              ),
                              itemCount: funds.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 12),
                              itemBuilder: (context, index) {
                                final fund = funds[index];
                                return _OrbitFundCard(
                                  fund: fund,
                                  onTap: () => _openFund(fund),
                                );
                              },
                            ),
                          ),
                  ),
                  if (funds.isNotEmpty)
                    _BottomActionBar(
                      onCreateFund: _openCreateFund,
                      onJoinFund: _openJoinFund,
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _HeroHeader extends StatelessWidget {
  const _HeroHeader({
    required this.userName,
    this.avatarUrl,
    required this.totalPotPaise,
    required this.activeCount,
    required this.draftCount,
    required this.onAlertsTap,
    required this.onAccountTap,
  });

  final String userName;
  final String? avatarUrl;
  final int totalPotPaise;
  final int activeCount;
  final int draftCount;
  final VoidCallback onAlertsTap;
  final VoidCallback onAccountTap;

  @override
  Widget build(BuildContext context) {
    final initial = userName.trim().isNotEmpty
        ? userName.trim()[0].toUpperCase()
        : 'O';

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            _HomeViewState._heroDark,
            _HomeViewState._heroMid,
            _HomeViewState._heroLight,
          ],
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.asset(
                      'assets/icon/orbit_icon.png',
                      width: 34,
                      height: 34,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.savings_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Orbit',
                    style: MandliTheme.headingStyle(
                      fontSize: 21,
                      color: Colors.white,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Alerts',
                    icon: const Icon(
                      Icons.notifications_none_rounded,
                      color: Colors.white,
                    ),
                    onPressed: onAlertsTap,
                  ),
                  const SizedBox(width: 4),
                  Semantics(
                    label: userName,
                    button: true,
                    child: Tooltip(
                      message: userName,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: onAccountTap,
                        child: CircleAvatar(
                          radius: 18,
                          backgroundColor: MandliColors.plum,
                          backgroundImage: _avatarImageProvider(avatarUrl),
                          child: _avatarImageProvider(avatarUrl) == null
                              ? Text(
                                  initial,
                                  style: MandliTheme.headingStyle(
                                    fontSize: 15,
                                    color: MandliColors.surface,
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'My funds',
                style: MandliTheme.headingStyle(
                  fontSize: 28,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Manage your funds, track progress and stay on top of your contributions.',
                style: MandliTheme.bodyStyle(
                  fontSize: 13.5,
                  color: Colors.white.withValues(alpha: 0.78),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: _HomeViewState._cardDark.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.14),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: IntrinsicHeight(
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: _HomeViewState._emeraldBright.withValues(
                            alpha: 0.15,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.trending_up_rounded,
                          color: _HomeViewState._emeraldBright,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              'Total Pot Value',
                              style: MandliTheme.bodyStyle(
                                fontSize: 11.5,
                                color: Colors.white.withValues(alpha: 0.72),
                              ),
                            ),
                            const SizedBox(height: 2),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                formatRupeesFromPaise(totalPotPaise),
                                style: MandliTheme.headingStyle(
                                  fontSize: 22,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      VerticalDivider(
                        width: 18,
                        thickness: 1,
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                      Expanded(
                        flex: 2,
                        child: _StatCounter(
                          label: 'Active',
                          value: '$activeCount',
                          valueColor: _HomeViewState._emeraldBright,
                        ),
                      ),
                      VerticalDivider(
                        width: 14,
                        thickness: 1,
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                      Expanded(
                        flex: 2,
                        child: _StatCounter(
                          label: 'Draft',
                          value: '$draftCount',
                          valueColor: MandliColors.marigold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static ImageProvider? _avatarImageProvider(String? url) {
    if (url == null || url.isEmpty) return null;
    if (url.startsWith('data:image/')) {
      final idx = url.indexOf('base64,');
      if (idx != -1) {
        try {
          return MemoryImage(base64Decode(url.substring(idx + 7)));
        } catch (_) {
          return null;
        }
      }
    }
    return NetworkImage(url);
  }
}

class _StatCounter extends StatelessWidget {
  const _StatCounter({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: MandliTheme.bodyStyle(
            fontSize: 11.5,
            color: Colors.white.withValues(alpha: 0.72),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: MandliTheme.headingStyle(fontSize: 20, color: valueColor),
        ),
      ],
    );
  }
}

class _EmptyFundsBody extends StatelessWidget {
  const _EmptyFundsBody({required this.onCreateFund, required this.onJoinFund});

  final VoidCallback onCreateFund;
  final VoidCallback onJoinFund;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(height: 16),
          const MandliRing(
            size: 124,
            strokeWidth: 14,
            totalSegments: 10,
            paidSegments: 0,
            dueSegments: 0,
            centerChild: Icon(
              Icons.group_outlined,
              size: 32,
              color: MandliColors.mutedText,
            ),
          ),
          const SizedBox(height: 22),
          Text('No funds yet', style: MandliTheme.headingStyle(fontSize: 22)),
          const SizedBox(height: 8),
          Text(
            'Start a new fund with friends or join one with an 8-character invite code.',
            textAlign: TextAlign.center,
            style: MandliTheme.bodyStyle(color: MandliColors.mutedText),
          ),
          const SizedBox(height: 28),
          MandliPillButton(
            label: 'Create fund',
            backgroundColor: _HomeViewState._heroMid,
            onPressed: onCreateFund,
          ),
          const SizedBox(height: 12),
          MandliPillButton(
            label: 'Join with code',
            backgroundColor: MandliColors.ink,
            onPressed: onJoinFund,
          ),
        ],
      ),
    );
  }
}

class _OrbitFundCard extends StatelessWidget {
  const _OrbitFundCard({required this.fund, required this.onTap});

  final Fund fund;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (
      Color accent,
      Color badgeBg,
      Color pillText,
      IconData icon,
      String statusText,
    ) = switch (fund.status) {
      FundStatus.active => (
        MandliColors.jade,
        MandliColors.jade.withValues(alpha: 0.14),
        MandliColors.jade,
        Icons.savings_rounded,
        'Active',
      ),
      FundStatus.completed => (
        MandliColors.plum,
        MandliColors.plum.withValues(alpha: 0.12),
        MandliColors.plum,
        Icons.verified_rounded,
        'Completed',
      ),
      FundStatus.draft => (
        MandliColors.marigold,
        MandliColors.marigold.withValues(alpha: 0.16),
        MandliColors.amber,
        Icons.groups_rounded,
        'Draft',
      ),
    };

    final scheduleText = fund.startedAt != null
        ? 'Started ${_formatShortDate(fund.startedAt!)}'
        : 'Due day ${fund.dueDay} · ${fund.effectiveDurationDays}d';

    final progressRatio = switch (fund.status) {
      FundStatus.completed => 1.0,
      FundStatus.active => 0.35,
      FundStatus.draft => 0.0,
    };

    return Material(
      color: MandliColors.surface,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: MandliColors.divider),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: badgeBg,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 22, color: pillText),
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
                                fund.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: MandliTheme.headingStyle(fontSize: 17.5),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: badgeBg,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: pillText,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    statusText,
                                    style: MandliTheme.bodyStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: pillText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Pot ${formatRupeesFromPaise(fund.potPaise)} · '
                          '${fund.totalCycles} ${fund.cycleFrequency.label.toLowerCase()} cycles',
                          style: MandliTheme.bodyStyle(
                            fontSize: 13.5,
                            color: MandliColors.mutedText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      fund.status == FundStatus.draft
                          ? 'Lobby setup · ${formatRupeesFromPaise(fund.instalmentPaise)} / share'
                          : '${formatRupeesFromPaise(fund.instalmentPaise)} / cycle',
                      style: MandliTheme.bodyStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: fund.status == FundStatus.draft
                            ? MandliColors.ink
                            : pillText,
                      ),
                    ),
                  ),
                  Text(
                    'Pot ${formatRupeesFromPaise(fund.potPaise)}',
                    style: MandliTheme.bodyStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: MandliColors.mutedText,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: progressRatio,
                  minHeight: 7,
                  backgroundColor: MandliColors.ringTrack.withValues(
                    alpha: 0.7,
                  ),
                  valueColor: AlwaysStoppedAnimation<Color>(accent),
                ),
              ),
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    fund.startedAt != null
                        ? Icons.calendar_today_rounded
                        : Icons.edit_calendar_rounded,
                    size: 15,
                    color: MandliColors.mutedText,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      scheduleText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MandliTheme.bodyStyle(
                        fontSize: 12.5,
                        color: MandliColors.mutedText,
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.people_outline_rounded,
                    size: 16,
                    color: MandliColors.mutedText,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '${fund.totalShares} Shares',
                    style: MandliTheme.bodyStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: MandliColors.mutedText,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: MandliColors.mutedText,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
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
    final local = date.toLocal();
    return '${local.day} ${months[local.month - 1]} ${local.year}';
  }
}

class _BottomActionBar extends StatelessWidget {
  const _BottomActionBar({
    required this.onCreateFund,
    required this.onJoinFund,
  });

  final VoidCallback onCreateFund;
  final VoidCallback onJoinFund;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        12 + MediaQuery.paddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            MandliColors.cream.withValues(alpha: 0.9),
            const Color(0xFFE7F2EC),
          ],
        ),
        border: const Border(top: BorderSide(color: MandliColors.divider)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 48,
              child: FilledButton.icon(
                onPressed: onCreateFund,
                style: FilledButton.styleFrom(
                  backgroundColor: _HomeViewState._heroMid,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                ),
                icon: const Icon(Icons.add_rounded, size: 20),
                label: Text(
                  'Create fund',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MandliTheme.headingStyle(
                    fontSize: 15,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                onPressed: onJoinFund,
                style: OutlinedButton.styleFrom(
                  backgroundColor: MandliColors.surface,
                  foregroundColor: _HomeViewState._heroDark,
                  side: const BorderSide(
                    color: _HomeViewState._heroMid,
                    width: 1.4,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                ),
                icon: const Icon(Icons.code_rounded, size: 19),
                label: Text(
                  'Join code',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MandliTheme.headingStyle(
                    fontSize: 15,
                    color: _HomeViewState._heroDark,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
