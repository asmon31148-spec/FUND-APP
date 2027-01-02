import 'package:mandli/domain/models/fund.dart';

enum CycleStatus {
  collecting,
  drawn,
  paidOut,
  closed;

  static CycleStatus fromString(String value) {
    return switch (value) {
      'drawn' => CycleStatus.drawn,
      'paid_out' => CycleStatus.paidOut,
      'closed' => CycleStatus.closed,
      _ => CycleStatus.collecting,
    };
  }
}

enum PaymentStatus {
  due,
  claimed,
  confirmed,
  coveredDeposit,
  coveredGuarantor,
  reversed;

  static PaymentStatus fromString(String value) {
    return switch (value) {
      'claimed' => PaymentStatus.claimed,
      'confirmed' => PaymentStatus.confirmed,
      'covered_deposit' => PaymentStatus.coveredDeposit,
      'covered_guarantor' => PaymentStatus.coveredGuarantor,
      'reversed' => PaymentStatus.reversed,
      _ => PaymentStatus.due,
    };
  }

  bool get isPaidOrCovered =>
      this == PaymentStatus.confirmed ||
      this == PaymentStatus.coveredDeposit ||
      this == PaymentStatus.coveredGuarantor;
}

class FundCycle {
  const FundCycle({
    required this.id,
    required this.fundId,
    required this.number,
    required this.dueDate,
    required this.status,
  });

  final String id;
  final String fundId;
  final int number;
  final DateTime dueDate;
  final CycleStatus status;
}

class SharePayment {
  const SharePayment({
    required this.id,
    required this.fundId,
    required this.cycleId,
    required this.shareId,
    required this.membershipId,
    required this.memberName,
    required this.memberUserId,
    required this.isGuest,
    required this.status,
    required this.source,
    this.reference,
    this.proofPath,
    this.rejectionReason,
    this.confirmedAt,
  });

  final String id;
  final String fundId;
  final String cycleId;
  final String shareId;
  final String membershipId;
  final String memberName;
  final String? memberUserId;
  final bool isGuest;
  final PaymentStatus status;
  final String source;
  final String? reference;
  final String? proofPath;
  final String? rejectionReason;
  final DateTime? confirmedAt;
}

/// Payment paired with its cycle due date for accurate IST late calculation.
class CycleSharePayment {
  const CycleSharePayment({required this.payment, required this.dueDate});

  final SharePayment payment;
  final DateTime dueDate;

  /// Positive = days late, 0 = due today, negative = days until due.
  int daysRelativeToDue({DateTime? nowUtc}) {
    final ist = (nowUtc ?? DateTime.now().toUtc()).add(
      const Duration(hours: 5, minutes: 30),
    );
    final istDate = DateTime.utc(ist.year, ist.month, ist.day);
    final dueOnly = DateTime.utc(dueDate.year, dueDate.month, dueDate.day);
    return istDate.difference(dueOnly).inDays;
  }

  bool isLate({DateTime? nowUtc}) =>
      !payment.status.isPaidOrCovered &&
      payment.status != PaymentStatus.claimed &&
      daysRelativeToDue(nowUtc: nowUtc) > 0;

  /// Sort priority on People screen: Late (0), Awaiting/Claimed/Due (1), Paid (2).
  int sortPriority({DateTime? nowUtc}) {
    if (payment.status.isPaidOrCovered) return 2;
    if (isLate(nowUtc: nowUtc)) return 0;
    return 1;
  }
}

class CycleDraw {
  const CycleDraw({
    required this.id,
    required this.fundId,
    required this.cycleId,
    required this.winnerShareId,
    required this.winnerMembershipId,
    required this.winnerName,
    required this.winnerUserId,
    required this.winnerIsGuest,
    required this.eligibleCount,
    required this.drawnAt,
  });

  final String id;
  final String fundId;
  final String cycleId;
  final String winnerShareId;
  final String winnerMembershipId;
  final String winnerName;
  final String? winnerUserId;
  final bool winnerIsGuest;
  final int eligibleCount;
  final DateTime drawnAt;
}

class CyclePayout {
  const CyclePayout({
    required this.id,
    required this.fundId,
    required this.cycleId,
    required this.amountPaise,
    this.reference,
    this.guarantorAcceptedAt,
    this.hostMarkedAt,
    this.winnerAcknowledgedAt,
  });

  final String id;
  final String fundId;
  final String cycleId;
  final int amountPaise;
  final String? reference;
  final DateTime? guarantorAcceptedAt;
  final DateTime? hostMarkedAt;
  final DateTime? winnerAcknowledgedAt;

  bool get isGuarantorAccepted => guarantorAcceptedAt != null;
  bool get isHostMarked => hostMarkedAt != null;
  bool get isWinnerAcknowledged => winnerAcknowledgedAt != null;
}

class AuditEntry {
  const AuditEntry({
    required this.id,
    required this.fundId,
    required this.action,
    required this.createdAt,
    this.actorName,
    this.summary,
  });

  final String id;
  final String fundId;
  final String action;
  final DateTime createdAt;
  final String? actorName;
  final String? summary;
}

class FundEditRequest {
  const FundEditRequest({
    required this.id,
    required this.fundId,
    required this.requestedBy,
    required this.proposedName,
    required this.proposedInstalmentPaise,
    required this.proposedDueDay,
    required this.proposedTotalDurationDays,
    required this.status,
    required this.createdAt,
  });

  final String id;
  final String fundId;
  final String requestedBy;
  final String proposedName;
  final int proposedInstalmentPaise;
  final int proposedDueDay;
  final int proposedTotalDurationDays;
  final String status;
  final DateTime createdAt;
}

class DeclinedDrawInfo {
  const DeclinedDrawInfo({
    required this.shareId,
    required this.memberName,
    required this.reason,
    required this.createdAt,
  });

  final String shareId;
  final String memberName;
  final String reason;
  final DateTime createdAt;
}

class FundLedgerSnapshot {
  const FundLedgerSnapshot({
    required this.detail,
    required this.cycles,
    required this.activeCycle,
    required this.payments,
    required this.auditEntries,
    this.activeDraw,
    this.activePayout,
    this.eligibleSharesCount = 0,
    this.pendingEditRequest,
    this.declinedDraws = const [],
  });

  final FundDetail detail;
  final List<FundCycle> cycles;
  final FundCycle? activeCycle;
  final List<SharePayment> payments;
  final List<AuditEntry> auditEntries;
  final CycleDraw? activeDraw;
  final CyclePayout? activePayout;
  final int eligibleSharesCount;
  final FundEditRequest? pendingEditRequest;
  final List<DeclinedDrawInfo> declinedDraws;

  int get confirmedCount =>
      payments.where((p) => p.status.isPaidOrCovered).length;

  int get claimedCount =>
      payments.where((p) => p.status == PaymentStatus.claimed).length;

  int get unpaidCount => payments.length - confirmedCount;

  bool get canRunDraw =>
      activeCycle != null &&
      activeCycle!.status == CycleStatus.collecting &&
      activeDraw == null &&
      payments.isNotEmpty &&
      unpaidCount == 0;

  int get collectedPaise => confirmedCount * detail.fund.instalmentPaise;

  List<SharePayment> get myPayments => payments
      .where((p) => p.memberUserId == detail.currentUserId)
      .toList(growable: false);
}
