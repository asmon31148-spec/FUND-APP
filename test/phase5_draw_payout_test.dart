import 'package:flutter_test/flutter_test.dart';
import 'package:mandli/data/repositories/fund_repository.dart';
import 'package:mandli/data/repositories/ledger_repository.dart';
import 'package:mandli/domain/models/ledger.dart';

void main() {
  test('Phase 5: simulate 10 cycles — every share wins once, two-share member wins twice', () async {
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

    // 10 shares across 8 people: Aman (2 shares), Riya (2 shares), + 6 guests (1 each)
    final created = await fundRepo.createFund(
      name: 'College Gang',
      instalmentPaise: 50000,
      totalShares: 10,
      dueDay: 5,
      hostShares: 2,
    );

    activeUid = 'user-2';
    activeName = 'Riya';
    await fundRepo.joinWithCode(
      inviteCode: created.inviteCode,
      shareCount: 2,
      acceptedRules: true,
    );

    activeUid = 'host-1';
    activeName = 'Aman';
    final detail = await fundRepo.getFundDetail(created.fundId);
    await fundRepo.approveMembership(
      created.fundId,
      detail.pendingMembers.first.id,
    );

    for (final guest in ['Sahil', 'Neha', 'Arjun', 'Priya', 'Kabir', 'Zoya']) {
      await fundRepo.addGuestMember(
        fundId: created.fundId,
        guestName: guest,
        shareCount: 1,
      );
    }

    await fundRepo.startFund(created.fundId);

    final winningShareIds = <String>{};
    var riyaWins = 0;
    var amanWins = 0;

    for (var cycleNum = 1; cycleNum <= 10; cycleNum++) {
      var snap = await ledgerRepo.getFundLedger(created.fundId);
      final cycle = snap.activeCycle!;
      expect(cycle.number, cycleNum);
      expect(snap.eligibleSharesCount, 11 - cycleNum);

      // Draw is locked before all 10 shares are confirmed
      await expectLater(
        ledgerRepo.runDraw(fundId: created.fundId, cycleId: cycle.id),
        throwsStateError,
      );

      // Every share pays (two-share members pay twice)
      for (final p in snap.payments) {
        if (p.isGuest) {
          activeUid = 'host-1';
          await ledgerRepo.confirmPayment(
            fundId: created.fundId,
            paymentId: p.id,
          );
        } else {
          activeUid = p.memberUserId!;
          await ledgerRepo.claimPayment(
            fundId: created.fundId,
            cycleId: cycle.id,
            shareId: p.shareId,
            reference: 'UTR-$cycleNum-${p.shareId}',
          );
          activeUid = 'host-1';
          await ledgerRepo.confirmPayment(
            fundId: created.fundId,
            paymentId: p.id,
          );
        }
      }

      // Run draw
      activeUid = 'host-1';
      final winnerShareId = await ledgerRepo.runDraw(
        fundId: created.fundId,
        cycleId: cycle.id,
      );
      expect(winningShareIds.add(winnerShareId), isTrue);

      // Pressing Draw twice must fail
      await expectLater(
        ledgerRepo.runDraw(fundId: created.fundId, cycleId: cycle.id),
        throwsStateError,
      );

      snap = await ledgerRepo.getFundLedger(created.fundId);
      final draw = snap.activeDraw!;
      if (draw.winnerUserId == 'user-2') riyaWins++;
      if (draw.winnerUserId == 'host-1') amanWins++;

      // Payout blocked until guarantor accepts
      await expectLater(
        ledgerRepo.recordPayout(
          fundId: created.fundId,
          cycleId: cycle.id,
          reference: 'PAY-$cycleNum',
        ),
        throwsStateError,
      );

      // Another member (Riya if Aman won, Aman if anyone else won) accepts as guarantor
      activeUid = draw.winnerUserId == 'host-1' ? 'user-2' : 'host-1';
      await ledgerRepo.acceptGuarantor(
        fundId: created.fundId,
        cycleId: cycle.id,
      );

      // Host records payout
      activeUid = 'host-1';
      await ledgerRepo.recordPayout(
        fundId: created.fundId,
        cycleId: cycle.id,
        reference: 'PAY-$cycleNum',
      );

      // Winner acknowledges (or host for guest winner)
      activeUid = draw.winnerIsGuest ? 'host-1' : draw.winnerUserId!;
      await ledgerRepo.acknowledgePayout(
        fundId: created.fundId,
        cycleId: cycle.id,
      );
    }

    expect(winningShareIds.length, 10);
    expect(amanWins, 2);
    expect(riyaWins, 2);

    final finalSnap = await ledgerRepo.getFundLedger(created.fundId);
    expect(finalSnap.cycles.every((c) => c.status == CycleStatus.closed), isTrue);
  });
}
