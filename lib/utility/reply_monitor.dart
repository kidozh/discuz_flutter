import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../client/ForumInteractionClient.dart';
import '../client/discuz_web_client.dart';
import '../entity/Discuz.dart';
import 'DiscuzCookieSessionManager.dart';
import 'UserPreferencesUtils.dart';
import 'discuz_json.dart';
import 'reply_alert.dart';
import 'reply_notifications.dart';

const _task = 'com.kidozh.discuzflutter.replyRefresh';

@pragma('vm:entry-point')
void replyDispatcher() {
  Workmanager().executeTask((task, input) async {
    if (task == _task) await ReplyMonitor.check();
    return true;
  });
}

// PersistCookieJar can delete malformed files even on a read. The background
// engine must never change the main engine's cookies, including on parse errors.
class _CookieReader extends FileStorage {
  _CookieReader(super.dir);
  @override
  Future<void> delete(String key) async {}
  @override
  Future<void> deleteAll(List<String> keys) async {}
  @override
  Future<void> write(String key, String value) async {}
}

class ReplyMonitor {
  static const remotePrefix = 'dhpush_account_';
  static const _prefix = 'reply_monitor_v1_';
  static const _state = 'reply_snapshot_v1_';
  static final prefs = SharedPreferencesAsync();
  static bool get supported => Platform.isAndroid || Platform.isIOS;
  static Future<void>? _init;
  static bool _checking = false;

  static Future<bool> enabled(ReplyAlert target) async =>
      await prefs.getString('$_prefix${target.account}') != null;

  static Future<void> configure(ReplyAlert target, bool value) async {
    final key = '$_prefix${target.account}';
    if (value) {
      await prefs.setString(
        key,
        jsonEncode({
          'url': target.site,
          'uid': target.uid,
          'since': DateTime.now().microsecondsSinceEpoch,
        }),
      );
    } else {
      await prefs.remove(key);
    }
    await prefs.remove('$_state${target.account}');
    if (!value) await ReplyNotifications.plugin.cancel(id: target.id);
    await schedule();
    if (value) unawaited(check().catchError((_) {}));
  }

  static Future<void> remove(String url, [int? uid]) async {
    if (!supported) return;
    final site = Discuz.normalizeSiteUrl(url);
    final keys = await prefs.getKeys();
    for (final key in keys) {
      final prefix = key.startsWith(_prefix) ? _prefix : remotePrefix;
      if (!key.startsWith(prefix)) continue;
      final identity = key.substring(prefix.length);
      final parts = jsonDecode(identity);
      if (parts is! List ||
          parts.length != 2 ||
          parts.first != site ||
          (uid != null && parts.last != uid)) {
        continue;
      }
      await prefs.remove(key);
      await prefs.remove('$_state$identity');
      final target = ReplyAlert(site, discuzInt(parts.last));
      await ReplyNotifications.plugin.cancel(id: target.id).catchError((_) {});
    }
    // A missing background scheduler must not prevent logout.
    await schedule().catchError((_) {});
  }

  static Future<void> pause() async {
    if (!supported) return;
    // On re-enabling notifications, do not deliver historical activity.
    for (final key in await prefs.getKeys()) {
      if (key.startsWith(_state)) await prefs.remove(key);
    }
  }

  static Future<ReplyAlert?> _target(String key) async {
    final raw = await prefs.getString(key);
    if (raw == null) return null;
    final data = discuzMap(jsonDecode(raw));
    final url = discuzString(data['url']);
    final uid = discuzInt(data['uid']);
    final target = ReplyAlert(url, uid);
    if (uid <= 0 ||
        Discuz.normalizeSiteUrl(url).isEmpty ||
        key != '$_prefix${target.account}') {
      return null;
    }
    return target;
  }

  static Future<void> schedule() async {
    if (!supported) return;
    _init ??= Workmanager().initialize(replyDispatcher);
    await _init;
    if (!await UserPreferencesUtils.getPushPreference() ||
        !(await prefs.getKeys()).any((key) => key.startsWith(_prefix))) {
      await Workmanager().cancelByUniqueName(_task);
      return;
    }
    const interval = Duration(minutes: 15);
    await Workmanager().registerPeriodicTask(
      _task,
      _task,
      frequency: interval,
      initialDelay: interval,
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      constraints: Constraints(networkType: NetworkType.connected),
    );
  }

  static Future<ReplySnapshot?> read(
    ForumInteractionClient client,
    int uid, {
    bool skipGuide = false,
  }) async {
    if (!skipGuide) {
      try {
        final result = await client.request('mythread', {
          'type': 'thread',
          'page': 1,
          'filter': 'common',
        });
        if (result.code.isEmpty) {
          return ReplySnapshot.fromVariables(result.variables, uid);
        }
        if (result.code != 'module_not_exists') return null;
      } on DioException catch (error) {
        if (!{404, 503}.contains(error.response?.statusCode)) rethrow;
      }
    }
    // X3.5 with Guide disabled can return 503 from mythread even for
    // members who have topics. The same user's thread list is still readable.
    final profile = await client.request('profile', {'uid': uid});
    if (profile.code.isNotEmpty) return null;
    final vars = profile.variables;
    final counts = ReplySnapshot.fromVariables(vars, uid);
    final hash = discuzString(vars['formhash']);
    if (counts == null || hash.isEmpty) return counts;
    try {
      final web = DiscuzWebClient(client);
      final page = await web.read(
        web.page('home.php', {
          'mod': 'space',
          'do': 'thread',
          'uid': '$uid',
          'view': 'me',
          'type': 'thread',
          'filter': 'common',
        }),
        allowRedirect: (_) => false,
      );
      final form = page.document.querySelector('form#delform');
      if (form == null ||
          form.querySelector('input[name=formhash]')?.attributes['value'] !=
              hash) {
        return counts;
      }
      final totals = <String, int>{};
      final others = <String>{};
      final me = discuzString(vars['member_username']);
      for (final row in form.querySelectorAll('tr').take(100)) {
        final link = web.threadLink(
          page.uri,
          row.querySelector('th a[href]')?.attributes['href'],
        );
        final replies = row.querySelector('td.num a[href]');
        final number = int.tryParse(replies?.text.trim() ?? '');
        if (link == null ||
            number == null ||
            number < 0 ||
            web.threadLink(page.uri, replies?.attributes['href'])?.tid !=
                link.tid) {
          continue;
        }
        final id = link.tid.toString();
        totals[id] = number;
        final last = row.querySelector('td.by cite')?.text.trim() ?? '';
        if (me.isNotEmpty && last.isNotEmpty && last != me) others.add(id);
      }
      return ReplySnapshot(counts.unread, totals, others, usedWeb: true);
    } on DioException {
      return counts;
    } on ForumApiException {
      return counts;
    }
  }

  static Future<ReplySnapshot?> _fetch(
    ReplyAlert target,
    bool skipGuide,
  ) async {
    final dir = DiscuzCookieSessionManager.cookieDirectory(
      await getApplicationDocumentsDirectory(),
      target.site,
      target.uid,
    );
    if (!await Directory(dir).exists()) return null;
    final jar = PersistCookieJar(
      storage: _CookieReader(dir),
      deleteHostCookiesWhenLoadFailed: false,
    );
    final dio = Dio(
      BaseOptions(
        followRedirects: false,
        connectTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 6),
      ),
    );
    try {
      final client = ForumInteractionClient(dio, target.site);
      final cookies = await jar.loadForRequest(client.endpoint);
      if (cookies.isEmpty) return null;
      dio.interceptors.add(CookieManager(jar, ignoreInvalidCookies: true));
      return await read(client, target.uid, skipGuide: skipGuide);
    } finally {
      dio.close(force: true);
    }
  }

  static Future<void> check({bool foreground = false}) async {
    if (!supported || _checking) return;
    if (foreground &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _checking = true;
    try {
      if (!await UserPreferencesUtils.getPushPreference()) return;
      final timer = Stopwatch()..start();
      for (final key in await prefs.getKeys()) {
        if (!key.startsWith(_prefix)) continue;
        if (timer.elapsed.inSeconds >= 18) break;
        try {
          final target = await _target(key);
          if (target == null) continue;
          final enrollment = await prefs.getString(key);
          final stateKey = '$_state${target.account}';
          final before = await prefs.getString(stateKey);
          final previous = discuzMap(jsonDecode(before ?? '{}'));
          final now = DateTime.now().millisecondsSinceEpoch;
          final age = now - discuzInt(previous['time']);
          if (age >= 0 && age < 45000) continue;
          final skipUntil = discuzInt(previous['skipGuideUntil']);
          final snapshot = await _fetch(target, now < skipUntil);
          if (snapshot == null ||
              enrollment == null ||
              await prefs.getString(key) != enrollment ||
              await prefs.getString(stateKey) != before) {
            continue;
          }
          final alert = snapshot.changeSince(target, previous);
          if (alert != null) {
            final shared = await SharedPreferences.getInstance();
            await shared.reload();
            if (!await UserPreferencesUtils.getPushPreference()) return;
            await ReplyNotifications.show(alert);
          }
          await prefs.setString(
            stateKey,
            jsonEncode({
              ...snapshot.record,
              'time': now,
              if (snapshot.usedWeb)
                'skipGuideUntil': now < skipUntil
                    ? skipUntil
                    : now + const Duration(days: 1).inMilliseconds,
            }),
          );
        } catch (_) {
          // Offline or expired sessions keep their last successful baseline.
        }
      }
    } finally {
      _checking = false;
    }
  }

  // Called only after a user-initiated visit to the notification inbox.
  static Future<void> onRead(ReplyAlert target) async {
    if (!supported || !await enabled(target)) return;
    final key = '$_state${target.account}';
    final previous = await prefs.getString(key);
    if (previous != null) {
      await prefs.setString(
        key,
        jsonEncode({...discuzMap(jsonDecode(previous)), 'unread': 0}),
      );
    }
    await ReplyNotifications.plugin.cancel(id: target.id);
  }
}
