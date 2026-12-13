import '../utility/discuz_json.dart';
import 'ForumInteractionClient.dart';
import 'discuz_web_client.dart';
import 'forum_native_form.dart';

enum ForumPrivacySection {
  space(
    {'mod': 'spacecp', 'ac': 'privacy', 'op': 'base'},
    {'mod': 'spacecp', 'ac': 'privacy', 'op': 'base'},
    'privacysubmit',
  ),
  relationships(
    {'mod': 'spacecp', 'ac': 'privacy', 'op': 'other'},
    {'mod': 'spacecp', 'ac': 'privacy', 'op': 'other'},
    'privacy3submit',
  ),
  messages(
    {'mod': 'space', 'do': 'pm', 'subop': 'setting'},
    {'mod': 'spacecp', 'ac': 'pm', 'op': 'setting'},
    'settingsubmit',
  );

  const ForumPrivacySection(this.query, this.postRoute, this.submit);
  final Map<String, String> query, postRoute;
  final String submit;
}

class ForumPrivacyClient {
  ForumPrivacyClient(this.web, this.uid);
  final DiscuzWebClient web;
  final int uid;

  Future<ForumNativeForm> load(ForumPrivacySection section) async {
    final hash = await web.accountHash(uid);
    final page = await web.read(web.page('home.php', section.query));
    final op = section.postRoute['op'];
    final selector = section == ForumPrivacySection.messages
        ? 'form#pmsettingform'
        : 'form[action*="ac=privacy"][action*="op=$op"]';
    final form = requireForumForm(
      web,
      page,
      selector,
      'home.php',
      section.postRoute,
    );
    if (hash != form.hash ||
        form.element.querySelector('[name="' + section.submit + '"]') == null) {
      throw const ForumApiException('forum_form_changed', '', fromForum: true);
    }
    final names = switch (section) {
      ForumPrivacySection.space => [
        for (final field in form.element.querySelectorAll(
          'select[name^="privacy[view]"]',
        ))
          if (RegExp(
            r'^privacy\[view\]\[(index|friend|wall|doing|blog|album|share|home|videoviewphoto)\]$',
          ).hasMatch(field.attributes['name']!))
            field.attributes['name']!,
      ],
      ForumPrivacySection.relationships => ['allowasfriend', 'allowasfollow'],
      ForumPrivacySection.messages => ['onlyacceptfriendpm', 'ignorelist'],
    };
    final fields = [
      for (final name in names)
        if (readForumField(form.element, name) case final field?) field,
    ];
    final complete = switch (section) {
      ForumPrivacySection.space =>
        fields.isNotEmpty &&
            fields.length ==
                form.element
                    .querySelectorAll('[name^="privacy[view]"]')
                    .length &&
            fields.every((f) => f.choices.isNotEmpty),
      ForumPrivacySection.relationships =>
        fields.isNotEmpty && fields.every((f) => f.choices.isNotEmpty),
      ForumPrivacySection.messages =>
        fields.length == 2 && fields.first.choices.isNotEmpty,
    };
    if (!complete) web.rejected(page.document, 'forum_form_changed');
    return ForumNativeForm(form.action, form.hash, fields);
  }

  Future<void> save(
    ForumPrivacySection section,
    ForumNativeForm original,
    Map<String, String> values,
    void Function() requireCurrent,
  ) async {
    final fresh = await load(section);
    if (!fresh.matches(original)) {
      throw const ForumApiException('forum_form_changed', '', fromForum: true);
    }
    final body = fresh.body(values);
    if (values.entries.every((e) => original.values[e.key] == e.value)) return;
    requireCurrent();
    final result = await web.read(
      forumPostAction(fresh.action),
      body: {...body, section.submit: 'true'},
    );
    requireCurrent();
    final verified = await load(section);
    if (!values.entries.every((e) => verified.values[e.key] == e.value)) {
      web.rejected(result.document, 'forum_settings_unconfirmed');
    }
  }
}

typedef ForumBlockedUser = ({int id, String name});
typedef ForumBlacklistPage = ({List<ForumBlockedUser> users, bool more});

class ForumBlacklistClient {
  ForumBlacklistClient(this.web, this.uid);
  final DiscuzWebClient web;
  final int uid;
  static const query = {'mod': 'space', 'do': 'friend', 'view': 'blacklist'};
  static const writeRoute = {
    'mod': 'spacecp',
    'ac': 'friend',
    'op': 'blacklist',
  };
  static const pageSize = 24;

  Future<ForumWebPage> _website(int page) =>
      web.read(web.page('home.php', {...query, 'page': '$page'}));

  Iterable<ForumBlockedUser> _entries(ForumWebPage page) sync* {
    for (final anchor in page.document.querySelectorAll(
      '#friend_ul ul.buddy h4 a[href]',
    )) {
      final link = web.siteLink(
        page.uri,
        anchor.attributes['href'],
        'home.php',
      );
      if (link?.queryParameters['mod'] != 'space') continue;
      final id = discuzInt(link?.queryParameters['uid']);
      final name = forumText(anchor);
      if (id > 0 && name.isNotEmpty) yield (id: id, name: name);
    }
  }

  Future<ForumBlacklistPage> load(int page) async {
    try {
      final result = await web.api.request('friend', {
        'view': 'blacklist',
        'page': page,
        'ppp': pageSize,
      });
      result.requireData('list');
      if (discuzInt(result.variables['member_uid']) != uid) {
        throw const ForumApiException('not_loggedin', '', fromForum: true);
      }
      final users = [
        for (final map in forumRows(result.variables['list']).map(discuzMap))
          if (discuzInt(map['uid']) > 0 &&
              discuzString(map['username']).isNotEmpty)
            (id: discuzInt(map['uid']), name: discuzString(map['username'])),
      ];
      return (
        users: users,
        more:
            users.isNotEmpty &&
            discuzInt(result.variables['count']) > page * pageSize,
      );
    } on ForumApiException catch (error) {
      if (!{
        'module_not_exists',
        'unexpected_markup_response',
        'invalid_response',
        'invalid_response_format',
        'empty_response',
      }.contains(error.code))
        rethrow;
    }
    await web.accountHash(uid);
    final fallback = await _website(page);
    requireForumForm(
      web,
      fallback,
      'form[name=blackform]',
      'home.php',
      writeRoute,
    );
    final next = web.siteLink(
      fallback.uri,
      fallback.document.querySelector('.pg a.nxt')?.attributes['href'],
      'home.php',
    );
    return (
      users: _entries(fallback).toList(),
      more:
          next != null &&
          query.entries.every((e) => next.queryParameters[e.key] == e.value) &&
          discuzInt(next.queryParameters['page']) > page,
    );
  }

  Future<void> add(String username, void Function() requireCurrent) async {
    final hash = await web.accountHash(uid);
    final page = await _website(1);
    final form = requireForumForm(
      web,
      page,
      'form[name=blackform]',
      'home.php',
      writeRoute,
    );
    if (form.hash != hash ||
        forumFormInput(form.element, 'blacklistsubmit').isEmpty ||
        username.trim().isEmpty) {
      throw const ForumApiException('forum_form_changed', '', fromForum: true);
    }
    requireCurrent();
    final result = await web.read(
      forumPostAction(form.action),
      body: {
        'formhash': form.hash,
        'blacklistsubmit': 'true',
        'username': username.trim(),
      },
    );
    requireCurrent();
    final after = await load(1);
    if (!after.users.any(
      (u) => u.name.toLowerCase() == username.trim().toLowerCase(),
    )) {
      web.rejected(result.document, 'forum_settings_unconfirmed');
    }
  }

  Future<void> remove(int id, int page, void Function() requireCurrent) async {
    await web.accountHash(uid);
    final current = await _website(page);
    requireForumForm(
      web,
      current,
      'form[name=blackform]',
      'home.php',
      writeRoute,
    );
    final actions = current.document
        .querySelectorAll('#friend_ul ul.buddy a[href]')
        .map(
          (a) => web.siteLink(current.uri, a.attributes['href'], 'home.php'),
        );
    final action = actions.whereType<Uri>().where((uri) {
      final p = uri.queryParameters;
      return writeRoute.entries.every((e) => p[e.key] == e.value) &&
          p['subop'] == 'delete' &&
          discuzInt(p['uid']) == id;
    }).firstOrNull;
    if (action == null) web.rejected(current.document, 'forum_form_changed');
    requireCurrent();
    final result = await web.read(forumPostAction(action));
    requireCurrent();
    final after = await load(page);
    if (after.users.any((u) => u.id == id)) {
      web.rejected(result.document, 'forum_settings_unconfirmed');
    }
  }
}
