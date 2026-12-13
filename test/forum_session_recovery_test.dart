import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:discuz_flutter/database/AppDatabase.dart';
import 'package:discuz_flutter/entity/Discuz.dart';
import 'package:discuz_flutter/entity/DiscuzAuthentication.dart';
import 'package:discuz_flutter/entity/DiscuzError.dart';
import 'package:discuz_flutter/entity/User.dart';
import 'package:discuz_flutter/generated/l10n.dart';
import 'package:discuz_flutter/provider/DiscuzAndUserNotifier.dart';
import 'package:discuz_flutter/utility/NetworkUtils.dart';
import 'package:discuz_flutter/utility/SecureStorageUtils.dart';
import 'package:discuz_flutter/utility/forum_session_recovery.dart';
import 'package:discuz_flutter/widget/ErrorCard.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
// ignore: depend_on_referenced_packages
import 'package:local_auth_platform_interface/local_auth_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _forum = Discuz(
  'https://forum.test/discuz',
  'X3.5',
  'utf-8',
  4,
  '',
  '',
  false,
  '',
  '',
  'Forum',
  '',
  '',
  '',
);

User _user(int uid, {String auth = ''}) =>
    User(auth, '', 'member-$uid', '', 10, uid, 10, _forum);

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.path);
  final String path;
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

class _LocalHttp extends HttpOverrides {}

class _TestDeviceAuth extends LocalAuthPlatform {
  int unlocks = 0;
  String? reason;

  @override
  Future<bool> deviceSupportsBiometrics() async => true;

  @override
  Future<bool> isDeviceSupported() async => true;

  @override
  Future<bool> authenticate({
    required String localizedReason,
    required Iterable<AuthMessages> authMessages,
    AuthenticationOptions options = const AuthenticationOptions(),
  }) async {
    unlocks++;
    reason = localizedReason;
    return true;
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('expiry in several views shares one recovery and failure', (
    tester,
  ) async {
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final account = DiscuzAndUserNotifier()..initDiscuz(_forum, user: _user(5));
    addTearDown(account.dispose);
    final response = Completer<User?>();
    var attempts = 0;
    final recovery = ForumSessionRecovery(
      attempt: (user, strings, isCurrent) {
        attempts++;
        return response.future;
      },
    );
    const expired = DiscuzError(
      'expired',
      'Sign-in expired',
      errorType: ErrorType.userExpired,
    );
    final visible = ValueNotifier<bool>(true);
    addTearDown(visible.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: account),
          Provider.value(value: recovery),
        ],
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: visible,
              builder: (context, show, child) => Column(
                children: [
                  ErrorCard(expired, null, largeSize: false),
                  if (show) ErrorCard(expired, null, largeSize: false),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(attempts, 1);
    expect(find.text(S.current.forumAutoLoginInProgress), findsNWidgets(2));

    response.completeError(const DiscuzError('login_seccheck2', 'challenge'));
    await tester.pumpAndSettle();
    final message =
        '${S.current.forumAutoLoginFailed}\n${S.current.forumAutoLoginVerificationRequired}';
    expect(find.text(message), findsNWidgets(2));
    expect(find.text(S.current.loginTitle), findsNWidgets(2));
    expect(find.text(S.current.reportIssue), findsNothing);

    visible.value = false;
    await tester.pump();
    visible.value = true;
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(find.text(message), findsNWidgets(2));
  });

  testWidgets('success renews the session and an immediate expiry stops', (
    tester,
  ) async {
    final user = _user(5);
    final restored = _user(5, auth: 'new-auth');
    final account = DiscuzAndUserNotifier()..initDiscuz(_forum, user: user);
    addTearDown(account.dispose);
    final strings = await S.load(const Locale('en'));
    var attempts = 0;
    final recovery = ForumSessionRecovery(
      attempt: (_, _, _) async {
        attempts++;
        return restored;
      },
    );
    final original = account.sessionIdentity;
    final task = recovery.forAccount(account, strings, allowStart: true);
    await tester.pump();
    expect(await task, isNull);
    expect(account.sessionIdentity, isNot(same(original)));
    expect(account.user, same(restored));
    final refused = recovery.forAccount(account, strings, allowStart: true);
    expect(await refused, strings.forumAutoLoginStillExpired);
    expect(
      recovery.forAccount(account, strings, allowStart: true),
      same(refused),
    );
    expect(attempts, 1);

    account.setUser(user); // Explicit sign-in establishes a new session.
    final next = recovery.forAccount(account, strings, allowStart: true);
    await tester.pump();
    expect(await next, isNull);
    expect(attempts, 2);
  });

  testWidgets('a late recovery never replaces a newly selected account', (
    tester,
  ) async {
    final original = _user(5);
    final other = _user(6);
    final account = DiscuzAndUserNotifier()..initDiscuz(_forum, user: original);
    addTearDown(account.dispose);
    final response = Completer<User?>();
    final strings = await S.load(const Locale('en'));
    final recovery = ForumSessionRecovery(
      attempt: (user, strings, isCurrent) async {
        final result = await response.future;
        expect(isCurrent(), isFalse);
        return result;
      },
    );
    expect(recovery.forAccount(account, strings, allowStart: false), isNull);
    final task = recovery.forAccount(account, strings, allowStart: true);
    await tester.pump();
    account.setUser(other);
    response.complete(original);
    expect(await task, isNull);
    expect(account.user, same(other));
  });

  test('vault sign-in validates cookies and stops at server challenges', () async {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    SharedPreferences.setMockInitialValues({});
    final strings = await S.load(const Locale('en'));
    final previousPaths = PathProviderPlatform.instance;
    final previousAuth = LocalAuthPlatform.instance;
    final deviceAuth = _TestDeviceAuth();
    LocalAuthPlatform.instance = deviceAuth;
    final directory = await Directory.systemTemp.createTemp('forum-renewal-');
    PathProviderPlatform.instance = _TestPaths(directory.path);
    final requests = <String>[];
    var challenge = false;
    var rejected = false;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final module = request.uri.queryParameters['module']!;
      requests.add(module);
      final response = request.response;
      response.headers.contentType = ContentType.json;
      final vars = <String, dynamic>{};
      final body = {'Variables': vars};
      if (module == 'profile') {
        vars['member_uid'] =
            request.cookies.any((cookie) => cookie.value == 'renewed')
            ? '5'
            : '0';
      } else if (module == 'secure' && challenge) {
        vars['sechash'] = 'requires-captcha';
      } else if (module == 'login') {
        final fields = Uri.splitQueryString(
          await utf8.decoder.bind(request).join(),
        );
        final matching =
            fields['username'] == 'member' &&
            fields['password'] == 'correct-fixture';
        final success = matching && !rejected;
        final code = success ? 'login_succeed' : 'login_invalid';
        body['Message'] = {'messageval': code, 'messagestr': 'mobile:$code'};
        if (success) {
          vars.addAll({
            'member_uid': '5',
            'member_username': 'member',
            'auth': 'new-auth',
          });
          response.cookies.add(Cookie('qa_auth', 'renewed')..path = '/');
        }
      }
      response.write(jsonEncode(body));
      await response.close();
    });
    final forum = Discuz(
      'http://127.0.0.1:${server.port}/discuz',
      'X3.5',
      'utf-8',
      4,
      '',
      '',
      false,
      '',
      '',
      'Forum',
      '',
      '',
      '',
    );
    final user = User('old-auth', '', 'member', '', 10, 5, 10, forum);
    final account = DiscuzAndUserNotifier()..initDiscuz(forum, user: user);
    addTearDown(() async {
      account.dispose();
      LocalAuthPlatform.instance = previousAuth;
      await server.close(force: true);
      await Hive.close();
      SecureStorageUtils.discuzAuthentificationBox = null;
      AppDatabase.userBox = null;
      PathProviderPlatform.instance = previousPaths;
      await directory.delete(recursive: true);
    });
    Hive.init(directory.path);
    Hive.registerAdapter(DiscuzAdapter());
    Hive.registerAdapter(UserAdapter());
    Hive.registerAdapter(DiscuzAuthenticationAdapter());
    final users = await AppDatabase.getUserDao();
    await users.insert(user);

    final recovery = ForumSessionRecovery();
    Future<String?> attempt() => HttpOverrides.runWithHttpOverrides(
      () => recovery.forAccount(account, strings, allowStart: true)!,
      _LocalHttp(),
    );

    expect(await attempt(), isNull);
    expect(requests, isEmpty);
    expect(deviceAuth.unlocks, 0);

    SecureStorageUtils.discuzAuthentificationBox =
        await Hive.openBox<DiscuzAuthentication>(
          '${SecureStorageUtils.discuzAuthentificationKey}_password',
          encryptionCipher: HiveAesCipher(Hive.generateSecureKey()),
        );
    final vault = await SecureStorageUtils.getDiscuzAuthenticationDao();
    for (final (site, name, password) in [
      (forum.siteIdentity, 'someone-else', 'wrong-fixture'),
      ('${forum.siteIdentity}/other', user.username, 'wrong-fixture'),
      (forum.siteIdentity, user.username, 'correct-fixture'),
    ]) {
      await vault.insertDiscuzAuthentication(
        DiscuzAuthentication()
          ..discuz_host = site
          ..account = name
          ..password = password,
      );
    }

    account.setUser(user);
    challenge = true;
    expect(
      await attempt(),
      '${strings.forumAutoLoginFailed}\n${strings.forumAutoLoginVerificationRequired}',
    );
    expect(requests, ['profile', 'secure']);
    expect(await attempt(), isNotNull);
    expect(deviceAuth.unlocks, 1);
    expect(deviceAuth.reason, strings.forumAutoLoginUnlock);

    account.setUser(user);
    requests.clear();
    challenge = false;
    rejected = true;
    expect(
      await attempt(),
      '${strings.forumAutoLoginFailed}\n${strings.forumLoginRejected}',
    );
    expect(requests, ['profile', 'secure', 'login']);
    expect(account.user, same(user));

    account.setUser(user);
    requests.clear();
    rejected = false;
    expect(await attempt(), isNull);
    expect(requests, ['profile', 'secure', 'login', 'profile']);
    expect(account.user!.auth, 'new-auth');
    expect(AppDatabase.userBox!.values.single.auth, 'new-auth');
    expect(deviceAuth.unlocks, 3);
    final jar = await NetworkUtils.getPersistentCookieJarByUser(account.user!);
    final cookies = await jar.loadForRequest(Uri.parse(forum.baseURL));
    expect(cookies.single.value, 'renewed');
  });
}
