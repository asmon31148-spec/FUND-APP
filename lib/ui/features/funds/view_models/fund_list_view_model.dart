import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mandli/data/repositories/fund_repository.dart';
import 'package:mandli/domain/models/fund.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FundListViewModel extends ChangeNotifier {
  FundListViewModel({required this._fundRepository}) {
    final cached = _memoryCacheByRepo[identityHashCode(_fundRepository)];
    if (cached != null && cached.isNotEmpty) {
      _funds = cached;
    }
  }

  static const String _cacheKey = 'orbit_cached_funds_v1';
  static final Map<int, List<Fund>> _memoryCacheByRepo = {};

  final FundRepository _fundRepository;
  StreamSubscription<List<Fund>>? _subscription;

  List<Fund> _funds = const [];
  List<Fund> get funds => _funds;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  bool _isBusy = false;
  bool get isBusy => _isBusy;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  Future<void> startWatching() async {
    _subscription?.cancel();
    if (_funds.isEmpty) {
      final diskCached = await _readDiskCache();
      if (diskCached.isNotEmpty) {
        _funds = diskCached;
        _memoryCacheByRepo[identityHashCode(_fundRepository)] = diskCached;
        notifyListeners();
      } else {
        _isLoading = true;
        notifyListeners();
      }
    }
    _errorMessage = null;

    _subscription = _fundRepository.watchMyFunds().listen(
      (fresh) async {
        _funds = fresh;
        _memoryCacheByRepo[identityHashCode(_fundRepository)] = fresh;
        _isLoading = false;
        _errorMessage = null;
        notifyListeners();
        await _writeDiskCache(fresh);
      },
      onError: (_) {
        _isLoading = false;
        _errorMessage = 'Could not load your funds. Pull to refresh.';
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

  Future<void> loadFunds() async {
    // Show cached funds immediately (memory first, then SharedPreferences),
    // then refresh quietly from Supabase in the background.
    if (_funds.isEmpty) {
      final diskCached = await _readDiskCache();
      if (diskCached.isNotEmpty) {
        _funds = diskCached;
        _memoryCacheByRepo[identityHashCode(_fundRepository)] = diskCached;
        notifyListeners();
      } else {
        _isLoading = true;
        notifyListeners();
      }
    }
    _errorMessage = null;

    try {
      final fresh = await _fundRepository.listMyFunds();
      _funds = fresh;
      _memoryCacheByRepo[identityHashCode(_fundRepository)] = fresh;
      await _writeDiskCache(fresh);
    } catch (_) {
      _errorMessage = 'Could not load your funds. Pull to refresh.';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<List<Fund>> _readDiskCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded.map((e) {
        final m = e as Map<String, dynamic>;
        return Fund(
          id: m['id'] as String,
          name: m['name'] as String,
          status: FundStatus.fromString(m['status'] as String? ?? 'draft'),
          instalmentPaise: m['instalmentPaise'] as int,
          totalShares: m['totalShares'] as int,
          dueDay: m['dueDay'] as int,
          maxSharesPerMember: m['maxSharesPerMember'] as int? ?? 2,
          createdBy: m['createdBy'] as String? ?? '',
          cycleFrequency: CycleFrequency.fromString(
            m['cycleFrequency'] as String? ?? 'monthly',
          ),
          cycleIntervalDays: m['cycleIntervalDays'] as int?,
          totalDurationDays: m['totalDurationDays'] as int?,
          startedAt: m['startedAt'] != null
              ? DateTime.tryParse(m['startedAt'] as String)
              : null,
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _writeDiskCache(List<Fund> funds) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(
        funds
            .map(
              (f) => {
                'id': f.id,
                'name': f.name,
                'status': f.status.name,
                'instalmentPaise': f.instalmentPaise,
                'totalShares': f.totalShares,
                'dueDay': f.dueDay,
                'maxSharesPerMember': f.maxSharesPerMember,
                'createdBy': f.createdBy,
                'cycleFrequency': f.cycleFrequency.apiValue,
                'cycleIntervalDays': f.cycleIntervalDays,
                'totalDurationDays': f.totalDurationDays,
                'startedAt': f.startedAt?.toIso8601String(),
              },
            )
            .toList(),
      );
      await prefs.setString(_cacheKey, encoded);
    } catch (_) {}
  }

  Future<({String fundId, String inviteCode})?> createFund({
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
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final result = await _fundRepository.createFund(
        name: name,
        instalmentPaise: instalmentPaise,
        totalShares: totalShares,
        dueDay: dueDay,
        hostShares: hostShares,
        maxSharesPerMember: maxSharesPerMember,
        cycleFrequency: cycleFrequency,
        cycleIntervalDays: cycleIntervalDays,
        totalDurationDays: totalDurationDays,
      );
      await loadFunds();
      return result;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<String?> joinWithCode({
    required String inviteCode,
    required int shareCount,
    required bool acceptedRules,
  }) async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final fundId = await _fundRepository.joinWithCode(
        inviteCode: inviteCode,
        shareCount: shareCount,
        acceptedRules: acceptedRules,
      );
      await loadFunds();
      return fundId;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<List<({String membershipId, String guestName, int shareCount})>>
  listUnclaimedGuests(String inviteCode) async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      return await _fundRepository.listUnclaimedGuests(inviteCode);
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('StateError: ', '');
      return const [];
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<String?> claimGuestSeat({
    required String inviteCode,
    required String membershipId,
    required bool acceptedRules,
  }) async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final fundId = await _fundRepository.claimGuestSeat(
        inviteCode: inviteCode,
        membershipId: membershipId,
        acceptedRules: acceptedRules,
      );
      await loadFunds();
      return fundId;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('StateError: ', '');
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }
}
