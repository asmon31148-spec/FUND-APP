import 'dart:async';

import 'package:mandli/data/repositories/fund_repository.dart';
import 'package:mandli/domain/models/fund.dart';
import 'package:mandli/domain/models/ledger.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Contract for Phase 4 payments, confirmation, rejection, reversal, and realtime updates.
abstract interface class LedgerRepository {
  Future<FundLedgerSnapshot> getFundLedger(String fundId);
  Stream<FundLedgerSnapshot> watchFundLedger(String fundId);

  Future<void> claimPayment({
    required String fundId,
    required String cycleId,
    required String shareId,
    required String reference,
  });

  Future<void> confirmPayment({
    required String fundId,
    required String paymentId,
  });

  Future<void> rejectPayment({
    required String fundId,
    required String paymentId,
    required String reason,
  });

  Future<void> reversePayment({
    required String fundId,
    required String paymentId,
    required String reason,
  });
}

class SupabaseLedgerRepository implements LedgerRepository {
  SupabaseLedgerRepository({
    required this._fundRepository,
    SupabaseClient? client,
  }) : _client = client ?? Supabase.instance.client;

  final FundRepository _fundRepository;
  final SupabaseClient _client;

  @override
  Future<FundLedgerSnapshot> getFundLedger(String fundId) async {
    final detail = await _fundRepository.getFundDetail(fundId);
    final memberMap = {for (final m in detail.members) m.id: m};
    final userNameMap = {
      for (final m in detail.members)
        if (m.userId != null) m.userId!: m.displayName,
    };

    final cycleRows = await _client
        .from('cycles')
        .select()
        .eq('fund_id', fundId)
        .order('number');

    final cycles = (cycleRows as List<dynamic>).map((raw) {
      final r = raw as Map<String, dynamic>;
      return FundCycle(
        id: r['id'] as String,
        fundId: r['fund_id'] as String,
        number: (r['number'] as num).toInt(),
        dueDate: DateTime.parse(r['due_date'] as String),
        status: CycleStatus.fromString(r['status'] as String),
      );
    }).toList(growable: false);

    FundCycle? activeCycle;
    for (final c in cycles) {
      if (c.status != CycleStatus.closed) {
        activeCycle = c;
        break;
      }
    }
    activeCycle ??= cycles.isNotEmpty ? cycles.last : null;

    var payments = <SharePayment>[];
    if (activeCycle != null) {
      final payRows = await _client
          .from('payments')
          .select('*, shares(membership_id)')
          .eq('cycle_id', activeCycle.id);

      payments = (payRows as List<dynamic>).map((raw) {
        final r = raw as Map<String, dynamic>;
        final share = r['shares'] as Map<String, dynamic>?;
        final membershipId = (share?['membership_id'] as String?) ?? '';
        final member = memberMap[membershipId];

        return SharePayment(
          id: r['id'] as String,
          fundId: r['fund_id'] as String,
          cycleId: r['cycle_id'] as String,
          shareId: r['share_id'] as String,
          membershipId: membershipId,
          memberName: member?.displayName ?? 'Member',
          memberUserId: member?.userId,
          isGuest: member?.isGuest ?? true,
          status: PaymentStatus.fromString(r['status'] as String),
          source: (r['source'] as String?) ?? 'member',
          reference: r['reference'] as String?,
          rejectionReason: r['rejection_reason'] as String?,
          confirmedAt: r['confirmed_at'] != null
              ? DateTime.parse(r['confirmed_at'] as String)
              : null,
        );
      }).toList(growable: false);
    }

    final auditRows = await _client
        .from('audit_log')
        .select()
        .eq('fund_id', fundId)
        .order('created_at', ascending: false)
        .limit(50);

    final auditEntries = (auditRows as List<dynamic>).map((raw) {
      final r = raw as Map<String, dynamic>;
      final actorId = r['actor'] as String?;
      final afterState = r['after_state'] as Map<String, dynamic>?;
      final reason = afterState?['reason'] as String?;
      final ref = afterState?['reference'] as String?;
      final summary = reason ?? (ref != null ? 'ref $ref' : null);

      return AuditEntry(
        id: r['id'] as String,
        fundId: r['fund_id'] as String,
        action: r['action'] as String,
        createdAt: DateTime.parse(r['created_at'] as String),
        actorName: actorId != null ? userNameMap[actorId] : null,
        summary: summary,
      );
    }).toList(growable: false);

    return FundLedgerSnapshot(
      detail: detail,
      cycles: cycles,
      activeCycle: activeCycle,
      payments: payments,
      auditEntries: auditEntries,
    );
  }

  @override
  Stream<FundLedgerSnapshot> watchFundLedger(String fundId) {
    late StreamController<FundLedgerSnapshot> controller;
    RealtimeChannel? channel;

    Future<void> emitLatest() async {
      if (controller.isClosed) return;
      try {
        final snapshot = await getFundLedger(fundId);
        if (!controller.isClosed) controller.add(snapshot);
      } catch (e, st) {
        if (!controller.isClosed) controller.addError(e, st);
      }
    }

    controller = StreamController<FundLedgerSnapshot>(
      onListen: () {
        emitLatest();
        channel = _client
            .channel('fund-ledger-$fundId')
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'payments',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'fund_id',
                value: fundId,
              ),
              callback: (_) => emitLatest(),
            )
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'cycles',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'fund_id',
                value: fundId,
              ),
              callback: (_) => emitLatest(),
            )
            .onPostgresChanges(
              event: PostgresChangeEvent.insert,
              schema: 'public',
              table: 'audit_log',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'fund_id',
                value: fundId,
              ),
              callback: (_) => emitLatest(),
            )
            .subscribe();
      },
      onCancel: () {
        channel?.unsubscribe();
        controller.close();
      },
    );

    return controller.stream;
  }

  @override
  Future<void> claimPayment({
    required String fundId,
    required String cycleId,
    required String shareId,
    required String reference,
  }) async {
    await _client.rpc<void>(
      'claim_payment',
      params: {
        'p_cycle_id': cycleId,
        'p_share_id': shareId,
        'p_reference': reference.trim(),
      },
    );
  }

  @override
  Future<void> confirmPayment({
    required String fundId,
    required String paymentId,
  }) async {
    await _client.rpc<void>(
      'confirm_payment',
      params: {'p_payment_id': paymentId},
    );
  }

  @override
  Future<void> rejectPayment({
    required String fundId,
    required String paymentId,
    required String reason,
  }) async {
    await _client.rpc<void>(
      'reject_payment',
      params: {'p_payment_id': paymentId, 'p_reason': reason.trim()},
    );
  }

  @override
  Future<void> reversePayment({
    required String fundId,
    required String paymentId,
    required String reason,
  }) async {
    await _client.rpc<void>(
      'reverse_payment',
      params: {'p_payment_id': paymentId, 'p_reason': reason.trim()},
    );
  }
}

/// In-memory real-time ledger repository for local preview and unit/widget tests.
class LocalPreviewLedgerRepository implements LedgerRepository {
  LocalPreviewLedgerRepository({
    required this._fundRepository,
    required this._currentUserIdProvider,
  });

  final LocalPreviewFundRepository _fundRepository;
  final String Function() _currentUserIdProvider;

  final Map<String, List<FundCycle>> _cycles = {};
  final Map<String, List<SharePayment>> _payments = {};
  final Map<String, List<AuditEntry>> _audit = {};
  final Map<String, StreamController<FundLedgerSnapshot>> _controllers = {};
  int _seq = 0;

  String _nextId(String prefix) => '$prefix-${++_seq}';

  Future<void> _ensureSeeded(String fundId, FundDetail detail) async {
    if (_cycles.containsKey(fundId) || !detail.fund.isLocked) return;

    final now = DateTime.now();
    final cycles = <FundCycle>[];
    for (var i = 1; i <= detail.fund.totalCycles; i++) {
      cycles.add(
        FundCycle(
          id: _nextId('cycle'),
          fundId: fundId,
          number: i,
          dueDate: DateTime(now.year, now.month + i - 1, detail.fund.dueDay),
          status: CycleStatus.collecting,
        ),
      );
    }
    _cycles[fundId] = cycles;

    final firstCycle = cycles.first;
    final payments = <SharePayment>[];
    for (final mem in detail.approvedMembers) {
      for (var s = 0; s < mem.allocatedShares; s++) {
        payments.add(
          SharePayment(
            id: _nextId('pay'),
            fundId: fundId,
            cycleId: firstCycle.id,
            shareId: _nextId('share-${mem.id}'),
            membershipId: mem.id,
            memberName: mem.displayName,
            memberUserId: mem.userId,
            isGuest: mem.isGuest,
            status: PaymentStatus.due,
            source: 'member',
          ),
        );
      }
    }
    _payments[fundId] = payments;
    _audit[fundId] = [
      AuditEntry(
        id: _nextId('audit'),
        fundId: fundId,
        action: 'fund_started',
        createdAt: now,
        summary: '${detail.fund.totalShares} shares locked',
      ),
    ];
  }

  @override
  Future<FundLedgerSnapshot> getFundLedger(String fundId) async {
    final detail = await _fundRepository.getFundDetail(fundId);
    await _ensureSeeded(fundId, detail);

    final cycles = List<FundCycle>.unmodifiable(_cycles[fundId] ?? const []);
    final activeCycle = cycles.isNotEmpty ? cycles.first : null;
    final payments =
        List<SharePayment>.unmodifiable(_payments[fundId] ?? const []);
    final audit =
        List<AuditEntry>.unmodifiable(_audit[fundId] ?? const []);

    return FundLedgerSnapshot(
      detail: detail,
      cycles: cycles,
      activeCycle: activeCycle,
      payments: payments,
      auditEntries: audit,
    );
  }

  @override
  Stream<FundLedgerSnapshot> watchFundLedger(String fundId) {
    final controller = _controllers.putIfAbsent(
      fundId,
      () => StreamController<FundLedgerSnapshot>.broadcast(),
    );

    getFundLedger(fundId).then((snapshot) {
      if (!controller.isClosed) controller.add(snapshot);
    });

    return controller.stream;
  }

  Future<void> _notify(String fundId) async {
    final controller = _controllers[fundId];
    if (controller != null && !controller.isClosed) {
      controller.add(await getFundLedger(fundId));
    }
  }

  @override
  Future<void> claimPayment({
    required String fundId,
    required String cycleId,
    required String shareId,
    required String reference,
  }) async {
    if (reference.trim().isEmpty) {
      throw ArgumentError('Payment reference number is required.');
    }
    final detail = await _fundRepository.getFundDetail(fundId);
    await _ensureSeeded(fundId, detail);
    final list = _payments[fundId]!;
    final idx = list.indexWhere(
      (p) => p.cycleId == cycleId && p.shareId == shareId,
    );
    if (idx == -1) throw StateError('Payment not found.');

    final current = list[idx];
    final uid = _currentUserIdProvider();
    if (current.memberUserId != uid && !detail.isCurrentUserHost) {
      throw StateError('You can only claim your own share payment.');
    }
    if (current.status != PaymentStatus.due &&
        current.status != PaymentStatus.reversed) {
      throw StateError('Payment cannot be claimed in its current state.');
    }

    list[idx] = SharePayment(
      id: current.id,
      fundId: current.fundId,
      cycleId: current.cycleId,
      shareId: current.shareId,
      membershipId: current.membershipId,
      memberName: current.memberName,
      memberUserId: current.memberUserId,
      isGuest: current.isGuest,
      status: PaymentStatus.claimed,
      source: 'member',
      reference: reference.trim(),
    );

    _audit[fundId]!.insert(
      0,
      AuditEntry(
        id: _nextId('audit'),
        fundId: fundId,
        action: 'payment_claimed',
        createdAt: DateTime.now(),
        actorName: current.memberName,
        summary: 'ref ${reference.trim()}',
      ),
    );
    await _notify(fundId);
  }

  @override
  Future<void> confirmPayment({
    required String fundId,
    required String paymentId,
  }) async {
    final detail = await _fundRepository.getFundDetail(fundId);
    if (!detail.isCurrentUserHost) {
      throw StateError('Only host or co-host can confirm payments.');
    }
    final list = _payments[fundId]!;
    final idx = list.indexWhere((p) => p.id == paymentId);
    if (idx == -1) throw StateError('Payment not found.');

    final current = list[idx];
    if (current.status != PaymentStatus.claimed &&
        !(current.isGuest && current.status == PaymentStatus.due)) {
      throw StateError('Payment must be claimed before confirming.');
    }

    final uid = _currentUserIdProvider();
    var source = 'member';
    if (current.memberUserId == uid) {
      final hasOtherHost = detail.approvedMembers.any(
        (m) => m.role.isHostOrCoHost && m.userId != null && m.userId != uid,
      );
      if (hasOtherHost) {
        throw StateError('Another host or co-host must confirm your payment.');
      }
      source = 'self_confirmed';
    }

    list[idx] = SharePayment(
      id: current.id,
      fundId: current.fundId,
      cycleId: current.cycleId,
      shareId: current.shareId,
      membershipId: current.membershipId,
      memberName: current.memberName,
      memberUserId: current.memberUserId,
      isGuest: current.isGuest,
      status: PaymentStatus.confirmed,
      source: source,
      reference: current.reference,
      confirmedAt: DateTime.now(),
    );

    _audit[fundId]!.insert(
      0,
      AuditEntry(
        id: _nextId('audit'),
        fundId: fundId,
        action: 'payment_confirmed',
        createdAt: DateTime.now(),
        actorName: current.memberName,
        summary: source == 'self_confirmed' ? 'self-confirmed' : 'by host',
      ),
    );
    await _notify(fundId);
  }

  @override
  Future<void> rejectPayment({
    required String fundId,
    required String paymentId,
    required String reason,
  }) async {
    if (reason.trim().isEmpty) {
      throw ArgumentError('A reason is required to reject a payment.');
    }
    final detail = await _fundRepository.getFundDetail(fundId);
    if (!detail.isCurrentUserHost) {
      throw StateError('Only host or co-host can reject payments.');
    }
    final list = _payments[fundId]!;
    final idx = list.indexWhere((p) => p.id == paymentId);
    if (idx == -1) throw StateError('Payment not found.');

    final current = list[idx];
    if (current.status != PaymentStatus.claimed) {
      throw StateError('Only claimed payments can be rejected.');
    }

    list[idx] = SharePayment(
      id: current.id,
      fundId: current.fundId,
      cycleId: current.cycleId,
      shareId: current.shareId,
      membershipId: current.membershipId,
      memberName: current.memberName,
      memberUserId: current.memberUserId,
      isGuest: current.isGuest,
      status: PaymentStatus.due,
      source: 'member',
      rejectionReason: reason.trim(),
    );

    _audit[fundId]!.insert(
      0,
      AuditEntry(
        id: _nextId('audit'),
        fundId: fundId,
        action: 'payment_rejected',
        createdAt: DateTime.now(),
        actorName: current.memberName,
        summary: reason.trim(),
      ),
    );
    await _notify(fundId);
  }

  @override
  Future<void> reversePayment({
    required String fundId,
    required String paymentId,
    required String reason,
  }) async {
    if (reason.trim().isEmpty) {
      throw ArgumentError('A reason is required to reverse a payment.');
    }
    final detail = await _fundRepository.getFundDetail(fundId);
    if (!detail.isCurrentUserHost) {
      throw StateError('Only host or co-host can reverse payments.');
    }
    final list = _payments[fundId]!;
    final idx = list.indexWhere((p) => p.id == paymentId);
    if (idx == -1) throw StateError('Payment not found.');

    final current = list[idx];
    if (!current.status.isPaidOrCovered) {
      throw StateError('Only confirmed or covered payments can be reversed.');
    }

    list[idx] = SharePayment(
      id: current.id,
      fundId: current.fundId,
      cycleId: current.cycleId,
      shareId: current.shareId,
      membershipId: current.membershipId,
      memberName: current.memberName,
      memberUserId: current.memberUserId,
      isGuest: current.isGuest,
      status: PaymentStatus.due,
      source: 'reversal',
      rejectionReason: reason.trim(),
    );

    _audit[fundId]!.insert(
      0,
      AuditEntry(
        id: _nextId('audit'),
        fundId: fundId,
        action: 'payment_reversed',
        createdAt: DateTime.now(),
        actorName: current.memberName,
        summary: 'Reason: ${reason.trim()}',
      ),
    );
    await _notify(fundId);
  }

  void dispose() {
    for (final c in _controllers.values) {
      c.close();
    }
  }
}
