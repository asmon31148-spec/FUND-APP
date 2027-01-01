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
  });

  final LedgerRepository _ledgerRepository;
  final ProtectionRepository _protectionRepository;
  final FundRepository? fundRepository;
  final String fundId;

  StreamSubscription<FundLedgerSnapshot>? _subscription;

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

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  void startWatching() {
    _subscription?.cancel();
    _isLoading = true;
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
            if (resolved.activeCycle != null) {
              _cycleCache[resolved.activeCycle!.id] = resolved;
            }
            try {
              _deposits = await _protectionRepository.listDeposits(fundId);
            } catch (_) {}
            _isLoading = false;
            _errorMessage = null;
            notifyListeners();
          },
          onError: (_) {
            _isLoading = false;
            _errorMessage = 'Could not load fund ledger.';
            notifyListeners();
          },
        );
  }

  Future<bool> claimPayment({
    required String cycleId,
    required String shareId,
    required String reference,
    Uint8List? proofBytes,
    String? proofExt,
  }) async {
    return _runAction(
      () => _ledgerRepository.claimPayment(
        fundId: fundId,
        cycleId: cycleId,
        shareId: shareId,
        reference: reference,
        proofBytes: proofBytes,
        proofExt: proofExt,
      ),
    );
  }

  Future<String?> getProofSignedUrl(String proofPath) =>
      _ledgerRepository.getProofSignedUrl(proofPath);

  Future<bool> confirmPayment(String paymentId) async {
    return _runAction(
      () => _ledgerRepository.confirmPayment(
        fundId: fundId,
        paymentId: paymentId,
      ),
    );
  }

  Future<bool> rejectPayment(String paymentId, String reason) async {
    return _runAction(
      () => _ledgerRepository.rejectPayment(
        fundId: fundId,
        paymentId: paymentId,
        reason: reason,
      ),
    );
  }

  Future<bool> reversePayment(String paymentId, String reason) async {
    return _runAction(
      () => _ledgerRepository.reversePayment(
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
    super.dispose();
  }
}
