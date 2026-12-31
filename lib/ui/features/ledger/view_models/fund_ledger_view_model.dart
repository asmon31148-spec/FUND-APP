import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mandli/data/repositories/ledger_repository.dart';
import 'package:mandli/domain/models/ledger.dart';

class FundLedgerViewModel extends ChangeNotifier {
  FundLedgerViewModel({
    required this._ledgerRepository,
    required this.fundId,
  });

  final LedgerRepository _ledgerRepository;
  final String fundId;

  StreamSubscription<FundLedgerSnapshot>? _subscription;

  FundLedgerSnapshot? _snapshot;
  FundLedgerSnapshot? get snapshot => _snapshot;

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

    _subscription = _ledgerRepository.watchFundLedger(fundId).listen(
      (data) {
        _snapshot = data;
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
  }) async {
    return _runAction(
      () => _ledgerRepository.claimPayment(
        fundId: fundId,
        cycleId: cycleId,
        shareId: shareId,
        reference: reference,
      ),
    );
  }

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
      () => _ledgerRepository.acknowledgePayout(
        fundId: fundId,
        cycleId: cycleId,
      ),
    );
  }

  Future<bool> _runAction(Future<void> Function() action) async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await action();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('StateError: ', '');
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
