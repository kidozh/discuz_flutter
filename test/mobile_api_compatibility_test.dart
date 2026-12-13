import 'package:dio/dio.dart';
import 'package:discuz_flutter/entity/Post.dart';
import 'package:discuz_flutter/JsonResult/CheckResult.dart';
import 'package:discuz_flutter/client/ForumInteractionClient.dart';
import 'package:discuz_flutter/client/MobileApiClient.dart';
import 'package:discuz_flutter/client/PostReviewClient.dart';
import 'package:discuz_flutter/client/discuz_web_client.dart';
import 'package:discuz_flutter/client/forum_community.dart';
import 'package:discuz_flutter/client/forum_guide.dart';
import 'package:discuz_flutter/client/forum_post_actions.dart';
import 'package:discuz_flutter/client/forum_site_info.dart';
import 'package:discuz_flutter/client/forum_web_content.dart';
import 'package:discuz_flutter/client/forum_web_features.dart';
import 'package:discuz_flutter/client/post_report.dart';
import 'package:discuz_flutter/client/poll_voters.dart';
import 'package:discuz_flutter/client/favorite_sync.dart';
import 'package:flutter_test/flutter_test.dart';

const base = 'https://forum.example.org/bbs/';
const missing = {'error': 'module_not_exists'};
const scope = {
  'Variables': {
    'formhash': 'fresh',
    'member_uid': '7',
    'fid': '10',
    'thread': {'tid': '21'},
    'postlist': [
      {'tid': '21', 'pid': '91', 'authorid': '5', 'first': '0'},
    ],
  },
};
const check = {
  'version': 5,
  'sitename': 'QA',
  'discuzversion': 'X3.2',
  'truediscuzversion': 'X3.5',
  'totalposts': 230,
  'totalmembers': '31',
  'totalthreads': '0',
  'testcookie': 123,
};

void main() {
  late ForumInteractionClient api;
  late DiscuzWebClient web;
  late List<RequestOptions> requests;
  late List<Object> responses;
  setUp(() {
    requests = [];
    responses = [];
    final dio = Dio();
    addTearDown(dio.close);
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests.add(request);
          if (responses.isEmpty) {
            handler.reject(DioException(requestOptions: request));
            return;
          }
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: 200,
              data: responses.removeAt(0),
            ),
          );
        },
      ),
    );
    api = ForumInteractionClient(dio, base);
    web = DiscuzWebClient(api);
  });
  List<String?> modules() =>
      requests.map((r) => r.uri.queryParameters['module']).toList();

  test(
    'thread page and interaction preflight use the same v5 reader',
    () async {
      responses.addAll([scope, scope, scope]);
      await MobileApiClient(
        api.dio,
        baseUrl: base,
      ).viewThreadPage(21, 1, 15, {});
      await api.request('viewthread', {'tid': 21, 'viewpid': 91});
      await api.request('forumindex', {});
      expect(requests.map((r) => r.uri.queryParameters['version']), [
        '5',
        '5',
        '4',
      ]);
    },
  );

  test('missing version cannot silently downgrade a saved v5 site', () async {
    responses.add({...check}..remove('version'));
    expect((await api.siteInfo()).api, 0);
  });

  test('group access respects visibility and only lists enabled categories of this group', () async {
    const group = {
      'Variables': {
        'forum': {'fid': '7', 'jointype': '2', 'gviewperm': '0'},
      },
    };
    const category = {
      'fid': '7',
      'typeid': '3',
      'name': 'Q &amp; A',
      'enablechecked': ' checked="checked"',
    };
    responses.addAll([
      group,
      group,
      {
        'Variables': {
          'threadtypes': [
            category,
            {...category, 'fid': '8', 'typeid': '4'},
            {...category, 'typeid': '5', 'enablechecked': ''},
          ],
        },
      },
      group,
    ]);
    final client = ForumCommunityClient(web);
    final locked = await client.groupAccess(7, canRead: false);
    expect(locked.join, 2);
    expect(locked.public, false);
    expect(locked.categories, isEmpty);
    expect((await client.groupAccess(7, canRead: true)).categories, ['Q & A']);
    await expectLater(
      client.groupAccess(8, canRead: true),
      throwsA(isA<ForumApiException>()),
    );
    expect(modules(), ['forum', 'forum', 'threadclass', 'forum']);
  });

  test('check accepts sparse numeric v5 profiles and distinguishes zero from unavailable totals', () async {
    final site = CheckResult.fromJson(check).toDiscuz(base);
    expect(site.apiVersion, 5);
    expect(site.qqconnect, isFalse);
    expect(
      CheckResult.fromJson({...check, 'version': 'broken'}).getApiVersion(),
      4,
    );
    responses.add(check);
    final stats = await api.siteInfo();
    expect(
      [stats.software, stats.posts, stats.members, stats.topics, stats.forums],
      ['X3.5', 230, 31, 0, null],
    );
    expect(requests.single.uri.queryParameters['version'], '5');
  });

  test('v4 checkcookie requires the exact nonce; optional PM sync accepts an empty body', () async {
    responses.addAll([
      '[]',
      {...check, 'testcookie': 'stale'},
      '',
    ]);
    expect(await api.testForumCookie(), isFalse);
    await api.refreshMessageFlag();
    expect(modules(), ['checkcookie', 'check', 'checknewpm']);
    expect(requests.first.uri.queryParameters['siteid'], isNotEmpty);
    expect(
      requests.every((r) => r.uri.path == '/bbs/api/mobile/index.php'),
      isTrue,
    );
  });

  test('sublist uses the parent ID, filters duplicate and unusable boards, and supports old sites', () async {
    responses.addAll([
      missing,
      {
        'Variables': {
          'sublist': {
            '0': {'fid': 4, 'name': 'Parent'},
            '2': {'fid': '5', 'name': 'Child'},
            '3': {'fid': 5, 'name': 'Again'},
            '8': {'fid': 0, 'name': 'Invalid'},
          },
        },
      },
    ]);
    expect((await api.subBoards(4)).single['name'], 'Child');
    expect(modules(), ['sublist', 'forumdisplay']);
    expect(requests.every((r) => r.uri.queryParameters['fid'] == '4'), isTrue);
  });

  test('v5 guide and optional v4 micro community use different response keys and scopes', () async {
    final rows = [
      {'tid': '8', 'subject': 'Topic'},
    ];
    responses.addAll([
      {
        'Variables': {'data': rows},
      },
      {
        'Variables': {
          'forum_threadlist': rows,
          'forum': {'fid': '3'},
        },
      },
      {
        'Variables': {
          'forum_threadlist': rows,
          'forum': {'fid': '9'},
        },
      },
    ]);
    expect(await api.nativeGuideThreads(NativeGuide.unanswered, 2), rows);
    expect(requests.single.uri.queryParameters, containsPair('view', 'sofa'));
    expect(
      await api.nativeGuideThreads(
        NativeGuide.microCommunity,
        1,
        defaultFid: 3,
      ),
      rows,
    );
    await expectLater(
      api.nativeGuideThreads(NativeGuide.microCommunity, 1, defaultFid: 3),
      throwsA(isA<ForumApiException>()),
    );
    expect(requests.map((r) => r.uri.queryParameters['version']), [
      '5',
      '4',
      '4',
    ]);
  });

  test(
    'legacy showactivity is read only and never fabricates a comment ID',
    () async {
      responses.addAll([
        missing,
        {
          'Variables': {
            'tid': 21,
            'pid': 91,
            'postlist': [
              {'message': 'Comment', 'author': 'Anna', 'authorid': 5},
            ],
          },
        },
      ]);
      final data = (await api.comments(21, 91, 1)).variables;
      final row = data['comments']['91'].single;
      expect(row['comment'], 'Comment');
      expect(row['id'], 0);
      expect(modules(), ['viewcomment', 'showactivity']);
      expect(requests.last.uri.queryParameters, isNot(contains('do')));
    },
  );

  test(
    'only an explicit missing module permits the positive recommendation alias',
    () async {
      responses.addAll([
        missing,
        {
          'Message': {'messageval': 'recommend_succed'},
        },
        missing,
        '',
      ]);
      await api.recommend(21, 'hash');
      await expectLater(
        api.recommend(21, 'hash', positive: false),
        throwsA(isA<ForumApiException>()),
      );
      await expectLater(
        api.recommend(21, 'hash'),
        throwsA(isA<ForumApiException>()),
      );
      expect(modules(), [
        'threadrecommend',
        'recommend',
        'threadrecommend',
        'threadrecommend',
      ]);
    },
  );

  test('v5 group search retains its keyword across pages without following server links', () async {
    final client = ForumCommunityClient(web);
    responses.addAll([
      for (final id in [6, 7])
        {
          'Variables': {
            'grouplist': {
              'row': {
                'fid': id,
                'name': 'A &amp; B',
                'description': '<b>Forum</b>',
                'url': 'https://other.invalid',
              },
            },
            'total': '2',
            'tpp': '1',
          },
        },
    ]);
    Future<CommunityPageData> load([Uri? next]) => client.load(
      CommunitySection.groupSearch,
      const {},
      keyword: 'A B',
      useMobileGroups: true,
      next: next,
    );
    final first = await load();
    expect(first.items.single.title, 'A & B');
    expect(first.items.single.uri.host, 'forum.example.org');
    expect(first.items.single.uri.queryParameters['fid'], '6');
    final last = await load(first.next);
    expect(last.next, isNull);
    expect(requests.last.uri.queryParameters, containsPair('kw', 'A B'));
    expect(requests.last.uri.queryParameters, containsPair('page', '2'));
    await expectLater(
      load(first.next!.replace(host: 'other.test')),
      throwsA(isA<ForumApiException>()),
    );
    expect(requests, hasLength(2));
  });

  test('portalcomment handles top-level rows, verifies the article and refuses a mixed page', () async {
    final client = ForumWebContentClient(web);
    const section = ForumContentKind.articleComments;
    final target = client.target(section, id: 7);
    responses.addAll([
      '{"commentlist":[{"id":7,"idtype":"aid","username":"Reader","message":"<b>Nice</b><script>hidden</script>"}]}',
      {
        'Variables': {
          'commentlist': [
            {'id': 9, 'message': 'different article'},
          ],
        },
      },
    ]);
    final first = await client.read(section, target, useMobileComments: true);
    expect(first.items.single.detail, 'Nice');
    await expectLater(
      client.read(section, target, next: first.next, useMobileComments: true),
      throwsFormatException,
    );
    expect(requests.last.uri.queryParameters['page'], '2');
    expect(modules(), ['portalcomment', 'portalcomment']);
  });

  test('mobile search rechecks the form, preserves criteria and rejects ignored board filters', () async {
    const form =
        '<form action="search.php?mod=forum"><input name="srchuname"><input name="formhash" value="fresh"></form>';
    final client = ForumSearchClient(web);
    responses.addAll([
      form,
      {
        'Variables': {
          'threadlist': [
            {
              'tid': '21',
              'fid': '10',
              'subject': '<em>Topic</em>',
              'message': '<b>excerpt</b>',
            },
          ],
          'total': 2,
          'tpp': 1,
        },
      },
      form,
      {
        'Variables': {'threadlist': [], 'total': 2, 'tpp': 1},
      },
    ]);
    final results = await client.search('Topic', null, mobile: true);
    expect(results.hits.single.title, 'Topic');
    expect(results.hits.single.fid, 10);
    expect(requests.last.data, containsPair('srchtxt', 'Topic'));
    expect(requests.last.uri.queryParameters, isNot(contains('srchtxt')));
    expect(
      (await client.search(
        'Topic',
        null,
        mobile: true,
        next: results.next,
      )).next,
      isNull,
    );
    await expectLater(
      client.search('Topic', 10, mobile: true),
      throwsA(isA<ForumApiException>()),
    );
    expect(modules(), [null, 'search', null, 'search']);
  });

  test(
    'v5 support uses fresh credentials and never retries a denied write',
    () async {
      responses.addAll([
        scope,
        {
          'Message': {'messageval': 'noreply_voted_error'},
        },
      ]);
      await expectLater(
        PostReviewClient(api)
            .vote(21, 91, 7, true, () => true, useMobileSupport: true),
        throwsA(isA<ForumApiException>()),
      );
      expect(modules(), ['viewthread', 'support']);
      expect(requests.last.data, containsPair('formhash', 'fresh'));
    },
  );

  Future<void> report({bool mobile = true, bool Function()? current}) =>
      api.reportPost(
        uid: 7,
        tid: 21,
        pid: 91,
        fid: 10,
        reason: 'Spam',
        useMobileReport: mobile,
        current: current ?? () => true,
      );

  test('report resolves thread, post, board and reason before a single confirmed write', () async {
    responses.addAll([
      scope,
      {
        'Message': {'messageval': 'report_succeed'},
      },
    ]);
    await report();
    expect(modules(), ['viewthread', 'report']);
    expect(requests.last.uri.queryParameters['inajax'], '1');
    expect(requests.last.data, {
      'formhash': 'fresh',
      'rtype': 'post',
      'rid': 91,
      'tid': 21,
      'fid': 10,
      'message': 'Spam',
    });
  });
  test(
    'failed reports and changed sessions cannot be mistaken for success',
    () async {
      responses.addAll([
        scope,
        scope,
        '<html>Login</html>',
        scope,
        '<div class="alert_error">Denied</div>',
      ]);
      await expectLater(
        report(current: () => requests.isEmpty),
        throwsA(isA<ForumApiException>()),
      );
      await expectLater(report(), throwsA(isA<ForumApiException>()));
      await expectLater(
        report(mobile: false),
        throwsA(isA<ForumApiException>()),
      );
      expect(requests.where((r) => r.method == 'POST'), hasLength(2));
    },
  );
  test('X3.5 AJAX report recognizes the explicit success dialog', () async {
    responses.addAll([
      scope,
      "<root><![CDATA[<script>hideWindow('miscreport120');showDialog('OK', 'right', null);</script>]]></root>",
    ]);
    await report(mobile: false);
    expect(requests.last.uri.path, '/bbs/misc.php');
  });
  const quoteForm = '''<?xml version="1.0" encoding="utf-8"?>
<root><![CDATA[<form id="postform" method="post"
 action="forum.php?mod=post&amp;action=reply&amp;fid=10&amp;tid=21&amp;replysubmit=yes">
 <input type="hidden" name="formhash" value="fresh">
 <input type="hidden" name="reppid" value="91">
 <input type="hidden" name="noticeauthor" value="signed+recipient/abc">
 <input type="hidden" name="other" value="unused">
</form>]]></root>''';
  test(
    'plain reply requests an owner notice without quoting a floor',
    () async {
      final first = Post()
        ..pid = 91
        ..tid = 21
        ..first = true
        ..authorId = 9;
      int? target({int uid = 7, int status = 32}) =>
          ForumPostActions.ownerPostId(
            tid: 21,
            uid: uid,
            owner: 9,
            status: status,
            posts: [Post()..pid = 94, first],
          );
      expect(target(), 91);
      expect(target(status: 0), isNull);
      expect(target(uid: 9), isNull);
      first.anonymous = true;
      expect(target(), isNull);
      first
        ..anonymous = false
        ..tid = 22;
      expect(target(), isNull);
      first
        ..tid = 21
        ..first = false;
      expect(target(), isNull);
      first.first = true;
      responses.addAll([quoteForm, scope]);
      final token = await ForumPostActions(
        web,
        7,
        21,
        pid: target(),
      ).replyNoticeAuthor(10, 'fresh', quote: false);
      expect(
        requests.single.uri.queryParameters,
        containsPair('reppost', '91'),
      );
      expect(requests.single.uri.queryParameters, isNot(contains('repquote')));
      expect(token, 'signed+recipient/abc');
      await MobileApiClient(api.dio, baseUrl: base).sendReplyResult(
        10,
        21,
        'fresh',
        null,
        null,
        null,
        'plain',
        '',
        '',
        '',
        {},
        noticeAuthor: token,
      );
      final reply = requests.last;
      expect(reply.data, containsPair('noticeauthor', token));
      expect(reply.uri.queryParameters, isNot(contains('repquote')));
      expect(reply.data, isNot(contains('noticetrimstr')));
      expect(reply.data, isNot(contains('reppid')));
      expect(reply.data, containsPair('message', 'plain'));
    },
  );
  test(
    'quote sends the forum-issued recipient only in the reply body',
    () async {
      responses.addAll([quoteForm, scope]);
      final post = ForumPostActions(web, 7, 21, pid: 91);
      final token = await post.replyNoticeAuthor(10, 'fresh');
      expect(token, 'signed+recipient/abc');
      final form = requests.single;
      expect(form.method, 'GET');
      expect(form.uri.path, '/bbs/forum.php');
      expect(form.uri.queryParameters, containsPair('repquote', '91'));
      expect(form.followRedirects, isFalse);
      await MobileApiClient(api.dio, baseUrl: base).sendReplyResult(
        10,
        21,
        'fresh',
        91,
        91,
        '[quote]original[/quote]',
        'reply',
        '',
        '',
        '',
        {},
        noticeAuthor: token,
      );
      expect(requests.where((r) => r.method == 'POST'), hasLength(1));
      final reply = requests.last;
      expect(reply.uri.queryParameters, containsPair('version', '5'));
      expect(reply.uri.queryParameters, containsPair('module', 'sendreply'));
      expect(reply.uri.queryParameters, containsPair('repquote', '91'));
      expect(reply.uri.queryParameters, isNot(contains('noticeauthor')));
      expect(reply.data, containsPair('noticeauthor', token));
      expect(reply.data, containsPair('reppid', 91));
      expect(reply.data, isNot(contains('other')));
    },
  );
  test(
    'a quoted recipient cannot cross accounts, sites, threads or posts',
    () async {
      for (final form in [
        quoteForm.replaceFirst('fresh', 'stale'),
        quoteForm.replaceFirst('forum.php', 'https://elsewhere.test/forum.php'),
        quoteForm.replaceFirst('tid=21', 'tid=23'),
        quoteForm.replaceFirst('fid=10', 'fid=12'),
        quoteForm.replaceFirst('value="91"', 'value="92"'),
      ]) {
        responses.add(form);
        await expectLater(
          ForumPostActions(web, 7, 21, pid: 91).replyNoticeAuthor(10, 'fresh'),
          throwsA(isA<ForumApiException>()),
        );
      }
      expect(requests.every((r) => r.method == 'GET'), isTrue);
    },
  );
  test(
    'missing original post skips the form and a missing recipient stays absent',
    () async {
      expect(
        await ForumPostActions(web, 7, 21).replyNoticeAuthor(10, 'fresh'),
        isNull,
      );
      expect(requests, isEmpty);
      responses.add(quoteForm.replaceFirst('noticeauthor', 'unsupported'));
      final post = ForumPostActions(web, 7, 21, pid: 91);
      expect(await post.replyNoticeAuthor(10, 'fresh'), isNull);
    },
  );
  test('reply question answers stay in the POST body and sign-in has no favorite flags', () async {
    final client = MobileApiClient(api.dio, baseUrl: base);
    responses.addAll([scope, scope, scope]);
    await client.sendReplyResult(
      10,
      21,
      'hash',
      null,
      null,
      null,
      'reply',
      '',
      '',
      '',
      {},
      questionHash: 'quiz',
      answer: 'answer',
    );
    expect(requests.single.data, isNot(contains('noticeauthor')));
    expect(requests.single.data, containsPair('secqaahash', 'quiz'));
    expect(requests.single.data, containsPair('secanswer', 'answer'));
    expect(requests.single.uri.queryParameters, isNot(contains('secanswer')));
    await client.mobileSignResult('hash');
    expect(requests.last.uri.queryParameters, {
      'module': 'mobilesign',
      'version': '4',
    });
    await client.favoriteForumActionResult('hash', 10);
    expect(requests.last.uri.queryParameters['type'], 'forum');
  });
  test('mobile poll voter pages retain public fields and honor permission failures', () async {
    final client = PollVotersClient(web);
    responses.addAll([
      {
        'Variables': {
          'viewvote': {
            'voterlist': List.generate(
              100,
              (i) => {'uid': i + 1, 'username': 'Voter $i', 'email': 'hidden'},
            ),
          },
        },
      },
      {
        'Message': {'messageval': 'thread_poll_nopermission'},
      },
    ]);
    final first = await client.load(21, 3, 1, useMobile: true);
    expect(first.voters.first, (uid: 1, name: 'Voter 0'));
    expect(first.next, 2);
    expect(requests.first.uri.queryParameters['polloptionid'], '3');
    await expectLater(
      client.load(21, 3, 2, useMobile: true),
      throwsA(isA<ForumApiException>()),
    );
    expect(modules(), ['forummisc', 'forummisc']);
  });

  test('v5 unfavorite uses target ID and falls back to the verified favorite ID only on missing module', () async {
    responses.addAll([
      {
        'Variables': {
          'member_uid': '7',
          'list': [
            {'id': 21, 'favid': 40, 'uid': 7},
          ],
          'count': 1,
        },
      },
      missing,
      {
        'Message': {'messageval': 'do_success'},
      },
    ]);
    await changeServerFavorite(
      api,
      uid: 7,
      threads: true,
      target: 21,
      add: false,
      formhash: 'fresh',
      isCurrent: () => true,
      useMobileFavorite: true,
    );
    expect(modules(), ['myfavthread', 'favorite', 'favthread']);
    expect(requests[1].data, {'id': 21, 'formhash': 'fresh'});
    expect(requests.last.data, {'favid': 40, 'formhash': 'fresh'});
  });

  test(
    'missing X3.5 group helper falls back to the same-site group search form',
    () async {
      responses.addAll([
        '<div class="info">Class "table_forum_forum" does not have a method named "fetch_all_search_group".</div>',
        '<form class="searchform" method="post" action="search.php?mod=group"><input name="formhash" value="token"></form>',
        '<div id="ct"><a href="forum.php?mod=group&fid=7">QA Circle</a></div>',
      ]);
      final results = await ForumCommunityClient(web).load(
        CommunitySection.groupSearch,
        const {},
        keyword: 'QA',
        useMobileGroups: true,
      );
      expect(results.items.single.id, 7);
      expect(requests.last.data, containsPair('srchtxt', 'QA'));
    },
  );
}
