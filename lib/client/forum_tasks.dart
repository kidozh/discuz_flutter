import '../utility/discuz_json.dart';
import 'ForumInteractionClient.dart';
import 'discuz_web_client.dart';
import 'forum_native_form.dart';

enum ForumTaskAction { apply, draw }

typedef ForumTaskDetail = ({
  String title,
  String description,
  List<({String label, String value})> rules,
  String status,
  double? progress,
  Uri? apply,
  Uri? draw,
});

class ForumTasksClient {
  ForumTasksClient(this.web, this.uid);
  final DiscuzWebClient web;
  final int uid;

  static Map<String, String> query(int id) => {
    'mod': 'task',
    'do': 'view',
    'id': '$id',
  };

  Future<ForumTaskDetail> load(int id) async {
    await web.accountHash(uid);
    return _read(id);
  }

  Future<ForumTaskDetail> _read(int id) async {
    final view = await web.read(web.page('home.php', query(id)));
    final title = view.document.querySelector('#ct .mn h1.xs2');
    final intro = title?.parent;
    final details = title == null ? null : forumAncestor(title, 'table');
    if (title == null ||
        intro == null ||
        details == null ||
        view.document.querySelector('#messagetext') != null ||
        view.uri.queryParameters['mod'] != 'task' ||
        view.uri.queryParameters['do'] != 'view' ||
        discuzInt(view.uri.queryParameters['id']) != id) {
      web.rejected(view.document, 'forum_api_unavailable');
    }
    if (DiscuzWebClient.hasCaptcha(details)) {
      throw const ForumApiException(
        'forum_security_challenge',
        '',
        fromForum: true,
      );
    }
    final progress = double.tryParse(
      forumText(details.querySelector('#csc_$id')),
    );
    Uri? button(ForumTaskAction action) {
      final labels = details.querySelectorAll('a.taskbtn[href]:not(.taskda)');
      for (final anchor in labels) {
        final link = web.siteLink(
          view.uri,
          anchor.attributes['href'],
          'home.php',
        );
        final p = link?.queryParameters;
        if (p?['mod'] == 'task' &&
            p?['do'] == action.name &&
            discuzInt(p?['id']) == id)
          return link;
      }
      return null;
    }

    return (
      title: forumText(title),
      description: intro.children
          .where((e) => e.localName == 'div')
          .map(forumText)
          .where((s) => s.isNotEmpty)
          .join('\n'),
      rules: [
        for (final th in details.querySelectorAll('th.bbda'))
          if (forumText(th.nextElementSibling) case final value
              when value.isNotEmpty)
            (label: forumText(th), value: value),
      ],
      status: [
        ...view.document.querySelectorAll('#ct .mn > .bm > p.xg2'),
        ...details.querySelectorAll('p.xg2.mbn'),
      ].map(forumText).where((s) => s.isNotEmpty).join('\n'),
      progress: progress?.clamp(0.0, 100.0),
      apply: button(ForumTaskAction.apply),
      draw: progress != null && progress >= 100
          ? button(ForumTaskAction.draw)
          : null,
    );
  }

  Future<ForumTaskDetail> submit(
    int id,
    ForumTaskAction operation,
    void Function() requireCurrent,
  ) async {
    final fresh = await load(id);
    final action = operation == ForumTaskAction.apply
        ? fresh.apply
        : fresh.draw;
    if (action == null)
      throw const ForumApiException('forum_form_changed', '', fromForum: true);
    requireCurrent();
    final result = await web.read(
      forumPostAction(action),
      allowRedirect: (destination) {
        final p = destination.queryParameters;
        // Built-in gift tasks can go straight from an explicit application to the
        // matching reward action. No redirect may operate on a different task.
        if (destination.path != web.base.resolve('home.php').path ||
            p['mod'] != 'task') {
          return false;
        }
        return (p['do'] == null &&
                {'new', 'doing', 'done', 'failed'}.contains(p['item'])) ||
            (discuzInt(p['id']) == id &&
                (p['do'] == 'view' ||
                    (operation == ForumTaskAction.apply && p['do'] == 'draw')));
      },
    );
    requireCurrent();
    final after = await _read(id);
    if (operation == ForumTaskAction.apply &&
        after.progress != null &&
        after.apply == null)
      return after;
    if (after.progress == null &&
        after.apply == null &&
        result.document.querySelector('#messagetext') != null) {
      final done = await web.read(
        web.page('home.php', {'mod': 'task', 'item': 'done'}),
      );
      final completed = done.document.querySelectorAll('#ct h3 a[href]').any((
        anchor,
      ) {
        final p = web
            .siteLink(done.uri, anchor.attributes['href'], 'home.php')
            ?.queryParameters;
        return p?['mod'] == 'task' &&
            p?['do'] == 'view' &&
            discuzInt(p?['id']) == id;
      });
      if (completed) return after;
    }
    web.rejected(result.document, 'forum_settings_unconfirmed');
  }
}
