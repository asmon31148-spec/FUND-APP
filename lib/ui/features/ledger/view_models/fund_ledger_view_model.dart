import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mandli/data/repositories/fund_repository.dart';
import 'package:mandli/data/repositories/ledger_repository.dart';
import 'package:mandli/data/repositories/protection_repository.dart';
import 'package:mandli/domain/models/ledger.dart';
import 'package:mandli/domain/models/protection.dart';

class FundLedgerViewModel extends ChangeNotifier {
  FundLedgerViewModel({
    required this._ledgerRepository,
    required this._protectionRepository,
    this.fundRepository,
    required this.fundId,
  }) {
    final cached =
        _memoryCache['${identityHashCode(_ledgerRepository)}:$fundId'];
    if (cached != null) {
      _snapshot = cached;
      _isLoading = false;
    }
  }

  static final Map<String, FundLedgerSnapshot> _memoryCache = {};

  final LedgerRepository _ledgerRepository;
  final ProtectionRepository _protectionRepository;
  final FundRepository? fundRepository;
  final String fundId;

  StreamSubscription<FundLedgerSnapshot>? _subscription;
  Timer? _fallbackTimer;
  Timer? _disconnectGraceTimer;

  FundLedgerSnapshot? _snapshot;
  FundLedgerSnapshot? get snapshot => _snapshot;

  List<SecurityDeposit> _deposits = const [];
  List<SecurityDeposit> get deposits => _deposits;

  String? _selectedCycleId;
  String? get selectedCycleId => _selectedCycleId ?? _snapshot?.activeCycle?.id;
  final Map<String, FundLedgerSnapshot> _cycleCache = {};

  bool _isLoading = true;
  bool get isLoading => _isLoading;

  bool _isBusy = false;
  bool get isBusy => _isBusy;

  bool _isRealtimeLive = true;
  bool get isRealtimeLive => _isRealtimeLive;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  void startWatching() {
    _subscription?.cancel();
    _fallbackTimer?.cancel();
    _disconnectGraceTimer?.cancel();
    if (_snapshot == null) {
      _isLoading = true;
    }
    _errorMessage = null;
    notifyListeners();

    _subscription = _ledgerRepository
        .watchFundLedger(fundId)
        .listen(
          (data) async {
            final resolved = _selectedCycleId == null
                ? data
                : await _ledgerRepository.getFundLedger(
                    fundId,
                    cycleId: _selectedCycleId,
                  );
            _snapshot = resolved;
            _memoryCache['${identityHashCode(_ledgerRepository)}:$fundId'] =
                resolved;
            if (resolved.activeCycle != null) {
              _cycleCache[resolved.activeCycle!.id] = resolved;
            }
            try {
              _deposits = await _protectionRepository.listDeposits(fundId);
            } catch (_) {}
            _isLoading = false;
            _isRealtimeLive = true;
            _fallbackTimer?.cancel();
            _disconnectGraceTimer?.cancel();
            _errorMessage = null;
            notifyListeners();
          },
          onError: (_) {
            _isLoading = false;
            _isRealtimeLive = false;
            _errorMessage = 'Could not load fund ledger.';
            _scheduleFallbackPolling();
            notifyListeners();
          },
        );
  }

  /// Re-subscribes and refreshes immediately (e.g. when returning from background).
  void reconnect() {
    startWatching();
  }

  void _scheduleFallbackPolling() {
    _disconnectGraceTimer?.cancel();
    _disconnectGraceTimer = Timer(const Duration(seconds: 10), () {
      _fallbackTimer?.cancel();
      _fallbackTimer = Timer.periodic(const Duration(seconds: 15), (_) async {
        try {
          final fresh = await _ledgerRepository.getFundLedger(
            fundId,
            cycleId: _selectedCycleId,
          );
          _snapshot = fresh;
          _memoryCache['${identityHashCode(_ledgerRepository)}:$fundId'] =
              fresh;
          _isRealtimeLive = true;
          _errorMessage = null;
          _fallbackTimer?.cancel();
          notifyListeners();
        } catch (_) {}
      });
    });
  }

  FundLedgerSnapshot? _withUpdatedPayment(
    String paymentId, {
    required PaymentStatus status,
    String? reference,
    String? rejectionReason,
  }) {
    final current = _snapshot;
    if (current == null) return null;
    final updatedPayments = current.payments
        .map(
          (p) => p.id == paymentId
              ? SharePayment(
                  id: p.id,
                  fundId: p.fundId,
                  cycleId: p.cycleId,
                  shareId: p.shareId,
                  membershipId: p.membershipId,
                  memberName: p.memberName,
                  memberUserId: p.memberUserId,
                  isGuest: p.isGuest,
                  status: status,
                  source: p.source,
                  reference: reference ?? p.reference,
                  proofPath: p.proofPath,
                  rejectionReason: rejectionReason,
                  confirmedAt: status == PaymentStatus.confirmed
                      ? DateTime.now()
                      : p.confirmedAt,
                )
              : p,
        )
        .toList(growable: false);
    return FundLedgerSnapshot(
      detail: current.detail,
      cycles: current.cycles,
      activeCycle: current.activeCycle,
      payments: updatedPayments,
      auditEntries: current.auditEntries,
      activeDraw: current.activeDraw,
      activePayout: current.activePayout,
      eligibleSharesCount: current.eligibleSharesCount,
    );
  }

  Future<bool> _runOptimisticPaymentAction({
    required FundLedgerSnapshot? optimisticSnapshot,
    required Future<void> Function() action,
  }) async {
    final previous = _snapshot;
    if (optimisticSnapshot != null) {
      _snapshot = optimisticSnapshot;
      notifyListeners();
    }
    final ok = await _runAction(action);
    if (!ok && previous != null) {
      // Roll back optimistic state if the server rejected the write.
      _snapshot = previous;
      notifyListeners();
    }
    return ok;
  }

  Future<bool> claimPayment({
    required String cycleId,
    required String shareId,
    required String reference,
    Uint8List? proofBytes,
    String? proofExt,
    String source = 'member',
  }) async {
    final current = _snapshot;
    FundLedgerSnapshot? optimistic;
    if (current != null) {
      final target = current.payments.where(
        (p) => p.cycleId == cycleId && p.shareId == shareId,
      );
      if (target.isNotEmpty) {
        optimistic = _withUpdatedPayment(
          target.first.id,
          status: PaymentStatus.claimed,
          reference: reference.trim().isEmpty ? 'screenshot' : reference.trim(),
          rejectionReason: null,
        );
      }
    }
    return _runOptimisticPaymentAction(
      optimisticSnapshot: optimistic,
      action: () => _ledgerRepository.claimPayment(
        fundId: fundId,
        cycleId: cycleId,
        shareId: shareId,
        reference: reference,
        proofBytes: proofBytes,
        proofExt: proofExt,
        source: source,
      ),
    );
  }

  Future<bool> updateHostUpiDetails({
    required String? upiId,
    required String? payeeName,
    Uint8List? qrBytes,
    bool clearQr = false,
  }) async {
    final repo = fundRepository;
    if (repo == null) return false;
    final ok = await _runAction(
      () => repo.updateHostUpiDetails(
        fundId: fundId,
        upiId: upiId,
        payeeName: payeeName,
        qrBytes: qrBytes,
        clearQr: clearQr,
      ),
    );
    if (ok) reconnect();
    return ok;
  }

  Future<String?> getHostQrSignedUrl(String qrPath) async {
    return fundRepository?.getHostQrSignedUrl(qrPath);
  }

  Future<bool> deleteFund() async {
    final repo = fundRepository;
    if (repo == null) return false;
    return _runAction(() => repo.deleteFund(fundId));
  }

  Future<String?> getProofSignedUrl(String proofPath) =>
      _ledgerRepository.getProofSignedUrl(proofPath);

  Future<bool> confirmPayment(String paymentId) async {
    return _runOptimisticPaymentAction(
      optimisticSnapshot: _withUpdatedPayment(
        paymentId,
        status: PaymentStatus.confirmed,
        rejectionReason: null,
      ),
      action: () => _ledgerRepository.confirmPayment(
        fundId: fundId,
        paymentId: paymentId,
      ),
    );
  }

  Future<bool> rejectPayment(String paymentId, String reason) async {
    return _runOptimisticPaymentAction(
      optimisticSnapshot: _withUpdatedPayment(
        paymentId,
        status: PaymentStatus.due,
        rejectionReason: reason.trim(),
      ),
      action: () => _ledgerRepository.rejectPayment(
        fundId: fundId,
        paymentId: paymentId,
        reason: reason,
      ),
    );
  }

  Future<bool> reversePayment(String paymentId, String reason) async {
    return _runOptimisticPaymentAction(
      optimisticSnapshot: _withUpdatedPayment(
        paymentId,
        status: PaymentStatus.reversed,
        rejectionReason: reason.trim(),
      ),
      action: () => _ledgerRepository.reversePayment(
        fundId: fundId,
        paymentId: paymentId,
        reason: reason,
      ),
    );
  }

  Future<bool> runDraw(String cycleId) async {
    return _runAction(
      () => _ledgerRepository.runDraw(fundId: fundId, cycleId: cycleId),
    );
  }

  Future<bool> redrawCycle(
    String cycleId, {
    String reason = 'Winner declined',
  }) async {
    return _runAction(
      () => _ledgerRepository.redrawCycle(
        fundId: fundId,
        cycleId: cycleId,
        reason: reason,
      ),
    );
  }

  Future<bool> acceptGuarantor(String cycleId) async {
    return _runAction(
      () => _ledgerRepository.acceptGuarantor(fundId: fundId, cycleId: cycleId),
    );
  }

  Future<bool> recordPayout(String cycleId, String reference) async {
    return _runAction(
      () => _ledgerRepository.recordPayout(
        fundId: fundId,
        cycleId: cycleId,
        reference: reference,
      ),
    );
  }

  Future<bool> acknowledgePayout(String cycleId) async {
    return _runAction(
      () =>
          _ledgerRepository.acknowledgePayout(fundId: fundId, cycleId: cycleId),
    );
  }

  Future<String?> requestActiveFundEdit({
    required String name,
    required int instalmentPaise,
    required int dueDay,
    required int totalDurationDays,
  }) async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final result = await _ledgerRepository.requestActiveFundEdit(
        fundId: fundId,
        name: name,
        instalmentPaise: instalmentPaise,
        dueDay: dueDay,
        totalDurationDays: totalDurationDays,
      );
      reconnect();
      return result;
    } catch (e) {
      final raw = e.toString();
      final match = RegExp(r'message:\s*([^,\)]+)').firstMatch(raw);
      _errorMessage = match != null
          ? match.group(1)!.trim()
          : raw.replaceFirst('StateError: ', '');
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> respondFundEditRequest(String requestId, bool approve) async {
    final ok = await _runAction(
      () => _ledgerRepository.respondFundEditRequest(
        fundId: fundId,
        requestId: requestId,
        approve: approve,
      ),
    );
    if (ok) {
      reconnect();
    }
    return ok;
  }

  Future<bool> coverWithDeposit(String paymentId) async {
    return _runAction(() async {
      await _protectionRepository.coverWithDeposit(
        fundId: fundId,
        paymentId: paymentId,
      );
      _deposits = await _protectionRepository.listDeposits(fundId);
    });
  }

  Future<bool> coverWithGuarantor(String paymentId) async {
    return _runAction(() async {
      await _protectionRepository.coverWithGuarantor(
        fundId: fundId,
        paymentId: paymentId,
      );
      _deposits = await _protectionRepository.listDeposits(fundId);
    });
  }

  Future<void> selectCycle(String cycleId) async {
    _selectedCycleId = cycleId;
    _errorMessage = null;
    final cached = _cycleCache[cycleId];
    if (cached != null) {
      _snapshot = cached;
      notifyListeners();
    }
    try {
      final fresh = await _ledgerRepository.getFundLedger(
        fundId,
        cycleId: cycleId,
      );
      _cycleCache[cycleId] = fresh;
      if (_selectedCycleId == cycleId) {
        _snapshot = fresh;
        notifyListeners();
      }
    } catch (e) {
      final raw = e.toString();
      final match = RegExp(r'message:\s*([^,\)]+)').firstMatch(raw);
      _errorMessage = match != null
          ? match.group(1)!.trim()
          : raw.replaceFirst('StateError: ', '');
      notifyListeners();
    }
  }

  void clearError() {
    if (_errorMessage != null) {
      _errorMessage = null;
      notifyListeners();
    }
  }

  Future<bool> setCoHost(String membershipId, bool isCoHost) async {
    if (fundRepository == null) return false;
    return _runAction(() async {
      await fundRepository!.setCoHost(fundId, membershipId, isCoHost);
      _snapshot = await _ledgerRepository.getFundLedger(
        fundId,
        cycleId: _selectedCycleId,
      );
    });
  }

  Future<bool> transferHost(String membershipId) async {
    if (fundRepository == null) return false;
    return _runAction(() async {
      await fundRepository!.transferHost(fundId, membershipId);
      _snapshot = await _ledgerRepository.getFundLedger(
        fundId,
        cycleId: _selectedCycleId,
      );
    });
  }

  Future<bool> returnDeposit(String depositId) async {
    return _runAction(() async {
      await _protectionRepository.returnDeposit(
        fundId: fundId,
        depositId: depositId,
      );
      _deposits = await _protectionRepository.listDeposits(fundId);
    });
  }

  Future<bool> _runAction(Future<void> Function() action) async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await action();
      return true;
    } catch (e) {
      final raw = e.toString();
      final match = RegExp(r'message:\s*([^,\)]+)').firstMatch(raw);
      _errorMessage = match != null
          ? match.group(1)!.trim()
          : raw.replaceFirst('StateError: ', '');
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _fallbackTimer?.cancel();
    _disconnectGraceTimer?.cancel();
    super.dispose();
  }
}
