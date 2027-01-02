import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mandli/data/services/supabase_config.dart';
import 'package:mandli/domain/models/user_profile.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Contract for authentication and profile name management.
abstract interface class AuthRepository {
  Stream<UserProfile?> get authStateChanges;
  UserProfile? get currentUser;

  Future<void> signInWithGoogle();
  Future<void> sendMagicLink(String email);
  Future<void> signInWithPassword(String email, String password);
  Future<void> signUpWithPassword(String email, String password);
  Future<void> signInPreview(String email);
  Future<UserProfile> updateDisplayName(String displayName);
  Future<UserProfile> updateAvatar(Uint8List? bytes);
  Future<void> signOut();
}

/// Real Supabase-backed auth & profile repository.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  @override
  Stream<UserProfile?> get authStateChanges {
    return _client.auth.onAuthStateChange.map((data) {
      final user = data.session?.user;
      if (user == null) return null;
      return _mapUser(user);
    });
  }

  @override
  UserProfile? get currentUser {
    final user = _client.auth.currentUser;
    if (user == null) return null;
    return _mapUser(user);
  }

  UserProfile _mapUser(User user) {
    final meta = user.userMetadata ?? const <String, dynamic>{};
    final rawName =
        (meta['display_name'] ?? meta['full_name'] ?? meta['name'] ?? '')
            .toString()
            .trim();
    final rawAvatar = (meta['avatar_url'] ?? meta['picture'] ?? '')
        .toString()
        .trim();
    return UserProfile(
      id: user.id,
      email: user.email ?? '',
      displayName: rawName,
      avatarUrl: rawAvatar.isEmpty ? null : rawAvatar,
    );
  }

  @override
  Future<void> signInWithGoogle() async {
    if (!kIsWeb && SupabaseConfig.googleWebClientId.isNotEmpty) {
      try {
        await GoogleSignIn.instance.initialize(
          serverClientId: SupabaseConfig.googleWebClientId,
        );
        final account = await GoogleSignIn.instance.authenticate();
        final idToken = account.authentication.idToken;
        if (idToken != null) {
          await _client.auth.signInWithIdToken(
            provider: OAuthProvider.google,
            idToken: idToken,
          );
          return;
        }
      } catch (_) {
        // Fall back to OAuth if native SHA-1 / client ID is not yet linked.
      }
    }

    await _client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: kIsWeb ? null : SupabaseConfig.redirectUrl,
    );
  }

  @override
  Future<void> sendMagicLink(String email) async {
    await _client.auth.signInWithOtp(
      email: email.trim(),
      emailRedirectTo: kIsWeb ? null : SupabaseConfig.redirectUrl,
    );
  }

  @override
  Future<void> signInWithPassword(String email, String password) async {
    await _client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
  }

  @override
  Future<void> signUpWithPassword(String email, String password) async {
    await _client.auth.signUp(email: email.trim(), password: password);
  }

  @override
  Future<void> signInPreview(String email) {
    throw UnsupportedError(
      'Preview sign-in is disabled when Supabase is configured.',
    );
  }

  @override
  Future<UserProfile> updateDisplayName(String displayName) async {
    final cleaned = displayName.trim();
    final response = await _client.auth.updateUser(
      UserAttributes(data: {'display_name': cleaned}),
    );
    final user = response.user;
    if (user == null) {
      throw StateError('No active user session.');
    }

    // Best-effort sync to profiles table once Phase 2 migrations are applied.
    try {
      await _client.from('profiles').upsert({
        'id': user.id,
        'display_name': cleaned,
      });
    } catch (_) {
      // Phase 2 creates the profiles table; ignore if not migrated yet.
    }

    return _mapUser(user).copyWith(displayName: cleaned);
  }

  @override
  Future<UserProfile> updateAvatar(Uint8List? bytes) async {
    final current = _client.auth.currentUser;
    if (current == null) {
      throw StateError('No active user session.');
    }

    String? avatarUrl;
    if (bytes != null && bytes.isNotEmpty) {
      try {
        final ts = DateTime.now().millisecondsSinceEpoch;
        final path = '${current.id}/avatar-$ts.jpg';
        await _client.storage
            .from('avatars')
            .uploadBinary(
              path,
              bytes,
              fileOptions: const FileOptions(upsert: true),
            );
        avatarUrl = _client.storage.from('avatars').getPublicUrl(path);
      } catch (_) {
        // Fallback if avatars bucket is not yet created: store compact data URI
        avatarUrl = 'data:image/jpeg;base64,${base64Encode(bytes)}';
      }
    }

    final response = await _client.auth.updateUser(
      UserAttributes(data: {'avatar_url': avatarUrl}),
    );
    final user = response.user ?? current;
    return _mapUser(user)
        .copyWith(avatarUrl: avatarUrl, clearAvatar: avatarUrl == null);
  }

  @override
  Future<void> signOut() async {
    await _client.auth.signOut();
  }
}

/// Local preview repository used only when Supabase keys are not yet supplied.
class LocalPreviewAuthRepository implements AuthRepository {
  LocalPreviewAuthRepository({required this._prefs}) {
    final signedIn = _prefs.getBool(_keySignedIn) ?? false;
    if (signedIn) {
      _currentUser = UserProfile(
        id: 'preview-user',
        email: _prefs.getString(_keyEmail) ?? 'friend@mandli.app',
        displayName: _prefs.getString(_keyDisplayName) ?? '',
        isLocalPreview: true,
      );
    }
  }

  static const _keySignedIn = 'preview_signed_in';
  static const _keyEmail = 'preview_email';
  static const _keyDisplayName = 'preview_display_name';

  final SharedPreferences _prefs;
  final StreamController<UserProfile?> _controller =
      StreamController<UserProfile?>.broadcast();

  UserProfile? _currentUser;

  @override
  Stream<UserProfile?> get authStateChanges => _controller.stream;

  @override
  UserProfile? get currentUser => _currentUser;

  @override
  Future<void> signInWithGoogle() async {
    await signInPreview('friend@gmail.com', defaultName: 'Aarav');
  }

  @override
  Future<void> sendMagicLink(String email) async {
    await signInPreview(email);
  }

  @override
  Future<void> signInWithPassword(String email, String password) async {
    await signInPreview(email);
  }

  @override
  Future<void> signUpWithPassword(String email, String password) async {
    await signInPreview(email);
  }

  @override
  Future<void> signInPreview(String email, {String defaultName = ''}) async {
    final cleanedEmail = email.trim();
    final existingName = _prefs.getString(_keyDisplayName) ?? defaultName;
    await _prefs.setBool(_keySignedIn, true);
    await _prefs.setString(_keyEmail, cleanedEmail);
    await _prefs.setString(_keyDisplayName, existingName);

    _currentUser = UserProfile(
      id: 'preview-user',
      email: cleanedEmail,
      displayName: existingName,
      isLocalPreview: true,
    );
    _controller.add(_currentUser);
  }

  @override
  Future<UserProfile> updateDisplayName(String displayName) async {
    final current = _currentUser;
    if (current == null) {
      throw StateError('No active user session.');
    }
    final cleaned = displayName.trim();
    await _prefs.setString(_keyDisplayName, cleaned);
    _currentUser = current.copyWith(displayName: cleaned);
    _controller.add(_currentUser);
    return _currentUser!;
  }

  @override
  Future<UserProfile> updateAvatar(Uint8List? bytes) async {
    final current = _currentUser;
    if (current == null) {
      throw StateError('No active user session.');
    }
    final url = (bytes == null || bytes.isEmpty)
        ? null
        : 'data:image/jpeg;base64,${base64Encode(bytes)}';
    _currentUser = current.copyWith(avatarUrl: url, clearAvatar: url == null);
    _controller.add(_currentUser);
    return _currentUser!;
  }

  @override
  Future<void> signOut() async {
    await _prefs.setBool(_keySignedIn, false);
    _currentUser = null;
    _controller.add(null);
  }

  void dispose() {
    _controller.close();
  }
}
