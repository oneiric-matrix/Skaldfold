import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// OAuth 2.0 Web Client ID required by `google_sign_in` v7 on Android
/// Credential Manager to return ID/access tokens.
const String kGoogleServerClientId = String.fromEnvironment(
  'GOOGLE_SERVER_CLIENT_ID',
  defaultValue:
      '965329914723-76t2jni2upc1nt560t9nltfask3hs3oc.apps.googleusercontent.com',
);

/// OAuth scopes requested when signing in with or linking a Google account.
const List<String> kGoogleDriveScopes = [
  'email',
  'profile',
  'https://www.googleapis.com/auth/drive.readonly',
  'https://www.googleapis.com/auth/drive.appdata',
];

enum AuthProviderKind { local, google, apple }

/// Google Identity Services issues browser access tokens valid for ~60 minutes.
/// Using a 55-minute client TTL avoids firing doomed 401 requests (and
/// triggering repeated re-auth popups/lag on iPadOS Safari).
const Duration kGoogleAccessTokenCacheTtl = Duration(minutes: 55);

/// Active signed-in session state.
class AuthSession {
  const AuthSession({
    required this.username,
    required this.email,
    required this.provider,
    this.googleAccessToken,
    this.googleAccessTokenExpiresAt,
  });

  final String username;
  final String email;
  final AuthProviderKind provider;
  final String? googleAccessToken;
  final DateTime? googleAccessTokenExpiresAt;

  bool get isGoogleLinked =>
      provider == AuthProviderKind.google || googleAccessToken != null;

  bool get hasValidCachedGoogleToken {
    final token = googleAccessToken;
    if (token == null || token.isEmpty) {
      return false;
    }
    final expiry = googleAccessTokenExpiresAt;
    if (expiry == null) {
      return true;
    }
    return DateTime.now().toUtc().isBefore(expiry);
  }

  Map<String, dynamic> toJson() => {
        'username': username,
        'email': email,
        'provider': provider.name,
        if (googleAccessToken != null && googleAccessToken!.isNotEmpty)
          'googleAccessToken': googleAccessToken,
        if (googleAccessTokenExpiresAt != null)
          'googleAccessTokenExpiresAt':
              googleAccessTokenExpiresAt!.toUtc().toIso8601String(),
      };

  static AuthSession? fromJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return null;
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final providerName = map['provider'] as String? ?? 'local';
      final provider = AuthProviderKind.values.firstWhere(
        (p) => p.name == providerName,
        orElse: () => AuthProviderKind.local,
      );
      final rawToken = map['googleAccessToken'] as String?;
      final rawExpiry = map['googleAccessTokenExpiresAt'] as String?;
      final nowUtc = DateTime.now().toUtc();
      // Allow a 5-minute clock-skew buffer while still rejecting legacy 7-day tokens.
      final maxValidExpiry =
          nowUtc.add(kGoogleAccessTokenCacheTtl + const Duration(minutes: 5));
      final expiry =
          rawExpiry != null ? DateTime.tryParse(rawExpiry)?.toUtc() : null;
      final tokenStillValid = rawToken != null &&
          rawToken.isNotEmpty &&
          expiry != null &&
          nowUtc.isBefore(expiry) &&
          !expiry.isAfter(maxValidExpiry);
      return AuthSession(
        username: map['username'] as String? ?? '',
        email: map['email'] as String? ?? '',
        provider: provider,
        googleAccessToken: tokenStillValid ? rawToken : null,
        googleAccessTokenExpiresAt: tokenStillValid ? expiry : null,
      );
    } on Object {
      return null;
    }
  }
}

/// Exception thrown for user-facing authentication failures.
class AuthException implements Exception {
  const AuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Hashes a password with a simple per-user salt using SHA-256.
String hashPassword(String username, String password) {
  final input = utf8.encode('skaldfold:${username.toLowerCase()}:$password');
  return sha256.convert(input).toString();
}

const String _kSessionKey = 'skaldfold_auth_session';
const String _kLocalUsersKey = 'skaldfold_local_users';

/// Manages local accounts, Google Sign-In (v7 API), and persisted sessions.
class AuthController extends StateNotifier<AuthSession?> {
  AuthController({
    AuthSession? initialSession,
    this.enableGoogleSignIn = true,
  }) : super(initialSession);

  final bool enableGoogleSignIn;
  bool _googleInitialized = false;
  StreamSubscription<GoogleSignInAuthenticationEvent>? _authEventsSub;

  /// Initializes `GoogleSignIn` for the current platform and subscribes to
  /// `authenticationEvents` (required on Web where `renderButton()` is used).
  Future<void> ensureGoogleInitialized() async {
    if (!enableGoogleSignIn || _googleInitialized) {
      return;
    }
    await GoogleSignIn.instance.initialize(
      clientId: kIsWeb ? kGoogleServerClientId : null,
      serverClientId: kIsWeb ? null : kGoogleServerClientId,
    );
    _googleInitialized = true;
    _authEventsSub ??= GoogleSignIn.instance.authenticationEvents.listen(
      (event) {
        if (event is GoogleSignInAuthenticationEventSignIn) {
          unawaited(_completeGoogleSignIn(event.user));
        }
      },
      onError: (Object _) {
        // Ignore background stream errors; interactive callers handle errors.
      },
    );
  }

  Future<void> _completeGoogleSignIn(GoogleSignInAccount account) async {
    String? accessToken;
    try {
      final auth = await account.authorizationClient.authorizeScopes(
        kGoogleDriveScopes,
      );
      accessToken = auth.accessToken;
    } on Object {
      // Account authenticated even if Drive scope prompt was deferred/cancelled.
      accessToken = null;
    }
    final session = AuthSession(
      username: account.displayName?.trim().isNotEmpty == true
          ? account.displayName!.trim()
          : account.email,
      email: account.email,
      provider: AuthProviderKind.google,
      googleAccessToken: accessToken,
      googleAccessTokenExpiresAt: accessToken != null
          ? DateTime.now().toUtc().add(kGoogleAccessTokenCacheTtl)
          : null,
    );
    await _persistSession(session);
    state = session;
  }

  @override
  void dispose() {
    unawaited(_authEventsSub?.cancel());
    super.dispose();
  }

  /// Loads any previously persisted session from [SharedPreferences].
  Future<void> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final restored = AuthSession.fromJson(prefs.getString(_kSessionKey));
    if (restored != null) {
      state = restored;
    }
  }

  Future<void> _persistSession(AuthSession? session) async {
    final prefs = await SharedPreferences.getInstance();
    if (session == null) {
      await prefs.remove(_kSessionKey);
    } else {
      await prefs.setString(_kSessionKey, jsonEncode(session.toJson()));
    }
  }

  Future<Map<String, String>> _loadLocalUsers() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kLocalUsersKey);
    if (raw == null || raw.isEmpty) {
      return {};
    }
    return (jsonDecode(raw) as Map<String, dynamic>)
        .map((k, v) => MapEntry(k, '$v'));
  }

  Future<void> _saveLocalUsers(Map<String, String> users) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kLocalUsersKey, jsonEncode(users));
  }

  /// Creates a local account and signs the user in.
  Future<void> signUpLocal({
    required String username,
    required String password,
  }) async {
    final user = username.trim();
    if (user.length < 3) {
      throw const AuthException('Username must be at least 3 characters.');
    }
    if (password.length < 4) {
      throw const AuthException('Password must be at least 4 characters.');
    }
    final users = await _loadLocalUsers();
    final key = user.toLowerCase();
    if (users.containsKey(key)) {
      throw const AuthException('An account with that username already exists.');
    }
    users[key] = hashPassword(user, password);
    await _saveLocalUsers(users);

    final session = AuthSession(
      username: user,
      email: user,
      provider: AuthProviderKind.local,
    );
    await _persistSession(session);
    state = session;
  }

  /// Signs in with a locally stored username and password.
  Future<void> signInLocal({
    required String username,
    required String password,
  }) async {
    final user = username.trim();
    if (user.isEmpty || password.isEmpty) {
      throw const AuthException('Enter both username and password.');
    }
    final users = await _loadLocalUsers();
    final key = user.toLowerCase();
    final storedHash = users[key];
    if (storedHash == null || storedHash != hashPassword(user, password)) {
      throw const AuthException('Invalid username or password.');
    }
    final session = AuthSession(
      username: user,
      email: user,
      provider: AuthProviderKind.local,
    );
    await _persistSession(session);
    state = session;
  }

  /// Changes the password for the currently signed-in local user.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final current = state;
    if (current == null || current.provider != AuthProviderKind.local) {
      throw const AuthException(
        'Password change is only available for local accounts.',
      );
    }
    if (newPassword.length < 4) {
      throw const AuthException('New password must be at least 4 characters.');
    }
    final users = await _loadLocalUsers();
    final key = current.username.toLowerCase();
    if (users[key] != hashPassword(current.username, currentPassword)) {
      throw const AuthException('Current password is incorrect.');
    }
    users[key] = hashPassword(current.username, newPassword);
    await _saveLocalUsers(users);
  }

  /// Launches the native Google account picker and requests Drive scopes.
  Future<void> signInWithGoogle() async {
    if (!enableGoogleSignIn) {
      throw const AuthException('Google Sign-In is disabled in this environment.');
    }
    if (kIsWeb) {
      await ensureGoogleInitialized();
      throw const AuthException(
        'On Web/iPad PWA, tap the Google button below to sign in.',
      );
    }
    try {
      await ensureGoogleInitialized();
      final account = await GoogleSignIn.instance.authenticate(
        scopeHint: kGoogleDriveScopes,
      );
      await _completeGoogleSignIn(account);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const AuthException('Google Sign-In was cancelled.');
      }
      throw AuthException(
        'Google Sign-In failed (${e.code.name}). Check SHA-1/OAuth client setup in Google Cloud Console.',
      );
    }
  }

  /// Clears any locally cached Google access token (e.g. after a 401 response
  /// from Google Drive) so the next request fetches a fresh token.
  Future<void> clearCachedGoogleAccessToken() async {
    final current = state;
    if (current == null || current.googleAccessToken == null) {
      return;
    }
    final cleared = AuthSession(
      username: current.username,
      email: current.email,
      provider: current.provider,
    );
    await _persistSession(cleared);
    state = cleared;
  }

  Future<String>? _inFlightTokenRequest;
  DateTime? _lastAuthFailureAt;
  static const Duration _kAuthFailureCooldown = Duration(seconds: 30);

  /// Returns a cached (up to 55-minute TTL) or fresh Google OAuth access
  /// token for Drive API v3 calls.
  ///
  /// When [interactive] is `false` on Web, never invokes `authorizeScopes()`
  /// (which would open a Google OAuth popup without a user gesture and cause
  /// lag/reload loops on iPadOS Safari).
  Future<String> requireGoogleAccessToken({
    bool forceRefresh = false,
    bool interactive = true,
  }) async {
    if (!forceRefresh && state?.hasValidCachedGoogleToken == true) {
      return state!.googleAccessToken!;
    }
    if (!enableGoogleSignIn) {
      throw const AuthException('Google account is not linked.');
    }
    if (kIsWeb && !interactive) {
      throw const AuthException(
        'Google session expired. Tap Rescan to sign in again.',
      );
    }
    if (kIsWeb && _lastAuthFailureAt != null) {
      final elapsed = DateTime.now().toUtc().difference(_lastAuthFailureAt!);
      if (elapsed < _kAuthFailureCooldown) {
        final remaining = (_kAuthFailureCooldown - elapsed).inSeconds;
        throw AuthException(
          'Google sign-in paused after a recent error. Try again in ${remaining}s.',
        );
      }
    }
    // Single-flight guard: share one OAuth prompt if multiple requests fire.
    final pending = _inFlightTokenRequest;
    if (pending != null) {
      return pending;
    }
    final future = _fetchFreshGoogleAccessToken();
    _inFlightTokenRequest = future;
    try {
      return await future;
    } finally {
      _inFlightTokenRequest = null;
    }
  }

  Future<String> _fetchFreshGoogleAccessToken() async {
    await ensureGoogleInitialized();

    final expiry = DateTime.now().toUtc().add(kGoogleAccessTokenCacheTtl);
    if (kIsWeb) {
      try {
        final auth = await GoogleSignIn.instance.authorizationClient
            .authorizeScopes(kGoogleDriveScopes);
        final token = auth.accessToken;
        _lastAuthFailureAt = null;
        final current = state;
        if (current != null) {
          final updated = AuthSession(
            username: current.username,
            email: current.email,
            provider: current.provider,
            googleAccessToken: token,
            googleAccessTokenExpiresAt: expiry,
          );
          await _persistSession(updated);
          state = updated;
        }
        return token;
      } on AuthException {
        _lastAuthFailureAt = DateTime.now().toUtc();
        rethrow;
      } on Object {
        _lastAuthFailureAt = DateTime.now().toUtc();
        throw const AuthException(
          'Google session expired or popup was blocked. Tap Rescan to reconnect.',
        );
      }
    }

    final account = await GoogleSignIn.instance.authenticate(
      scopeHint: kGoogleDriveScopes,
    );
    final auth = await account.authorizationClient.authorizeScopes(
      kGoogleDriveScopes,
    );
    final token = auth.accessToken;
    final updated = AuthSession(
      username: account.displayName?.trim().isNotEmpty == true
          ? account.displayName!.trim()
          : account.email,
      email: account.email,
      provider: state?.provider ?? AuthProviderKind.google,
      googleAccessToken: token,
      googleAccessTokenExpiresAt: expiry,
    );
    await _persistSession(updated);
    state = updated;
    return token;
  }

  /// Signs out of the active session and clears persisted credentials.
  Future<void> signOut() async {
    if (enableGoogleSignIn && _googleInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } on Object {
        // Ignore sign-out errors when offline.
      }
    }
    _lastAuthFailureAt = null;
    await _persistSession(null);
    state = null;
  }
}

/// Global authentication controller provider. Defaults to signed-out (`null`).
final authControllerProvider =
    StateNotifierProvider<AuthController, AuthSession?>((ref) {
  return AuthController();
});
