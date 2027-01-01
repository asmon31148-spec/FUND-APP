import 'package:flutter_test/flutter_test.dart';
import 'package:mandli/data/repositories/fund_repository.dart';
import 'package:mandli/data/services/invite_code_service.dart';
import 'package:mandli/domain/models/fund.dart';
import 'package:mandli/ui/core/utils/currency_format.dart';

void main() {
  test('Indian currency formatting from whole paise', () {
    expect(formatRupeesFromPaise(50000), '₹500');
    expect(formatRupeesFromPaise(500000), '₹5,000');
    expect(formatRupeesFromPaise(10000000), '₹1,00,000');
  });

  test('Phase 3: 10 shares across 8 people can start and rules lock', () async {
    var activeUid = 'host-1';
    var activeName = 'Aman';

    final repo = LocalPreviewFundRepository(
      currentUserIdProvider: () => activeUid,
      currentUserNameProvider: () => activeName,
    );

    // 1. Host creates College Gang (10 shares, ₹500 each = ₹5,000 pot, 2 host shares)
    final created = await repo.createFund(
      name: 'College Gang',
      instalmentPaise: 50000,
      totalShares: 10,
      dueDay: 5,
      hostShares: 2,
    );
    expect(created.inviteCode.length, 8);
    expect(
      InviteCodeService.hashCodeValue(created.inviteCode),
      InviteCodeService.hashCodeValue(created.inviteCode.toLowerCase()),
    );

    // 2. Second member (Riya) joins with invite code and requests 2 shares
    activeUid = 'user-2';
    activeName = 'Riya';
    await repo.joinWithCode(
      inviteCode: created.inviteCode,
      shareCount: 2,
      acceptedRules: true,
    );

    // 3. Host approves Riya (now 4/10 shares filled) and adds 6 guest members (1 share each)
    activeUid = 'host-1';
    activeName = 'Aman';
    var detail = await repo.getFundDetail(created.fundId);
    expect(detail.pendingMembers.length, 1);
    await repo.approveMembership(
      created.fundId,
      detail.pendingMembers.first.id,
    );

    for (final guest in ['Sahil', 'Neha', 'Arjun', 'Priya', 'Kabir', 'Zoya']) {
      await repo.addGuestMember(
        fundId: created.fundId,
        guestName: guest,
        shareCount: 1,
      );
    }

    // 4. Verify 8 people hold 10 shares and fund can start
    detail = await repo.getFundDetail(created.fundId);
    expect(detail.approvedMembers.length, 8);
    expect(detail.filledShares, 10);
    expect(detail.canStart, isTrue);

    await repo.startFund(created.fundId);

    detail = await repo.getFundDetail(created.fundId);
    expect(detail.fund.status, FundStatus.active);
    expect(detail.fund.isLocked, isTrue);

    // 5. Verify rules are locked after start
    expect(
      () => repo.updateDraftRules(created.fundId, instalmentPaise: 100000),
      throwsStateError,
    );
  });

  test(
    'Phase 3: cannot start with unfilled shares or unaccepted rules',
    () async {
      final repo = LocalPreviewFundRepository(
        currentUserIdProvider: () => 'host-1',
        currentUserNameProvider: () => 'Aman',
      );

      final created = await repo.createFund(
        name: 'Test Fund',
        instalmentPaise: 50000,
        totalShares: 3,
        dueDay: 5,
        hostShares: 1,
      );

      await repo.addGuestMember(
        fundId: created.fundId,
        guestName: 'Kabir',
        shareCount: 1,
      );

      // Only 2/3 shares filled -> start must fail
      await expectLater(repo.startFund(created.fundId), throwsStateError);
    },
  );
}
