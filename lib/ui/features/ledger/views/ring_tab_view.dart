import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:mandli/domain/models/ledger.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/utils/currency_format.dart';
import 'package:mandli/ui/core/widgets/mandli_pill_button.dart';
import 'package:mandli/ui/core/widgets/mandli_ring.dart';
import 'package:mandli/ui/features/ledger/view_models/fund_ledger_view_model.dart';
import 'package:mandli/ui/features/ledger/views/upi_pay_bridge_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// Page 6 Ring screen: answers in one glance how much is in, what I owe, and when.
class RingTabView extends StatelessWidget {
  const RingTabView({super.key, required this.viewModel});

  final FundLedgerViewModel viewModel;

  static const _months = [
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

  String _formatDate(DateTime dt) => '${dt.day} ${_months[dt.month - 1]}';

  void _openClaimSheet(BuildContext context, SharePayment targetPayment) {
    final refController = TextEditingController();
    Uint8List? proofBytes;
    String? proofName;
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
                    'Upload payment proof',
                    style: MandliTheme.headingStyle(fontSize: 20),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Pay into your group account, attach your payment screenshot, and submit for host approval.',
                    style: MandliTheme.bodyStyle(
                      fontSize: 14,
                      color: MandliColors.mutedText,
                    ),
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await ImagePicker().pickImage(
                        source: ImageSource.gallery,
                        imageQuality: 75,
                      );
                      if (picked != null) {
                        final bytes = await picked.readAsBytes();
                        setSheetState(() {
                          proofBytes = bytes;
                          proofName = picked.name;
                          localError = null;
                        });
                      }
                    },
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: Text(
                      proofBytes != null
                          ? 'Screenshot attached ($proofName)'
                          : 'Attach payment screenshot',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: refController,
                    decoration: const InputDecoration(
                      labelText: 'Reference / note (optional if screenshot)',
                      hintText: 'e.g. 412398764821',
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
                    listenable: viewModel,
                    builder: (context, _) {
                      return MandliPillButton(
                        label: 'Submit payment proof',
                        backgroundColor: MandliColors.plum,
                        isLoading: viewModel.isBusy,
                        onPressed: () async {
                          final ref = refController.text.trim();
                          if (ref.isEmpty && proofBytes == null) {
                            setSheetState(
                              () => localError =
                                  'Attach a screenshot or enter a reference.',
                            );
                            return;
                          }
                          final ext =
                              proofName != null && proofName!.contains('.')
                              ? proofName!.split('.').last
                              : 'jpg';
                          final ok = await viewModel.claimPayment(
                            cycleId: targetPayment.cycleId,
                            shareId: targetPayment.shareId,
                            reference: ref,
                            proofBytes: proofBytes,
                            proofExt: ext,
                          );
                          if (ok && sheetContext.mounted) {
                            Navigator.of(sheetContext).pop();
                          } else if (viewModel.errorMessage != null) {
                            setSheetState(
                              () => localError = viewModel.errorMessage,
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
    final snapshot = viewModel.snapshot!;
    final fund = snapshot.detail.fund;
    final cycle = snapshot.activeCycle;
    final myPayments = snapshot.myPayments;

    SharePayment? claimable;
    for (final p in myPayments) {
      if (p.status == PaymentStatus.due || p.status == PaymentStatus.reversed) {
        claimable = p;
        break;
      }
    }

    final (IconData statusIcon, Color statusColor, String statusText) =
        _myStatusSummary(myPayments, cycle?.dueDate);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: Column(
        children: [
          const SizedBox(height: 12),
          MandliRing(
            size: 210,
            strokeWidth: 20,
            totalSegments: fund.totalShares,
            paidSegments: snapshot.confirmedCount,
            dueSegments: snapshot.claimedCount,
            centerChild: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  formatRupeesFromPaise(snapshot.collectedPaise),
                  style: MandliTheme.headingStyle(
                    fontSize: 28,
                    tabularFigures: true,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'of ${formatRupeesFromPaise(fund.monthlyCollectionPaise)} in',
                  style: MandliTheme.bodyStyle(
                    fontSize: 14,
                    color: MandliColors.mutedText,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          if (cycle != null)
            Text(
              'Cycle ${cycle.number} · due ${_formatDate(cycle.dueDate)}',
              style: MandliTheme.headingStyle(fontSize: 18),
            ),
          const SizedBox(height: 16),
          const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              children: [
                Icon(statusIcon, size: 22, color: statusColor),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        myPayments.length > 1
                            ? 'Your ${myPayments.length} shares'
                            : 'Your share',
                        style: MandliTheme.bodyStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        statusText,
                        style: MandliTheme.bodyStyle(
                          fontSize: 14,
                          color: statusColor,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  formatRupeesFromPaise(
                    fund.instalmentPaise *
                        (myPayments.isEmpty ? 1 : myPayments.length),
                  ),
                  style: MandliTheme.headingStyle(
                    fontSize: 17,
                    tabularFigures: true,
                  ),
                ),
              ],
            ),
          ),
          const Divider(),
          const SizedBox(height: 16),
          if (claimable != null) ...[
            MandliPillButton(
              label: fund.hasUpiBridge ? 'Pay / I have paid' : 'I have paid',
              backgroundColor: MandliColors.plum,
              isLoading: viewModel.isBusy,
              onPressed: () {
                if (fund.hasUpiBridge && cycle != null) {
                  showUpiPayBridgeSheet(
                    context: context,
                    vm: viewModel,
                    snapshot: snapshot,
                    payment: claimable!,
                    myDueCount: myPayments
                        .where(
                          (p) =>
                              p.status == PaymentStatus.due ||
                              p.status == PaymentStatus.reversed,
                        )
                        .length,
                    dueDate: cycle.dueDate,
                  );
                } else {
                  _openClaimSheet(context, claimable!);
                }
              },
            ),
            const SizedBox(height: 20),
          ],
          if (snapshot.detail.isCurrentUserHost) ...[
            Material(
              color: MandliColors.surface,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => showHostUpiSetupSheet(
                  context: context,
                  vm: viewModel,
                  fund: fund,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: fund.hasUpiBridge
                          ? MandliColors.jade.withValues(alpha: 0.45)
                          : MandliColors.divider,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.qr_code_2_rounded,
                        size: 20,
                        color: fund.hasUpiBridge
                            ? MandliColors.jade
                            : MandliColors.plum,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          fund.hasUpiBridge
                              ? 'UPI Pay Bridge active · ${fund.hostUpiId}'
                              : 'Set up UPI Pay Bridge (optional)',
                          style: MandliTheme.bodyStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: fund.hasUpiBridge
                                ? MandliColors.jade
                                : MandliColors.ink,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: MandliColors.mutedText,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (snapshot.payments.isNotEmpty) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Members this cycle',
                style: MandliTheme.headingStyle(fontSize: 17),
              ),
            ),
            const SizedBox(height: 8),
            const Divider(),
            for (final p in snapshot.payments) ...[
              _RingMemberStatusRow(
                payment: p,
                dueDate: cycle?.dueDate ?? DateTime.now(),
              ),
              const Divider(),
            ],
          ],
        ],
      ),
    );
  }

  (IconData, Color, String) _myStatusSummary(
    List<SharePayment> myPayments,
    DateTime? dueDate,
  ) {
    if (myPayments.isEmpty) {
      return (Icons.info_outline, MandliColors.mutedText, 'No share assigned');
    }
    if (myPayments.every((p) => p.status.isPaidOrCovered)) {
      return (Icons.check_circle_rounded, MandliColors.jade, 'Paid');
    }
    if (myPayments.any((p) => p.status == PaymentStatus.claimed)) {
      return (
        Icons.more_horiz_rounded,
        MandliColors.amber,
        'Awaiting host check',
      );
    }
    if (dueDate != null) {
      final csp = CycleSharePayment(
        payment: myPayments.first,
        dueDate: dueDate,
      );
      final diff = csp.daysRelativeToDue();
      if (diff > 0) {
        return (
          Icons.error_rounded,
          MandliColors.red,
          'Late by $diff ${diff == 1 ? 'day' : 'days'}',
        );
      }
      if (diff == 0) {
        return (Icons.schedule_rounded, MandliColors.amber, 'Due today');
      }
      return (
        Icons.schedule_rounded,
        MandliColors.amber,
        'Due in ${-diff} ${-diff == 1 ? 'day' : 'days'}',
      );
    }
    return (Icons.schedule_rounded, MandliColors.amber, 'Due');
  }
}

class _RingMemberStatusRow extends StatelessWidget {
  const _RingMemberStatusRow({required this.payment, required this.dueDate});

  final SharePayment payment;
  final DateTime dueDate;

  @override
  Widget build(BuildContext context) {
    final csp = CycleSharePayment(payment: payment, dueDate: dueDate);
    final (
      IconData icon,
      Color color,
      String label,
    ) = payment.status.isPaidOrCovered
        ? (Icons.check_circle_rounded, MandliColors.jade, 'Paid')
        : payment.status == PaymentStatus.claimed
        ? (Icons.more_horiz_rounded, MandliColors.amber, 'Check payment')
        : csp.isLate()
        ? (
            Icons.error_rounded,
            MandliColors.red,
            'Late ${csp.daysRelativeToDue()}d',
          )
        : (Icons.schedule_rounded, MandliColors.amber, 'Due');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              payment.memberName,
              style: MandliTheme.bodyStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              label,
              style: MandliTheme.bodyStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
