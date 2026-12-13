import 'package:dio/dio.dart';

import '../utility/discuz_json.dart';
import 'ForumInteractionClient.dart';
import 'discuz_web_client.dart';
import 'forum_native_form.dart';

enum ForumTopicMark { stamp, stamplist }

enum ForumTopicChange { split, merge, delcomment }

typedef TopicChangePlan = ({
  int fid,
  String title,
  int otherTid,
  int otherFid,
  String otherTitle,
  List<({int floor, int pid})> posts,
});

class ForumModerationForms {
  const ForumModerationForms(this.web, this.uid, this.tid);

  final DiscuzWebClient web;
  final int uid, tid;

  static Map<String, String> markQuery(ForumTopicMark kind, int tid) => {
    'mod': 'topicadmin',
    'action': kind.name,
    'tid': '$tid',
  };

  Future<ForumNativeForm> loadMark(ForumTopicMark kind) async {
    final hash = await web.accountHash(uid, tid: tid);
    final page = await web.read(web.page('forum.php', markQuery(kind, tid)));
    final form = requireForumForm(
      web,
      page,
      'form#topicadminform',
      'forum.php',
      {'mod': 'topicadmin', 'action': kind.name, 'modsubmit': 'yes'},
    );
    final field = readForumField(form.element, kind.name);
    final reason = readForumField(form.element, 'reason');
    if (form.hash != hash ||
        forumFormInput(form.element, 'tid') != '$tid' ||
        int.tryParse(forumFormInput(form.element, 'fid')) == null ||
        field == null ||
        !field.choices.containsKey('') ||
        reason == null) {
      web.rejected(page.document, 'forum_form_changed');
    }
    final action = form.action.replace(
      queryParameters: {
        ...markQuery(kind, tid),
        'fid': forumFormInput(form.element, 'fid'),
      },
    );
    return ForumNativeForm(action, hash, [field, reason]);
  }

  Future<void> saveMark(
    ForumTopicMark kind,
    ForumNativeForm original,
    Map<String, String> values,
    void Function() requireCurrent,
  ) async {
    final fresh = await loadMark(kind);
    if (!fresh.matches(original)) {
      throw const ForumApiException('forum_form_changed', '', fromForum: true);
    }
    final data = fresh.body(values);
    requireCurrent();
    final result = await web.api.request(
      'topicadmin',
      fresh.action.queryParameters,
      body: {...data, 'modsubmit': 'yes'},
    );
    result.requireSuccess({'admin_succeed'});
  }

  static Map<String, String> changeQuery(
    ForumTopicChange change,
    int tid, {
    int? comment,
  }) => {
    'mod': 'topicadmin',
    'action': change.name,
    'tid': '$tid',
    if (comment != null) 'topiclist[]': '$comment',
  };

  Future<ForumReply> _topic(int target, {int? pid, int? page}) async {
    final reply = await web.api.request('viewthread', {
      'tid': target,
      if (pid != null) 'viewpid': pid,
      if (page != null) 'page': page,
      'ordertype': '0',
    });
    reply.requireData('thread');
    final v = reply.variables;
    final thread = discuzMap(v['thread']);
    if (uid <= 0 ||
        discuzInt(v['member_uid']) != uid ||
        !(discuzPermission(v['ismoderator']) == true ||
            discuzInt(v['ismoderator']) > 0) ||
        discuzInt(v['fid']) <= 0 ||
        discuzInt(thread['tid']) != target ||
        discuzString(v['formhash']).isEmpty) {
      throw const ForumApiException('admin_nopermission', '', fromForum: true);
    }
    return reply;
  }

  Iterable<Map<String, dynamic>> _posts(ForumReply reply) =>
      forumRows(reply.variables['postlist']).map(discuzMap);

  Future<ForumNativeForm> loadChange(
    ForumTopicChange change, {
    int? comment,
  }) async {
    final scope = await _topic(tid);
    final fid = discuzInt(scope.variables['fid']);
    final page = await web.read(
      web.page('forum.php', {
        ...changeQuery(change, tid, comment: comment),
        'fid': '$fid',
      }),
    );
    final parsed = requireForumForm(
      web,
      page,
      'form#topicadminform',
      'forum.php',
      {'mod': 'topicadmin', 'action': change.name, 'modsubmit': 'yes'},
    );
    if (parsed.hash != discuzString(scope.variables['formhash']) ||
        forumFormInput(parsed.element, 'tid') != '$tid' ||
        forumFormInput(parsed.element, 'fid') != '$fid' ||
        (comment != null &&
            forumFormInput(parsed.element, 'topiclist') != '$comment')) {
      web.rejected(page.document, 'forum_form_changed');
    }
    final fields = <ForumNativeField>[];
    final names = switch (change) {
      ForumTopicChange.split => ['subject', 'split'],
      ForumTopicChange.merge => ['othertid'],
      ForumTopicChange.delcomment => <String>[],
    };
    for (final name in [...names, 'reason']) {
      final field = readForumField(
        parsed.element,
        name,
        required: name != 'reason',
        numeric: name == 'othertid',
      );
      if (field == null) web.rejected(page.document, 'forum_form_changed');
      fields.add(field);
    }
    final notify = parsed.element.querySelector(
      'input[name=sendreasonpm][type=checkbox]',
    );
    // The forum applies required notifications itself. Preserve an enabled
    // checkbox as an explicit choice in the native form.
    if (notify != null && !notify.attributes.containsKey('disabled')) {
      fields.add(
        ForumNativeField(
          'sendreasonpm',
          'sendreasonpm',
          value: notify.attributes.containsKey('checked') ? '1' : '0',
          choices: const {'0': '0', '1': '1'},
        ),
      );
    }
    final action = parsed.action.replace(
      queryParameters: {
        ...changeQuery(change, tid),
        'fid': '$fid',
        if (comment != null) 'topiclist': '$comment',
      },
    );
    return ForumNativeForm(action, parsed.hash, fields);
  }

  Future<TopicChangePlan> planChange(
    ForumTopicChange change,
    Map<String, String> values,
  ) async {
    const invalid = ForumApiException(
      'forum_topic_change_invalid',
      '',
      fromForum: true,
    );
    final source = await _topic(tid, page: 1);
    final thread = discuzMap(source.variables['thread']);
    final fid = discuzInt(source.variables['fid']);
    final title = discuzString(thread['subject']);
    if (discuzInt(thread['special']) != 0 ||
        title.isEmpty ||
        (int.tryParse(discuzString(thread['displayorder'])) ?? -1) < 0) {
      throw invalid;
    }
    if (change == ForumTopicChange.merge) {
      final otherTid = int.tryParse(values['othertid']?.trim() ?? '') ?? 0;
      if (otherTid <= 0 || otherTid == tid) throw invalid;
      final other = await _topic(otherTid, page: 1);
      final otherThread = discuzMap(other.variables['thread']);
      final first = _posts(other)
          .where(
            (row) =>
                discuzInt(row['first']) == 1 &&
                discuzInt(row['tid']) == otherTid,
          )
          .firstOrNull;
      final pid = discuzInt(first?['pid']);
      if (pid <= 0 ||
          discuzInt(otherThread['special']) != 0 ||
          (int.tryParse(discuzString(otherThread['displayorder'])) ?? -1) < 0) {
        throw invalid;
      }
      return (
        fid: fid,
        title: title,
        otherTid: otherTid,
        otherFid: discuzInt(other.variables['fid']),
        otherTitle: discuzString(otherThread['subject']),
        posts: [(floor: 1, pid: pid)],
      );
    }
    if (change != ForumTopicChange.split) throw invalid;
    final raw = values['split']?.trim() ?? '';
    final newTitle = values['subject']?.trim() ?? '';
    final floors = raw.split(RegExp(r'[,，\s]+')).map(int.tryParse).toSet();
    if (newTitle.isEmpty || floors.any((floor) => floor == null || floor < 2)) {
      throw invalid;
    }
    final found = <int, int>{};
    final ppp = discuzInt(source.variables['ppp']);
    if (ppp <= 0) throw invalid;
    final replies = discuzInt(thread['replies']);
    final lastPage = replies ~/ ppp + 1;
    for (var page = 1; page <= lastPage; page++) {
      final data = page == 1 ? source : await _topic(tid, page: page);
      if (discuzInt(data.variables['fid']) != fid) throw invalid;
      for (final row in _posts(data)) {
        final floor = discuzInt(row['position']);
        final pid = discuzInt(row['pid']);
        if (floors.contains(floor) &&
            pid > 0 &&
            floor > 1 &&
            discuzInt(row['tid']) == tid &&
            discuzInt(row['first']) == 0) {
          if (found.containsKey(floor) && found[floor] != pid) throw invalid;
          found[floor] = pid;
        }
      }
      if (found.length == floors.length) break;
    }
    if (found.length != floors.length) throw invalid;
    return (
      fid: fid,
      title: title,
      otherTid: 0,
      otherFid: fid,
      otherTitle: newTitle,
      posts: [
        for (final floor in found.keys.toList()..sort())
          (floor: floor, pid: found[floor]!),
      ],
    );
  }

  Future<int?> _findMovedPost(int pid) async {
    final uri = web.page('forum.php', {
      'mod': 'redirect',
      'goto': 'findpost',
      'pid': '$pid',
    });
    final response = await web.api.dio.getUri<String>(
      uri,
      options: Options(
        followRedirects: false,
        responseType: ResponseType.plain,
        validateStatus: (status) =>
            status != null && status >= 200 && status < 400,
      ),
    );
    final redirect = web.siteLink(
      uri,
      response.headers.value('location'),
      'forum.php',
    );
    if (redirect?.fragment != 'pid$pid' ||
        redirect?.queryParameters['mod'] != 'viewthread')
      return null;
    return int.tryParse(redirect!.queryParameters['tid'] ?? '');
  }

  Future<void> saveChange(
    ForumTopicChange change,
    ForumNativeForm original,
    Map<String, String> values,
    void Function() requireCurrent, {
    TopicChangePlan? reviewed,
    int? pid,
    int? comment,
  }) async {
    final fresh = await loadChange(change, comment: comment);
    const changed = ForumApiException(
      'forum_form_changed',
      '',
      fromForum: true,
    );
    const unconfirmed = ForumApiException(
      'forum_settings_unconfirmed',
      '',
      fromForum: true,
    );
    if (!fresh.matches(original)) throw changed;
    final body = fresh.body(values);
    final notify = body.remove('sendreasonpm') == '1';
    if (change == ForumTopicChange.delcomment) {
      if (pid == null ||
          comment == null ||
          !await _containsComment(pid, comment)) {
        throw changed;
      }
    } else {
      final plan = await planChange(change, values);
      if (reviewed == null ||
          (
                plan.fid,
                plan.title,
                plan.otherTid,
                plan.otherFid,
                plan.otherTitle,
              ) !=
              (
                reviewed.fid,
                reviewed.title,
                reviewed.otherTid,
                reviewed.otherFid,
                reviewed.otherTitle,
              ) ||
          plan.posts.length != reviewed.posts.length ||
          plan.posts.indexed.any((row) => row.$2 != reviewed.posts[row.$1])) {
        throw changed;
      }
      if (change == ForumTopicChange.split) {
        body['split'] = plan.posts.map((row) => row.floor).join(',');
        body['subject'] = plan.otherTitle;
      } else {
        body['othertid'] = '${plan.otherTid}';
      }
    }
    requireCurrent();
    final result = await web.api.request(
      'topicadmin',
      fresh.action.queryParameters,
      body: {...body, 'modsubmit': 'yes', if (notify) 'sendreasonpm': 'on'},
    );
    result.requireSuccess({'admin_succeed'});
    requireCurrent();
    if (change == ForumTopicChange.delcomment) {
      if (await _containsComment(pid!, comment!)) throw unconfirmed;
      return;
    }
    int? destination = change == ForumTopicChange.merge ? tid : null;
    for (final row in reviewed!.posts) {
      final target = await _findMovedPost(row.pid);
      requireCurrent();
      if (target == null ||
          (change == ForumTopicChange.split && target == tid) ||
          (destination != null && destination != target))
        throw unconfirmed;
      destination = target;
      final verified = await _topic(target, pid: row.pid);
      requireCurrent();
      if (discuzInt(verified.variables['fid']) != reviewed.fid ||
          !_posts(verified).any(
            (post) =>
                discuzInt(post['pid']) == row.pid &&
                discuzInt(post['tid']) == target,
          ))
        throw unconfirmed;
    }
  }

  Future<bool> _containsComment(int pid, int id) async {
    final thread = await _topic(tid, pid: pid);
    if (!_posts(thread).any(
      (post) => discuzInt(post['pid']) == pid && discuzInt(post['tid']) == tid,
    )) {
      throw const ForumApiException('post_not_found', '', fromForum: true);
    }
    var seen = 0;
    for (var page = 1; ; page++) {
      final reply = await web.api.comments(tid, pid, page);
      if (discuzInt(reply.variables['member_uid']) != uid) {
        throw const ForumApiException('account_changed', '');
      }
      final list = forumRows(discuzMap(reply.variables['comments'])['$pid'])
          .map(discuzMap)
          .toList();
      if (list.any(
        (row) =>
            discuzInt(row['id']) == id &&
            discuzInt(row['tid']) == tid &&
            discuzInt(row['pid']) == pid,
      ))
        return true;
      seen += list.length;
      if (list.isEmpty || seen >= discuzInt(reply.variables['count']))
        return false;
    }
  }

  /// Classic theme exposes the bin link only for an authorized moderator
  /// when the current board puts deleted topics in the recycle bin.
  Future<bool?> recycleStatus(int fid) async {
    final page = await web.read(
      web.page('forum.php', {'mod': 'forumdisplay', 'fid': '$fid'}),
    );
    if (page.uri.queryParameters['fid'] != '$fid' ||
        page.uri.queryParameters['mod'] != 'forumdisplay' ||
        page.document.querySelector('#messagetext') != null) {
      return null;
    }
    for (final link in page.document.querySelectorAll('#ct a.fa_bin[href]')) {
      final href = link.attributes['href'];
      final admin = web.siteLink(page.uri, href, 'admin.php');
      final mod = web.siteLink(page.uri, href, 'forum.php');
      if ((admin?.queryParameters['mod'] == 'forum' &&
              admin?.queryParameters['action'] == 'recyclebin') ||
          (mod?.queryParameters['mod'] == 'modcp' &&
              mod?.queryParameters['action'] == 'recyclebin' &&
              mod?.queryParameters['fid'] == '$fid')) {
        return true;
      }
    }
    for (final link in page.document.querySelectorAll('#ct .bm_h a[href]')) {
      final href = web.siteLink(page.uri, link.attributes['href'], 'forum.php');
      if (href?.queryParameters['mod'] == 'modcp' &&
          href?.queryParameters['fid'] == '$fid') {
        return false;
      }
    }
    return null;
  }
}
