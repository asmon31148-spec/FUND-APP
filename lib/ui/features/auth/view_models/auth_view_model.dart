import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mandli/data/repositories/auth_repository.dart';
import 'package:mandli/domain/models/user_profile.dart';

/// Manages authentication, profile name editing, and Phase 1 routing state.
class AuthViewModel extends ChangeNotifier {
  AuthViewModel({
    required this._authRepository,
    required this.isSupabaseConfigured,
  }) {
    _user = _authRepository.currentUser;
    _subscription = _authRepository.authStateChanges.listen((user) {
      _user = user;
      _isEditingName = false;
      notifyListeners();
    });
  }

  final AuthRepository _authRepository;
  final bool isSupabaseConfigured;
  StreamSubscription<UserProfile?>? _subscription;

  UserProfile? _user;
  UserProfile? get user => _user;

  bool _isBusy = false;
  bool get isBusy => _isBusy;

  bool _magicLinkSent = false;
  bool get magicLinkSent => _magicLinkSent;

  bool _isEditingName = false;
  bool get isEditingName => _isEditingName;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  bool get needsProfileName {
    final current = _user;
    if (current == null) return false;
    return !current.hasDisplayName || _isEditingName;
  }

  void startEditingName() {
    _isEditingName = true;
    _errorMessage = null;
    notifyListeners();
  }

  void cancelEditingName() {
    if (_user?.hasDisplayName ?? false) {
      _isEditingName = false;
      _errorMessage = null;
      notifyListeners();
    }
  }

  void clearError() {
    if (_errorMessage != null) {
      _errorMessage = null;
      notifyListeners();
    }
  }

  Future<void> signInWithGoogle() async {
    await _runAction(() async {
      await _authRepository.signInWithGoogle();
    });
  }

  Future<void> sendMagicLink(String email) async {
    final cleaned = email.trim();
    if (cleaned.isEmpty || !cleaned.contains('@')) {
      _errorMessage = 'Enter a valid email address.';
      notifyListeners();
      return;
    }

    await _runAction(() async {
      await _authRepository.sendMagicLink(cleaned);
      if (isSupabaseConfigured) {
        _magicLinkSent = true;
      }
    });
  }

  Future<void> signInWithPassword(String email, String password) async {
    final cleaned = email.trim();
    if (cleaned.isEmpty || !cleaned.contains('@')) {
      _errorMessage = 'Enter a valid email address.';
      notifyListeners();
      return;
    }
    if (password.length < 6) {
      _errorMessage = 'Password must be at least 6 characters.';
      notifyListeners();
      return;
    }
    await _runAction(() async {
      await _authRepository.signInWithPassword(cleaned, password);
    });
  }

  Future<void> signUpWithPassword(String email, String password) async {
    final cleaned = email.trim();
    if (cleaned.isEmpty || !cleaned.contains('@')) {
      _errorMessage = 'Enter a valid email address.';
      notifyListeners();
      return;
    }
    if (password.length < 6) {
      _errorMessage = 'Password must be at least 6 characters.';
      notifyListeners();
      return;
    }
    await _runAction(() async {
      await _authRepository.signUpWithPassword(cleaned, password);
    });
  }

  Future<bool> saveDisplayName(String displayName) async {
    final cleaned = displayName.trim();
    if (cleaned.isEmpty) {
      _errorMessage = 'Enter the name your friends know you by.';
      notifyListeners();
      return false;
    }

    var saved = false;
    await _runAction(() async {
      _user = await _authRepository.updateDisplayName(cleaned);
      _isEditingName = false;
      saved = true;
    });
    return saved;
  }

  Future<void> signOut() async {
    await _runAction(() async {
      _magicLinkSent = false;
      _isEditingName = false;
      await _authRepository.signOut();
    });
  }

  Future<void> _runAction(Future<void> Function() action) async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await action();
    } catch (e) {
      _errorMessage = 'Something went wrong. Please try again.';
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
