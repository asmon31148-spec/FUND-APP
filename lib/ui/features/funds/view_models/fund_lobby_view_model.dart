import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mandli/data/repositories/fund_repository.dart';
import 'package:mandli/domain/models/fund.dart';

class FundLobbyViewModel extends ChangeNotifier {
  FundLobbyViewModel({
    required this._fundRepository,
    required this.fundId,
    String? initialInviteCode,
  }) : _inviteCode = initialInviteCode {
    final cached = _memoryCache['${identityHashCode(_fundRepository)}:$fundId'];
    if (cached != null) {
      _detail = cached;
      _inviteCode ??= cached.latestInviteCode;
      _isLoading = false;
    }
  }

  static final Map<String, FundDetail> _memoryCache = {};

  final FundRepository _fundRepository;
  final String fundId;
  StreamSubscription<FundDetail>? _subscription;

  FundDetail? _detail;
  FundDetail? get detail => _detail;

  String? _inviteCode;
  String? get inviteCode => _inviteCode ?? _detail?.latestInviteCode;

  bool _isLoading = true;
  bool get isLoading => _isLoading;

  bool _isBusy = false;
  bool get isBusy => _isBusy;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  void startWatching() {
    _subscription?.cancel();
    if (_detail == null) {
      _isLoading = true;
    }
    _errorMessage = null;
    notifyListeners();

    _subscription = _fundRepository
        .watchFundDetail(fundId)
        .listen(
          (fresh) {
            _detail = fresh;
            _memoryCache['${identityHashCode(_fundRepository)}:$fundId'] =
                fresh;
            _inviteCode ??= fresh.latestInviteCode;
            _isLoading = false;
            _errorMessage = null;
            notifyListeners();
          },
          onError: (_) {
            _isLoading = false;
            if (_detail == null) {
              _errorMessage = 'Could not load fund details.';
            }
            notifyListeners();
          },
        );
  }

  void reconnect() => startWatching();

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    if (_detail == null) {
      _isLoading = true;
    }
    _errorMessage = null;
    notifyListeners();

    try {
      final fresh = await _fundRepository.getFundDetail(fundId);
      _detail = fresh;
      _memoryCache['${identityHashCode(_fundRepository)}:$fundId'] = fresh;
      _inviteCode ??= fresh.latestInviteCode;
    } catch (_) {
      if (_detail == null) {
        _errorMessage = 'Could not load fund details.';
      }
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> resetInviteCode() async {
    await _runBusy(() async {
      _inviteCode = await _fundRepository.resetInviteCode(fundId);
      _detail = await _fundRepository.getFundDetail(fundId);
    });
  }

  Future<void> approveMember(String membershipId) async {
    await _runBusy(() async {
      await _fundRepository.approveMembership(fundId, membershipId);
      _detail = await _fundRepository.getFundDetail(fundId);
    });
  }

  Future<void> rejectMember(String membershipId) async {
    await _runBusy(() async {
      await _fundRepository.rejectMembership(fundId, membershipId);
      _detail = await _fundRepository.getFundDetail(fundId);
    });
  }

  Future<bool> addGuest(String guestName, int shareCount) async {
    var ok = false;
    await _runBusy(() async {
      await _fundRepository.addGuestMember(
        fundId: fundId,
        guestName: guestName,
        shareCount: shareCount,
      );
      _detail = await _fundRepository.getFundDetail(fundId);
      ok = true;
    });
    return ok;
  }

  Future<void> acceptRules() async {
    await _runBusy(() async {
      await _fundRepository.acceptRules(fundId);
      _detail = await _fundRepository.getFundDetail(fundId);
    });
  }

  Future<bool> startFund() async {
    var started = false;
    await _runBusy(() async {
      await _fundRepository.startFund(fundId);
      _detail = await _fundRepository.getFundDetail(fundId);
      started = true;
    });
    return started;
  }

  Future<void> setCoHost(String membershipId, bool isCoHost) async {
    await _runBusy(() async {
      await _fundRepository.setCoHost(fundId, membershipId, isCoHost);
      _detail = await _fundRepository.getFundDetail(fundId);
    });
  }

  Future<void> transferHost(String membershipId) async {
    await _runBusy(() async {
      await _fundRepository.transferHost(fundId, membershipId);
      _detail = await _fundRepository.getFundDetail(fundId);
    });
  }

  Future<bool> updateDraftFund({
    required String name,
    required int instalmentPaise,
    required int totalShares,
    required int dueDay,
  }) async {
    var ok = false;
    await _runBusy(() async {
      await _fundRepository.updateDraftFund(
        fundId: fundId,
        name: name,
        instalmentPaise: instalmentPaise,
        totalShares: totalShares,
        dueDay: dueDay,
      );
      _detail = await _fundRepository.getFundDetail(fundId);
      ok = true;
    });
    return ok;
  }

  Future<bool> deleteDraftFund() async {
    var deleted = false;
    await _runBusy(() async {
      await _fundRepository.deleteDraftFund(fundId);
      deleted = true;
    });
    return deleted;
  }

  Future<void> removeMember(String membershipId) async {
    await _runBusy(() async {
      await _fundRepository.removeDraftMember(fundId, membershipId);
      _detail = await _fundRepository.getFundDetail(fundId);
    });
  }

  Future<void> _runBusy(Future<void> Function() action) async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await action();
    } catch (e) {
      final msg = e.toString();
      final match = RegExp(r'message:\s*([^,\)]+)').firstMatch(msg);
      _errorMessage = match != null
          ? match.group(1)!.trim()
          : msg.replaceFirst('StateError: ', '');
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }
}
