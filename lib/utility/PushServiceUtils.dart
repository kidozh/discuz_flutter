import 'dart:async';
import 'dart:io';

import 'package:discuz_flutter/client/MobileApiClient.dart';
import 'package:discuz_flutter/page/PushServicePage.dart';
import 'package:firebase_messaging/firebase_messaging.dart' as fcm;
import 'package:material_ui/material_ui.dart';
import 'package:discuz_flutter/utility/PlatformAdaptiveWidgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:push/push.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/AppDatabase.dart';
import '../client/ForumInteractionClient.dart';
import '../generated/l10n.dart';
import '../page/ViewThreadSliverPage.dart';
import '../provider/DiscuzAndUserNotifier.dart';
import '../page/DiscuzUserNotificationPage.dart';
import 'reply_alert.dart';
import 'reply_notifications.dart';
import 'reply_monitor.dart';
import 'discuz_json.dart';
import 'NetworkUtils.dart';
import 'PostTextFieldUtils.dart';
import 'UserPreferencesUtils.dart';

enum PushChannel { fcm, apn, xmi, hms }

class PushTokenChannel {
  String token;
  PushChannel channel;
  String deviceName;
  String packageId;

  PushTokenChannel(this.token, this.channel, this.deviceName, this.packageId);

  String get channelName {
    switch (channel) {
      case PushChannel.fcm:
        return "FCM";
      case PushChannel.apn:
        return "APN";
      case PushChannel.xmi:
        return "XMI";
      case PushChannel.hms:
        return "HMS";
    }
  }

  String getLocalizedChannelName(BuildContext context) {
    switch (channel) {
      case PushChannel.fcm:
        return S.of(context).pushChannelFCM;
      case PushChannel.apn:
        return S.of(context).pushChannelAPN;
      case PushChannel.xmi:
        return S.of(context).pushChannelXMI;
      case PushChannel.hms:
        return S.of(context).pushChannelHMS;
    }
  }
}

class PushServiceUtils {
  static Future<PushTokenChannel?> getPushToken() async {
    try {
      final deviceName = await PostTextFieldUtils.getDeviceName();
      final packageInfo = await PackageInfo.fromPlatform();

      final channel = Platform.isIOS ? PushChannel.apn : PushChannel.fcm;
      final token = Platform.isIOS
          ? await Push.instance.token.timeout(const Duration(seconds: 6))
          // dhpush expects an FCM registration token, not an installation ID.
          // ignore: deprecated_member_use
          : await fcm.FirebaseMessaging.instance.getToken().timeout(
              const Duration(seconds: 6),
            );
      return token == null
          ? null
          : PushTokenChannel(
              token,
              channel,
              deviceName,
              packageInfo.packageName,
            );
    } catch (_) {
      return null;
    }
  }

  static String _remoteKey(ReplyAlert target) =>
      '${ReplyMonitor.remotePrefix}${target.account}';

  static Future<void> setRemote(ReplyAlert target, bool enabled) async {
    final prefs = SharedPreferencesAsync();
    if (enabled) {
      await prefs.setBool(_remoteKey(target), true);
    } else {
      await prefs.remove(_remoteKey(target));
    }
  }

  static Future<bool> remoteEnabled(ReplyAlert target) async =>
      (await SharedPreferencesAsync().getBool(_remoteKey(target))) == true;

  // Never send a token to a different account on the same installation.
  static Future<void> refreshRegistrations() async {
    if (!await UserPreferencesUtils.getPushPreference()) return;
    final users = await AppDatabase.getUserDao();
    for (final user in users.findAllUsers()) {
      final discuz = user.discuz;
      final target = ReplyAlert(discuz.baseURL, user.uid);
      if (!await remoteEnabled(target)) continue;
      try {
        final channel = await getPushToken();
        if (channel == null) return;
        final dio = await NetworkUtils.getDioWithPersistCookieJar(user);
        try {
          dio.options.followRedirects = false;
          final client = MobileApiClient(dio, baseUrl: discuz.baseURL);
          final result = await client.getPushTokenListResult();
          if (result.formhash.isEmpty ||
              result.list.any((entry) => entry.uid != user.uid) ||
              result.list.any(
                (entry) =>
                    entry.token == channel.token &&
                    (!entry.allowPush ||
                        DateTime.now().difference(entry.updateAt).inDays < 6),
              )) {
            continue;
          }
          final session = await ForumInteractionClient(
            dio,
            discuz.baseURL,
          ).request('profile', {'uid': user.uid});
          if (discuzInt(session.variables['member_uid']) != user.uid ||
              session.variables['formhash'] != result.formhash ||
              !await remoteEnabled(target) ||
              !await UserPreferencesUtils.getPushPreference()) {
            continue;
          }
          await client.sendToken(
            result.formhash,
            channel.token,
            channel.deviceName,
            channel.packageId,
            channel.channelName,
          );
        } finally {
          dio.close();
        }
      } catch (_) {
        // This opt-in plugin is independent of local forum checks.
      }
    }
  }

  static Future<void> receive(Object? input) async {
    final data = ReplyAlert.unpack(input);
    final target = ReplyAlert.parse(data);
    if (target == null ||
        !await UserPreferencesUtils.getPushPreference() ||
        !await remoteEnabled(target)) {
      return;
    }
    await ReplyNotifications.show(
      target,
      title: discuzString(data['title']),
      body: discuzString(data['message']),
    );
  }

  static Future<void> open(Object? input, GlobalKey<NavigatorState> key) async {
    final data = ReplyAlert.unpack(input);
    final target = ReplyAlert.parse(data);
    final login = data['type'] == 'login';
    final feed = data['type'] == 'RSS_FEED';
    if (target == null && !login && !feed) return;
    final tid = discuzInt(data['tid']);
    if (feed && tid <= 0) return;
    final sites = await AppDatabase.getDiscuzDao();
    final site = sites.findDiscuzByBaseURL(discuzString(data['site_url']));
    if (site == null) return;
    final users = await AppDatabase.getUserDao();
    final navigator = key.currentState;
    if (navigator == null || !navigator.mounted) return;
    final context = navigator.context;
    if (!context.mounted) return;
    final account = context.read<DiscuzAndUserNotifier>();
    final user = feed
        ? (site.isSameSite(account.discuz)
              ? account.user
              : users.findAllUsersByDiscuz(site).firstOrNull)
        : users.findUsersByDiscuzAndUid(site, discuzInt(data['uid']));
    if (!feed && user == null) return;
    if (!site.isSameSite(account.discuz) || account.user != user) {
      account.initDiscuz(site, user: user);
    }
    await navigator.push(
      platformPageRoute(
        context: context,
        iosTitle: login
            ? S.of(context).pushNotification
            : tid > 0
            ? S.of(context).viewThreadTitle
            : S.of(context).notification,
        builder: (_) => login
            ? PushServicePage()
            : tid <= 0
            ? DiscuzUserNotificationPage()
            : ViewThreadSliverPage(
                site,
                user,
                tid,
                openLatestReply: target?.pid == 0,
                initialPid: (target?.pid ?? 0) > 0 ? target!.pid : null,
                passedSubject: data['title'] is String
                    ? data['title'] as String
                    : null,
              ),
      ),
    );
  }
}

@pragma('vm:entry-point')
Future<void> androidPushBackground(fcm.RemoteMessage message) async {
  // System notifications are already displayed by Android in the background.
  if (message.notification == null) {
    await PushServiceUtils.receive(message.data);
  }
}

class ReplyNotificationHost extends StatefulWidget {
  const ReplyNotificationHost({
    super.key,
    required this.navigatorKey,
    required this.child,
  });
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  @override
  State<ReplyNotificationHost> createState() => _ReplyNotificationHostState();
}

class _ReplyNotificationHostState extends State<ReplyNotificationHost>
    with WidgetsBindingObserver {
  final _stop = <VoidCallback>[];
  Timer? _timer;
  String? _lastTap;
  DateTime? _tapAt;

  @override
  void initState() {
    super.initState();
    if (!ReplyMonitor.supported) return;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _timer = Timer.periodic(const Duration(minutes: 1), (_) => _check());
      _check();
      unawaited(_listen());
      unawaited(ReplyMonitor.schedule().catchError((_) {}));
    });
  }

  void _check() =>
      unawaited(ReplyMonitor.check(foreground: true).catchError((_) {}));

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  void _tap(Object? input) {
    if (input == null || !mounted) return;
    final key = ReplyAlert.unpack(input).toString();
    final now = DateTime.now();
    if (_lastTap == key &&
        now.difference(_tapAt!) < const Duration(seconds: 2)) {
      return;
    }
    _lastTap = key;
    _tapAt = now;
    unawaited(
      PushServiceUtils.open(input, widget.navigatorKey).catchError((_) {
        debugPrint('Unable to open notification target');
      }),
    );
  }

  Future<void> _listen() async {
    ReplyNotifications.onOpen = _tap;
    try {
      await ReplyNotifications.initialize();
      final launch = await ReplyNotifications.plugin
          .getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) {
        _tap(launch?.notificationResponse?.payload);
      }
    } catch (_) {
      debugPrint('Local notification setup unavailable');
    }
    if (!mounted) return;
    try {
      if (Platform.isIOS) {
        // dhpush uses APNs device tokens directly, including non-FCM alerts.
        final push = Push.instance;
        _stop.add(
          push.addOnMessage(
            (message) => PushServiceUtils.receive(message.data),
          ),
        );
        _stop.add(
          push.addOnBackgroundMessage((message) async {
            if (message.notification == null) {
              await PushServiceUtils.receive(message.data);
            }
          }),
        );
        _stop.add(push.addOnNotificationTap(_tap));
        _stop.add(
          push.addOnNewToken(
            (_) => unawaited(PushServiceUtils.refreshRegistrations()),
          ),
        );
        _tap(await push.notificationTapWhichLaunchedAppFromTerminated);
      } else {
        final messaging = fcm.FirebaseMessaging.instance;
        _stop.add(
          fcm.FirebaseMessaging.onMessage
              .listen((msg) => PushServiceUtils.receive(msg.data))
              .cancel,
        );
        _stop.add(
          fcm.FirebaseMessaging.onMessageOpenedApp
              .listen((msg) => _tap(msg.data))
              .cancel,
        );
        _stop.add(
          // ignore: deprecated_member_use
          messaging.onTokenRefresh
              .listen((_) => unawaited(PushServiceUtils.refreshRegistrations()))
              .cancel,
        );
        _tap((await messaging.getInitialMessage())?.data);
      }
      if (mounted) await PushServiceUtils.refreshRegistrations();
    } catch (_) {
      debugPrint('Remote notifications unavailable');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    for (final stop in _stop) {
      stop();
    }
    ReplyNotifications.onOpen = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
