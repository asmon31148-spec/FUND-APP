import 'package:mandli/data/repositories/fund_repository.dart';
import 'package:mandli/data/repositories/ledger_repository.dart';
import 'package:mandli/domain/models/ledger.dart';
import 'package:mandli/domain/models/protection.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Contract for security deposit ledger, late cover, and in-app alerts.
abstract interface class ProtectionRepository {
  Future<List<SecurityDeposit>> listDeposits(String fundId);
  Future<void> coverWithDeposit({
    required String fundId,
    required String paymentId,
  });
  Future<void> coverWithGuarantor({
    required String fundId,
    required String paymentId,
    String reference,
  });
  Future<void> returnDeposit({
    required String fundId,
    required String depositId,
  });

  Future<List<InAppAlert>> listAlerts();
  Future<void> markAlertRead(String alertId);
}

class SupabaseProtectionRepository implements ProtectionRepository {
  SupabaseProtectionRepository({
    required this._fundRepository,
    SupabaseClient? client,
  }) : _client = client ?? Supabase.instance.client;

  final FundRepository _fundRepository;
  final SupabaseClient _client;

  @override
  Future<List<SecurityDeposit>> listDeposits(String fundId) async {
    final detail = await _fundRepository.getFundDetail(fundId);
    final memberMap = {for (final m in detail.members) m.id: m};

    final rows = await _client
        .from('deposits')
        .select('*, shares(membership_id)')
        .eq('fund_id', fundId)
        .order('updated_at');

    return (rows as List<dynamic>)
        .map((raw) {
          final r = raw as Map<String, dynamic>;
          final share = r['shares'] as Map<String, dynamic>?;
          final membershipId = (share?['membership_id'] as String?) ?? '';
          final member = memberMap[membershipId];

          return SecurityDeposit(
            id: r['id'] as String,
            fundId: r['fund_id'] as String,
            shareId: r['share_id'] as String,
            memberName: member?.displayName ?? 'Member',
            amountPaise: (r['amount_paise'] as num).toInt(),
            state: DepositState.fromString(r['state'] as String),
          );
        })
        .toList(growable: false);
  }

  @override
  Future<void> coverWithDeposit({
    required String fundId,
    required String paymentId,
  }) async {
    await _client.rpc<void>(
      'cover_with_deposit',
      params: {'p_payment_id': paymentId},
    );
  }

  @override
  Future<void> coverWithGuarantor({
    required String fundId,
    required String paymentId,
    String reference = 'guarantor',
  }) async {
    await _client.rpc<void>(
      'cover_with_guarantor',
      params: {'p_payment_id': paymentId, 'p_reference': reference},
    );
  }

  @override
  Future<void> returnDeposit({
    required String fundId,
    required String depositId,
  }) async {
    await _client.rpc<void>(
      'return_deposit',
      params: {'p_deposit_id': depositId},
    );
  }

  @override
  Future<List<InAppAlert>> listAlerts() async {
    final rows = await _client
        .from('notifications')
        .select()
        .order('created_at', ascending: false)
        .limit(50);

    return (rows as List<dynamic>)
        .map((raw) {
          final r = raw as Map<String, dynamic>;
          return InAppAlert(
            id: r['id'] as String,
            fundId: r['fund_id'] as String?,
            userId: r['user_id'] as String,
            dedupKey: r['dedup_key'] as String,
            title: r['title'] as String,
            body: r['body'] as String,
            createdAt: DateTime.parse(r['created_at'] as String),
            readAt: r['read_at'] != null
                ? DateTime.parse(r['read_at'] as String)
                : null,
          );
        })
        .toList(growable: false);
  }

  @override
  Future<void> markAlertRead(String alertId) async {
    await _client
        .from('notifications')
        .update({'read_at': DateTime.now().toIso8601String()})
        .eq('id', alertId);
  }
}

/// Preview/test implementation of deposits, late cover, and deduplicated reminders.
class LocalPreviewProtectionRepository implements ProtectionRepository {
  LocalPreviewProtectionRepository({
    required this._fundRepository,
    required this._ledgerRepository,
    required this._currentUserIdProvider,
  });

  final LocalPreviewFundRepository _fundRepository;
  final LocalPreviewLedgerRepository _ledgerRepository;
  final String Function() _currentUserIdProvider;

  final Map<String, List<SecurityDeposit>> _deposits = {};
  final List<InAppAlert> _alerts = [];
  final Set<String> _dedupKeys = {};
  int _seq = 0;

  String _nextId(String prefix) => '$prefix-${++_seq}';

  Future<void> _ensureSeeded(String fundId) async {
    if (_deposits.containsKey(fundId)) return;
    final snap = await _ledgerRepository.getFundLedger(fundId);
    if (!snap.detail.fund.isLocked) return;

    _deposits[fundId] = snap.payments.map((p) {
      return SecurityDeposit(
        id: _nextId('dep'),
        fundId: fundId,
        shareId: p.shareId,
        memberName: p.memberName,
        amountPaise: snap.detail.fund.instalmentPaise,
        state: DepositState.held,
      );
    }).toList();
  }

  @override
  Future<List<SecurityDeposit>> listDeposits(String fundId) async {
    await _ensureSeeded(fundId);
    return List.unmodifiable(_deposits[fundId] ?? const []);
  }

  @override
  Future<void> coverWithDeposit({
    required String fundId,
    required String paymentId,
  }) async {
    await _ensureSeeded(fundId);
    final detail = await _fundRepository.getFundDetail(fundId);
    if (!detail.isCurrentUserHost) {
      throw StateError('Only host or co-host can apply a security deposit.');
    }

    final payment = _ledgerRepository.findPayment(fundId, paymentId);
    if (payment == null || payment.status != PaymentStatus.due) {
      throw StateError('Only due/late payments can be covered by deposit.');
    }

    final deps = _deposits[fundId]!;
    final depIdx = deps.indexWhere((d) => d.shareId == payment.shareId);
    if (depIdx == -1 || deps[depIdx].state != DepositState.held) {
      throw StateError('No held security deposit available for this share.');
    }

    final old = deps[depIdx];
    deps[depIdx] = SecurityDeposit(
      id: old.id,
      fundId: old.fundId,
      shareId: old.shareId,
      memberName: old.memberName,
      amountPaise: old.amountPaise,
      state: DepositState.applied,
    );

    await _ledgerRepository.markPaymentCovered(
      fundId: fundId,
      paymentId: paymentId,
      status: PaymentStatus.coveredDeposit,
      source: 'deposit',
      auditAction: 'payment_covered_deposit',
    );
  }

  @override
  Future<void> coverWithGuarantor({
    required String fundId,
    required String paymentId,
    String reference = 'guarantor',
  }) async {
    final detail = await _fundRepository.getFundDetail(fundId);
    if (!detail.isCurrentUserHost) {
      throw StateError('Only host or co-host can record guarantor cover.');
    }

    final payment = _ledgerRepository.findPayment(fundId, paymentId);
    if (payment == null || payment.status != PaymentStatus.due) {
      throw StateError('Only due/late payments can be covered by guarantor.');
    }

    await _ledgerRepository.markPaymentCovered(
      fundId: fundId,
      paymentId: paymentId,
      status: PaymentStatus.coveredGuarantor,
      source: 'guarantor',
      auditAction: 'payment_covered_guarantor',
      reference: reference,
    );
  }

  @override
  Future<void> returnDeposit({
    required String fundId,
    required String depositId,
  }) async {
    await _ensureSeeded(fundId);
    final deps = _deposits[fundId]!;
    final idx = deps.indexWhere((d) => d.id == depositId);
    if (idx == -1 || deps[idx].state != DepositState.held) {
      throw StateError('Only held deposits can be returned.');
    }
    final old = deps[idx];
    deps[idx] = SecurityDeposit(
      id: old.id,
      fundId: old.fundId,
      shareId: old.shareId,
      memberName: old.memberName,
      amountPaise: old.amountPaise,
      state: DepositState.returned,
    );
  }

  /// Mirrors `public.run_daily_reminders` for testing zero duplicate reminders.
  Future<int> runDailyReminders({
    required String fundId,
    required DateTime nowUtc,
  }) async {
    final snap = await _ledgerRepository.getFundLedger(fundId);
    final cycle = snap.activeCycle;
    if (cycle == null || cycle.status != CycleStatus.collecting) return 0;

    final ist = nowUtc.add(const Duration(hours: 5, minutes: 30));
    final istDate = DateTime.utc(ist.year, ist.month, ist.day);
    final dueOnly = DateTime.utc(
      cycle.dueDate.year,
      cycle.dueDate.month,
      cycle.dueDate.day,
    );
    final diff = istDate.difference(dueOnly).inDays;

    var inserted = 0;
    for (final p in snap.payments) {
      if (p.status != PaymentStatus.due || p.memberUserId == null) continue;

      String? key;
      String? title;
      String? body;
      if (diff == -3) {
        key = 'due_3d:${cycle.id}:${p.memberUserId}';
        title = '${snap.detail.fund.name} due in 3 days';
        body = 'Your instalment is due in 3 days.';
      } else if (diff == -1) {
        key = 'due_1d:${cycle.id}:${p.memberUserId}';
        title = '${snap.detail.fund.name} due tomorrow';
        body = 'Due tomorrow.';
      } else if (diff == 0 && ist.hour >= 10) {
        key = 'due_0d:${cycle.id}:${p.memberUserId}';
        title = '${snap.detail.fund.name} due today';
        body = 'Due today.';
      } else if (diff == 1 || diff == 3) {
        key = 'late_${diff}d:${cycle.id}:${p.memberUserId}';
        title = '${snap.detail.fund.name} instalment late';
        body = 'Your instalment is late.';
      }

      if (key != null && _dedupKeys.add(key)) {
        _alerts.insert(
          0,
          InAppAlert(
            id: _nextId('alert'),
            fundId: fundId,
            userId: p.memberUserId!,
            dedupKey: key,
            title: title!,
            body: body!,
            createdAt: nowUtc,
          ),
        );
        inserted++;
      }
    }
    return inserted;
  }

  @override
  Future<List<InAppAlert>> listAlerts() async {
    final uid = _currentUserIdProvider();
    return _alerts.where((a) => a.userId == uid).toList(growable: false);
  }

  @override
  Future<void> markAlertRead(String alertId) async {
    final idx = _alerts.indexWhere((a) => a.id == alertId);
    if (idx == -1) return;
    final old = _alerts[idx];
    _alerts[idx] = InAppAlert(
      id: old.id,
      fundId: old.fundId,
      userId: old.userId,
      dedupKey: old.dedupKey,
      title: old.title,
      body: old.body,
      createdAt: old.createdAt,
      readAt: DateTime.now(),
    );
  }
}
