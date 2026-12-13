import 'dart:convert';

import '../client/ForumInteractionClient.dart';
import '../entity/Discuz.dart';
import 'discuz_json.dart';

/// The route is stored separately from the message shown on the lock screen.
class ReplyAlert {
  const ReplyAlert(this.site, this.uid, {this.tid = 0, this.pid = 0});
  final String site;
  final int uid, tid, pid;

  String get account => jsonEncode([Discuz.normalizeSiteUrl(site), uid]);
  String get payload => jsonEncode({
    'type': tid > 0 ? 'thread_reply' : 'my_post',
    'site_url': site,
    'uid': uid,
    'tid': tid,
    'pid': pid,
  });

  // Stable across engines and launches. A repeat delivery replaces the same
  // notification, without overwriting a different thread or recipient.
  int get id {
    var value = 17;
    for (final c in '$account/$tid/$pid'.codeUnits) {
      value = (31 * value + c) & 0x3fffffff;
    }
    return value | 0x40000000;
  }

  static Map<String, dynamic> unpack(Object? input) {
    try {
      for (var i = 0; i < 4; i++) {
        if (input is String) {
          input = jsonDecode(input);
          continue;
        }
        final data = discuzMap(input);
        if (data.containsKey('type')) return data;
        input = data['payload'] ?? data['data'];
      }
    } on FormatException {
      return {};
    }
    return {};
  }

  static ReplyAlert? parse(Object? input) {
    final data = unpack(input);
    final type = data['type'];
    if (!{'thread_reply', 'reply', 'quote', 'post', 'my_post'}.contains(type)) {
      return null;
    }
    final site = Discuz.normalizeSiteUrl(discuzString(data['site_url']));
    final uid = discuzInt(data['uid']);
    final tid = discuzInt(data['tid']);
    final pid = discuzInt(data['pid']);
    if (site.isEmpty ||
        uid <= 0 ||
        discuzInt(data['sender_id']) == uid ||
        (type != 'my_post' && tid <= 0)) {
      return null;
    }
    return ReplyAlert(site, uid, tid: tid, pid: pid > 0 ? pid : 0);
  }
}

/// A read of mynotelist marks messages read on Discuz. Only inspect counters
/// and the first page of the user's own topics during unattended checks.
class ReplySnapshot {
  const ReplySnapshot(
    this.unread,
    this.replies,
    this.byOthers, {
    this.usedWeb = false,
  });
  final bool usedWeb;
  final int unread;
  final Map<String, int> replies;
  final Set<String> byOthers;

  static ReplySnapshot? fromVariables(Map<String, dynamic> vars, int uid) {
    if (uid <= 0 || discuzInt(vars['member_uid']) != uid) return null;
    final count = int.tryParse(
      discuzString(discuzMap(vars['notice'])['newmypost']),
    );
    if (count == null || count < 0) return null;
    final replies = <String, int>{};
    final byOthers = <String>{};
    final me = discuzString(vars['member_username']);
    for (final item in forumRows(vars['data']).take(100)) {
      final row = discuzMap(item);
      final tid = discuzInt(row['tid']);
      final total = int.tryParse(discuzString(row['replies']));
      if (tid <= 0 ||
          total == null ||
          total < 0 ||
          discuzInt(row['authorid']) != uid ||
          discuzInt(row['displayorder']) < 0 ||
          !ForumInteractionClient.receivesThreadReplyNotices(
            discuzInt(row['status']),
          )) {
        continue;
      }
      replies['$tid'] = total;
      final last = discuzString(row['lastposter']);
      if (me.isNotEmpty && last.isNotEmpty && last != me) byOthers.add('$tid');
    }
    return ReplySnapshot(count, replies, byOthers);
  }

  Map<String, dynamic> get record => {'unread': unread, 'replies': replies};

  ReplyAlert? changeSince(ReplyAlert target, Map<String, dynamic> previous) {
    if (!previous.containsKey('unread') || unread == 0) return null;
    final old = discuzMap(previous['replies']);
    final changed = byOthers
        .where((id) => old.containsKey(id) && replies[id]! > discuzInt(old[id]))
        .toList();
    // Discuz merges successive unquoted replies to a topic into one notice.
    if (changed.length == 1) {
      return ReplyAlert(
        target.site,
        target.uid,
        tid: int.parse(changed.single),
      );
    }
    return changed.isNotEmpty || unread > discuzInt(previous['unread'])
        ? target
        : null;
  }
}
