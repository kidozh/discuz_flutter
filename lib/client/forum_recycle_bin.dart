import '../utility/discuz_json.dart';
import 'ForumInteractionClient.dart';
import 'discuz_web_client.dart';
import 'forum_native_form.dart';

typedef ForumRecycleEntry = ({
  int id,
  String title,
  String detail,
  Uri? link,
  bool canRestore,
});

typedef ForumRecycleBatch = ({
  List<ForumRecycleEntry> rows,
  Uri source,
  Uri? next,
  Map<String, String> postTables,
  int postTable,
});

class ForumRecycleBinClient {
  ForumRecycleBinClient(this.web, this.uid, this.fid, this.replies);

  final DiscuzWebClient web;
  final int uid, fid;
  final bool replies;

  static Map<String, String> query(int fid, bool replies) => {
    'mod': 'modcp',
    'action': replies ? 'recyclebinpost' : 'recyclebin',
    'fid': '$fid',
  };

  Map<String, String> get scope => query(fid, replies);
  Uri get index => web.page('forum.php', scope);

  bool _inScope(Uri uri) =>
      web.siteLink(web.base, uri.toString(), 'forum.php') != null &&
      scope.entries.every((e) => uri.queryParameters[e.key] == e.value) &&
      {'list', 'search', null}.contains(uri.queryParameters['op']);

  Future<ForumRecycleBatch> load({
    Uri? next,
    String keyword = '',
    String author = '',
    int postTable = 0,
    bool search = false,
  }) async {
    final hash = await web.accountHash(uid);
    if (next != null) {
      if (!_inScope(next))
        throw const ForumApiException('forum_form_changed', '');
      return _parse(await web.read(forumPostAction(next)), hash);
    }
    final initial = await web.read(
      web.page('forum.php', {
        ...scope,
        if (replies && postTable != 0) 'posttableid': '$postTable',
      }),
    );
    if (!search) return _parse(initial, hash);
    final form = _searchForm(initial);
    final fields = DiscuzWebClient.formFields(form.element);
    if (hash != form.hash ||
        (replies &&
            postTable != 0 &&
            _postTables(form).containsKey('$postTable') == false)) {
      throw const ForumApiException('forum_form_changed', '', fromForum: true);
    }
    final result = await web.read(
      forumPostAction(form.action),
      body: {
        for (final name in [
          'threadoption',
          'typeid',
          'starttime',
          'endtime',
          'viewsmore',
          'viewsless',
          'noreplydays',
          'repliesmore',
          'repliesless',
        ])
          if (fields[name] case final String value) name: value,
        'formhash': hash,
        'searchsubmit': 'true',
        'keywords': keyword.trim(),
        'users': author.trim(),
        'fid': '$fid',
        if (replies) 'posttableid': '$postTable',
      },
    );
    return _parse(result, hash, searched: true, postTable: postTable);
  }

  ForumFormElement _searchForm(ForumWebPage page) {
    final form = requireForumForm(
      web,
      page,
      '#ct form[action*="op=search"]',
      'forum.php',
      {'mod': 'modcp', 'action': scope['action']!, 'op': 'search'},
    );
    final boards = form.element.querySelector('select[name=fid]');
    if (boards == null || !forumSelectOptions(boards).containsKey('$fid')) {
      web.rejected(page.document, 'no_privilege');
    }
    if (form.element.querySelector('[name=searchsubmit]') == null) {
      web.rejected(page.document, 'forum_form_changed');
    }
    return form;
  }

  Map<String, String> _postTables(ForumFormElement form) {
    final select = form.element.querySelector('select[name=posttableid]');
    return select == null ? const {} : forumSelectOptions(select);
  }

  ForumRecycleBatch _parse(
    ForumWebPage page,
    String hash, {
    bool searched = false,
    int? postTable,
  }) {
    final search = _searchForm(page);
    final table =
        postTable ?? discuzInt(page.uri.queryParameters['posttableid']);
    final target = searched
        ? web.page('forum.php', {
            ...scope,
            'op': 'search',
            if (replies) 'posttableid': '$table',
          })
        : page.uri;
    if (search.hash != hash || !_inScope(target)) {
      web.rejected(page.document, 'forum_form_changed');
    }
    final form = page.document.querySelector('#ct form#moderate');
    final canRestore =
        form != null &&
        forumFormInput(form, 'formhash') == hash &&
        _inScope(
          web.siteLink(page.uri, form.attributes['action'], 'forum.php') ??
              Uri(),
        ) &&
        form
            .querySelectorAll('button[onclick]')
            .any(
              (b) => (b.attributes['onclick'] ?? '').contains(
                "modthreads('restore')",
              ),
            );
    final rows = <ForumRecycleEntry>[];
    if (form != null) {
      for (final input in form.querySelectorAll('input[name="moderate[]"]')) {
        final id = discuzInt(input.attributes['value']);
        final row = forumAncestor(input, 'tr');
        if (id <= 0 || row == null) continue;
        final link = row.querySelector('a[href*="modthreadkey"]');
        final raw = link?.attributes['href'];
        final resolved = web.siteLink(page.uri, raw, 'forum.php');
        final thread = web.threadLink(page.uri, raw);
        final title = forumText(link);
        if (title.isEmpty) continue;
        final detail = row.children
            .skip(2)
            .map(forumText)
            .where((s) => s.isNotEmpty)
            .join(' · ');
        rows.add((
          id: id,
          title: title,
          detail: detail,
          link: (replies ? thread?.pid == id : thread?.tid == id)
              ? resolved
              : null,
          canRestore: canRestore && !input.attributes.containsKey('disabled'),
        ));
      }
    }
    final next = web.siteLink(
      page.uri,
      page.document.querySelector('#ct .pg a.nxt')?.attributes['href'],
      'forum.php',
    );
    final scopedNext = next != null && replies
        ? next.replace(
            queryParameters: {...next.queryParameters, 'posttableid': '$table'},
          )
        : next;
    return (
      rows: rows,
      source: target,
      next: scopedNext != null && _inScope(scopedNext) ? scopedNext : null,
      postTables: _postTables(search),
      postTable: table,
    );
  }

  Future<void> restore(
    int id,
    Uri source,
    int table,
    void Function() requireCurrent,
  ) async {
    if (!_inScope(source))
      throw const ForumApiException('forum_form_changed', '');
    final hash = await web.accountHash(uid);
    final initial = await web.read(forumPostAction(source));
    final searched = source.queryParameters['op'] == 'search';
    if (!_parse(
      initial,
      hash,
      postTable: table,
    ).rows.any((r) => r.id == id && r.canRestore)) {
      web.rejected(initial.document, 'no_privilege');
    }
    final form = requireForumForm(
      web,
      initial,
      '#ct form#moderate',
      'forum.php',
      scope,
    );
    if (replies &&
        discuzInt(forumFormInput(form.element, 'posttableid')) != table) {
      web.rejected(initial.document, 'forum_form_changed');
    }
    requireCurrent();
    final result = await web.read(
      forumPostAction(form.action),
      body: {
        'formhash': hash,
        'op': 'restore',
        // Return to the full bin after restoring. X3.5's search branch can
        // raise a PHP error when it removes the final hit from its cache.
        'oldop': 'list',
        'dosubmit': 'submit',
        'moderate[]': ['$id'],
        if (replies) 'posttableid': '$table',
      },
    );
    requireCurrent();
    final search = searched ? _searchForm(initial).element : null;
    final rows = search != null
        ? (await load(
            keyword: forumFormInput(search, 'keywords'),
            author: forumFormInput(search, 'users'),
            postTable: table,
            search: true,
          )).rows
        : _parse(
            await web.read(forumPostAction(source)),
            hash,
            postTable: table,
          ).rows;
    if (rows.any((r) => r.id == id)) {
      web.rejected(result.document, 'forum_settings_unconfirmed');
    }
  }
}
