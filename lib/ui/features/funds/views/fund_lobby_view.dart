import 'package:flutter/services.dart';
import 'package:mandli/domain/models/fund.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/utils/currency_format.dart';
import 'package:mandli/ui/core/widgets/mandli_pill_button.dart';
import 'package:mandli/ui/core/widgets/mandli_state_view.dart';
import 'package:mandli/ui/features/funds/view_models/fund_lobby_view_model.dart';
import 'package:material_ui/material_ui.dart';

/// Phase 3 Fund Lobby: invites, member approval, guest names, rule acceptance, Start.
class FundLobbyView extends StatefulWidget {
  const FundLobbyView({super.key, required this.viewModel});

  final FundLobbyViewModel viewModel;

  @override
  State<FundLobbyView> createState() => _FundLobbyViewState();
}

class _FundLobbyViewState extends State<FundLobbyView>
    with WidgetsBindingObserver {
  MembershipStatus? _lastKnownStatus;
  bool _autoAdvancing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.viewModel.addListener(_onLobbyChanged);
    widget.viewModel.startWatching();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.viewModel.removeListener(_onLobbyChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.viewModel.reconnect();
    }
  }

  void _onLobbyChanged() {
    final detail = widget.viewModel.detail;
    if (detail == null || !mounted) return;

    final status = detail.currentMember?.status;
    if (_lastKnownStatus == MembershipStatus.pending &&
        status == MembershipStatus.approved) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Your join request was approved!')),
        );
    }
    _lastKnownStatus = status;

    if (detail.fund.isLocked && !_autoAdvancing) {
      _autoAdvancing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Navigator.of(context).pop(true);
        }
      });
    }
  }

  void _showRoleSheet(FundMember member) {
    final isCoHost = member.role == FundRole.coHost;
    showModalBottomSheet<void>(
      context: context,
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
                  member.displayName,
                  style: MandliTheme.headingStyle(fontSize: 20),
                ),
                const SizedBox(height: 16),
                MandliPillButton(
                  label: isCoHost ? 'Remove co-host' : 'Name as co-host',
                  backgroundColor: MandliColors.plum,
                  onPressed: () async {
                    Navigator.of(sheetContext).pop();
                    await widget.viewModel.setCoHost(member.id, !isCoHost);
                  },
                ),
                const SizedBox(height: 10),
                MandliPillButton(
                  label: 'Transfer host',
                  backgroundColor: MandliColors.ink,
                  onPressed: () async {
                    Navigator.of(sheetContext).pop();
                    await widget.viewModel.transferHost(member.id);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showAddGuestDialog(FundDetail detail) async {
    final nameController = TextEditingController();
    var shares = 1;
    final maxAllowed = detail.remainingShares.clamp(
      1,
      detail.fund.maxSharesPerMember,
    );

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(
                'Add guest',
                style: MandliTheme.headingStyle(fontSize: 20),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Guests have no account yet and can claim their seat later with an invite code.',
                    style: MandliTheme.bodyStyle(
                      fontSize: 14,
                      color: MandliColors.mutedText,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameController,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Guest name',
                      hintText: 'e.g. Kabir',
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (maxAllowed >= 2)
                    Wrap(
                      spacing: 8,
                      children: [
                        for (var s = 1; s <= maxAllowed; s++)
                          ChoiceChip(
                            label: Text(s == 1 ? '1 share' : '$s shares'),
                            selected: shares == s,
                            onSelected: (_) {
                              setDialogState(() => shares = s);
                            },
                          ),
                      ],
                    ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () async {
                    final ok = await widget.viewModel.addGuest(
                      nameController.text,
                      shares,
                    );
                    if (ok && dialogContext.mounted) {
                      Navigator.of(dialogContext).pop();
                    }
                  },
                  child: const Text('Add'),
                ),
              ],
            );
          },
        );
      },
    );
    nameController.dispose();
  }

  Future<void> _showEditFundDialog(FundDetail detail) async {
    final fund = detail.fund;
    final nameCtrl = TextEditingController(text: fund.name);
    final instCtrl = TextEditingController(
      text: (fund.instalmentPaise ~/ 100).toString(),
    );
    final sharesCtrl = TextEditingController(text: '${fund.totalShares}');
    final dueCtrl = TextEditingController(text: '${fund.dueDay}');

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          'Edit draft fund',
          style: MandliTheme.headingStyle(fontSize: 20),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Fund name'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: instCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Instalment (₹)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: sharesCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Duration / shares',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: dueCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Due day (1 to 28)',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final inst = int.tryParse(instCtrl.text.trim()) ?? 0;
              final shares = int.tryParse(sharesCtrl.text.trim()) ?? 0;
              final due = int.tryParse(dueCtrl.text.trim()) ?? 0;
              final ok = await widget.viewModel.updateDraftFund(
                name: nameCtrl.text,
                instalmentPaise: inst * 100,
                totalShares: shares,
                dueDay: due,
              );
              if (ok && dialogContext.mounted) {
                Navigator.of(dialogContext).pop();
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    instCtrl.dispose();
    sharesCtrl.dispose();
    dueCtrl.dispose();
  }

  Future<void> _confirmDeleteFund() async {
    final fundName = widget.viewModel.detail?.fund.name ?? 'this draft fund';
    final confirmed = await showTwoStepDeleteFundDialog(
      context,
      fundName: fundName,
      isDraft: true,
    );
    if (confirmed && mounted) {
      final deleted = await widget.viewModel.deleteDraftFund();
      if (deleted && mounted) {
        Navigator.of(context).pop(false);
      }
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
            final name = widget.viewModel.detail?.fund.name ?? 'Fund';
            return Text(name, style: MandliTheme.headingStyle(fontSize: 22));
          },
        ),
        actions: [
          ListenableBuilder(
            listenable: widget.viewModel,
            builder: (context, _) {
              final detail = widget.viewModel.detail;
              if (detail == null ||
                  !detail.isCurrentUserHost ||
                  detail.fund.isLocked) {
                return const SizedBox.shrink();
              }
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Edit fund',
                    icon: const Icon(
                      Icons.edit_outlined,
                      color: MandliColors.plum,
                    ),
                    onPressed: () => _showEditFundDialog(detail),
                  ),
                  IconButton(
                    tooltip: 'Delete draft',
                    icon: const Icon(
                      Icons.delete_outline,
                      color: MandliColors.red,
                    ),
                    onPressed: _confirmDeleteFund,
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
                if (vm.isLoading && vm.detail == null) {
                  return const FundLobbySkeleton();
                }
                final detail = vm.detail;
                if (detail == null) {
                  return MandliListStateView.error(
                    message: vm.errorMessage ?? 'Could not load fund.',
                    onRetry: vm.load,
                  );
                }

                final fund = detail.fund;
                final isHost = detail.isCurrentUserHost;
                final currentMem = detail.currentMember;

                return Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _FundStatusRow(fund: fund),
                                const SizedBox(height: 8),
                                Text(
                                  'Pot ${formatRupeesFromPaise(fund.potPaise)} · '
                                  '${formatRupeesFromPaise(fund.instalmentPaise)}/month · '
                                  'Due day ${fund.dueDay}',
                                  style: MandliTheme.bodyStyle(
                                    fontSize: 15,
                                    color: MandliColors.mutedText,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '${detail.filledShares} of ${fund.totalShares} shares filled',
                                  style: MandliTheme.headingStyle(
                                    fontSize: 18,
                                    color:
                                        detail.filledShares == fund.totalShares
                                        ? MandliColors.jade
                                        : MandliColors.plum,
                                    tabularFigures: true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (isHost && !fund.isLocked) ...[
                            const SizedBox(height: 16),
                            const Divider(),
                            _InviteSection(
                              inviteCode: vm.inviteCode,
                              isBusy: vm.isBusy,
                              onCopy: () {
                                final code = vm.inviteCode;
                                if (code == null) return;
                                Clipboard.setData(ClipboardData(text: code));
                                ScaffoldMessenger.of(context)
                                  ..hideCurrentSnackBar()
                                  ..showSnackBar(
                                    SnackBar(
                                      content: Text('Invite code $code copied'),
                                    ),
                                  );
                              },
                              onReset: vm.resetInviteCode,
                            ),
                          ],
                          if (vm.errorMessage != null) ...[
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.error_outline,
                                    size: 18,
                                    color: MandliColors.red,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      vm.errorMessage!,
                                      style: MandliTheme.bodyStyle(
                                        fontSize: 14,
                                        color: MandliColors.red,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          const Divider(),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Members',
                                    style: MandliTheme.headingStyle(
                                      fontSize: 18,
                                    ),
                                  ),
                                ),
                                if (isHost &&
                                    !fund.isLocked &&
                                    detail.remainingShares > 0)
                                  TextButton.icon(
                                    onPressed: () =>
                                        _showAddGuestDialog(detail),
                                    icon: const Icon(Icons.person_add_alt_1),
                                    label: const Text('Add guest'),
                                  ),
                              ],
                            ),
                          ),
                          if (detail.pendingMembers.isNotEmpty) ...[
                            for (final mem in detail.pendingMembers) ...[
                              _MemberRow(
                                member: mem,
                                showApprovalActions: isHost && !fund.isLocked,
                                onApprove: () => vm.approveMember(mem.id),
                                onReject: () => vm.rejectMember(mem.id),
                              ),
                              const Divider(),
                            ],
                          ],
                          for (final mem in detail.approvedMembers) ...[
                            _MemberRow(
                              member: mem,
                              onRemove:
                                  (isHost &&
                                      !fund.isLocked &&
                                      mem.role != FundRole.host)
                                  ? () => vm.removeMember(mem.id)
                                  : null,
                              onManageRole:
                                  (detail.currentMember?.role ==
                                          FundRole.host &&
                                      !mem.isGuest &&
                                      mem.role != FundRole.host)
                                  ? () => _showRoleSheet(mem)
                                  : null,
                            ),
                            const Divider(),
                          ],
                          if (currentMem?.status == MembershipStatus.pending)
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: MandliColors.marigold.withValues(
                                    alpha: 0.14,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  'Request sent! Waiting for the host to approve your seat.',
                                  style: MandliTheme.bodyStyle(
                                    fontSize: 14,
                                    color: MandliColors.ink,
                                  ),
                                ),
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Rules',
                                    style: MandliTheme.headingStyle(
                                      fontSize: 18,
                                    ),
                                  ),
                                ),
                                Icon(
                                  fund.isLocked
                                      ? Icons.lock_rounded
                                      : Icons.lock_open_rounded,
                                  size: 16,
                                  color: MandliColors.mutedText,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  fund.isLocked ? 'Locked' : 'Locks on start',
                                  style: MandliTheme.bodyStyle(
                                    fontSize: 13,
                                    color: MandliColors.mutedText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (final rule in MandliCoreRules.items)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 3,
                                    ),
                                    child: Text(
                                      '• ${rule.title}: ${rule.detail}',
                                      style: MandliTheme.bodyStyle(
                                        fontSize: 14,
                                        color: MandliColors.mutedText,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
                    if (!fund.isLocked)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                        child: isHost
                            ? MandliPillButton(
                                label: detail.canStart
                                    ? 'Start fund'
                                    : 'Fill ${detail.remainingShares} more shares to start',
                                backgroundColor: MandliColors.jade,
                                isLoading: vm.isBusy,
                                onPressed: detail.canStart
                                    ? () async {
                                        final ok = await vm.startFund();
                                        if (ok && context.mounted) {
                                          Navigator.of(context).pop(true);
                                        }
                                      }
                                    : null,
                              )
                            : (currentMem != null &&
                                  !currentMem.hasAcceptedRules)
                            ? MandliPillButton(
                                label: 'Agree to rules',
                                backgroundColor: MandliColors.plum,
                                isLoading: vm.isBusy,
                                onPressed: vm.acceptRules,
                              )
                            : const SizedBox.shrink(),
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

class _FundStatusRow extends StatelessWidget {
  const _FundStatusRow({required this.fund});

  final Fund fund;

  @override
  Widget build(BuildContext context) {
    final isLocked = fund.isLocked;
    final color = isLocked ? MandliColors.jade : MandliColors.amber;
    final icon = isLocked ? Icons.check_circle_rounded : Icons.schedule_rounded;
    final label = isLocked ? 'Active · Rules locked' : 'Draft · Filling shares';

    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
        Text(
          label,
          style: MandliTheme.bodyStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _InviteSection extends StatelessWidget {
  const _InviteSection({
    required this.inviteCode,
    required this.isBusy,
    required this.onCopy,
    required this.onReset,
  });

  final String? inviteCode;
  final bool isBusy;
  final VoidCallback onCopy;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Invite code',
                  style: MandliTheme.bodyStyle(
                    fontSize: 13,
                    color: MandliColors.mutedText,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  inviteCode ?? 'Tap Reset to generate',
                  style: MandliTheme.headingStyle(
                    fontSize: 20,
                    color: MandliColors.plum,
                  ),
                ),
              ],
            ),
          ),
          if (inviteCode != null)
            IconButton(
              tooltip: 'Copy code',
              onPressed: onCopy,
              icon: const Icon(Icons.copy_rounded, color: MandliColors.plum),
            ),
          TextButton(
            onPressed: isBusy ? null : onReset,
            child: const Text('Reset'),
          ),
        ],
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.member,
    this.showApprovalActions = false,
    this.onApprove,
    this.onReject,
    this.onManageRole,
    this.onRemove,
  });

  final FundMember member;
  final bool showApprovalActions;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;
  final VoidCallback? onManageRole;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final shareCount = member.effectiveShares;
    final sharesLabel = shareCount == 1 ? '1 share' : '$shareCount shares';
    final roleLabel = switch (member.role) {
      FundRole.host => 'Host',
      FundRole.coHost => 'Co-host',
      FundRole.guest => 'Guest',
      FundRole.member => 'Member',
    };

    final (
      IconData icon,
      Color color,
      String statusText,
    ) = switch (member.status) {
      MembershipStatus.pending => (
        Icons.hourglass_top_rounded,
        MandliColors.amber,
        'Waiting approval',
      ),
      MembershipStatus.rejected => (
        Icons.cancel_outlined,
        MandliColors.red,
        'Rejected',
      ),
      MembershipStatus.approved =>
        member.isGuest
            ? (Icons.person_outline_rounded, MandliColors.plum, 'Guest seat')
            : member.hasAcceptedRules
            ? (Icons.check_circle_rounded, MandliColors.jade, 'Rules accepted')
            : (
                Icons.info_outline_rounded,
                MandliColors.amber,
                'Needs rule accept',
              ),
    };

    return InkWell(
      onTap: onManageRole,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${member.displayName} · $sharesLabel',
                    style: MandliTheme.bodyStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '$roleLabel · $statusText',
                    style: MandliTheme.bodyStyle(fontSize: 14, color: color),
                  ),
                ],
              ),
            ),
            if (onRemove != null)
              IconButton(
                tooltip: 'Remove',
                icon: const Icon(
                  Icons.person_remove_outlined,
                  size: 20,
                  color: MandliColors.red,
                ),
                onPressed: onRemove,
              ),
            if (onManageRole != null)
              const Icon(
                Icons.chevron_right_rounded,
                color: MandliColors.mutedText,
              ),
            if (showApprovalActions) ...[
              const SizedBox(width: 8),
              Wrap(
                spacing: 4,
                children: [
                  TextButton(onPressed: onReject, child: const Text('Reject')),
                  FilledButton(
                    onPressed: onApprove,
                    child: const Text('Approve'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
