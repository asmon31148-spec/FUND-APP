import 'package:flutter_test/flutter_test.dart';
import 'package:mandli/data/repositories/fund_repository.dart';
import 'package:mandli/data/repositories/ledger_repository.dart';
import 'package:mandli/data/repositories/protection_repository.dart';
import 'package:mandli/domain/models/ledger.dart';
import 'package:mandli/domain/models/protection.dart';

void main() {
  test('Phase 6: security deposit ledger and late cover', () async {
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
    final protectionRepo = LocalPreviewProtectionRepository(
      fundRepository: fundRepo,
      ledgerRepository: ledgerRepo,
      currentUserIdProvider: () => activeUid,
    );
    addTearDown(ledgerRepo.dispose);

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

    var deposits = await protectionRepo.listDeposits(created.fundId);
    expect(deposits.length, 2);
    expect(deposits.every((d) => d.state == DepositState.held), isTrue);

    var snap = await ledgerRepo.getFundLedger(created.fundId);
    final riyaPay = snap.payments.firstWhere((p) => p.memberUserId == 'user-2');

    // Host covers Riya's late payment using security deposit
    await protectionRepo.coverWithDeposit(
      fundId: created.fundId,
      paymentId: riyaPay.id,
    );

    deposits = await protectionRepo.listDeposits(created.fundId);
    expect(deposits.where((d) => d.state == DepositState.applied).length, 1);
    snap = await ledgerRepo.getFundLedger(created.fundId);
    expect(
      snap.payments.firstWhere((p) => p.id == riyaPay.id).status,
      PaymentStatus.coveredDeposit,
    );

    // Covering Aman's share by guarantor
    final amanPay = snap.payments.firstWhere((p) => p.memberUserId == 'host-1');
    await protectionRepo.coverWithGuarantor(
      fundId: created.fundId,
      paymentId: amanPay.id,
    );
    snap = await ledgerRepo.getFundLedger(created.fundId);
    expect(snap.canRunDraw, isTrue);
  });

  test('Phase 6: no duplicate reminders when daily job runs twice', () async {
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
    final protectionRepo = LocalPreviewProtectionRepository(
      fundRepository: fundRepo,
      ledgerRepository: ledgerRepo,
      currentUserIdProvider: () => activeUid,
    );
    addTearDown(ledgerRepo.dispose);

    final created = await fundRepo.createFund(
      name: 'Reminder Fund',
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

    final snap = await ledgerRepo.getFundLedger(created.fundId);
    final dueDate = snap.activeCycle!.dueDate;
    // 1 day late in IST (e.g. dueDate + 1 day at 12:00 IST == 06:30 UTC)
    final oneDayLateUtc = DateTime.utc(
      dueDate.year,
      dueDate.month,
      dueDate.day + 1,
      6,
      30,
    );

    final firstRun = await protectionRepo.runDailyReminders(
      fundId: created.fundId,
      nowUtc: oneDayLateUtc,
    );
    expect(firstRun, 1);

    // Running the job a second time on the same day must insert 0 duplicates
    final secondRun = await protectionRepo.runDailyReminders(
      fundId: created.fundId,
      nowUtc: oneDayLateUtc.add(const Duration(hours: 2)),
    );
    expect(secondRun, 0);

    final alerts = await protectionRepo.listAlerts();
    expect(alerts.length, 1);
  });
}
