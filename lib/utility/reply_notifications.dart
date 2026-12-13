import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'reply_alert.dart';

class ReplyNotifications {
  static final plugin = FlutterLocalNotificationsPlugin();
  static void Function(String payload)? onOpen;
  static Future<void>? _ready;
  static Future<void> initialize() => _ready ??= _initialize();

  static Future<void> _initialize() async {
    const apple = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_new_post_notification'),
        iOS: apple,
        macOS: apple,
      ),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null) onOpen?.call(payload);
      },
    );
  }

  static Future<bool> requestPermission() async {
    await initialize();
    final android = plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      return await android.requestNotificationsPermission() ?? false;
    }
    final ios = plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    return await ios?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        ) ??
        false;
  }

  static Future<void> show(
    ReplyAlert alert, {
    String? title,
    String? body,
  }) async {
    await initialize();
    final zh = PlatformDispatcher.instance.locale.languageCode == 'zh';
    final channel = zh ? '帖子回复与互动' : 'Replies and interactions';
    final summary = alert.tid > 0
        ? (zh ? '你的帖子有新回复' : 'New reply to your post')
        : (zh ? '你的帖子有新互动' : 'New activity on your posts');
    await plugin.show(
      id: alert.id,
      title: title?.isNotEmpty == true ? title : summary,
      body: body?.isNotEmpty == true ? body : Uri.parse(alert.site).host,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'discuz_replies',
          channel,
          importance: Importance.high,
          priority: Priority.high,
          onlyAlertOnce: false,
          visibility: NotificationVisibility.private,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentSound: true,
          presentBanner: true,
          threadIdentifier: alert.account,
        ),
      ),
      payload: alert.payload,
    );
  }
}
