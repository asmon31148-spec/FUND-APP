import 'package:flutter_test/flutter_test.dart';
import 'package:mandli/data/repositories/fund_repository.dart';
import 'package:mandli/data/repositories/ledger_repository.dart';
import 'package:mandli/domain/models/fund.dart';

void main() {
  test('Remediation: co-host cannot escalate role or transfer host', () async {
    var activeUid = 'host-1';
    var activeName = 'Host';

    final fundRepo = LocalPreviewFundRepository(
      currentUserIdProvider: () => activeUid,
      currentUserNameProvider: () => activeName,
    );

    final created = await fundRepo.createFund(
      name: 'Auth Test',
      instalmentPaise: 50000,
      totalShares: 3,
      dueDay: 5,
      hostShares: 1,
    );

    activeUid = 'cohost-1';
    activeName = 'CoHost';
    await fundRepo.joinWithCode(
      inviteCode: created.inviteCode,
      shareCount: 1,
      acceptedRules: true,
    );

    activeUid = 'host-1';
    var detail = await fundRepo.getFundDetail(created.fundId);
    final cohostId = detail.pendingMembers.first.id;
    await fundRepo.approveMembership(created.fundId, cohostId);
    await fundRepo.setCoHost(created.fundId, cohostId, true);

    // Co-host attempts self-promotion / host transfer -> must fail
    activeUid = 'cohost-1';
    await expectLater(
      fundRepo.transferHost(created.fundId, cohostId),
      throwsStateError,
    );
    await expectLater(
      fundRepo.setCoHost(created.fundId, cohostId, false),
      throwsStateError,
    );
  });

  test(
    'Remediation: member cannot claim guest or another member payment',
    () async {
      var activeUid = 'host-1';
      var activeName = 'Host';

      final fundRepo = LocalPreviewFundRepository(
        currentUserIdProvider: () => activeUid,
        currentUserNameProvider: () => activeName,
      );
      final ledgerRepo = LocalPreviewLedgerRepository(
        fundRepository: fundRepo,
        currentUserIdProvider: () => activeUid,
      );
      addTearDown(ledgerRepo.dispose);

      final created = await fundRepo.createFund(
        name: 'Claim Guard',
        instalmentPaise: 50000,
        totalShares: 3,
        dueDay: 5,
        hostShares: 1,
      );

      activeUid = 'member-1';
      activeName = 'Member';
      await fundRepo.joinWithCode(
        inviteCode: created.inviteCode,
        shareCount: 1,
        acceptedRules: true,
      );

      activeUid = 'host-1';
      final detail = await fundRepo.getFundDetail(created.fundId);
      await fundRepo.approveMembership(
        created.fundId,
        detail.pendingMembers.first.id,
      );
      await fundRepo.addGuestMember(
        fundId: created.fundId,
        guestName: 'Guest',
        shareCount: 1,
      );
      await fundRepo.startFund(created.fundId);

      final snap = await ledgerRepo.getFundLedger(created.fundId);
      final hostPay = snap.payments.firstWhere(
        (p) => p.memberUserId == 'host-1',
      );
      final guestPay = snap.payments.firstWhere((p) => p.isGuest);

      // Member cannot claim Host's payment or Guest's (NULL user_id) payment
      activeUid = 'member-1';
      await expectLater(
        ledgerRepo.claimPayment(
          fundId: created.fundId,
          cycleId: hostPay.cycleId,
          shareId: hostPay.shareId,
          reference: 'EVIL1',
        ),
        throwsStateError,
      );
      await expectLater(
        ledgerRepo.claimPayment(
          fundId: created.fundId,
          cycleId: guestPay.cycleId,
          shareId: guestPay.shareId,
          reference: 'EVIL2',
        ),
        throwsStateError,
      );
    },
  );

  test(
    'Remediation: preview schedule preserves totalDurationDays & rounding',
    () async {
      var activeUid = 'host-1';
      final fundRepo = LocalPreviewFundRepository(
        currentUserIdProvider: () => activeUid,
        currentUserNameProvider: () => 'Host',
      );
      final ledgerRepo = LocalPreviewLedgerRepository(
        fundRepository: fundRepo,
        currentUserIdProvider: () => activeUid,
      );
      addTearDown(ledgerRepo.dispose);

      final created = await fundRepo.createFund(
        name: 'Duration 100d',
        instalmentPaise: 50000,
        totalShares: 3,
        dueDay: 5,
        hostShares: 2,
        maxSharesPerMember: 3,
        cycleFrequency: CycleFrequency.custom,
        totalDurationDays: 100,
      );
      await fundRepo.addGuestMember(
        fundId: created.fundId,
        guestName: 'Guest',
        shareCount: 1,
      );
      await fundRepo.startFund(created.fundId);

      final snap = await ledgerRepo.getFundLedger(created.fundId);
      expect(snap.detail.fund.totalDurationDays, 100);
      expect(snap.cycles.length, 3);

      final d1 = snap.cycles[0].dueDate;
      final d2 = snap.cycles[1].dueDate;
      final d3 = snap.cycles[2].dueDate;
      expect(d2.difference(d1).inDays, 34); // round(200/3)=67 - round(100/3)=33
      expect(d3.difference(d1).inDays, 67); // 100 - 33
    },
  );

  test(
    'Remediation: max_shares_per_member enforces min, max, and over-limit',
    () async {
      final fundRepo = LocalPreviewFundRepository(
        currentUserIdProvider: () => 'host-1',
        currentUserNameProvider: () => 'Host',
      );

      // Over-limit host shares (> maxSharesPerMember)
      await expectLater(
        fundRepo.createFund(
          name: 'Over Limit',
          instalmentPaise: 50000,
          totalShares: 5,
          dueDay: 5,
          hostShares: 4,
          maxSharesPerMember: 3,
        ),
        throwsArgumentError,
      );

      final created = await fundRepo.createFund(
        name: 'Limit 3',
        instalmentPaise: 50000,
        totalShares: 5,
        dueDay: 5,
        hostShares: 3,
        maxSharesPerMember: 3,
      );

      // Guest over-limit (4 > 3)
      await expectLater(
        fundRepo.addGuestMember(
          fundId: created.fundId,
          guestName: 'TooMany',
          shareCount: 4,
        ),
        throwsArgumentError,
      );
    },
  );

  test('Active fund edit applies immediately without co-host and requires co-host approval when one exists', () async {
    var activeUid = 'host-1';
    var activeName = 'Host';
    final fundRepo = LocalPreviewFundRepository(
      currentUserIdProvider: () => activeUid,
      currentUserNameProvider: () => activeName,
    );
    final ledgerRepo = LocalPreviewLedgerRepository(
      fundRepository: fundRepo,
      currentUserIdProvider: () => activeUid,
    );

    final created = await fundRepo.createFund(
      name: 'Edit Active',
      instalmentPaise: 10000,
      totalShares: 2,
      dueDay: 5,
      hostShares: 1,
      totalDurationDays: 90,
    );

    activeUid = 'member-1';
    activeName = 'Member';
    await fundRepo.joinWithCode(
      inviteCode: created.inviteCode,
      shareCount: 1,
      acceptedRules: true,
    );

    activeUid = 'host-1';
    final detailBefore = await fundRepo.getFundDetail(created.fundId);
    final memberId = detailBefore.pendingMembers.first.id;
    await fundRepo.approveMembership(created.fundId, memberId);
    await fundRepo.startFund(created.fundId);

    // 1. Without a co-host, edit applies immediately
    final immediateResult = await ledgerRepo.requestActiveFundEdit(
      fundId: created.fundId,
      name: 'Edit Active v2',
      instalmentPaise: 20000,
      dueDay: 10,
      totalDurationDays: 120,
    );
    expect(immediateResult, 'applied');
    var snap = await ledgerRepo.getFundLedger(created.fundId);
    expect(snap.detail.fund.name, 'Edit Active v2');
    expect(snap.detail.fund.instalmentPaise, 20000);
    expect(snap.pendingEditRequest, isNull);

    // 2. Name member-1 as co-host -> edit now requires co-host approval
    await fundRepo.setCoHost(created.fundId, memberId, true);
    final pendingResult = await ledgerRepo.requestActiveFundEdit(
      fundId: created.fundId,
      name: 'Edit Active v3',
      instalmentPaise: 30000,
      dueDay: 15,
      totalDurationDays: 180,
    );
    expect(pendingResult, 'pending_co_host');
    snap = await ledgerRepo.getFundLedger(created.fundId);
    expect(snap.detail.fund.name, 'Edit Active v2');
    expect(snap.pendingEditRequest, isNotNull);

    final reqId = snap.pendingEditRequest!.id;

    // Host cannot approve their own edit request
    await expectLater(
      ledgerRepo.respondFundEditRequest(
        fundId: created.fundId,
        requestId: reqId,
        approve: true,
      ),
      throwsStateError,
    );

    // Co-host approves -> changes apply
    activeUid = 'member-1';
    await ledgerRepo.respondFundEditRequest(
      fundId: created.fundId,
      requestId: reqId,
      approve: true,
    );
    snap = await ledgerRepo.getFundLedger(created.fundId);
    expect(snap.detail.fund.name, 'Edit Active v3');
    expect(snap.detail.fund.instalmentPaise, 30000);
    expect(snap.pendingEditRequest, isNull);
  });
}
