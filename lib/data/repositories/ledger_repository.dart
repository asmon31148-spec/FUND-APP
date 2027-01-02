import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:mandli/data/repositories/fund_repository.dart';
import 'package:mandli/domain/models/fund.dart';
import 'package:mandli/domain/models/ledger.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Contract for Phase 4 payments, confirmation, rejection, reversal, and realtime updates.
abstract interface class LedgerRepository {
  Future<FundLedgerSnapshot> getFundLedger(String fundId, {String? cycleId});
  Stream<FundLedgerSnapshot> watchFundLedger(String fundId);

  Future<void> claimPayment({
    required String fundId,
    required String cycleId,
    required String shareId,
    required String reference,
    Uint8List? proofBytes,
    String? proofExt,
    String source = 'member',
  });

  Future<String?> getProofSignedUrl(String proofPath);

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

  Future<String> runDraw({required String fundId, required String cycleId});

  Future<String> redrawCycle({
    required String fundId,
    required String cycleId,
    String reason = 'Winner declined',
  });

  Future<void> acceptGuarantor({
    required String fundId,
    required String cycleId,
  });

  Future<void> recordPayout({
    required String fundId,
    required String cycleId,
    required String reference,
  });

  Future<void> acknowledgePayout({
    required String fundId,
    required String cycleId,
  });

  Future<String> requestActiveFundEdit({
    required String fundId,
    required String name,
    required int instalmentPaise,
    required int dueDay,
    required int totalDurationDays,
  });

  Future<void> respondFundEditRequest({
    required String fundId,
    required String requestId,
    required bool approve,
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
  Future<FundLedgerSnapshot> getFundLedger(
    String fundId, {
    String? cycleId,
  }) async {
    final results = await Future.wait<dynamic>([
      _fundRepository.getFundDetail(fundId),
      _client.from('cycles').select().eq('fund_id', fundId).order('number'),
      _client
          .from('audit_log')
          .select()
          .eq('fund_id', fundId)
          .order('created_at', ascending: false)
          .limit(50),
    ]);

    final detail = results[0] as FundDetail;
    final cycleRows = results[1] as List<dynamic>;
    final auditRows = results[2] as List<dynamic>;

    FundEditRequest? pendingEditRequest;
    try {
      final reqRows = await _client
          .from('fund_edit_requests')
          .select()
          .eq('fund_id', fundId)
          .eq('status', 'pending')
          .order('created_at', ascending: false)
          .limit(1);
      if (reqRows.isNotEmpty) {
        final r = reqRows.first;
        pendingEditRequest = FundEditRequest(
          id: r['id'] as String,
          fundId: r['fund_id'] as String,
          requestedBy: r['requested_by'] as String,
          proposedName: r['proposed_name'] as String,
          proposedInstalmentPaise: (r['proposed_instalment_paise'] as num)
              .toInt(),
          proposedDueDay: (r['proposed_due_day'] as num).toInt(),
          proposedTotalDurationDays: (r['proposed_total_duration_days'] as num)
              .toInt(),
          status: r['status'] as String,
          createdAt: DateTime.parse(r['created_at'] as String),
        );
      }
    } catch (_) {}

    final memberMap = {for (final m in detail.members) m.id: m};
    final userNameMap = {
      for (final m in detail.members)
        if (m.userId != null) m.userId!: m.displayName,
    };

    final cycles = cycleRows.map((raw) {
      final r = raw as Map<String, dynamic>;
      return FundCycle(
        id: r['id'] as String,
        fundId: r['fund_id'] as String,
        number: (r['number'] as num).toInt(),
        dueDate: DateTime.parse(r['due_date'] as String),
        status: CycleStatus.fromString(r['status'] as String),
      );
    }).toList()..sort((a, b) => a.number.compareTo(b.number));

    FundCycle? activeCycle;
    if (cycleId != null) {
      for (final c in cycles) {
        if (c.id == cycleId) {
          activeCycle = c;
          break;
        }
      }
    }
    if (activeCycle == null) {
      for (final c in cycles) {
        if (c.status != CycleStatus.closed) {
          activeCycle = c;
          break;
        }
      }
    }
    activeCycle ??= cycles.isNotEmpty ? cycles.last : null;

    var payments = <SharePayment>[];
    CycleDraw? activeDraw;
    CyclePayout? activePayout;
    var eligibleSharesCount = 0;
    var declinedDraws = <DeclinedDrawInfo>[];

    if (activeCycle != null) {
      final cycleData = await Future.wait<dynamic>([
        _client
            .from('payments')
            .select('*, shares(membership_id)')
            .eq('cycle_id', activeCycle.id),
        _client
            .from('shares')
            .select('id')
            .eq('fund_id', fundId)
            .isFilter('won_cycle_id', null),
        _client
            .from('draws')
            .select('*, shares(membership_id)')
            .eq('cycle_id', activeCycle.id)
            .limit(1),
        _client
            .from('payouts')
            .select()
            .eq('cycle_id', activeCycle.id)
            .limit(1),
      ]);

      final payRows = cycleData[0] as List<dynamic>;
      final eligibleRows = cycleData[1] as List<dynamic>;
      final drawRows = cycleData[2] as List<Map<String, dynamic>>;
      final payoutRows = cycleData[3] as List<Map<String, dynamic>>;

      payments = payRows
          .map((raw) {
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
              proofPath: r['proof_path'] as String?,
              rejectionReason: r['rejection_reason'] as String?,
              confirmedAt: r['confirmed_at'] != null
                  ? DateTime.parse(r['confirmed_at'] as String)
                  : null,
            );
          })
          .toList(growable: false);

      eligibleSharesCount = eligibleRows.length;

      if (drawRows.isNotEmpty) {
        final d = drawRows.first;
        final share = d['shares'] as Map<String, dynamic>?;
        final membershipId = (share?['membership_id'] as String?) ?? '';
        final winner = memberMap[membershipId];
        final eligibleIds = (d['eligible_ids'] as List<dynamic>?) ?? const [];

        activeDraw = CycleDraw(
          id: d['id'] as String,
          fundId: d['fund_id'] as String,
          cycleId: d['cycle_id'] as String,
          winnerShareId: d['share_id'] as String,
          winnerMembershipId: membershipId,
          winnerName: winner?.displayName ?? 'Winner',
          winnerUserId: winner?.userId,
          winnerIsGuest: winner?.isGuest ?? true,
          eligibleCount: eligibleIds.length,
          drawnAt: DateTime.parse(d['drawn_at'] as String),
        );
      }

      if (payoutRows.isNotEmpty) {
        final p = payoutRows.first;
        activePayout = CyclePayout(
          id: p['id'] as String,
          fundId: p['fund_id'] as String,
          cycleId: p['cycle_id'] as String,
          amountPaise: (p['amount_paise'] as num).toInt(),
          reference: p['reference'] as String?,
          guarantorAcceptedAt: p['guarantor_accepted_at'] != null
              ? DateTime.parse(p['guarantor_accepted_at'] as String)
              : null,
          hostMarkedAt: p['host_marked_at'] != null
              ? DateTime.parse(p['host_marked_at'] as String)
              : null,
          winnerAcknowledgedAt: p['winner_acknowledged_at'] != null
              ? DateTime.parse(p['winner_acknowledged_at'] as String)
              : null,
        );
      }
      try {
        final declinedRows = await _client
            .from('declined_draws')
            .select()
            .eq('cycle_id', activeCycle.id)
            .order('created_at');
        declinedDraws = (declinedRows as List<dynamic>)
            .map((raw) {
              final r = raw as Map<String, dynamic>;
              final membershipId = r['membership_id'] as String;
              final member = memberMap[membershipId];
              return DeclinedDrawInfo(
                shareId: r['share_id'] as String,
                memberName: member?.displayName ?? 'Member',
                reason: (r['reason'] as String?) ?? 'Winner declined',
                createdAt: DateTime.parse(r['created_at'] as String),
              );
            })
            .toList(growable: false);
      } catch (_) {}
    }

    final auditEntries = auditRows
        .map((raw) {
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
        })
        .toList(growable: false);

    return FundLedgerSnapshot(
      detail: detail,
      cycles: cycles,
      activeCycle: activeCycle,
      payments: payments,
      auditEntries: auditEntries,
      activeDraw: activeDraw,
      activePayout: activePayout,
      eligibleSharesCount: eligibleSharesCount,
      pendingEditRequest: pendingEditRequest,
      declinedDraws: declinedDraws,
    );
  }

  @override
  Stream<FundLedgerSnapshot> watchFundLedger(String fundId) {
    late StreamController<FundLedgerSnapshot> controller;
    RealtimeChannel? channel;
    Timer? debounce;

    Future<void> emitLatest() async {
      if (controller.isClosed) return;
      try {
        final snapshot = await getFundLedger(fundId);
        if (!controller.isClosed) controller.add(snapshot);
      } catch (e, st) {
        if (!controller.isClosed) controller.addError(e, st);
      }
    }

    void scheduleRefresh() {
      debounce?.cancel();
      debounce = Timer(const Duration(milliseconds: 120), emitLatest);
    }

    controller = StreamController<FundLedgerSnapshot>(
      onListen: () {
        emitLatest();
        channel = _client
            .channel('fund-ledger-$fundId')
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
              table: 'deposits',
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
              table: 'payments',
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
              table: 'cycles',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'fund_id',
                value: fundId,
              ),
              callback: (_) => scheduleRefresh(),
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
              callback: (_) => scheduleRefresh(),
            )
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'draws',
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
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'declined_draws',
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
              table: 'fund_edit_requests',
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
              table: 'payouts',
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

  static const int _maxProofBytes = 5 * 1024 * 1024;

  static String? _detectImageExt(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 4 &&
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
    String? proofPath;
    if (proofBytes != null && proofBytes.isNotEmpty) {
      if (proofBytes.length > _maxProofBytes) {
        throw ArgumentError('Payment screenshot must be 5 MB or smaller.');
      }
      final detectedExt = _detectImageExt(proofBytes);
      if (detectedExt == null) {
        throw ArgumentError(
          'Unsupported file type. Upload a JPG, PNG, or WebP image.',
        );
      }
      final ts = DateTime.now().millisecondsSinceEpoch;
      proofPath = '$fundId/$cycleId-$shareId-$ts.$detectedExt';
      await _client.storage
          .from('payment-proofs')
          .uploadBinary(
            proofPath,
            proofBytes,
            fileOptions: const FileOptions(upsert: false),
          );
    }

    await _client.rpc<void>(
      'claim_payment',
      params: {
        'p_cycle_id': cycleId,
        'p_share_id': shareId,
        'p_reference': reference.trim().isEmpty
            ? 'screenshot'
            : reference.trim(),
        'p_proof_path': proofPath,
        'p_source': source,
      },
    );
  }

  @override
  Future<String?> getProofSignedUrl(String proofPath) async {
    return _client.storage
        .from('payment-proofs')
        .createSignedUrl(proofPath, 300);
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

  @override
  Future<String> runDraw({
    required String fundId,
    required String cycleId,
  }) async {
    return _client.rpc<String>('run_draw', params: {'p_cycle_id': cycleId});
  }

  @override
  Future<String> redrawCycle({
    required String fundId,
    required String cycleId,
    String reason = 'Winner declined',
  }) async {
    return _client.rpc<String>(
      'redraw_cycle',
      params: {'p_cycle_id': cycleId, 'p_reason': reason.trim()},
    );
  }

  @override
  Future<void> acceptGuarantor({
    required String fundId,
    required String cycleId,
  }) async {
    await _client.rpc<void>(
      'accept_guarantor',
      params: {'p_cycle_id': cycleId},
    );
  }

  @override
  Future<void> recordPayout({
    required String fundId,
    required String cycleId,
    required String reference,
  }) async {
    await _client.rpc<void>(
      'record_payout',
      params: {'p_cycle_id': cycleId, 'p_reference': reference.trim()},
    );
  }

  @override
  Future<void> acknowledgePayout({
    required String fundId,
    required String cycleId,
  }) async {
    await _client.rpc<void>(
      'acknowledge_payout',
      params: {'p_cycle_id': cycleId},
    );
  }

  @override
  Future<String> requestActiveFundEdit({
    required String fundId,
    required String name,
    required int instalmentPaise,
    required int dueDay,
    required int totalDurationDays,
  }) async {
    final res = await _client.rpc<String>(
      'request_active_fund_edit',
      params: {
        'p_fund_id': fundId,
        'p_name': name.trim(),
        'p_instalment_paise': instalmentPaise,
        'p_due_day': dueDay,
        'p_total_duration_days': totalDurationDays,
      },
    );
    return res;
  }

  @override
  Future<void> respondFundEditRequest({
    required String fundId,
    required String requestId,
    required bool approve,
  }) async {
    await _client.rpc<void>(
      'respond_fund_edit_request',
      params: {'p_request_id': requestId, 'p_approve': approve},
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
  final Map<String, Set<String>> _wonShareIds = {};
  final Map<String, Map<String, CycleDraw>> _draws = {};
  final Map<String, Map<String, CyclePayout>> _payouts = {};
  final Map<String, Map<String, List<DeclinedDrawInfo>>> _declinedDraws = {};
  final Map<String, FundEditRequest> _pendingEdits = {};
  final Map<String, StreamController<FundLedgerSnapshot>> _controllers = {};
  final Random _secureRandom = Random.secure();
  int _seq = 0;

  String _nextId(String prefix) => '$prefix-${++_seq}';

  Future<void> _ensureSeeded(String fundId, FundDetail detail) async {
    if (_cycles.containsKey(fundId) || !detail.fund.isLocked) return;

    final nowIst = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    final cycles = <FundCycle>[];
    for (var i = 1; i <= detail.fund.totalCollectionPeriods; i++) {
      cycles.add(
        FundCycle(
          id: _nextId('cycle'),
          fundId: fundId,
          number: i,
          dueDate: detail.fund.computeCycleDueDate(nowIst, i),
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
        createdAt: nowIst,
        summary: '${detail.fund.totalShares} shares locked',
      ),
    ];
  }

  @override
  Future<FundLedgerSnapshot> getFundLedger(
    String fundId, {
    String? cycleId,
  }) async {
    final detail = await _fundRepository.getFundDetail(fundId);
    await _ensureSeeded(fundId, detail);

    final cycles = List<FundCycle>.unmodifiable(_cycles[fundId] ?? const []);
    FundCycle? activeCycle;
    if (cycleId != null) {
      for (final c in cycles) {
        if (c.id == cycleId) {
          activeCycle = c;
          break;
        }
      }
    }
    if (activeCycle == null) {
      for (final c in cycles) {
        if (c.status != CycleStatus.closed) {
          activeCycle = c;
          break;
        }
      }
    }
    activeCycle ??= cycles.isNotEmpty ? cycles.last : null;

    final allPayments = _payments[fundId] ?? const [];
    final payments = activeCycle == null
        ? const <SharePayment>[]
        : List<SharePayment>.unmodifiable(
            allPayments.where((p) => p.cycleId == activeCycle!.id),
          );
    final audit = List<AuditEntry>.unmodifiable(_audit[fundId] ?? const []);
    final activeDraw = activeCycle == null
        ? null
        : _draws[fundId]?[activeCycle.id];
    final activePayout = activeCycle == null
        ? null
        : _payouts[fundId]?[activeCycle.id];
    final wonCount = _wonShareIds[fundId]?.length ?? 0;

    return FundLedgerSnapshot(
      detail: detail,
      cycles: cycles,
      activeCycle: activeCycle,
      payments: payments,
      auditEntries: audit,
      activeDraw: activeDraw,
      activePayout: activePayout,
      eligibleSharesCount: detail.fund.totalShares - wonCount,
      pendingEditRequest: _pendingEdits[fundId],
      declinedDraws: activeCycle == null
          ? const []
          : List.unmodifiable(
              _declinedDraws[fundId]?[activeCycle.id] ?? const [],
            ),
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
    Uint8List? proofBytes,
    String? proofExt,
    String source = 'member',
  }) async {
    if (reference.trim().isEmpty &&
        (proofBytes == null || proofBytes.isEmpty)) {
      throw ArgumentError('Upload a screenshot or enter a reference.');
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

    final cleanedRef = reference.trim().isEmpty
        ? 'screenshot'
        : reference.trim();
    final proofPath = (proofBytes != null && proofBytes.isNotEmpty)
        ? '$fundId/$cycleId-$shareId.jpg'
        : null;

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
      reference: cleanedRef,
      proofPath: proofPath,
    );

    _audit[fundId]!.insert(
      0,
      AuditEntry(
        id: _nextId('audit'),
        fundId: fundId,
        action: 'payment_claimed',
        createdAt: DateTime.now(),
        actorName: current.memberName,
        summary: 'ref $cleanedRef',
      ),
    );
    await _notify(fundId);
  }

  @override
  Future<String?> getProofSignedUrl(String proofPath) async => null;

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

  @override
  Future<String> runDraw({
    required String fundId,
    required String cycleId,
  }) async {
    final detail = await _fundRepository.getFundDetail(fundId);
    if (!detail.isCurrentUserHost) {
      throw StateError('Only host or co-host can run the draw.');
    }

    final cycles = _cycles[fundId]!;
    final cycleIdx = cycles.indexWhere((c) => c.id == cycleId);
    if (cycleIdx == -1) throw StateError('Cycle not found.');
    final cycle = cycles[cycleIdx];

    if (cycle.status != CycleStatus.collecting ||
        _draws[fundId]?.containsKey(cycleId) == true) {
      throw StateError('Draw already completed for this cycle.');
    }

    final cyclePayments = _payments[fundId]!
        .where((p) => p.cycleId == cycleId)
        .toList();
    if (cyclePayments.any((p) => !p.status.isPaidOrCovered)) {
      throw StateError('Draw is locked until every share is confirmed.');
    }

    final won = _wonShareIds.putIfAbsent(fundId, () => <String>{});
    final eligible = cyclePayments
        .where((p) => !won.contains(p.shareId))
        .toList();
    if (eligible.isEmpty) {
      throw StateError('No eligible shares remain.');
    }

    // Section 09 unbiased rejection sampling: r < floor(2^32 / n) * n
    final n = eligible.length;
    final limit = (4294967296 ~/ n) * n;
    int r;
    do {
      r =
          (_secureRandom.nextInt(1 << 16) << 16) |
          _secureRandom.nextInt(1 << 16);
    } while (r >= limit);

    final winner = eligible[r % n];
    won.add(winner.shareId);

    _draws.putIfAbsent(fundId, () => {})[cycleId] = CycleDraw(
      id: _nextId('draw'),
      fundId: fundId,
      cycleId: cycleId,
      winnerShareId: winner.shareId,
      winnerMembershipId: winner.membershipId,
      winnerName: winner.memberName,
      winnerUserId: winner.memberUserId,
      winnerIsGuest: winner.isGuest,
      eligibleCount: n,
      drawnAt: DateTime.now(),
    );

    _payouts.putIfAbsent(fundId, () => {})[cycleId] = CyclePayout(
      id: _nextId('payout'),
      fundId: fundId,
      cycleId: cycleId,
      amountPaise: detail.fund.potPaise,
    );

    cycles[cycleIdx] = FundCycle(
      id: cycle.id,
      fundId: cycle.fundId,
      number: cycle.number,
      dueDate: cycle.dueDate,
      status: CycleStatus.drawn,
    );

    _audit[fundId]!.insert(
      0,
      AuditEntry(
        id: _nextId('audit'),
        fundId: fundId,
        action: 'draw_completed',
        createdAt: DateTime.now(),
        actorName: winner.memberName,
        summary: 'Cycle ${cycle.number}',
      ),
    );
    await _notify(fundId);
    return winner.shareId;
  }

  @override
  Future<String> redrawCycle({
    required String fundId,
    required String cycleId,
    String reason = 'Winner declined',
  }) async {
    final detail = await _fundRepository.getFundDetail(fundId);
    if (!detail.isCurrentUserHost) {
      throw StateError('Only host or co-host can redraw.');
    }
    final cycles = _cycles[fundId]!;
    final cycleIdx = cycles.indexWhere((c) => c.id == cycleId);
    if (cycleIdx == -1) throw StateError('Cycle not found.');
    final cycle = cycles[cycleIdx];
    final currentDraw = _draws[fundId]?[cycleId];
    if (cycle.status != CycleStatus.drawn || currentDraw == null) {
      throw StateError('Redraw is only available after a draw.');
    }
    final currentPayout = _payouts[fundId]?[cycleId];
    if (currentPayout?.isHostMarked == true) {
      throw StateError('Cannot redraw after payout has been recorded.');
    }

    final declinedList = _declinedDraws
        .putIfAbsent(fundId, () => {})
        .putIfAbsent(cycleId, () => []);
    declinedList.add(
      DeclinedDrawInfo(
        shareId: currentDraw.winnerShareId,
        memberName: currentDraw.winnerName,
        reason: reason.trim().isEmpty ? 'Winner declined' : reason.trim(),
        createdAt: DateTime.now(),
      ),
    );
    final declinedShareIds = declinedList.map((d) => d.shareId).toSet();

    final won = _wonShareIds.putIfAbsent(fundId, () => <String>{});
    won.remove(currentDraw.winnerShareId);

    final cyclePayments = _payments[fundId]!
        .where((p) => p.cycleId == cycleId)
        .toList();
    final eligible = cyclePayments
        .where(
          (p) =>
              !won.contains(p.shareId) && !declinedShareIds.contains(p.shareId),
        )
        .toList();
    if (eligible.isEmpty) {
      // Restore previous draw if no one else is left
      won.add(currentDraw.winnerShareId);
      declinedList.removeLast();
      throw StateError(
        'No other eligible shares remain to redraw in this cycle.',
      );
    }

    final n = eligible.length;
    final limit = (4294967296 ~/ n) * n;
    int r;
    do {
      r =
          (_secureRandom.nextInt(1 << 16) << 16) |
          _secureRandom.nextInt(1 << 16);
    } while (r >= limit);

    final newWinner = eligible[r % n];
    won.add(newWinner.shareId);

    _draws[fundId]![cycleId] = CycleDraw(
      id: _nextId('draw'),
      fundId: fundId,
      cycleId: cycleId,
      winnerShareId: newWinner.shareId,
      winnerMembershipId: newWinner.membershipId,
      winnerName: newWinner.memberName,
      winnerUserId: newWinner.memberUserId,
      winnerIsGuest: newWinner.isGuest,
      eligibleCount: n,
      drawnAt: DateTime.now(),
    );
    _payouts[fundId]![cycleId] = CyclePayout(
      id: _nextId('payout'),
      fundId: fundId,
      cycleId: cycleId,
      amountPaise: detail.fund.potPaise,
    );
    _audit[fundId]!.insert(
      0,
      AuditEntry(
        id: _nextId('audit'),
        fundId: fundId,
        action: 'draw_declined_redraw',
        createdAt: DateTime.now(),
        actorName: newWinner.memberName,
        summary: '${currentDraw.winnerName} declined · Cycle ${cycle.number}',
      ),
    );
    await _notify(fundId);
    return newWinner.shareId;
  }

  @override
  Future<void> acceptGuarantor({
    required String fundId,
    required String cycleId,
  }) async {
    final detail = await _fundRepository.getFundDetail(fundId);
    final draw = _draws[fundId]?[cycleId];
    if (draw == null) throw StateError('Draw not found.');

    final uid = _currentUserIdProvider();
    final guarantor = detail.approvedMembers.firstWhere(
      (m) => m.userId == uid,
      orElse: () => throw StateError('Only approved members can be guarantor.'),
    );
    if (guarantor.id == draw.winnerMembershipId) {
      throw StateError('You cannot be your own guarantor.');
    }

    final payout = _payouts[fundId]![cycleId]!;
    _payouts[fundId]![cycleId] = CyclePayout(
      id: payout.id,
      fundId: payout.fundId,
      cycleId: payout.cycleId,
      amountPaise: payout.amountPaise,
      reference: payout.reference,
      guarantorAcceptedAt: DateTime.now(),
      hostMarkedAt: payout.hostMarkedAt,
      winnerAcknowledgedAt: payout.winnerAcknowledgedAt,
    );

    _audit[fundId]!.insert(
      0,
      AuditEntry(
        id: _nextId('audit'),
        fundId: fundId,
        action: 'guarantor_accepted',
        createdAt: DateTime.now(),
        actorName: guarantor.displayName,
        summary: 'for ${draw.winnerName}',
      ),
    );
    await _notify(fundId);
  }

  @override
  Future<void> recordPayout({
    required String fundId,
    required String cycleId,
    required String reference,
  }) async {
    final detail = await _fundRepository.getFundDetail(fundId);
    if (!detail.isCurrentUserHost) {
      throw StateError('Only host or co-host can record payout.');
    }
    final cycles = _cycles[fundId]!;
    final cycleIdx = cycles.indexWhere((c) => c.id == cycleId);
    if (cycleIdx == -1) throw StateError('Cycle not found.');
    final cycle = cycles[cycleIdx];
    if (cycle.status != CycleStatus.drawn) {
      throw StateError('Payout can only be recorded after the draw.');
    }

    final resolvedRef = reference.trim().isEmpty
        ? UpiPayBridgeHelper.generatePayoutRef(cycle.number)
        : reference.trim();

    final payout = _payouts[fundId]![cycleId]!;

    _payouts[fundId]![cycleId] = CyclePayout(
      id: payout.id,
      fundId: payout.fundId,
      cycleId: payout.cycleId,
      amountPaise: payout.amountPaise,
      reference: resolvedRef,
      guarantorAcceptedAt: payout.guarantorAcceptedAt,
      hostMarkedAt: DateTime.now(),
      winnerAcknowledgedAt: payout.winnerAcknowledgedAt,
    );

    cycles[cycleIdx] = FundCycle(
      id: cycle.id,
      fundId: cycle.fundId,
      number: cycle.number,
      dueDate: cycle.dueDate,
      status: CycleStatus.paidOut,
    );

    _audit[fundId]!.insert(
      0,
      AuditEntry(
        id: _nextId('audit'),
        fundId: fundId,
        action: 'payout_recorded',
        createdAt: DateTime.now(),
        summary: 'ref $resolvedRef',
      ),
    );
    await _notify(fundId);
  }

  @override
  Future<void> acknowledgePayout({
    required String fundId,
    required String cycleId,
  }) async {
    final detail = await _fundRepository.getFundDetail(fundId);
    final cycles = _cycles[fundId]!;
    final cycleIdx = cycles.indexWhere((c) => c.id == cycleId);
    if (cycleIdx == -1) throw StateError('Cycle not found.');
    final cycle = cycles[cycleIdx];
    if (cycle.status != CycleStatus.paidOut) {
      throw StateError('Payout must be recorded before acknowledging.');
    }

    final draw = _draws[fundId]![cycleId]!;
    final uid = _currentUserIdProvider();
    if (!draw.winnerIsGuest && draw.winnerUserId != uid) {
      throw StateError('Only the winner can acknowledge receipt.');
    }
    if (draw.winnerIsGuest && !detail.isCurrentUserHost) {
      throw StateError('Host must acknowledge on behalf of a guest winner.');
    }

    final payout = _payouts[fundId]![cycleId]!;
    _payouts[fundId]![cycleId] = CyclePayout(
      id: payout.id,
      fundId: payout.fundId,
      cycleId: payout.cycleId,
      amountPaise: payout.amountPaise,
      reference: payout.reference,
      guarantorAcceptedAt: payout.guarantorAcceptedAt,
      hostMarkedAt: payout.hostMarkedAt,
      winnerAcknowledgedAt: DateTime.now(),
    );

    cycles[cycleIdx] = FundCycle(
      id: cycle.id,
      fundId: cycle.fundId,
      number: cycle.number,
      dueDate: cycle.dueDate,
      status: CycleStatus.closed,
    );

    // Seed payments for the next cycle using the same shareIds
    if (cycleIdx + 1 < cycles.length) {
      final nextCycle = cycles[cycleIdx + 1];
      final prevPayments = _payments[fundId]!
          .where((p) => p.cycleId == cycleId)
          .toList();
      for (final prev in prevPayments) {
        _payments[fundId]!.add(
          SharePayment(
            id: _nextId('pay'),
            fundId: fundId,
            cycleId: nextCycle.id,
            shareId: prev.shareId,
            membershipId: prev.membershipId,
            memberName: prev.memberName,
            memberUserId: prev.memberUserId,
            isGuest: prev.isGuest,
            status: PaymentStatus.due,
            source: 'member',
          ),
        );
      }
    }

    _audit[fundId]!.insert(
      0,
      AuditEntry(
        id: _nextId('audit'),
        fundId: fundId,
        action: 'payout_acknowledged',
        createdAt: DateTime.now(),
        actorName: draw.winnerName,
        summary: 'Cycle ${cycle.number} closed',
      ),
    );
    await _notify(fundId);
  }

  SharePayment? findPayment(String fundId, String paymentId) {
    final list = _payments[fundId];
    if (list == null) return null;
    for (final p in list) {
      if (p.id == paymentId) return p;
    }
    return null;
  }

  Future<void> markPaymentCovered({
    required String fundId,
    required String paymentId,
    required PaymentStatus status,
    required String source,
    required String auditAction,
    String? reference,
  }) async {
    final list = _payments[fundId]!;
    final idx = list.indexWhere((p) => p.id == paymentId);
    if (idx == -1) throw StateError('Payment not found.');
    final current = list[idx];
    list[idx] = SharePayment(
      id: current.id,
      fundId: current.fundId,
      cycleId: current.cycleId,
      shareId: current.shareId,
      membershipId: current.membershipId,
      memberName: current.memberName,
      memberUserId: current.memberUserId,
      isGuest: current.isGuest,
      status: status,
      source: source,
      reference: reference ?? current.reference,
      confirmedAt: DateTime.now(),
    );
    _audit[fundId]!.insert(
      0,
      AuditEntry(
        id: _nextId('audit'),
        fundId: fundId,
        action: auditAction,
        createdAt: DateTime.now(),
        actorName: current.memberName,
        summary: source == 'deposit'
            ? 'covered by deposit'
            : 'covered by guarantor',
      ),
    );
    await _notify(fundId);
  }

  @override
  Future<String> requestActiveFundEdit({
    required String fundId,
    required String name,
    required int instalmentPaise,
    required int dueDay,
    required int totalDurationDays,
  }) async {
    final detail = await _fundRepository.getFundDetail(fundId);
    final caller = detail.currentMember;
    if (caller == null || caller.role != FundRole.host) {
      throw StateError('Only the fund host can edit an active fund.');
    }
    if (detail.fund.status != FundStatus.active) {
      throw StateError('Only active funds can use active fund edit.');
    }
    final hasCoHost = detail.approvedMembers.any(
      (m) => m.role == FundRole.coHost && !m.isGuest,
    );
    if (!hasCoHost) {
      _fundRepository.applyActiveFundEdit(
        fundId: fundId,
        name: name.trim(),
        instalmentPaise: instalmentPaise,
        dueDay: dueDay,
        totalDurationDays: totalDurationDays,
      );
      await _recalculateUpcomingCycles(fundId);
      _pendingEdits.remove(fundId);
      await _notify(fundId);
      return 'applied';
    }
    _pendingEdits[fundId] = FundEditRequest(
      id: _nextId('edit-req'),
      fundId: fundId,
      requestedBy: detail.currentUserId,
      proposedName: name.trim(),
      proposedInstalmentPaise: instalmentPaise,
      proposedDueDay: dueDay,
      proposedTotalDurationDays: totalDurationDays,
      status: 'pending',
      createdAt: DateTime.now(),
    );
    await _notify(fundId);
    return 'pending_co_host';
  }

  @override
  Future<void> respondFundEditRequest({
    required String fundId,
    required String requestId,
    required bool approve,
  }) async {
    final detail = await _fundRepository.getFundDetail(fundId);
    final caller = detail.currentMember;
    final req = _pendingEdits[fundId];
    if (req == null || req.id != requestId) {
      throw StateError('Edit request not found.');
    }
    if (caller == null ||
        caller.role != FundRole.coHost ||
        caller.userId == req.requestedBy) {
      throw StateError('Only an approved co-host can approve or reject.');
    }
    if (approve) {
      _fundRepository.applyActiveFundEdit(
        fundId: fundId,
        name: req.proposedName,
        instalmentPaise: req.proposedInstalmentPaise,
        dueDay: req.proposedDueDay,
        totalDurationDays: req.proposedTotalDurationDays,
      );
      await _recalculateUpcomingCycles(fundId);
    }
    _pendingEdits.remove(fundId);
    await _notify(fundId);
  }

  Future<void> _recalculateUpcomingCycles(String fundId) async {
    final detail = await _fundRepository.getFundDetail(fundId);
    final list = _cycles[fundId];
    if (list == null) return;
    final startIst = (detail.fund.startedAt ?? DateTime.now()).toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    final draws = _draws[fundId] ?? const {};
    for (var i = 0; i < list.length; i++) {
      final c = list[i];
      if (c.status == CycleStatus.collecting && !draws.containsKey(c.id)) {
        list[i] = FundCycle(
          id: c.id,
          fundId: c.fundId,
          number: c.number,
          dueDate: detail.fund.computeCycleDueDate(startIst, c.number),
          status: c.status,
        );
      }
    }
  }

  void dispose() {
    for (final c in _controllers.values) {
      c.close();
    }
  }
}
