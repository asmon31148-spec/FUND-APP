import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mandli/data/repositories/auth_repository.dart';
import 'package:mandli/data/repositories/fund_repository.dart';
import 'package:mandli/data/repositories/ledger_repository.dart';
import 'package:mandli/data/repositories/protection_repository.dart';
import 'package:mandli/domain/models/ledger.dart';
import 'package:mandli/main.dart';
import 'package:mandli/ui/features/ledger/view_models/fund_ledger_view_model.dart';
import 'package:mandli/ui/features/ledger/views/fund_shell_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _OfflineLedgerRepository implements LedgerRepository {
  _OfflineLedgerRepository(this._inner);

  final LocalPreviewLedgerRepository _inner;

  @override
  Future<FundLedgerSnapshot> getFundLedger(String fundId, {String? cycleId}) =>
      _inner.getFundLedger(fundId, cycleId: cycleId);

  @override
  Stream<FundLedgerSnapshot> watchFundLedger(String fundId) =>
      _inner.watchFundLedger(fundId);

  @override
  Future<void> claimPayment({
    required String fundId,
    required String cycleId,
    required String shareId,
    required String reference,
    Uint8List? proofBytes,
    String? proofExt,
    String source = 'member',
  }) async {
    throw StateError('Offline: could not reach server.');
  }

  @override
  Future<String?> getProofSignedUrl(String proofPath) async => null;

  @override
  Future<void> confirmPayment({
    required String fundId,
    required String paymentId,
  }) => throw StateError('Offline');

  @override
  Future<void> rejectPayment({
    required String fundId,
    required String paymentId,
    required String reason,
  }) => throw StateError('Offline');

  @override
  Future<void> reversePayment({
    required String fundId,
    required String paymentId,
    required String reason,
  }) => throw StateError('Offline');

  @override
  Future<String> runDraw({required String fundId, required String cycleId}) =>
      throw StateError('Offline');

  @override
  Future<String> redrawCycle({
    required String fundId,
    required String cycleId,
    String reason = 'Winner declined',
  }) => throw StateError('Offline');

  @override
  Future<void> acceptGuarantor({
    required String fundId,
    required String cycleId,
  }) => throw StateError('Offline');

  @override
  Future<void> recordPayout({
    required String fundId,
    required String cycleId,
    required String reference,
  }) => throw StateError('Offline');

  @override
  Future<void> acknowledgePayout({
    required String fundId,
    required String cycleId,
  }) => throw StateError('Offline');

  @override
  Future<String> requestActiveFundEdit({
    required String fundId,
    required String name,
    required int instalmentPaise,
    required int dueDay,
    required int totalDurationDays,
  }) => throw StateError('Offline');

  @override
  Future<void> respondFundEditRequest({
    required String fundId,
    required String requestId,
    required bool approve,
  }) => throw StateError('Offline');
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'Phase 7: 360px layout with 1.5x large text and reduced motion has no overflow',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final prefs = await SharedPreferences.getInstance();
      final authRepo = LocalPreviewAuthRepository(prefs: prefs);
      addTearDown(authRepo.dispose);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 640),
            textScaler: TextScaler.linear(1.5),
            disableAnimations: true,
          ),
          child: MandliApp(
            authRepository: authRepo,
            isSupabaseConfigured: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Orbit'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Phase 7: offline phone does not show a payment as saved', (
    tester,
  ) async {
    final fundRepo = LocalPreviewFundRepository(
      currentUserIdProvider: () => 'host-1',
      currentUserNameProvider: () => 'Aman',
    );
    final innerLedger = LocalPreviewLedgerRepository(
      fundRepository: fundRepo,
      currentUserIdProvider: () => 'host-1',
    );
    addTearDown(innerLedger.dispose);

    final offlineLedger = _OfflineLedgerRepository(innerLedger);
    final protectionRepo = LocalPreviewProtectionRepository(
      fundRepository: fundRepo,
      ledgerRepository: innerLedger,
      currentUserIdProvider: () => 'host-1',
    );

    final created = await fundRepo.createFund(
      name: 'Offline Test',
      instalmentPaise: 50000,
      totalShares: 2,
      dueDay: 5,
      hostShares: 1,
    );
    await fundRepo.addGuestMember(
      fundId: created.fundId,
      guestName: 'Kabir',
      shareCount: 1,
    );
    await fundRepo.startFund(created.fundId);

    final vm = FundLedgerViewModel(
      ledgerRepository: offlineLedger,
      protectionRepository: protectionRepo,
      fundId: created.fundId,
    );
    addTearDown(vm.dispose);

    await tester.pumpWidget(MaterialApp(home: FundShellView(viewModel: vm)));
    await tester.pumpAndSettle();

    final pay = vm.snapshot!.myPayments.first;
    final ok = await vm.claimPayment(
      cycleId: pay.cycleId,
      shareId: pay.shareId,
      reference: 'UPI-OFFLINE',
    );
    await tester.pumpAndSettle();

    expect(ok, isFalse);
    expect(vm.snapshot!.claimedCount, 0);
    expect(find.textContaining('Offline'), findsWidgets);
  });
}
