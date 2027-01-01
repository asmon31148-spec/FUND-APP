import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mandli/domain/models/fund.dart';
import 'package:mandli/domain/models/ledger.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/utils/currency_format.dart';
import 'package:mandli/ui/core/widgets/mandli_pill_button.dart';
import 'package:mandli/ui/features/ledger/view_models/fund_ledger_view_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Optional UPI Pay Bridge: Member Pay sheet + Host UPI setup sheet.
/// Orbit never moves or holds money; it only opens the member's UPI app and
/// records the two-step claim -> host confirmation flow.
Future<void> showUpiPayBridgeSheet({
  required BuildContext context,
  required FundLedgerViewModel vm,
  required FundLedgerSnapshot snapshot,
  required SharePayment payment,
  required int myDueCount,
  required DateTime dueDate,
}) async {
  final fund = snapshot.detail.fund;
  final cycle = snapshot.activeCycle!;
  final upiId = fund.hostUpiId ?? '';
  final payeeName = fund.hostPayeeName ?? 'Host';
  final shareCount = myDueCount < 1 ? 1 : myDueCount;
  final totalPaise = fund.instalmentPaise * shareCount;

  final refController = TextEditingController();
  final picker = ImagePicker();
  Uint8List? proofBytes;
  String? proofName;
  String? localError;
  String? linkWarning;
  var sourceUsed = 'member';

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: MandliColors.cream,
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final statusInfo = _statusLine(payment.status, dueDate);

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                18,
                16,
                20 + MediaQuery.viewInsetsOf(sheetContext).bottom,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${fund.name} · Cycle ${cycle.number}',
                      style: MandliTheme.headingStyle(fontSize: 18),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Due ${_formatDate(dueDate)}',
                      style: MandliTheme.bodyStyle(
                        fontSize: 13,
                        color: MandliColors.mutedText,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          formatRupeesFromPaise(totalPaise),
                          style: MandliTheme.headingStyle(
                            fontSize: 32,
                            color: MandliColors.ink,
                            tabularFigures: true,
                          ),
                        ),
                        if (shareCount > 1) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: MandliColors.plum.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '$shareCount shares',
                              style: MandliTheme.bodyStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: MandliColors.plum,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: MandliColors.marigold.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.verified_user_outlined,
                            size: 18,
                            color: MandliColors.amber,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Pay only the person named here. Check the name in your UPI app before you confirm.',
                              style: MandliTheme.bodyStyle(
                                fontSize: 12.5,
                                color: MandliColors.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: MandliColors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: MandliColors.divider),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  payeeName,
                                  style: MandliTheme.bodyStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  upiId,
                                  style: MandliTheme.bodyStyle(
                                    fontSize: 13.5,
                                    color: MandliColors.mutedText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Copy UPI ID',
                            icon: const Icon(
                              Icons.copy_rounded,
                              size: 20,
                              color: MandliColors.plum,
                            ),
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: upiId));
                              ScaffoldMessenger.of(sheetContext).showSnackBar(
                                const SnackBar(
                                  content: Text('UPI ID copied'),
                                  duration: Duration(seconds: 1),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    MandliPillButton(
                      label: 'Pay with UPI app',
                      icon: Icons.account_balance_wallet_outlined,
                      backgroundColor: MandliColors.jade,
                      onPressed: () async {
                        final uri = UpiPayBridgeHelper.buildUpiUri(
                          upiId: upiId,
                          payeeName: payeeName,
                          amountPaise: totalPaise,
                          note: '${fund.name} Cycle ${cycle.number}',
                        );
                        try {
                          final launched = await launchUrl(
                            uri,
                            mode: LaunchMode.externalApplication,
                          );
                          if (!sheetContext.mounted) return;
                          if (launched) {
                            setSheetState(() {
                              sourceUsed = 'upi_link';
                              linkWarning = null;
                            });
                          } else {
                            setSheetState(() {
                              linkWarning = 'Could not open a UPI app. Copy the UPI ID or scan the QR code.';
                            });
                          }
                        } catch (_) {
                          if (!sheetContext.mounted) return;
                          setSheetState(() {
                            linkWarning = 'Could not open a UPI app. Copy the UPI ID or scan the QR code.';
                          });
                        }
                      },
                    ),
                    if (fund.hostQrPath != null) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            setSheetState(() => sourceUsed = 'qr');
                            await _showFullScreenQr(
                              sheetContext,
                              vm,
                              fund.hostQrPath!,
                              payeeName,
                              upiId,
                            );
                          },
                          icon: const Icon(Icons.qr_code_2_rounded),
                          label: const Text('Show QR code'),
                        ),
                      ),
                    ],
                    if (linkWarning != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        linkWarning!,
                        style: MandliTheme.bodyStyle(
                          fontSize: 13,
                          color: MandliColors.amber,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    const Divider(),
                    const SizedBox(height: 10),
                    Text(
                      'I have paid',
                      style: MandliTheme.headingStyle(fontSize: 16),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: refController,
                      keyboardType: TextInputType.text,
                      decoration: const InputDecoration(
                        labelText: '12-digit UPI reference number',
                        hintText: 'e.g. 402918374612',
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await picker.pickImage(
                          source: ImageSource.gallery,
                          maxWidth: 1280,
                          imageQuality: 80,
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
                      icon: Icon(
                        proofBytes == null
                            ? Icons.add_photo_alternate_outlined
                            : Icons.check_circle_rounded,
                        color: proofBytes == null
                            ? MandliColors.plum
                            : MandliColors.jade,
                      ),
                      label: Text(
                        proofBytes == null
                            ? 'Optional screenshot (hide account & balance)'
                            : 'Attached: ${proofName ?? 'screenshot'}',
                      ),
                    ),
                    if (localError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        localError!,
                        style: MandliTheme.bodyStyle(
                          fontSize: 13,
                          color: MandliColors.red,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    ListenableBuilder(
                      listenable: vm,
                      builder: (context, _) {
                        return MandliPillButton(
                          label: 'I have paid',
                          backgroundColor: MandliColors.plum,
                          isLoading: vm.isBusy,
                          onPressed: () async {
                            final ref = refController.text.trim();
                            if (ref.isEmpty && proofBytes == null) {
                              setSheetState(
                                () => localError = 'Enter the 12-digit UPI reference or attach a screenshot.',
                              );
                              return;
                            }
                            final ok = await vm.claimPayment(
                              cycleId: payment.cycleId,
                              shareId: payment.shareId,
                              reference: ref,
                              proofBytes: proofBytes,
                              source: sourceUsed,
                            );
                            if (ok && sheetContext.mounted) {
                              Navigator.of(sheetContext).pop();
                            } else if (vm.errorMessage != null) {
                              setSheetState(() => localError = vm.errorMessage);
                            }
                          },
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(statusInfo.$1, size: 16, color: statusInfo.$3),
                        const SizedBox(width: 6),
                        Text(
                          statusInfo.$2,
                          style: MandliTheme.bodyStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: statusInfo.$3,
                          ),
                        ),
                      ],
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

  refController.dispose();
}

Future<void> showHostUpiSetupSheet({
  required BuildContext context,
  required FundLedgerViewModel vm,
  required Fund fund,
}) async {
  final upiCtrl = TextEditingController(text: fund.hostUpiId ?? '');
  final nameCtrl = TextEditingController(text: fund.hostPayeeName ?? '');
  final picker = ImagePicker();
  Uint8List? qrBytes;
  String? qrName;
  bool clearQr = false;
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
                      'UPI Pay Bridge (Optional)',
                      style: MandliTheme.headingStyle(fontSize: 20),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Add your UPI ID so members can open their UPI app prefilled. Every change is logged and sent to members.',
                      style: MandliTheme.bodyStyle(
                        fontSize: 13,
                        color: MandliColors.mutedText,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: upiCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Host UPI ID',
                        hintText: 'e.g. yourname@oksbi',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Payee display name',
                        hintText: 'e.g. Asmon Khan',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await picker.pickImage(
                              source: ImageSource.gallery,
                              maxWidth: 1280,
                              imageQuality: 85,
                            );
                            if (picked != null) {
                              final bytes = await picked.readAsBytes();
                              setSheetState(() {
                                qrBytes = bytes;
                                qrName = picked.name;
                                clearQr = false;
                                error = null;
                              });
                            }
                          },
                          icon: const Icon(Icons.qr_code_rounded),
                          label: Text(
                            qrBytes != null
                                ? 'QR: ${qrName ?? 'selected'}'
                                : (fund.hostQrPath != null && !clearQr)
                                ? 'Replace QR image'
                                : 'Upload QR image (optional)',
                          ),
                        ),
                        if (fund.hostQrPath != null && !clearQr)
                          TextButton(
                            onPressed: () =>
                                setSheetState(() => clearQr = true),
                            child: const Text('Remove QR'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () async {
                        final upi = upiCtrl.text.trim();
                        final pn = nameCtrl.text.trim();
                        if (!UpiPayBridgeHelper.isValidUpiId(upi) ||
                            pn.isEmpty) {
                          setSheetState(
                            () => error = 'Enter a valid UPI ID and payee name before testing.',
                          );
                          return;
                        }
                        final uri = UpiPayBridgeHelper.buildUpiUri(
                          upiId: upi,
                          payeeName: pn,
                          amountPaise: 100,
                          note: '${fund.name} test',
                        );
                        await launchUrl(
                          uri,
                          mode: LaunchMode.externalApplication,
                        );
                      },
                      icon: const Icon(Icons.science_outlined, size: 18),
                      label: const Text('Send ₹1 test payment'),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        error!,
                        style: MandliTheme.bodyStyle(
                          fontSize: 13,
                          color: MandliColors.red,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    ListenableBuilder(
                      listenable: vm,
                      builder: (context, _) {
                        return Column(
                          children: [
                            MandliPillButton(
                              label: 'Save UPI details',
                              backgroundColor: MandliColors.plum,
                              isLoading: vm.isBusy,
                              onPressed: () async {
                                final upi = upiCtrl.text.trim();
                                final pn = nameCtrl.text.trim();
                                if (upi.isNotEmpty &&
                                    !UpiPayBridgeHelper.isValidUpiId(upi)) {
                                  setSheetState(
                                    () => error = 'Enter a valid UPI ID (e.g. name@bank).',
                                  );
                                  return;
                                }
                                if (upi.isNotEmpty && pn.isEmpty) {
                                  setSheetState(
                                    () => error =
                                        'Payee display name is required.',
                                  );
                                  return;
                                }
                                final ok = await vm.updateHostUpiDetails(
                                  upiId: upi.isEmpty ? null : upi,
                                  payeeName: pn.isEmpty ? null : pn,
                                  qrBytes: qrBytes,
                                  clearQr: clearQr,
                                );
                                if (!sheetCtx.mounted) return;
                                if (ok) {
                                  Navigator.of(sheetCtx).pop();
                                } else {
                                  setSheetState(
                                    () => error =
                                        vm.errorMessage ?? 'Could not save.',
                                  );
                                }
                              },
                            ),
                            if (fund.hasUpiBridge) ...[
                              const SizedBox(height: 8),
                              TextButton(
                                onPressed: vm.isBusy
                                    ? null
                                    : () async {
                                        final ok = await vm
                                            .updateHostUpiDetails(
                                              upiId: null,
                                              payeeName: null,
                                              clearQr: true,
                                            );
                                        if (ok && sheetCtx.mounted) {
                                          Navigator.of(sheetCtx).pop();
                                        }
                                      },
                                child: const Text(
                                  'Disable UPI Pay Bridge for this fund',
                                ),
                              ),
                            ],
                          ],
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

  upiCtrl.dispose();
  nameCtrl.dispose();
}

Future<void> _showFullScreenQr(
  BuildContext context,
  FundLedgerViewModel vm,
  String qrPath,
  String payeeName,
  String upiId,
) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => Dialog.fullscreen(
      backgroundColor: MandliColors.ink,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Align(
                alignment: Alignment.topRight,
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ),
              Text(
                payeeName,
                style: MandliTheme.headingStyle(
                  fontSize: 22,
                  color: Colors.white,
                ),
              ),
              Text(
                upiId,
                style: MandliTheme.bodyStyle(
                  fontSize: 15,
                  color: Colors.white70,
                ),
              ),
              const SizedBox(height: 24),
              Expanded(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: FutureBuilder<String?>(
                      future: vm.getHostQrSignedUrl(qrPath),
                      builder: (context, snap) {
                        if (snap.connectionState == ConnectionState.waiting) {
                          return const CircularProgressIndicator();
                        }
                        final url = snap.data;
                        if (url == null) {
                          return Text(
                            'QR image unavailable. Use UPI ID: $upiId',
                            textAlign: TextAlign.center,
                          );
                        }
                        return Image.network(url, fit: BoxFit.contain);
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

(IconData, String, Color) _statusLine(PaymentStatus status, DateTime dueDate) {
  final isLate =
      status == PaymentStatus.due &&
      DateTime.now().isAfter(dueDate.add(const Duration(days: 1)));
  if (status.isPaidOrCovered) {
    return (Icons.check_circle_rounded, 'Status: Confirmed', MandliColors.jade);
  }
  if (status == PaymentStatus.claimed) {
    return (
      Icons.schedule_rounded,
      'Status: Awaiting host check',
      MandliColors.amber,
    );
  }
  if (isLate) {
    return (Icons.error_rounded, 'Status: Late', MandliColors.red);
  }
  return (Icons.radio_button_unchecked, 'Status: Due', MandliColors.mutedText);
}

String _formatDate(DateTime date) {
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
