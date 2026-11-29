import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';

import '../client/ForumInteractionClient.dart';
import '../client/MobileApiClient.dart';
import '../database/AppDatabase.dart';
import '../entity/DiscuzError.dart';
import '../entity/User.dart';
import '../generated/l10n.dart';
import '../provider/DiscuzAndUserNotifier.dart';
import 'NetworkUtils.dart';
import 'SecureStorageUtils.dart';
import 'discuz_json.dart';
import 'forum_error.dart';

typedef ForumSessionAttempt = Future<User?> Function(
  User user,
  S strings,
  bool Function() isCurrent,
);

class ForumSessionRecovery {
  ForumSessionRecovery({ForumSessionAttempt? attempt})
    : _attempt = attempt ?? _restoreWithSavedPassword;

  static final shared = ForumSessionRecovery();
  final ForumSessionAttempt _attempt;
  final _attempts = Expando<Future<String?>>();
  final _renewed = Expando<DateTime>();

  /// Expiry from multiple views shares a single attempt and a single result.
  Future<String?>? forAccount(
    DiscuzAndUserNotifier account,
    S strings, {
    required bool allowStart,
  }) {
    final user = account.user;
    if (user == null || user.uid <= 0) return null;
    final session = account.sessionIdentity;
    final pending = _attempts[session];
    if (pending != null || !allowStart) return pending;

    final renewed = _renewed[session];
    if (renewed != null &&
        DateTime.now().difference(renewed) < const Duration(minutes: 1)) {
      // If the refreshed session is immediately rejected, let the user
      // recover it explicitly even if more expiry responses keep coming in.
      return _attempts[session] = Future.value(
        strings.forumAutoLoginStillExpired,
      );
    }

    // Reserve the attempt before any work and leave the card's build first.
    return _attempts[session] = Future.microtask(
      () => _restore(account, session, user, strings),
    );
  }

  Future<String?> _restore(
    DiscuzAndUserNotifier account,
    Object session,
    User user,
    S strings,
  ) async {
    bool isCurrent() => identical(session, account.sessionIdentity);
    if (!isCurrent()) return null;
    try {
      final restored = await _attempt(user, strings, isCurrent);
      if (restored == null || !isCurrent()) return null;
      if (restored != user) {
        return '${strings.forumAutoLoginFailed}\n${strings.forumAccountChanged}';
      }
      if (account.setUser(restored, expectedSession: session)) {
        _renewed[account.sessionIdentity] = DateTime.now();
      }
      return null;
    } catch (error) {
      if (!isCurrent()) return null;
      final failure = forumRequestError(strings, error);
      final reason =
          const {
            'forum_security_challenge',
            'login_seccheck2',
            'login_question_empty',
            'login_question_invalid',
            'submit_seccode_invalid',
            'submit_secqaa_invalid',
          }.contains(failure.key)
          ? strings.forumAutoLoginVerificationRequired
          : failure.content;
      return '${strings.forumAutoLoginFailed}\n$reason';
    }
  }
}

bool get forumRecoveryIsForeground =>
    WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

Future<User?> _restoreWithSavedPassword(
  User user,
  S strings,
  bool Function() isCurrent,
) async {
  final forum = user.discuz;
  bool canContinue() => isCurrent() && forumRecoveryIsForeground;
  if (forum.siteIdentity.isEmpty || !canContinue()) return null;
  try {
    if (!await SecureStorageUtils.hasPasswordStore()) return null;
  } catch (_) {
    throw DiscuzError('password_store', strings.savedPasswordsUnavailable);
  }
  if (!canContinue()) return null;

  final previous = _configureRecoveryDio(
    await NetworkUtils.getDioWithPersistCookieJar(user),
  );
  try {
    if (await _signedInUid(previous, user) == user.uid) return null;
  } finally {
    previous.close(force: true);
  }
  if (!canContinue() || !await SecureStorageUtils.canAuthenticated()) {
    return null;
  }
  if (!canContinue()) return null;
  if (!await SecureStorageUtils.authenticate(strings.forumAutoLoginUnlock)) {
    throw DiscuzError('unlock_cancelled', strings.forumAutoLoginUnlockFailed);
  }
  if (!isCurrent()) return null;

  final String? password;
  try {
    final vault = await SecureStorageUtils.getDiscuzAuthenticationDao();
    var entries = vault
        .getDiscuzAuthenticationListByHost(forum.siteIdentity)
        .where((entry) => entry.account == user.username);
    if (entries.isEmpty) {
      final forums = await AppDatabase.getDiscuzDao();
      // Older records used just the hostname. Reuse them only if it identifies
      // one configured forum and that forum is the account's current site.
      if (forum.isSameSite(forums.findDiscuzByRealHost(forum.host))) {
        entries = vault
            .getDiscuzAuthenticationListByHost(forum.host)
            .where((entry) => entry.account == user.username);
      }
    }
    password = entries.length == 1 ? entries.single.password : null;
  } catch (_) {
    throw DiscuzError('password_store', strings.savedPasswordsUnavailable);
  }
  if (password == null || password.isEmpty || !isCurrent()) return null;

  final jar = CookieJar();
  final dio = _configureRecoveryDio(NetworkUtils.getDio());
  NetworkUtils.addCookieManager(dio, jar);
  try {
    final api = MobileApiClient(dio, baseUrl: forum.baseURL);
    final verification = await api.captchaResult('login');
    if (!isCurrent()) return null;
    final fields = verification.variables;
    if (fields.secHash.trim().isNotEmpty ||
        fields.securityQuestion.trim().isNotEmpty) {
      throw DiscuzError(
        'login_verification',
        strings.forumAutoLoginVerificationRequired,
      );
    }
    final preflightError = forumResponseError(strings, verification);
    if (preflightError != null) throw preflightError;
    if (!canContinue()) return null;

    final login = await api.sendLoginRequest(
      user.username,
      password,
      '',
      '',
      '',
    );
    if (!isCurrent()) return null;
    if (forumMessageKey(login.errorResult?.key ?? '') != 'login_succeed') {
      throw forumResponseError(strings, login) ?? const FormatException();
    }
    final restored = login.loginVariables.getUser(forum);
    if (restored != user || await _signedInUid(dio, user) != user.uid) {
      throw DiscuzError(
        'session_not_restored',
        strings.forumAutoLoginStillExpired,
      );
    }
    if (!isCurrent()) return null;

    final origin = Uri.parse(forum.getBaseURLWithAfterfix());
    final cookies = await jar.loadForRequest(origin);
    if (cookies.isEmpty) {
      throw DiscuzError(
        'session_not_restored',
        strings.forumAutoLoginStillExpired,
      );
    }
    final users = await AppDatabase.getUserDao();
    final stored = users.findUsersByDiscuzAndUid(forum, restored.uid);
    if (!isCurrent() || stored == null) return null;
    await NetworkUtils.replacePersistentCookiesForUser(
      restored,
      origin,
      cookies,
    );
    if (!isCurrent()) return null;
    await users.insertWithKey(stored.key, restored);
    return restored;
  } finally {
    dio.close(force: true);
  }
}

Dio _configureRecoveryDio(Dio dio) => dio
  ..options.followRedirects = false
  ..options.connectTimeout = const Duration(seconds: 15)
  ..options.sendTimeout = const Duration(seconds: 15)
  ..options.receiveTimeout = const Duration(seconds: 15);

Future<int> _signedInUid(Dio dio, User user) async {
  final profile = await ForumInteractionClient(
    dio,
    user.discuz.baseURL,
  ).request('profile', const {'uid': 0});
  if (forumRequiresSignIn(profile.code)) return 0;
  profile.requireData('member_uid');
  final uid = int.tryParse(discuzString(profile.variables['member_uid']));
  if (uid == null) throw const FormatException();
  return uid;
}
