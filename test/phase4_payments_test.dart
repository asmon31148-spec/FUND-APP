import 'package:flutter_test/flutter_test.dart';
import 'package:mandli/data/repositories/fund_repository.dart';
import 'package:mandli/data/repositories/ledger_repository.dart';
import 'package:mandli/domain/models/ledger.dart';

void main() {
  test(
    'Phase 4: claim, confirm, reject, reversal, and realtime stream',
    () async {
      var activeUid = 'host-1';
      var activeName = 'Aman';

      final fundRepo = LocalPreviewFundRepository(
        currentUserIdProvider: () => activeUid,
        currentUserNameProvider: () => activeName,
      );
      final ledgerRepo = LocalPreviewLedgerRepository(
        fundRepository: fundRepo,
        currentUserIdProvider: () => activeUid,
      );
      addTearDown(ledgerRepo.dispose);

      // Create & start a 2-share fund (Host Aman + Member Riya)
      final created = await fundRepo.createFund(
        name: 'Pair Fund',
        instalmentPaise: 50000,
        totalShares: 2,
        dueDay: 5,
        hostShares: 1,
      );

      activeUid = 'user-2';
      activeName = 'Riya';
      await fundRepo.joinWithCode(
        inviteCode: created.inviteCode,
        shareCount: 1,
        acceptedRules: true,
      );

      activeUid = 'host-1';
      activeName = 'Aman';
      final detail = await fundRepo.getFundDetail(created.fundId);
      await fundRepo.approveMembership(
        created.fundId,
        detail.pendingMembers.first.id,
      );
      await fundRepo.startFund(created.fundId);

      // Watch realtime stream
      final updates = <FundLedgerSnapshot>[];
      final sub = ledgerRepo
          .watchFundLedger(created.fundId)
          .listen(updates.add);
      addTearDown(sub.cancel);

      var snap = await ledgerRepo.getFundLedger(created.fundId);
      expect(snap.payments.length, 2);
      expect(snap.confirmedCount, 0);

      // Riya claims her payment
      activeUid = 'user-2';
      final riyaPay = snap.payments.firstWhere(
        (p) => p.memberUserId == 'user-2',
      );
      await ledgerRepo.claimPayment(
        fundId: created.fundId,
        cycleId: riyaPay.cycleId,
        shareId: riyaPay.shareId,
        reference: 'UPI4821',
      );

      // Host rejects Riya's claim with a reason
      activeUid = 'host-1';
      snap = await ledgerRepo.getFundLedger(created.fundId);
      expect(snap.claimedCount, 1);
      await ledgerRepo.rejectPayment(
        fundId: created.fundId,
        paymentId: riyaPay.id,
        reason: 'Wrong UTR',
      );
      snap = await ledgerRepo.getFundLedger(created.fundId);
      expect(snap.claimedCount, 0);

      // Riya re-claims, Host confirms
      activeUid = 'user-2';
      await ledgerRepo.claimPayment(
        fundId: created.fundId,
        cycleId: riyaPay.cycleId,
        shareId: riyaPay.shareId,
        reference: 'UPI9999',
      );
      activeUid = 'host-1';
      await ledgerRepo.confirmPayment(
        fundId: created.fundId,
        paymentId: riyaPay.id,
      );

      snap = await ledgerRepo.getFundLedger(created.fundId);
      expect(snap.confirmedCount, 1);
      expect(snap.collectedPaise, 50000);

      // Host reverses Riya's payment with reason
      await ledgerRepo.reversePayment(
        fundId: created.fundId,
        paymentId: riyaPay.id,
        reason: 'Wrong member',
      );
      snap = await ledgerRepo.getFundLedger(created.fundId);
      expect(snap.confirmedCount, 0);
      expect(
        snap.auditEntries.any((e) => e.action == 'payment_reversed'),
        isTrue,
      );

      // Host self-confirms when no co-host exists -> marked self_confirmed
      final amanPay = snap.payments.firstWhere(
        (p) => p.memberUserId == 'host-1',
      );
      await ledgerRepo.claimPayment(
        fundId: created.fundId,
        cycleId: amanPay.cycleId,
        shareId: amanPay.shareId,
        reference: 'UPI1111',
      );
      await ledgerRepo.confirmPayment(
        fundId: created.fundId,
        paymentId: amanPay.id,
      );
      snap = await ledgerRepo.getFundLedger(created.fundId);
      final confirmedAman = snap.payments.firstWhere((p) => p.id == amanPay.id);
      expect(confirmedAman.source, 'self_confirmed');
      expect(updates.length, greaterThanOrEqualTo(4));
    },
  );

  test('Phase 4: IST midnight due-date boundary for late calculation', () {
    final payment = SharePayment(
      id: 'p1',
      fundId: 'f1',
      cycleId: 'c1',
      shareId: 's1',
      membershipId: 'm1',
      memberName: 'Neha',
      memberUserId: 'u1',
      isGuest: false,
      status: PaymentStatus.due,
      source: 'member',
    );
    final csp = CycleSharePayment(
      payment: payment,
      dueDate: DateTime(2027, 2, 5),
    );

    // 2027-02-05 18:29 UTC == 2027-02-05 23:59 IST -> due today (not late)
    expect(csp.daysRelativeToDue(nowUtc: DateTime.utc(2027, 2, 5, 18, 29)), 0);
    expect(csp.isLate(nowUtc: DateTime.utc(2027, 2, 5, 18, 29)), isFalse);

    // 2027-02-05 18:30 UTC == 2027-02-06 00:00 IST -> 1 day late
    expect(csp.daysRelativeToDue(nowUtc: DateTime.utc(2027, 2, 5, 18, 30)), 1);
    expect(csp.isLate(nowUtc: DateTime.utc(2027, 2, 5, 18, 30)), isTrue);
  });
}
