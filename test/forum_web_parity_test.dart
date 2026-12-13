import 'package:dio/dio.dart';
import 'package:discuz_flutter/client/ForumInteractionClient.dart';
import 'package:discuz_flutter/client/discuz_web_client.dart';
import 'package:discuz_flutter/client/forum_credit_operations.dart';
import 'package:discuz_flutter/client/forum_moderation_forms.dart';
import 'package:discuz_flutter/client/forum_post_actions.dart';
import 'package:discuz_flutter/client/forum_privacy.dart';
import 'package:discuz_flutter/client/forum_recycle_bin.dart';
import 'package:discuz_flutter/client/forum_settings_forms.dart';
import 'package:discuz_flutter/client/forum_tasks.dart';
import 'package:discuz_flutter/client/forum_web_content.dart';
import 'package:flutter_test/flutter_test.dart';

DiscuzWebClient _web(Object Function(RequestOptions) respond) {
  final dio = Dio()
    ..interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) => handler.resolve(
          Response(
            requestOptions: request,
            statusCode: 200,
            data: respond(request),
          ),
        ),
      ),
    );
  addTearDown(dio.close);
  return DiscuzWebClient(
    ForumInteractionClient(dio, 'https://forum.test/bbs/'),
  );
}

void main() {
  test(
    'topic splitting refuses a floor reassigned after confirmation',
    () async {
      var changed = false;
      final client = ForumModerationForms(
        _web((request) {
          expect(request.method, 'GET');
          if (request.uri.queryParameters['module'] == 'viewthread') {
            return {
              'Variables': {
                'member_uid': '7',
                'formhash': 'fresh',
                'ismoderator': '1',
                'fid': '3',
                'ppp': '15',
                'thread': {
                  'tid': '12',
                  'subject': 'Source',
                  'replies': '1',
                  'displayorder': '0',
                  'special': '0',
                },
                'postlist': [
                  {
                    'tid': '12',
                    'position': '2',
                    'pid': changed ? '44' : '43',
                    'first': '0',
                  },
                ],
              },
            };
          }
          expect(request.uri.queryParameters['action'], 'split');
          return '''
<form id="topicadminform" method="post"
 action="forum.php?mod=topicadmin&amp;action=split&amp;modsubmit=yes">
<input name="formhash" value="fresh"><input name="tid" value="12"><input name="fid" value="3">
<input name="subject"><textarea name="split"></textarea><textarea name="reason"></textarea>
</form>''';
        }),
        7,
        12,
      );
      final form = await client.loadChange(ForumTopicChange.split);
      final values = {
        'subject': 'New topic',
        'split': '2',
        'reason': 'Requested',
      };
      final reviewed = await client.planChange(ForumTopicChange.split, values);
      expect(reviewed.posts.single.pid, 43);
      changed = true;
      await expectLater(
        client.saveChange(
          ForumTopicChange.split,
          form,
          values,
          () {},
          reviewed: reviewed,
        ),
        throwsA(
          isA<ForumApiException>().having(
            (e) => e.code,
            'code',
            'forum_form_changed',
          ),
        ),
      );
    },
  );

  test('member replies retain the topic title and each post ID', () async {
    final client = ForumWebContentClient(
      _web((request) {
        expect(request.uri.queryParameters['uid'], '7');
        return '''
<div id="ct"><div class="mn"><div class="tl"><table>
<tr><th><a href="forum.php?mod=redirect&goto=findpost&ptid=12&pid=">Weekend walk</a></th>
<td><a href="forum.php?mod=forumdisplay&fid=3">Outdoors</a></td></tr>
<tr><td colspan="5"><a href="forum.php?mod=redirect&goto=findpost&ptid=12&pid=101">Meet at eight</a></td></tr>
<tr><td colspan="5"><a href="forum.php?mod=redirect&goto=findpost&ptid=12&pid=102">Bring a map</a></td></tr>
</table></div><div class="pg"><a class="nxt" href="home.php?mod=space&amp;do=thread&amp;view=me&amp;uid=8&amp;from=space&amp;type=reply&amp;page=2">Next</a></div></div></div>
''';
      }),
    );
    const kind = ForumContentKind.memberReplies;
    final result = await client.read(kind, client.target(kind, id: 7));
    expect(result.items.map((row) => row.thread?.pid), [101, 102]);
    expect(result.items.map((row) => row.title), everyElement('Weekend walk'));
    expect(result.items.map((row) => row.detail), [
      'Meet at eight',
      'Bring a map',
    ]);
    expect(result.next, isNull);
  });

  test(
    'a postscript cannot submit a form targeting a different reply',
    () async {
      final client = ForumPostActions(
        _web((request) {
          expect(request.method, 'GET');
          if (request.uri.queryParameters['module'] == 'viewthread') {
            return {
              'Variables': {'member_uid': '7', 'formhash': 'token'},
            };
          }
          return '''
<form id="postappendform" method="post"
 action="forum.php?mod=misc&action=postappend&tid=12&pid=103&postappendsubmit=yes">
<input name="formhash" value="token"><textarea name="postappendmessage"></textarea>
<button name="postappendsubmit">Submit</button></form>
''';
        }),
        7,
        12,
        pid: 102,
      );
      await expectLater(
        client.load(ForumPostAction.append),
        throwsA(isA<ForumApiException>()),
      );
    },
  );

  test('an attachment ID must belong to the visible paid reply', () async {
    final client = ForumWebContentClient(
      _web((request) {
        final p = request.uri.queryParameters;
        expect(p['module'], 'viewthread');
        expect(p['viewpid'], '102');
        return {
          'Variables': {
            'member_uid': '7',
            'thread': {'tid': '12'},
            'postlist': [
              {
                'tid': '12',
                'pid': '102',
                'attachments': {
                  '9': {'aid': '9', 'price': '3'},
                },
              },
            ],
          },
        };
      }),
    );
    final target = client.target(
      ForumContentKind.attachmentBuyers,
      id: 12,
      pid: 102,
      aid: 10,
    );
    await expectLater(
      client.read(ForumContentKind.attachmentBuyers, target, memberId: 7),
      throwsA(isA<ForumApiException>()),
    );
  });

  test(
    'recycle bin status is inferred only from scoped moderator controls',
    () async {
      String? binLink;
      var moderator = true;
      final client = ForumModerationForms(
        _web(
          (_) =>
              '''
<div id="ct"><div class="bm_h">
${moderator ? '<a href="forum.php?mod=modcp&fid=3">Moderator</a>' : ''}
${binLink == null ? '' : '<a class="fa_bin" href="$binLink">Bin</a>'}
</div></div>''',
        ),
        7,
        12,
      );
      expect(await client.recycleStatus(3), isFalse);
      binLink = 'forum.php?mod=modcp&action=recyclebin&fid=4';
      expect(await client.recycleStatus(3), isFalse);
      binLink = 'forum.php?mod=modcp&action=recyclebin&fid=3';
      expect(await client.recycleStatus(3), isTrue);
      binLink = null;
      moderator = false;
      expect(await client.recycleStatus(3), isNull);
    },
  );

  test(
    'featured debates and standard rows coexist without duplicate topics',
    () async {
      final client = ForumWebContentClient(
        _web(
          (_) => '''
<div id="ct"><div class="mn">
  <div class="ds"><h3><a href="forum.php?mod=viewthread&tid=4">City park</a></h3>
  <table><tr><td class="si_1"><strong>For (2)</strong></td><td class="si_2"><strong>Against (1)</strong></td></tr></table></div>
  <div class="tl"><table><tr><th><a href="forum.php?mod=viewthread&tid=5">City trees</a></th><td>Open</td></tr>
  <tr><th><a href="forum.php?mod=viewthread&tid=4">City park</a></th></tr></table></div>
</div></div>
''',
        ),
      );
      const kind = ForumContentKind.debates;
      final result = await client.read(
        kind,
        client.target(kind, id: 7, filter: 'orig'),
      );
      expect(result.items.map((row) => row.thread?.tid), [4, 5]);
      expect(result.items.first.detail, 'For (2) · Against (1)');
    },
  );

  test(
    'trade records keep status and amounts while deduplicating order links',
    () async {
      final client = ForumWebContentClient(
        _web(
          (_) => '''
<div id="ct"><div class="mn"><table id="list_trade_selles">
<tr><td>Goods</td><td></td></tr><tbody><tr><td></td>
<td><a href="forum.php?mod=trade&orderid=123">Camera</a></td>
<td>Seller</td><td>120.00</td><td><cite><a href="forum.php?mod=trade&orderid=123">Pending</a></cite></td>
</tr></tbody></table></div></div>
''',
        ),
      );
      const kind = ForumContentKind.trades;
      final result = await client.read(
        kind,
        client.target(kind, id: 7, filter: 'buy'),
      );
      expect(result.items.single.title, 'Camera');
      expect(result.items.single.detail, 'Seller · 120.00 · Pending');
    },
  );

  test(
    'article body drops executable markup and identifies related articles',
    () async {
      final client = ForumWebContentClient(
        _web(
          (_) => '''
<div id="ct"><div class="mn"><div class="vw">
<div class="h"><h1 class="ph">Town news</h1></div>
<table><tr><td id="article_content">
<script>window.alert(1)</script><img src="data/attachment/pic.jpg" onload="alert(1)">
<a href="javascript:alert(1)">No external action</a><p>Body</p>
</td></tr></table>
<div id="related_article"><ul><li><a href="article-26-1.html">Town plans</a></li></ul></div>
</div></div></div>
''',
        ),
      );
      const kind = ForumContentKind.article;
      final result = await client.read(kind, client.target(kind, id: 25));
      expect(
        result.body,
        contains('https://forum.test/bbs/data/attachment/pic.jpg'),
      );
      expect(result.body, isNot(contains('alert(1)')));
      expect(result.relatedArticles.single.article, 26);
    },
  );

  test('settings refuse a form token from a different login', () async {
    final client = ForumSettingsClient(
      _web((request) {
        if (request.uri.path.endsWith('index.php')) {
          return {
            'Variables': {
              'member_uid': '7',
              'formhash': 'test-cookie-formhash',
            },
          };
        }
        return '''
<form name="manage" method="post" action="forum.php?mod=group&action=manage&op=group&fid=3">
<input type="hidden" name="formhash" value="different-token">
</form>
''';
      }),
      7,
    );
    await expectLater(
      client.load(ForumSettingsKind.group, 3, 'base'),
      throwsA(
        isA<ForumApiException>().having(
          (e) => e.code,
          'code',
          'account_changed',
        ),
      ),
    );
  });

  test('privacy preserves a preference alongside the edited value', () async {
    var allowFriend = '1';
    final client = ForumPrivacyClient(
      _web((request) {
        if (request.uri.path.endsWith('index.php')) {
          return {
            'Variables': {'member_uid': '7', 'formhash': 'token'},
          };
        }
        if (request.method == 'POST') {
          final body = request.data as Map;
          expect(body['allowasfollow'], '0');
          expect(body['privacy3submit'], 'true');
          allowFriend = body['allowasfriend'] as String;
        }
        return '''
<form action="home.php?mod=spacecp&ac=privacy&op=other" method="post">
<input name="formhash" value="token">
<select name="allowasfriend">
  <option value="1" ${allowFriend == '1' ? 'selected' : ''}>Yes</option>
  <option value="0" ${allowFriend == '0' ? 'selected' : ''}>No</option>
</select>
<select name="allowasfollow"><option value="1">Yes</option>
  <option value="0" selected>No</option></select>
<button name="privacy3submit">Save</button>
</form>
''';
      }),
      7,
    );
    const section = ForumPrivacySection.relationships;
    final form = await client.load(section);
    await client.save(section, form, {
      ...form.values,
      'allowasfriend': '0',
    }, () {});
    expect(allowFriend, '0');
  });

  test('tasks below full progress cannot submit a claim', () async {
    final client = ForumTasksClient(
      _web((request) {
        final p = request.uri.queryParameters;
        if (p['module'] == 'profile') {
          return {
            'Variables': {'member_uid': '7', 'formhash': 'token'},
          };
        }
        expect(p['do'], 'view');
        return '''
<div id="ct"><div class="mn"><table><tr><td><h1 class="xs2">Upload avatar</h1>
<span id="csc_12">90</span>
<a class="taskbtn" href="home.php?mod=task&do=draw&id=12&formhash=token">Draw</a>
</td></tr></table></div></div>
''';
      }),
      7,
    );
    expect((await client.load(12)).draw, isNull);
    await expectLater(
      client.submit(12, ForumTaskAction.draw, () => fail('Sent a claim')),
      throwsA(
        isA<ForumApiException>().having(
          (e) => e.code,
          'code',
          'forum_form_changed',
        ),
      ),
    );
  });

  test('credit quotes follow X3.5 rounding and minimum remaining balance', () {
    final exchange = ForumCreditForm(
      Uri.parse('https://forum.test/home.php'),
      'token',
      const [],
      detail: '',
      operation: ForumCreditOperation.exchange,
      tax: .2,
      minimum: 5,
      transferCredit: null,
      currencies: const {
        1: (id: 1, title: 'Tokens', balance: 50, ratio: 1.0),
        2: (id: 2, title: 'Points', balance: 20, ratio: 2.0),
      },
    );
    final forward = exchange.quote({
      'fromcredits': '1',
      'tocredits': '2',
      'exchangeamount': '5',
    });
    expect((forward.debit, forward.received, forward.fee), (12, 5, 2));
    final reverse = exchange.quote({
      'fromcredits': '2',
      'tocredits': '1',
      'exchangeamount': '7',
    });
    expect((reverse.debit, reverse.received, reverse.fee), (5, 7, 1));
    expect(
      () => exchange.quote({
        'fromcredits': '2',
        'tocredits': '1',
        'exchangeamount': '27',
      }),
      throwsA(
        isA<ForumApiException>().having(
          (e) => e.code,
          'code',
          'credits_transfer_balance_insufficient',
        ),
      ),
    );
  });

  test(
    'restoring a recycle search result refreshes the forum search cache',
    () async {
      var restored = false;
      var searchPosts = 0;
      final client = ForumRecycleBinClient(
        _web((request) {
          final p = request.uri.queryParameters;
          if (p['module'] == 'profile') {
            return {
              'Variables': {'member_uid': '7', 'formhash': 'token'},
            };
          }
          if (request.method == 'POST') {
            final body = request.data as Map;
            if (body['op'] == 'restore') {
              expect(body['oldop'], 'list');
              expect(body['moderate[]'], ['12']);
              restored = true;
            } else {
              expect(body['keywords'], 'last result');
              searchPosts++;
            }
          }
          final stale =
              restored && p['op'] == 'search' && request.method == 'GET';
          return '''
<div id="ct"><form method="post" action="forum.php?mod=modcp&action=recyclebin&op=search">
<input name="formhash" value="token"><input name="keywords" value="last result">
<select name="fid"><option value="3">Forum</option></select>
<button name="searchsubmit">Find</button></form>
${!restored || stale ? '''
<form id="moderate" method="post" action="forum.php?mod=modcp&action=recyclebin&fid=3">
<input name="formhash" value="token"><table><tr><td>
<input name="moderate[]" value="12">
<a href="forum.php?mod=viewthread&tid=12&modthreadkey=key">Last result</a>
</td></tr></table><button onclick="modthreads('restore')">Restore</button>
</form>
''' : ''}
</div>''';
        }),
        7,
        3,
        false,
      );
      final result = await client.load(keyword: 'last result', search: true);
      await client.restore(12, result.source, 0, () {});
      expect(restored, isTrue);
      expect(searchPosts, 2);
    },
  );
}
