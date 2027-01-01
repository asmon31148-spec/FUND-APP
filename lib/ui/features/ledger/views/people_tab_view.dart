import 'package:mandli/domain/models/fund.dart';
import 'package:mandli/domain/models/ledger.dart';
import 'package:mandli/domain/models/protection.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/utils/currency_format.dart';
import 'package:mandli/ui/core/widgets/mandli_pill_button.dart';
import 'package:mandli/ui/core/widgets/mandli_state_view.dart';
import 'package:mandli/ui/features/ledger/view_models/fund_ledger_view_model.dart';
import 'package:material_ui/material_ui.dart';

/// Page 6 People screen: Late first, then awaiting, then paid.
/// Host taps a row to confirm, reject (with reason), or reverse (with reason).
class PeopleTabView extends StatelessWidget {
  const PeopleTabView({super.key, required this.viewModel});

  final FundLedgerViewModel viewModel;

  void _openHostActionSheet(BuildContext context, SharePayment payment) {
    final reasonController = TextEditingController();
    String? localError;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: MandliColors.cream,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final isPrimaryHost =
                viewModel.snapshot?.detail.currentMember?.role == FundRole.host;
            FundMember? targetMember;
            for (final m
                in viewModel.snapshot?.detail.members ?? const <FundMember>[]) {
              if (m.id == payment.membershipId) {
                targetMember = m;
                break;
              }
            }
            final canManageRole =
                isPrimaryHost &&
                viewModel.fundRepository != null &&
                targetMember != null &&
                !targetMember.isGuest &&
                targetMember.role != FundRole.host;
            final isCollecting =
                viewModel.snapshot?.activeCycle?.status ==
                CycleStatus.collecting;
            final canConfirm =
                payment.status == PaymentStatus.claimed ||
                (payment.isGuest && payment.status == PaymentStatus.due);
            final canReject = payment.status == PaymentStatus.claimed;
            final canReverse = isCollecting && payment.status.isPaidOrCovered;
            final canCover = payment.status == PaymentStatus.due;
            final hasHeldDeposit = viewModel.deposits.any(
              (d) =>
                  d.shareId == payment.shareId && d.state == DepositState.held,
            );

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
                    payment.memberName,
                    style: MandliTheme.headingStyle(fontSize: 20),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Amount: ${formatRupeesFromPaise(viewModel.snapshot?.detail.fund.instalmentPaise ?? 0)} · '
                    'Status: ${payment.status.name}',
                    style: MandliTheme.bodyStyle(
                      fontSize: 14,
                      color: MandliColors.mutedText,
                    ),
                  ),
                  if (payment.confirmedAt != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Approved: ${payment.confirmedAt!.toLocal().toString().substring(0, 16)}',
                      style: MandliTheme.bodyStyle(
                        fontSize: 13,
                        color: MandliColors.jade,
                      ),
                    ),
                  ],
                  if (payment.reference != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Reference: ${payment.reference}',
                      style: MandliTheme.bodyStyle(
                        fontSize: 14,
                        color: MandliColors.mutedText,
                      ),
                    ),
                  ],
                  if (!isCollecting && payment.status.isPaidOrCovered) ...[
                    const SizedBox(height: 8),
                    Text(
                      'This cycle is already drawn, so confirmed payments are locked.',
                      style: MandliTheme.bodyStyle(
                        fontSize: 13,
                        color: MandliColors.mutedText,
                      ),
                    ),
                  ],
                  if (payment.proofPath != null) ...[
                    const SizedBox(height: 10),
                    FutureBuilder<String?>(
                      future: viewModel.getProofSignedUrl(payment.proofPath!),
                      builder: (context, snapshot) {
                        final url = snapshot.data;
                        if (url == null) {
                          return const SizedBox(
                            height: 40,
                            child: Center(
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          );
                        }
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.network(
                            url,
                            height: 180,
                            width: double.infinity,
                            fit: BoxFit.cover,
                          ),
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (canConfirm) ...[
                    MandliPillButton(
                      label: 'Approve payment',
                      backgroundColor: MandliColors.jade,
                      isLoading: viewModel.isBusy,
                      onPressed: () async {
                        final ok = await viewModel.confirmPayment(payment.id);
                        if (ok && sheetContext.mounted) {
                          Navigator.of(sheetContext).pop();
                        } else if (viewModel.errorMessage != null) {
                          setSheetState(
                            () => localError = viewModel.errorMessage,
                          );
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (canReject || canReverse) ...[
                    TextField(
                      controller: reasonController,
                      decoration: InputDecoration(
                        labelText: canReject
                            ? 'Rejection reason'
                            : 'Reversal reason',
                        hintText: canReject
                            ? 'e.g. Not received yet'
                            : 'e.g. Wrong member',
                      ),
                    ),
                    const SizedBox(height: 12),
                    MandliPillButton(
                      label: canReject ? 'Reject payment' : 'Reverse entry',
                      backgroundColor: MandliColors.red,
                      isLoading: viewModel.isBusy,
                      onPressed: () async {
                        final reason = reasonController.text.trim();
                        if (reason.isEmpty) {
                          setSheetState(
                            () => localError = 'Please enter a reason.',
                          );
                          return;
                        }
                        final ok = canReject
                            ? await viewModel.rejectPayment(payment.id, reason)
                            : await viewModel.reversePayment(
                                payment.id,
                                reason,
                              );
                        if (ok && sheetContext.mounted) {
                          Navigator.of(sheetContext).pop();
                        } else if (viewModel.errorMessage != null) {
                          setSheetState(
                            () => localError = viewModel.errorMessage,
                          );
                        }
                      },
                    ),
                  ],
                  if (canCover) ...[
                    if (hasHeldDeposit) ...[
                      MandliPillButton(
                        label: 'Cover with deposit',
                        backgroundColor: MandliColors.amber,
                        isLoading: viewModel.isBusy,
                        onPressed: () async {
                          final ok = await viewModel.coverWithDeposit(
                            payment.id,
                          );
                          if (ok && sheetContext.mounted) {
                            Navigator.of(sheetContext).pop();
                          } else if (viewModel.errorMessage != null) {
                            setSheetState(
                              () => localError = viewModel.errorMessage,
                            );
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                    ],
                    MandliPillButton(
                      label: 'Cover by guarantor',
                      backgroundColor: MandliColors.ink,
                      isLoading: viewModel.isBusy,
                      onPressed: () async {
                        final ok = await viewModel.coverWithGuarantor(
                          payment.id,
                        );
                        if (ok && sheetContext.mounted) {
                          Navigator.of(sheetContext).pop();
                        } else if (viewModel.errorMessage != null) {
                          setSheetState(
                            () => localError = viewModel.errorMessage,
                          );
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (canManageRole) ...[
                    const Divider(),
                    const SizedBox(height: 10),
                    MandliPillButton(
                      label: targetMember.role == FundRole.coHost
                          ? 'Remove co-host'
                          : 'Name as co-host',
                      backgroundColor: MandliColors.plum,
                      isLoading: viewModel.isBusy,
                      onPressed: () async {
                        final ok = await viewModel.setCoHost(
                          targetMember!.id,
                          targetMember.role != FundRole.coHost,
                        );
                        if (ok && sheetContext.mounted) {
                          Navigator.of(sheetContext).pop();
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    MandliPillButton(
                      label: 'Transfer host',
                      backgroundColor: MandliColors.ink,
                      isLoading: viewModel.isBusy,
                      onPressed: () async {
                        final ok = await viewModel.transferHost(
                          targetMember!.id,
                        );
                        if (ok && sheetContext.mounted) {
                          Navigator.of(sheetContext).pop();
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (localError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      localError!,
                      style: MandliTheme.bodyStyle(
                        fontSize: 14,
                        color: MandliColors.red,
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    ).whenComplete(reasonController.dispose);
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = viewModel.snapshot!;
    final isHost = snapshot.detail.isCurrentUserHost;
    final dueDate = snapshot.activeCycle?.dueDate ?? DateTime.now();

    final sorted =
        snapshot.payments
            .map((p) => CycleSharePayment(payment: p, dueDate: dueDate))
            .toList()
          ..sort((a, b) {
            final cmp = a.sortPriority().compareTo(b.sortPriority());
            if (cmp != 0) return cmp;
            return a.payment.memberName.compareTo(b.payment.memberName);
          });

    if (sorted.isEmpty) {
      return const MandliListStateView.empty(
        icon: Icons.group_outlined,
        title: 'No shares yet',
        message: 'Approved shares will appear here once the fund starts.',
      );
    }

    return ListView.separated(
      itemCount: sorted.length,
      separatorBuilder: (_, _) => const Divider(),
      itemBuilder: (context, index) {
        final item = sorted[index];
        final p = item.payment;
        final (IconData icon, Color color, String label) = _rowStatus(item);

        final canTap =
            isHost ||
            p.proofPath != null ||
            p.reference != null ||
            p.confirmedAt != null;

        return InkWell(
          onTap: canTap ? () => _openHostActionSheet(context, p) : null,
          child: Padding(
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
                        p.memberName,
                        style: MandliTheme.bodyStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        label,
                        style: MandliTheme.bodyStyle(
                          fontSize: 14,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                ),
                if (canTap)
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: MandliColors.mutedText,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  (IconData, Color, String) _rowStatus(CycleSharePayment item) {
    final p = item.payment;
    if (p.status == PaymentStatus.coveredDeposit) {
      return (Icons.shield_rounded, MandliColors.jade, 'Covered by deposit');
    }
    if (p.status == PaymentStatus.coveredGuarantor) {
      return (
        Icons.verified_user_rounded,
        MandliColors.jade,
        'Covered by guarantor',
      );
    }
    if (p.status.isPaidOrCovered) {
      final suffix = p.source == 'self_confirmed' ? ' · self-confirmed' : '';
      return (Icons.check_circle_rounded, MandliColors.jade, 'Paid$suffix');
    }
    if (p.status == PaymentStatus.claimed) {
      return (
        Icons.more_horiz_rounded,
        MandliColors.amber,
        'Submitted · waiting host approval',
      );
    }
    final diff = item.daysRelativeToDue();
    if (diff > 0) {
      return (
        Icons.error_rounded,
        MandliColors.red,
        'Late $diff ${diff == 1 ? 'day' : 'days'}',
      );
    }
    if (diff == 0) {
      return (Icons.more_horiz_rounded, MandliColors.amber, 'Due today');
    }
    return (
      Icons.more_horiz_rounded,
      MandliColors.amber,
      'Due in ${-diff} ${-diff == 1 ? 'day' : 'days'}',
    );
  }
}
