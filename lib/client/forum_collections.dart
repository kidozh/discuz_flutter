import 'package:html/dom.dart';

import '../utility/discuz_json.dart';
import 'ForumInteractionClient.dart';
import 'discuz_web_client.dart';
import 'forum_native_form.dart';

typedef ForumCollectionControls = ({
  bool canEdit,
  bool? following,
  Set<int> removableThreads,
  int page,
});

class ForumCollectionsClient {
  ForumCollectionsClient(this.web, this.uid);
  final DiscuzWebClient web;
  final int uid;

  static Map<String, String> editQuery({int? collection, int? thread}) => {
    'mod': 'collection',
    'action': 'edit',
    'op': thread != null
        ? 'addthread'
        : collection == null
        ? 'add'
        : 'edit',
    if (collection != null) 'ctid': '$collection',
    if (thread != null) 'tid': '$thread',
  };

  static Map<String, String> viewQuery(int id, {int page = 1}) => {
    'mod': 'collection',
    'action': 'view',
    'ctid': '$id',
    'page': '$page',
  };

  static ForumCollectionControls? controls(
    DiscuzWebClient web,
    ForumWebPage page,
    int id,
  ) {
    bool editLink(Element anchor) {
      final query = web
          .siteLink(page.uri, anchor.attributes['href'], 'forum.php')
          ?.queryParameters;
      return query?['mod'] == 'collection' &&
          query?['action'] == 'edit' &&
          query?['op'] == 'edit' &&
          discuzInt(query?['ctid']) == id;
    }

    final heading = page.document.querySelector('#ct h1 a[href]');
    final target = web
        .siteLink(page.uri, heading?.attributes['href'], 'forum.php')
        ?.queryParameters;
    if (target?['mod'] != 'collection' ||
        target?['action'] != 'view' ||
        discuzInt(target?['ctid']) != id) {
      return null;
    }
    final edit = page.document.querySelectorAll('#ct a[href]').any(editLink);
    final follow = page.document.querySelector('#ct a#followlink');
    final remove = page.document.querySelector(
      '#ct form[action*="op=delthread"]',
    );
    return (
      canEdit: edit,
      following: follow == null ? null : follow.querySelector('i.u') != null,
      removableThreads: {
        if (remove != null && discuzInt(forumFormInput(remove, 'ctid')) == id)
          for (final input in remove.querySelectorAll(
            'input[name="delthread[]"]:not([disabled])',
          ))
            if (discuzInt(input.attributes['value']) > 0)
              discuzInt(input.attributes['value']),
      },
      page: discuzInt(page.uri.queryParameters['page']).clamp(1, 2147483647),
    );
  }

  Future<ForumNativeForm> editor(int? id) async {
    final hash = await web.accountHash(uid);
    final page = await web.read(
      web.page('forum.php', editQuery(collection: id)),
    );
    final form = requireForumForm(
      web,
      page,
      '#ct form[action*="action=edit"]',
      'forum.php',
      {'mod': 'collection', 'action': 'edit'},
    );
    if (form.hash != hash ||
        forumFormInput(form.element, 'op') != (id == null ? 'add' : 'edit') ||
        (id != null && discuzInt(forumFormInput(form.element, 'ctid')) != id) ||
        form.element.querySelector('[name=collectionsubmit]') == null ||
        forumFormInput(form.element, 'submitcollection').isEmpty) {
      web.rejected(page.document, 'forum_form_changed');
    }
    final fields = [
      for (final key in ['title', 'desc', 'keyword'])
        if (readForumField(form.element, key, required: key == 'title')
            case final f?)
          f,
    ];
    if (fields.length != 3) web.rejected(page.document, 'forum_form_changed');
    return ForumNativeForm(form.action, form.hash, fields);
  }

  Future<Set<int>> _mine(String title) async {
    final page = await web.read(
      web.page('forum.php', {'mod': 'collection', 'op': 'my'}),
    );
    if (page.document.querySelector('#messagetext') != null ||
        page.document.querySelector('#ct') == null) {
      web.rejected(page.document, 'forum_api_unavailable');
    }
    return {
      for (final anchor in page.document.querySelectorAll('#ct a[href]'))
        if (forumText(anchor) == title)
          if (web
                  .siteLink(page.uri, anchor.attributes['href'], 'forum.php')
                  ?.queryParameters
              case final p?)
            if (p['mod'] == 'collection' &&
                p['action'] == 'view' &&
                discuzInt(p['ctid']) > 0)
              discuzInt(p['ctid']),
    };
  }

  Future<void> saveEditor(
    int? id,
    ForumNativeForm original,
    Map<String, String> values,
    void Function() requireCurrent,
  ) async {
    values = {...values, 'title': values['title']!.trim()};
    final fresh = await editor(id);
    if (!fresh.matches(original)) {
      throw const ForumApiException('forum_form_changed', '', fromForum: true);
    }
    final title = values['title']!;
    final before = id == null ? await _mine(title) : const <int>{};
    requireCurrent();
    final result = await web.read(
      forumPostAction(fresh.action),
      body: {
        ...fresh.body(values),
        'op': id == null ? 'add' : 'edit',
        if (id != null) 'ctid': '$id',
        'submitcollection': '1',
        'collectionsubmit': 'submit',
      },
    );
    requireCurrent();
    if (id == null) {
      if ((await _mine(title)).difference(before).isEmpty) {
        web.rejected(result.document, 'forum_settings_unconfirmed');
      }
    } else {
      final updated = await editor(id);
      if (!values.entries.every((e) => updated.values[e.key] == e.value)) {
        web.rejected(result.document, 'forum_settings_unconfirmed');
      }
    }
  }

  Future<ForumNativeForm> picker(int tid) async {
    final hash = await web.accountHash(uid, tid: tid);
    final page = await web.read(web.page('forum.php', editQuery(thread: tid)));
    final form = requireForumForm(
      web,
      page,
      '#form_addcollectionthread',
      'forum.php',
      {'mod': 'collection', 'action': 'edit', 'op': 'addthread'},
    );
    final targets = form.element.querySelectorAll('input[name="tids[]"]');
    final options = form.element.querySelector('select[name=ctid]');
    final choices = options == null
        ? const <String, String>{}
        : forumSelectOptions(options);
    final reason = readForumField(form.element, 'reason');
    if (hash != form.hash ||
        targets.length != 1 ||
        discuzInt(targets.single.attributes['value']) != tid ||
        reason == null ||
        forumFormInput(form.element, 'addthread').isEmpty) {
      web.rejected(page.document, 'forum_form_changed');
    }
    if (choices.isEmpty) {
      throw const ForumApiException(
        'collection_none_avail_collection',
        '',
        fromForum: true,
      );
    }
    return ForumNativeForm(form.action, form.hash, [
      ForumNativeField(
        'ctid',
        '',
        value: choices.keys.first,
        choices: choices,
        required: true,
      ),
      reason,
    ]);
  }

  Future<void> addThread(
    int tid,
    ForumNativeForm original,
    Map<String, String> values,
    void Function() requireCurrent,
  ) async {
    final fresh = await picker(tid);
    if (!fresh.matches(original)) {
      throw const ForumApiException('forum_form_changed', '', fromForum: true);
    }
    requireCurrent();
    final result = await web.read(
      forumPostAction(fresh.action),
      body: {
        ...fresh.body(values),
        'tids[]': ['$tid'],
        'addthread': '1',
      },
    );
    requireCurrent();
    final id = discuzInt(values['ctid']);
    final view = await web.read(web.page('forum.php', viewQuery(id)));
    if (view.document
        .querySelectorAll('#ct a.xst[href]')
        .any((a) => web.threadLink(view.uri, a.attributes['href'])?.tid == tid))
      return;

    // The thread may be on a later page in a date-sorted collection.
    try {
      final after = await picker(tid);
      if (!after.fields.first.choices.containsKey('$id')) return;
    } on ForumApiException catch (error) {
      if (error.code != 'collection_none_avail_collection') rethrow;
      // Some templates return only a message when no collection is left.
      // Require a receipt targeting the exact collection in that case.
      if (result.uri.queryParameters['ctid'] == '$id' &&
          result.uri.queryParameters['action'] == 'view')
        return;
    }
    web.rejected(result.document, 'forum_settings_unconfirmed');
  }

  Future<void> changeFollow(
    int id,
    bool follow,
    void Function() requireCurrent,
  ) async {
    final hash = await web.accountHash(uid);
    final view = web.page('forum.php', viewQuery(id));
    final initial = await web.read(view);
    final previous = controls(web, initial, id)?.following;
    if (previous == null)
      web.rejected(initial.document, 'collection_permission_deny');
    if (previous == follow) return;
    requireCurrent();
    final result = await web.read(
      web.page('forum.php', {
        'mod': 'collection',
        'action': 'follow',
        'ctid': '$id',
        'op': follow ? 'follow' : 'unfo',
        'formhash': hash,
      }),
    );
    requireCurrent();
    if (controls(web, await web.read(view), id)?.following != follow) {
      web.rejected(result.document, 'forum_settings_unconfirmed');
    }
  }

  Future<void> removeThread(
    int id,
    int tid,
    int page,
    void Function() requireCurrent,
  ) async {
    final hash = await web.accountHash(uid);
    final view = web.page('forum.php', viewQuery(id, page: page));
    final initial = await web.read(view);
    final form = requireForumForm(
      web,
      initial,
      '#ct form[action*="op=delthread"]',
      'forum.php',
      {'mod': 'collection', 'action': 'edit', 'op': 'delthread'},
    );
    if (hash != form.hash ||
        controls(web, initial, id)?.removableThreads.contains(tid) != true) {
      web.rejected(initial.document, 'collection_permission_deny');
    }
    requireCurrent();
    final result = await web.read(
      forumPostAction(form.action),
      body: {
        'ctid': '$id',
        'delthread[]': ['$tid'],
        'formhash': form.hash,
      },
    );
    requireCurrent();
    final updated = await web.read(view);
    final verified = controls(web, updated, id);
    if (verified == null || verified.removableThreads.contains(tid)) {
      web.rejected(result.document, 'forum_settings_unconfirmed');
    }
  }
}
