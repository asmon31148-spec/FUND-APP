import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:mandli/data/services/invite_code_service.dart';
import 'package:mandli/domain/models/fund.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Contract for Phase 3 fund creation, invites, joining, guests, and start.
abstract interface class FundRepository {
  Future<List<Fund>> listMyFunds();
  Stream<List<Fund>> watchMyFunds();
  Future<FundDetail> getFundDetail(String fundId);
  Stream<FundDetail> watchFundDetail(String fundId);

  Future<({String fundId, String inviteCode})> createFund({
    required String name,
    required int instalmentPaise,
    required int totalShares,
    required int dueDay,
    required int hostShares,
    int maxSharesPerMember = 2,
    CycleFrequency cycleFrequency = CycleFrequency.monthly,
    int? cycleIntervalDays,
    int? totalDurationDays,
  });

  Future<String> resetInviteCode(String fundId);

  Future<String> joinWithCode({
    required String inviteCode,
    required int shareCount,
    required bool acceptedRules,
  });

  Future<void> approveMembership(String fundId, String membershipId);
  Future<void> rejectMembership(String fundId, String membershipId);

  Future<void> addGuestMember({
    required String fundId,
    required String guestName,
    required int shareCount,
  });

  Future<void> acceptRules(String fundId);
  Future<void> startFund(String fundId);
  Future<void> setCoHost(String fundId, String membershipId, bool isCoHost);
  Future<void> transferHost(String fundId, String newHostMembershipId);

  Future<List<({String membershipId, String guestName, int shareCount})>>
  listUnclaimedGuests(String inviteCode);

  Future<String> claimGuestSeat({
    required String inviteCode,
    required String membershipId,
    required bool acceptedRules,
  });

  Future<void> updateDraftFund({
    required String fundId,
    required String name,
    required int instalmentPaise,
    required int totalShares,
    required int dueDay,
  });

  Future<void> deleteDraftFund(String fundId);
  Future<void> deleteFund(String fundId);
  Future<void> removeDraftMember(String fundId, String membershipId);

  Future<void> updateHostUpiDetails({
    required String fundId,
    required String? upiId,
    required String? payeeName,
    Uint8List? qrBytes,
    bool clearQr = false,
  });

  Future<String?> getHostQrSignedUrl(String qrPath);
}

/// Supabase-backed implementation using Phase 3 SECURITY DEFINER RPCs.
class SupabaseFundRepository implements FundRepository {
  SupabaseFundRepository({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;
  final Map<String, String> _cachedInviteCodes = {};

  String get _uid => _client.auth.currentUser?.id ?? '';

  @override
  Future<List<Fund>> listMyFunds() async {
    final rows = await _client
        .from('funds')
        .select()
        .neq('status', 'deleted')
        .order('created_at', ascending: false);

    return (rows as List<dynamic>)
        .map((row) => _mapFund(row as Map<String, dynamic>))
        .toList(growable: false);
  }

  @override
  Future<FundDetail> getFundDetail(String fundId) async {
    final fundRow = await _client
        .from('funds')
        .select()
        .eq('id', fundId)
        .single();
    final fund = _mapFund(fundRow);

    final memRows = await _client
        .from('memberships')
        .select('*, profiles(display_name)')
        .eq('fund_id', fundId)
        .order('created_at');

    final shareRows = await _client
        .from('shares')
        .select('membership_id')
        .eq('fund_id', fundId);

    final shareCounts = <String, int>{};
    for (final row in (shareRows as List<dynamic>)) {
      final membershipId =
          (row as Map<String, dynamic>)['membership_id'] as String;
      shareCounts[membershipId] = (shareCounts[membershipId] ?? 0) + 1;
    }

    final members = (memRows as List<dynamic>)
        .map((raw) {
          final row = raw as Map<String, dynamic>;
          final profile = row['profiles'] as Map<String, dynamic>?;
          final guestName = (row['guest_name'] as String?)?.trim() ?? '';
          final profileName =
              (profile?['display_name'] as String?)?.trim() ?? '';
          final displayName = guestName.isNotEmpty
              ? guestName
              : (profileName.isNotEmpty ? profileName : 'Member');

          final id = row['id'] as String;
          return FundMember(
            id: id,
            fundId: row['fund_id'] as String,
            userId: row['user_id'] as String?,
            displayName: displayName,
            role: FundRole.fromString(row['role'] as String),
            status: MembershipStatus.fromString(row['status'] as String),
            requestedShares: (row['requested_shares'] as num?)?.toInt() ?? 1,
            allocatedShares: shareCounts[id] ?? 0,
            acceptedRulesAt: row['accepted_rules_at'] != null
                ? DateTime.parse(row['accepted_rules_at'] as String)
                : null,
          );
        })
        .toList(growable: false);

    return FundDetail(
      fund: fund,
      members: members,
      currentUserId: _uid,
      latestInviteCode:
          _cachedInviteCodes[fundId] ?? await _loadSavedInviteCode(fundId),
    );
  }

  Future<String?> _loadSavedInviteCode(String fundId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('orbit_invite_$fundId');
      if (saved != null) _cachedInviteCodes[fundId] = saved;
      return saved;
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveInviteCode(String fundId, String code) async {
    _cachedInviteCodes[fundId] = code;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('orbit_invite_$fundId', code);
    } catch (_) {}
  }

  @override
  Future<({String fundId, String inviteCode})> createFund({
    required String name,
    required int instalmentPaise,
    required int totalShares,
    required int dueDay,
    required int hostShares,
    int maxSharesPerMember = 2,
    CycleFrequency cycleFrequency = CycleFrequency.monthly,
    int? cycleIntervalDays,
    int? totalDurationDays,
  }) async {
    final code = InviteCodeService.generateCode();
    final hash = InviteCodeService.hashCodeValue(code);

    final fundId = await _client.rpc<String>(
      'create_fund',
      params: {
        'p_name': name.trim(),
        'p_instalment_paise': instalmentPaise,
        'p_total_shares': totalShares,
        'p_due_day': dueDay,
        'p_invite_hash': hash,
        'p_host_shares': hostShares,
        'p_max_shares_per_member': maxSharesPerMember,
        'p_cycle_frequency': cycleFrequency.apiValue,
        'p_cycle_interval_days': cycleIntervalDays,
        'p_total_duration_days': totalDurationDays,
      },
    );

    await _saveInviteCode(fundId, code);
    return (fundId: fundId, inviteCode: code);
  }

  @override
  Future<String> resetInviteCode(String fundId) async {
    final code = InviteCodeService.generateCode();
    final hash = InviteCodeService.hashCodeValue(code);
    await _client.rpc<void>(
      'reset_invite_code',
      params: {'p_fund_id': fundId, 'p_new_invite_hash': hash},
    );
    await _saveInviteCode(fundId, code);
    return code;
  }

  @override
  Future<String> joinWithCode({
    required String inviteCode,
    required int shareCount,
    required bool acceptedRules,
  }) async {
    final hash = InviteCodeService.hashCodeValue(inviteCode);
    return _client.rpc<String>(
      'join_fund_by_code',
      params: {
        'p_invite_hash': hash,
        'p_share_count': shareCount,
        'p_accept_rules': acceptedRules,
      },
    );
  }

  @override
  Future<void> approveMembership(String fundId, String membershipId) async {
    await _client.rpc<void>(
      'approve_membership',
      params: {'p_membership_id': membershipId},
    );
  }

  @override
  Future<void> rejectMembership(String fundId, String membershipId) async {
    await _client.rpc<void>(
      'reject_membership',
      params: {'p_membership_id': membershipId},
    );
  }

  @override
  Future<void> addGuestMember({
    required String fundId,
    required String guestName,
    required int shareCount,
  }) async {
    await _client.rpc<String>(
      'add_guest_member',
      params: {
        'p_fund_id': fundId,
        'p_guest_name': guestName.trim(),
        'p_share_count': shareCount,
      },
    );
  }

  @override
  Future<void> acceptRules(String fundId) async {
    await _client.rpc<void>('accept_fund_rules', params: {'p_fund_id': fundId});
  }

  @override
  Future<void> startFund(String fundId) async {
    await _client.rpc<void>('start_fund', params: {'p_fund_id': fundId});
  }

  @override
  Future<void> setCoHost(
    String fundId,
    String membershipId,
    bool isCoHost,
  ) async {
    await _client.rpc<void>(
      'set_co_host',
      params: {'p_membership_id': membershipId, 'p_is_co_host': isCoHost},
    );
  }

  @override
  Future<void> transferHost(String fundId, String newHostMembershipId) async {
    await _client.rpc<void>(
      'transfer_host',
      params: {'p_new_host_membership_id': newHostMembershipId},
    );
  }

  @override
  Future<List<({String membershipId, String guestName, int shareCount})>>
  listUnclaimedGuests(String inviteCode) async {
    final hash = InviteCodeService.hashCodeValue(inviteCode);
    final rows = await _client.rpc<List<dynamic>>(
      'list_unclaimed_guests',
      params: {'p_invite_hash': hash},
    );
    return rows
        .map((raw) {
          final r = raw as Map<String, dynamic>;
          return (
            membershipId: r['membership_id'] as String,
            guestName: (r['guest_name'] as String?) ?? 'Guest',
            shareCount: (r['share_count'] as num?)?.toInt() ?? 1,
          );
        })
        .toList(growable: false);
  }

  @override
  Future<String> claimGuestSeat({
    required String inviteCode,
    required String membershipId,
    required bool acceptedRules,
  }) async {
    final hash = InviteCodeService.hashCodeValue(inviteCode);
    return _client.rpc<String>(
      'claim_guest_seat',
      params: {
        'p_invite_hash': hash,
        'p_membership_id': membershipId,
        'p_accept_rules': acceptedRules,
      },
    );
  }

  @override
  Future<void> updateDraftFund({
    required String fundId,
    required String name,
    required int instalmentPaise,
    required int totalShares,
    required int dueDay,
  }) async {
    await _client.rpc<void>(
      'update_draft_fund',
      params: {
        'p_fund_id': fundId,
        'p_name': name.trim(),
        'p_instalment_paise': instalmentPaise,
        'p_total_shares': totalShares,
        'p_due_day': dueDay,
      },
    );
  }

  @override
  Future<void> deleteDraftFund(String fundId) async {
    await _client.rpc<void>('delete_draft_fund', params: {'p_fund_id': fundId});
  }

  @override
  Future<void> deleteFund(String fundId) async {
    await _client.rpc<void>('delete_fund', params: {'p_fund_id': fundId});
  }

  @override
  Future<void> removeDraftMember(String fundId, String membershipId) async {
    await _client.rpc<void>(
      'remove_draft_member',
      params: {'p_membership_id': membershipId},
    );
  }

  Fund _mapFund(Map<String, dynamic> row) {
    return Fund(
      id: row['id'] as String,
      name: row['name'] as String,
      status: FundStatus.fromString(row['status'] as String),
      instalmentPaise: (row['instalment_paise'] as num).toInt(),
      totalShares: (row['total_shares'] as num).toInt(),
      dueDay: (row['due_day'] as num).toInt(),
      maxSharesPerMember: (row['max_shares_per_member'] as num?)?.toInt() ?? 2,
      cycleFrequency: CycleFrequency.fromString(
        (row['cycle_frequency'] as String?) ?? 'monthly',
      ),
      cycleIntervalDays: (row['cycle_interval_days'] as num?)?.toInt(),
      totalDurationDays: (row['total_duration_days'] as num?)?.toInt(),
      createdBy: row['created_by'] as String,
      startedAt: row['started_at'] != null
          ? DateTime.parse(row['started_at'] as String)
          : null,
      hostUpiId: row['host_upi_id'] as String?,
      hostPayeeName: row['host_payee_name'] as String?,
      hostQrPath: row['host_qr_path'] as String?,
    );
  }

  @override
  Future<void> updateHostUpiDetails({
    required String fundId,
    required String? upiId,
    required String? payeeName,
    Uint8List? qrBytes,
    bool clearQr = false,
  }) async {
    String? qrPath;
    if (!clearQr) {
      if (qrBytes != null && qrBytes.isNotEmpty) {
        if (qrBytes.length > 5 * 1024 * 1024) {
          throw ArgumentError('QR image must be 5 MB or smaller.');
        }
        final ext = _detectQrExt(qrBytes);
        if (ext == null) {
          throw ArgumentError('Upload a JPG, PNG, or WebP QR image.');
        }
        final ts = DateTime.now().millisecondsSinceEpoch;
        qrPath = '$fundId/qr-$ts.$ext';
        await _client.storage
            .from('upi-qrs')
            .uploadBinary(
              qrPath,
              qrBytes,
              fileOptions: const FileOptions(upsert: false),
            );
      } else {
        final detail = await getFundDetail(fundId);
        qrPath = detail.fund.hostQrPath;
      }
    }

    await _client.rpc<void>(
      'update_host_upi_details',
      params: {
        'p_fund_id': fundId,
        'p_upi_id': upiId?.trim(),
        'p_payee_name': payeeName?.trim(),
        'p_qr_path': upiId == null || upiId.trim().isEmpty ? null : qrPath,
      },
    );
  }

  @override
  Future<String?> getHostQrSignedUrl(String qrPath) async {
    return _client.storage.from('upi-qrs').createSignedUrl(qrPath, 300);
  }

  @override
  Stream<List<Fund>> watchMyFunds() {
    late StreamController<List<Fund>> controller;
    RealtimeChannel? channel;
    Timer? debounce;

    Future<void> emitLatest() async {
      if (controller.isClosed) return;
      try {
        final list = await listMyFunds();
        if (!controller.isClosed) controller.add(list);
      } catch (e, st) {
        if (!controller.isClosed) controller.addError(e, st);
      }
    }

    void scheduleRefresh() {
      debounce?.cancel();
      debounce = Timer(const Duration(milliseconds: 120), emitLatest);
    }

    controller = StreamController<List<Fund>>(
      onListen: () {
        emitLatest();
        channel = _client
            .channel('my-funds-${_uid.isEmpty ? 'anon' : _uid}')
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'funds',
              callback: (_) => scheduleRefresh(),
            )
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'memberships',
              callback: (_) => scheduleRefresh(),
            )
            .subscribe((status, [error]) {
              if (status == RealtimeSubscribeStatus.channelError ||
                  status == RealtimeSubscribeStatus.timedOut) {
                scheduleRefresh();
              }
            });
      },
      onCancel: () {
        debounce?.cancel();
        channel?.unsubscribe();
        controller.close();
      },
    );

    return controller.stream;
  }

  @override
  Stream<FundDetail> watchFundDetail(String fundId) {
    late StreamController<FundDetail> controller;
    RealtimeChannel? channel;
    Timer? debounce;

    Future<void> emitLatest() async {
      if (controller.isClosed) return;
      try {
        final detail = await getFundDetail(fundId);
        if (!controller.isClosed) controller.add(detail);
      } catch (e, st) {
        if (!controller.isClosed) controller.addError(e, st);
      }
    }

    void scheduleRefresh() {
      debounce?.cancel();
      debounce = Timer(const Duration(milliseconds: 120), emitLatest);
    }

    controller = StreamController<FundDetail>(
      onListen: () {
        emitLatest();
        channel = _client
            .channel('fund-lobby-$fundId')
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'funds',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'id',
                value: fundId,
              ),
              callback: (_) => scheduleRefresh(),
            )
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'memberships',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'fund_id',
                value: fundId,
              ),
              callback: (_) => scheduleRefresh(),
            )
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'shares',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'fund_id',
                value: fundId,
              ),
              callback: (_) => scheduleRefresh(),
            )
            .subscribe((status, [error]) {
              if (status == RealtimeSubscribeStatus.channelError ||
                  status == RealtimeSubscribeStatus.timedOut) {
                scheduleRefresh();
              }
            });
      },
      onCancel: () {
        debounce?.cancel();
        channel?.unsubscribe();
        controller.close();
      },
    );

    return controller.stream;
  }

  static String? _detectQrExt(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
    }
    return null;
  }
}

/// In-memory repository for local preview mode and unit/widget testing.
/// Enforces the exact same server rules as the Postgres RPCs.
class LocalPreviewFundRepository implements FundRepository {
  LocalPreviewFundRepository({
    required this._currentUserIdProvider,
    required this._currentUserNameProvider,
  });

  final String Function() _currentUserIdProvider;
  final String Function() _currentUserNameProvider;

  final Map<String, Fund> _funds = {};
  final Map<String, String> _inviteHashes = {};
  final Map<String, String> _inviteCodes = {};
  final Map<String, List<FundMember>> _members = {};
  final StreamController<void> _changes = StreamController<void>.broadcast();
  int _seq = 0;

  @override
  Stream<List<Fund>> watchMyFunds() async* {
    yield await listMyFunds();
    await for (final _ in _changes.stream) {
      yield await listMyFunds();
    }
  }

  @override
  Stream<FundDetail> watchFundDetail(String fundId) async* {
    yield await getFundDetail(fundId);
    await for (final _ in _changes.stream) {
      if (_funds.containsKey(fundId)) {
        yield await getFundDetail(fundId);
      }
    }
  }

  String _nextId(String prefix) => '$prefix-${++_seq}';

  @override
  Future<List<Fund>> listMyFunds() async {
    final uid = _currentUserIdProvider();
    return _funds.values
        .where((f) {
          final mems = _members[f.id] ?? const [];
          return mems.any((m) => m.userId == uid);
        })
        .toList(growable: false)
        .reversed
        .toList(growable: false);
  }

  @override
  Future<FundDetail> getFundDetail(String fundId) async {
    final fund = _funds[fundId];
    if (fund == null) throw StateError('Fund not found.');
    return FundDetail(
      fund: fund,
      members: List.unmodifiable(_members[fundId] ?? const []),
      currentUserId: _currentUserIdProvider(),
      latestInviteCode: _inviteCodes[fundId],
    );
  }

  @override
  Future<({String fundId, String inviteCode})> createFund({
    required String name,
    required int instalmentPaise,
    required int totalShares,
    required int dueDay,
    required int hostShares,
    int maxSharesPerMember = 2,
    CycleFrequency cycleFrequency = CycleFrequency.monthly,
    int? cycleIntervalDays,
    int? totalDurationDays,
  }) async {
    if (name.trim().isEmpty) throw ArgumentError('Fund name is required.');
    if (instalmentPaise <= 0) throw ArgumentError('Instalment must be > 0.');
    if (totalShares < 2) throw ArgumentError('At least 2 shares required.');
    if (dueDay < 1 || dueDay > 28) {
      throw ArgumentError('Monthly payment day must be between 1 and 28.');
    }
    if (maxSharesPerMember < 1 || maxSharesPerMember > totalShares) {
      throw ArgumentError('Max shares per person must be 1 to $totalShares.');
    }
    if (hostShares < 1 || hostShares > maxSharesPerMember) {
      throw ArgumentError('Host shares must be 1 to $maxSharesPerMember.');
    }

    final uid = _currentUserIdProvider();
    final userName = _currentUserNameProvider().trim();
    final fundId = _nextId('fund');
    final code = InviteCodeService.generateCode();

    _funds[fundId] = Fund(
      id: fundId,
      name: name.trim(),
      status: FundStatus.draft,
      instalmentPaise: instalmentPaise,
      totalShares: totalShares,
      dueDay: dueDay,
      maxSharesPerMember: maxSharesPerMember,
      cycleFrequency: cycleFrequency,
      cycleIntervalDays: cycleIntervalDays,
      totalDurationDays: totalDurationDays,
      createdBy: uid,
    );
    _inviteCodes[fundId] = code;
    _inviteHashes[fundId] = InviteCodeService.hashCodeValue(code);
    _members[fundId] = [
      FundMember(
        id: _nextId('mem'),
        fundId: fundId,
        userId: uid,
        displayName: userName.isEmpty ? 'Host' : userName,
        role: FundRole.host,
        status: MembershipStatus.approved,
        requestedShares: hostShares,
        allocatedShares: hostShares,
        acceptedRulesAt: DateTime.now(),
      ),
    ];

    return (fundId: fundId, inviteCode: code);
  }

  @override
  Future<String> resetInviteCode(String fundId) async {
    final detail = await getFundDetail(fundId);
    if (!detail.isCurrentUserHost) {
      throw StateError('Only host or co-host can reset invite code.');
    }
    final code = InviteCodeService.generateCode();
    _inviteCodes[fundId] = code;
    _inviteHashes[fundId] = InviteCodeService.hashCodeValue(code);
    return code;
  }

  @override
  Future<String> joinWithCode({
    required String inviteCode,
    required int shareCount,
    required bool acceptedRules,
  }) async {
    if (!acceptedRules) {
      throw StateError('You must accept the fund rules before joining.');
    }
    final hash = InviteCodeService.hashCodeValue(inviteCode);
    String? matchedFundId;
    for (final entry in _inviteHashes.entries) {
      if (entry.value == hash) {
        matchedFundId = entry.key;
        break;
      }
    }
    if (matchedFundId == null) throw StateError('Invalid invite code.');

    final fund = _funds[matchedFundId]!;
    if (fund.isLocked) throw StateError('This fund has already started.');
    if (shareCount < 1 || shareCount > fund.maxSharesPerMember) {
      throw ArgumentError(
        'Share count must be 1 or ${fund.maxSharesPerMember}.',
      );
    }

    final uid = _currentUserIdProvider();
    final mems = _members[matchedFundId]!;
    if (mems.any((m) => m.userId == uid)) return matchedFundId;

    final userName = _currentUserNameProvider().trim();
    mems.add(
      FundMember(
        id: _nextId('mem'),
        fundId: matchedFundId,
        userId: uid,
        displayName: userName.isEmpty ? 'Member' : userName,
        role: FundRole.member,
        status: MembershipStatus.pending,
        requestedShares: shareCount,
        allocatedShares: 0,
        acceptedRulesAt: DateTime.now(),
      ),
    );
    return matchedFundId;
  }

  @override
  Future<void> approveMembership(String fundId, String membershipId) async {
    final detail = await getFundDetail(fundId);
    if (!detail.isCurrentUserHost) {
      throw StateError('Only host or co-host can approve members.');
    }
    if (detail.fund.isLocked) {
      throw StateError('Cannot approve members after fund has started.');
    }

    final mems = _members[fundId]!;
    final index = mems.indexWhere((m) => m.id == membershipId);
    if (index == -1) throw StateError('Membership not found.');
    final target = mems[index];
    if (target.status == MembershipStatus.approved) return;

    if (detail.filledShares + target.requestedShares >
        detail.fund.totalShares) {
      throw StateError('Not enough remaining shares in this fund.');
    }

    mems[index] = FundMember(
      id: target.id,
      fundId: target.fundId,
      userId: target.userId,
      displayName: target.displayName,
      role: target.role,
      status: MembershipStatus.approved,
      requestedShares: target.requestedShares,
      allocatedShares: target.requestedShares,
      acceptedRulesAt: target.acceptedRulesAt,
    );
    _emitChange();
  }

  @override
  Future<void> rejectMembership(String fundId, String membershipId) async {
    final detail = await getFundDetail(fundId);
    if (!detail.isCurrentUserHost) {
      throw StateError('Only host or co-host can reject members.');
    }
    final mems = _members[fundId]!;
    final index = mems.indexWhere((m) => m.id == membershipId);
    if (index == -1) throw StateError('Membership not found.');
    final target = mems[index];
    if (target.role == FundRole.host) {
      throw StateError('Cannot reject the host.');
    }
    mems[index] = FundMember(
      id: target.id,
      fundId: target.fundId,
      userId: target.userId,
      displayName: target.displayName,
      role: target.role,
      status: MembershipStatus.rejected,
      requestedShares: target.requestedShares,
      allocatedShares: 0,
      acceptedRulesAt: target.acceptedRulesAt,
    );
    _emitChange();
  }

  @override
  Future<void> addGuestMember({
    required String fundId,
    required String guestName,
    required int shareCount,
  }) async {
    final detail = await getFundDetail(fundId);
    if (!detail.isCurrentUserHost) {
      throw StateError('Only host or co-host can add guest members.');
    }
    if (detail.fund.isLocked) {
      throw StateError('Cannot add guests after fund has started.');
    }
    if (guestName.trim().isEmpty) {
      throw ArgumentError('Guest name is required.');
    }
    if (shareCount < 1 || shareCount > detail.fund.maxSharesPerMember) {
      throw ArgumentError('Share count must be 1 or 2.');
    }
    if (detail.filledShares + shareCount > detail.fund.totalShares) {
      throw StateError('Not enough remaining shares in this fund.');
    }

    _members[fundId]!.add(
      FundMember(
        id: _nextId('mem'),
        fundId: fundId,
        displayName: guestName.trim(),
        role: FundRole.guest,
        status: MembershipStatus.approved,
        requestedShares: shareCount,
        allocatedShares: shareCount,
      ),
    );
  }

  @override
  Future<void> acceptRules(String fundId) async {
    final uid = _currentUserIdProvider();
    final mems = _members[fundId];
    if (mems == null) throw StateError('Fund not found.');
    final index = mems.indexWhere((m) => m.userId == uid);
    if (index == -1) throw StateError('Membership not found.');
    final target = mems[index];
    mems[index] = FundMember(
      id: target.id,
      fundId: target.fundId,
      userId: target.userId,
      displayName: target.displayName,
      role: target.role,
      status: target.status,
      requestedShares: target.requestedShares,
      allocatedShares: target.allocatedShares,
      acceptedRulesAt: target.acceptedRulesAt ?? DateTime.now(),
    );
  }

  @override
  Future<void> startFund(String fundId) async {
    final detail = await getFundDetail(fundId);
    if (!detail.isCurrentUserHost) {
      throw StateError('Only host or co-host can start the fund.');
    }
    if (detail.fund.isLocked) {
      throw StateError('Fund has already started.');
    }
    if (detail.filledShares != detail.fund.totalShares) {
      throw StateError(
        'All ${detail.fund.totalShares} shares must be filled before starting.',
      );
    }
    if (!detail.allAccountMembersAcceptedRules) {
      throw StateError('All members must accept the rules before starting.');
    }

    final fund = detail.fund;
    _funds[fundId] = Fund(
      id: fund.id,
      name: fund.name,
      status: FundStatus.active,
      instalmentPaise: fund.instalmentPaise,
      totalShares: fund.totalShares,
      dueDay: fund.dueDay,
      maxSharesPerMember: fund.maxSharesPerMember,
      cycleFrequency: fund.cycleFrequency,
      cycleIntervalDays: fund.cycleIntervalDays,
      totalDurationDays: fund.totalDurationDays,
      createdBy: fund.createdBy,
      startedAt: DateTime.now(),
    );
  }

  @override
  Future<void> setCoHost(
    String fundId,
    String membershipId,
    bool isCoHost,
  ) async {
    final detail = await getFundDetail(fundId);
    if (detail.currentMember?.role != FundRole.host) {
      throw StateError('Only the host can name a co-host.');
    }
    final mems = _members[fundId]!;
    final idx = mems.indexWhere((m) => m.id == membershipId);
    if (idx == -1) throw StateError('Membership not found.');
    final target = mems[idx];
    if (target.isGuest || target.status != MembershipStatus.approved) {
      throw StateError('Co-host must be an approved member with an account.');
    }
    mems[idx] = FundMember(
      id: target.id,
      fundId: target.fundId,
      userId: target.userId,
      displayName: target.displayName,
      role: isCoHost ? FundRole.coHost : FundRole.member,
      status: target.status,
      requestedShares: target.requestedShares,
      allocatedShares: target.allocatedShares,
      acceptedRulesAt: target.acceptedRulesAt,
    );
  }

  @override
  Future<void> transferHost(String fundId, String newHostMembershipId) async {
    final detail = await getFundDetail(fundId);
    final caller = detail.currentMember;
    if (caller == null || caller.role != FundRole.host) {
      throw StateError('Only the host can transfer host.');
    }
    final mems = _members[fundId]!;
    final callerIdx = mems.indexWhere((m) => m.id == caller.id);
    final targetIdx = mems.indexWhere((m) => m.id == newHostMembershipId);
    if (targetIdx == -1) throw StateError('Target membership not found.');
    final target = mems[targetIdx];
    if (target.isGuest || target.status != MembershipStatus.approved) {
      throw StateError('New host must be an approved member with an account.');
    }
    mems[callerIdx] = FundMember(
      id: caller.id,
      fundId: caller.fundId,
      userId: caller.userId,
      displayName: caller.displayName,
      role: FundRole.coHost,
      status: caller.status,
      requestedShares: caller.requestedShares,
      allocatedShares: caller.allocatedShares,
      acceptedRulesAt: caller.acceptedRulesAt,
    );
    mems[targetIdx] = FundMember(
      id: target.id,
      fundId: target.fundId,
      userId: target.userId,
      displayName: target.displayName,
      role: FundRole.host,
      status: target.status,
      requestedShares: target.requestedShares,
      allocatedShares: target.allocatedShares,
      acceptedRulesAt: target.acceptedRulesAt,
    );
  }

  @override
  Future<List<({String membershipId, String guestName, int shareCount})>>
  listUnclaimedGuests(String inviteCode) async {
    final hash = InviteCodeService.hashCodeValue(inviteCode);
    String? matchedFundId;
    for (final entry in _inviteHashes.entries) {
      if (entry.value == hash) {
        matchedFundId = entry.key;
        break;
      }
    }
    if (matchedFundId == null) throw StateError('Invalid invite code.');
    return (_members[matchedFundId] ?? const [])
        .where((m) => m.isGuest && m.status == MembershipStatus.approved)
        .map(
          (m) => (
            membershipId: m.id,
            guestName: m.displayName,
            shareCount: m.allocatedShares,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<String> claimGuestSeat({
    required String inviteCode,
    required String membershipId,
    required bool acceptedRules,
  }) async {
    if (!acceptedRules) {
      throw StateError('You must accept the fund rules to claim a seat.');
    }
    final hash = InviteCodeService.hashCodeValue(inviteCode);
    String? matchedFundId;
    for (final entry in _inviteHashes.entries) {
      if (entry.value == hash) {
        matchedFundId = entry.key;
        break;
      }
    }
    if (matchedFundId == null) throw StateError('Invalid invite code.');

    final uid = _currentUserIdProvider();
    final mems = _members[matchedFundId]!;
    final idx = mems.indexWhere((m) => m.id == membershipId && m.isGuest);
    if (idx == -1) throw StateError('Guest seat not found.');
    final target = mems[idx];
    final userName = _currentUserNameProvider().trim();

    mems[idx] = FundMember(
      id: target.id,
      fundId: target.fundId,
      userId: uid,
      displayName: userName.isEmpty ? target.displayName : userName,
      role: FundRole.member,
      status: MembershipStatus.approved,
      requestedShares: target.requestedShares,
      allocatedShares: target.allocatedShares,
      acceptedRulesAt: DateTime.now(),
    );
    return matchedFundId;
  }

  @override
  Future<void> updateDraftFund({
    required String fundId,
    required String name,
    required int instalmentPaise,
    required int totalShares,
    required int dueDay,
  }) async {
    final detail = await getFundDetail(fundId);
    if (!detail.isCurrentUserHost) {
      throw StateError('Only host or co-host can edit this fund.');
    }
    if (detail.fund.isLocked) {
      throw StateError('Rules are locked once the fund has started.');
    }
    if (totalShares < max(2, detail.filledShares)) {
      throw StateError(
        'Total shares cannot be less than allocated shares (${detail.filledShares}).',
      );
    }
    _funds[fundId] = Fund(
      id: detail.fund.id,
      name: name.trim(),
      status: detail.fund.status,
      instalmentPaise: instalmentPaise,
      totalShares: totalShares,
      dueDay: dueDay,
      maxSharesPerMember: detail.fund.maxSharesPerMember,
      cycleFrequency: detail.fund.cycleFrequency,
      cycleIntervalDays: detail.fund.cycleIntervalDays,
      totalDurationDays: detail.fund.totalDurationDays,
      createdBy: detail.fund.createdBy,
      startedAt: detail.fund.startedAt,
    );
  }

  @override
  Future<void> deleteDraftFund(String fundId) async {
    final detail = await getFundDetail(fundId);
    if (!detail.isCurrentUserHost) {
      throw StateError('Only host or co-host can delete this fund.');
    }
    if (detail.fund.isLocked) {
      throw StateError('Cannot delete a fund after it has started.');
    }
    _funds.remove(fundId);
    _members.remove(fundId);
    _inviteCodes.remove(fundId);
    _inviteHashes.remove(fundId);
  }

  @override
  Future<void> deleteFund(String fundId) async {
    final detail = await getFundDetail(fundId);
    if (detail.fund.status == FundStatus.draft) {
      await deleteDraftFund(fundId);
      return;
    }
    if (detail.currentMember?.role != FundRole.host) {
      throw StateError(
        'Only the fund host can delete an active or completed fund.',
      );
    }
    _funds.remove(fundId);
    _members.remove(fundId);
    _inviteCodes.remove(fundId);
    _inviteHashes.remove(fundId);
  }

  @override
  Future<void> removeDraftMember(String fundId, String membershipId) async {
    final detail = await getFundDetail(fundId);
    if (!detail.isCurrentUserHost) {
      throw StateError('Only host or co-host can remove members.');
    }
    if (detail.fund.isLocked) {
      throw StateError('Cannot remove members after fund has started.');
    }
    _members[fundId]?.removeWhere(
      (m) => m.id == membershipId && m.role != FundRole.host,
    );
  }

  /// Helper for testing rule-lock enforcement in local mode.
  void updateDraftRules(
    String fundId, {
    int? instalmentPaise,
    int? totalShares,
    int? dueDay,
  }) {
    final fund = _funds[fundId];
    if (fund == null) throw StateError('Fund not found.');
    if (fund.isLocked) {
      throw StateError(
        'Fund rules (amount, share count, due day) are locked after start.',
      );
    }
    _funds[fundId] = Fund(
      id: fund.id,
      name: fund.name,
      status: fund.status,
      instalmentPaise: instalmentPaise ?? fund.instalmentPaise,
      totalShares: max(2, totalShares ?? fund.totalShares),
      dueDay: dueDay ?? fund.dueDay,
      maxSharesPerMember: fund.maxSharesPerMember,
      createdBy: fund.createdBy,
      startedAt: fund.startedAt,
    );
  }

  /// Applies an approved active-fund edit in local preview mode.
  void applyActiveFundEdit({
    required String fundId,
    required String name,
    required int instalmentPaise,
    required int dueDay,
    required int totalDurationDays,
  }) {
    final fund = _funds[fundId];
    if (fund == null) throw StateError('Fund not found.');
    _funds[fundId] = Fund(
      id: fund.id,
      name: name,
      status: fund.status,
      instalmentPaise: instalmentPaise,
      totalShares: fund.totalShares,
      dueDay: dueDay,
      maxSharesPerMember: fund.maxSharesPerMember,
      createdBy: fund.createdBy,
      cycleFrequency: fund.cycleFrequency,
      cycleIntervalDays: fund.cycleIntervalDays,
      totalDurationDays: totalDurationDays,
      startedAt: fund.startedAt,
      hostUpiId: fund.hostUpiId,
      hostPayeeName: fund.hostPayeeName,
      hostQrPath: fund.hostQrPath,
    );
  }

  @override
  Future<void> updateHostUpiDetails({
    required String fundId,
    required String? upiId,
    required String? payeeName,
    Uint8List? qrBytes,
    bool clearQr = false,
  }) async {
    final detail = await getFundDetail(fundId);
    if (!detail.isCurrentUserHost) {
      throw StateError('Only host or co-host can update UPI payment details.');
    }
    final cleanUpi = upiId?.trim();
    final cleanName = payeeName?.trim();
    if (cleanUpi != null && cleanUpi.isNotEmpty) {
      if (!UpiPayBridgeHelper.isValidUpiId(cleanUpi)) {
        throw ArgumentError('Enter a valid UPI ID (for example, name@bank).');
      }
      if (cleanName == null || cleanName.isEmpty) {
        throw ArgumentError('Payee display name is required.');
      }
    }
    final fund = _funds[fundId]!;
    _funds[fundId] = Fund(
      id: fund.id,
      name: fund.name,
      status: fund.status,
      instalmentPaise: fund.instalmentPaise,
      totalShares: fund.totalShares,
      dueDay: fund.dueDay,
      maxSharesPerMember: fund.maxSharesPerMember,
      createdBy: fund.createdBy,
      cycleFrequency: fund.cycleFrequency,
      cycleIntervalDays: fund.cycleIntervalDays,
      totalDurationDays: fund.totalDurationDays,
      startedAt: fund.startedAt,
      hostUpiId: (cleanUpi == null || cleanUpi.isEmpty) ? null : cleanUpi,
      hostPayeeName: (cleanUpi == null || cleanUpi.isEmpty) ? null : cleanName,
      hostQrPath: clearQr || (cleanUpi == null || cleanUpi.isEmpty)
          ? null
          : (qrBytes != null && qrBytes.isNotEmpty
                ? '$fundId/qr-${DateTime.now().millisecondsSinceEpoch}.png'
                : fund.hostQrPath),
    );
  }

  @override
  Future<String?> getHostQrSignedUrl(String qrPath) async => null;

  void _emitChange() {
    if (!_changes.isClosed) _changes.add(null);
  }
}
