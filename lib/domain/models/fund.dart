import 'dart:math';

enum FundStatus {
  draft,
  active,
  completed;

  static FundStatus fromString(String value) {
    return switch (value) {
      'active' => FundStatus.active,
      'completed' => FundStatus.completed,
      _ => FundStatus.draft,
    };
  }
}

enum FundRole {
  host,
  coHost,
  member,
  guest;

  static FundRole fromString(String value) {
    return switch (value) {
      'host' => FundRole.host,
      'co_host' => FundRole.coHost,
      'guest' => FundRole.guest,
      _ => FundRole.member,
    };
  }

  bool get isHostOrCoHost => this == FundRole.host || this == FundRole.coHost;
}

enum MembershipStatus {
  pending,
  approved,
  rejected;

  static MembershipStatus fromString(String value) {
    return switch (value) {
      'approved' => MembershipStatus.approved,
      'rejected' => MembershipStatus.rejected,
      _ => MembershipStatus.pending,
    };
  }
}

enum CycleFrequency {
  weekly,
  biweekly,
  monthly,
  custom;

  static CycleFrequency fromString(String value) {
    return switch (value) {
      'weekly' => CycleFrequency.weekly,
      'biweekly' => CycleFrequency.biweekly,
      'custom' => CycleFrequency.custom,
      _ => CycleFrequency.monthly,
    };
  }

  String get apiValue => switch (this) {
    CycleFrequency.weekly => 'weekly',
    CycleFrequency.biweekly => 'biweekly',
    CycleFrequency.monthly => 'monthly',
    CycleFrequency.custom => 'custom',
  };

  String get label => switch (this) {
    CycleFrequency.weekly => 'Weekly',
    CycleFrequency.biweekly => 'Every 2 weeks',
    CycleFrequency.monthly => 'Monthly',
    CycleFrequency.custom => 'Custom days',
  };
}

class Fund {
  const Fund({
    required this.id,
    required this.name,
    required this.status,
    required this.instalmentPaise,
    required this.totalShares,
    required this.dueDay,
    required this.maxSharesPerMember,
    required this.createdBy,
    this.cycleFrequency = CycleFrequency.monthly,
    this.cycleIntervalDays,
    this.totalDurationDays,
    this.startedAt,
    this.hostUpiId,
    this.hostPayeeName,
    this.hostQrPath,
  });

  final String id;
  final String name;
  final FundStatus status;
  final int instalmentPaise;
  final int totalShares;
  final int dueDay;
  final int maxSharesPerMember;
  final String createdBy;
  final CycleFrequency cycleFrequency;
  final int? cycleIntervalDays;
  final int? totalDurationDays;
  final DateTime? startedAt;
  final String? hostUpiId;
  final String? hostPayeeName;
  final String? hostQrPath;

  bool get hasUpiBridge => hostUpiId != null && hostUpiId!.trim().isNotEmpty;

  int get durationMonths =>
      effectiveDurationDays >= 30 ? (effectiveDurationDays / 30).round() : 1;

  /// Each winner's payout pot: monthly deposit × total duration in months.
  int get potPaise => instalmentPaise * durationMonths;

  /// Total money collected across the entire fund duration.
  int get totalPoolPaise => instalmentPaise * totalShares * durationMonths;

  /// Total money collected each month across all shares.
  int get monthlyCollectionPaise => instalmentPaise * totalShares;

  /// Days between each draw across the fund duration.
  int get drawIntervalDays => totalShares > 0
      ? (effectiveDurationDays / totalShares).round().clamp(1, 3650)
      : effectiveDurationDays;

  int get totalCycles => totalShares;

  /// Number of monthly deposit periods (at least durationMonths, or totalShares if more draws).
  int get totalCollectionPeriods =>
      durationMonths >= totalShares ? durationMonths : totalShares;

  bool get isLocked => status != FundStatus.draft;

  int get effectiveDurationDays {
    if (totalDurationDays != null && totalDurationDays! >= 2) {
      return totalDurationDays!;
    }
    return switch (cycleFrequency) {
      CycleFrequency.weekly => totalShares * 7,
      CycleFrequency.biweekly => totalShares * 14,
      CycleFrequency.custom => totalShares * (cycleIntervalDays ?? 30),
      CycleFrequency.monthly => totalShares * 30,
    };
  }

  /// Shared monthly due-date formula matching `start_fund()` in Postgres.
  DateTime computeCycleDueDate(DateTime startIstDate, int cycleNumber) {
    final daysOffset = durationMonths > totalShares
        ? cycleNumber * 30
        : ((cycleNumber * effectiveDurationDays) / totalCollectionPeriods)
              .round();
    final clamped = daysOffset < 1 ? 1 : daysOffset;
    final base = DateTime(
      startIstDate.year,
      startIstDate.month,
      startIstDate.day,
    );
    return base.add(Duration(days: clamped));
  }

  /// Exact start & end dates for draw cycle `cycleNumber` (1..totalShares),
  /// ending on the exact fund end date (`start + effectiveDurationDays`).
  ({DateTime start, DateTime end}) computeDrawCycleRange(
    DateTime startIstDate,
    int cycleNumber,
  ) {
    final base = DateTime(
      startIstDate.year,
      startIstDate.month,
      startIstDate.day,
    );
    final startOffset =
        (((cycleNumber - 1) * effectiveDurationDays) / totalShares).round();
    final endOffset = cycleNumber >= totalShares
        ? effectiveDurationDays
        : ((cycleNumber * effectiveDurationDays) / totalShares).round();
    return (
      start: base.add(Duration(days: startOffset)),
      end: base.add(Duration(days: endOffset)),
    );
  }
}

/// Pure helpers for building & validating UPI Pay Bridge deep links.
abstract final class UpiPayBridgeHelper {
  static final RegExp _upiRegex = RegExp(
    r'^[a-zA-Z0-9._-]{2,}@[a-zA-Z0-9]{2,}$',
  );

  static bool isValidUpiId(String value) => _upiRegex.hasMatch(value.trim());

  static Uri buildUpiUri({
    required String upiId,
    required String payeeName,
    required int amountPaise,
    required String note,
  }) {
    final rupees = (amountPaise / 100).toStringAsFixed(2);
    return Uri(
      scheme: 'upi',
      host: 'pay',
      queryParameters: <String, String>{
        'pa': upiId.trim(),
        'pn': payeeName.trim(),
        'am': rupees,
        'cu': 'INR',
        'tn': note.trim(),
      },
    );
  }

  /// Generates a short, human-readable, trackable payout reference (e.g. ORB-C1-4829).
  static String generatePayoutRef(int cycleNumber) {
    final code = 1000 + Random.secure().nextInt(9000);
    return 'ORB-C$cycleNumber-$code';
  }
}

class FundMember {
  const FundMember({
    required this.id,
    required this.fundId,
    required this.displayName,
    required this.role,
    required this.status,
    required this.requestedShares,
    required this.allocatedShares,
    this.userId,
    this.acceptedRulesAt,
  });

  final String id;
  final String fundId;
  final String? userId;
  final String displayName;
  final FundRole role;
  final MembershipStatus status;
  final int requestedShares;
  final int allocatedShares;
  final DateTime? acceptedRulesAt;

  bool get isGuest => role == FundRole.guest || userId == null;
  bool get hasAcceptedRules => acceptedRulesAt != null;
  int get effectiveShares =>
      status == MembershipStatus.approved ? allocatedShares : requestedShares;
}

class FundDetail {
  const FundDetail({
    required this.fund,
    required this.members,
    required this.currentUserId,
    this.latestInviteCode,
  });

  final Fund fund;
  final List<FundMember> members;
  final String currentUserId;
  final String? latestInviteCode;

  FundMember? get currentMember {
    for (final member in members) {
      if (member.userId == currentUserId) return member;
    }
    return null;
  }

  bool get isCurrentUserHost => currentMember?.role.isHostOrCoHost ?? false;

  List<FundMember> get approvedMembers => members
      .where((m) => m.status == MembershipStatus.approved)
      .toList(growable: false);

  List<FundMember> get pendingMembers => members
      .where((m) => m.status == MembershipStatus.pending)
      .toList(growable: false);

  int get filledShares =>
      approvedMembers.fold(0, (sum, m) => sum + m.allocatedShares);

  int get remainingShares => fund.totalShares - filledShares;

  bool get allAccountMembersAcceptedRules =>
      approvedMembers.where((m) => !m.isGuest).every((m) => m.hasAcceptedRules);

  bool get canStart =>
      !fund.isLocked &&
      filledShares == fund.totalShares &&
      allAccountMembersAcceptedRules;
}

/// Core rules from Section 01 (locked when the fund starts).
abstract final class MandliCoreRules {
  static const List<({String title, String detail})> items = [
    (
      title: 'Share',
      detail: 'The unit of the fund. One person may hold 1 or more shares up to the host-configured limit.',
    ),
    (
      title: 'Cycles',
      detail: 'Always equal to the number of shares, spaced evenly across the total fund duration.',
    ),
    (
      title: 'Multiple shares',
      detail: 'Pays per share each cycle, gets one draw entry per share, and wins once per share.',
    ),
    (
      title: 'After winning',
      detail: 'Keeps paying every cycle until the last draw.',
    ),
    (
      title: 'Draw',
      detail:
          'Opens only when every share for that cycle is confirmed or covered.',
    ),
    (
      title: 'Changes',
      detail: 'Amount, share count, and duration cannot be edited after start.',
    ),
  ];

  static const String legalNotice =
      'Orbit never touches money — it is a shared record-keeping register. '
      'Check local laws (such as the Chit Funds Act, 1982) before collecting real money.';
}
