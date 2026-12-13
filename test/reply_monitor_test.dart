import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:discuz_flutter/JsonResult/PushTokenListResult.dart';
import 'package:discuz_flutter/client/ForumInteractionClient.dart';
import 'package:discuz_flutter/utility/reply_alert.dart';
import 'package:discuz_flutter/utility/reply_monitor.dart';
import 'package:flutter_test/flutter_test.dart';

const owner = ReplyAlert('https://forum.example/bbs', 7);
Map<String, dynamic> variables(
  int unread,
  int total, {
  String poster = 'Bob',
  int status = 32,
}) => {
  'member_uid': '7',
  'member_username': 'Alice',
  'formhash': 'fresh',
  'notice': {'newmypost': '$unread'},
  'data': [
    {
      'tid': '44',
      'authorid': '7',
      'lastposter': poster,
      'status': '$status',
      'replies': '$total',
    },
  ],
};
ReplySnapshot snapshot(
  int unread,
  int total, {
  String poster = 'Bob',
  int status = 32,
}) => ReplySnapshot.fromVariables(
  variables(unread, total, poster: poster, status: status),
  7,
)!;

void main() {
  test(
    'dhpush handles keyed lists and string limits without guessing consent',
    () {
      final result = PushTokenListResult.fromJson({
        'maxToken': '3',
        'formhash': 'hash',
        'list': {
          '8': {'uid': '7', 'token': 'example', 'updateAt': '100'},
        },
      });
      expect(result.maxToken, 3);
      expect(result.list.single.uid, 7);
      expect(result.list.single.allowPush, isFalse);
      expect(PostTokenResult.fromJson({'result': 'success'}).result, 'success');
      expect(
        () => PushTokenListResult.fromJson({'formhash': 'x'}),
        throwsFormatException,
      );
    },
  );
  test(
    'plain replies keep notifying when X3.5 merges them into one unread row',
    () {
      final original = snapshot(0, 0);
      final one = snapshot(1, 1);
      final two = snapshot(1, 2);
      expect(one.changeSince(owner, {}), isNull);
      expect(one.changeSince(owner, original.record)?.tid, 44);
      expect(two.changeSince(owner, one.record)?.tid, 44);
      expect(two.changeSince(owner, two.record), isNull);
      expect(snapshot(0, 3).changeSince(owner, two.record), isNull);
      expect(
        snapshot(1, 3, poster: 'Alice').changeSince(owner, two.record),
        isNull,
      );
      expect(snapshot(1, 3, status: 0).changeSince(owner, two.record), isNull);
    },
  );
  test('quotes and other activity without a unique topic open the inbox', () {
    final result = snapshot(2, 1).changeSince(owner, snapshot(1, 1).record);
    expect(result?.tid, 0);
    expect(ReplyAlert.parse(result!.payload)?.account, owner.account);
    expect(ReplySnapshot.fromVariables(variables(1, 1), 8), isNull);
    expect(ReplySnapshot.fromVariables({'member_uid': 7}, 7), isNull);
  });
  test(
    'native taps decode nested payloads and keep forum, recipient and floor',
    () {
      final route = {
        'site_url': 'https://forum.example/bbs/',
        'type': 'thread_reply',
        'uid': '7',
        'pid': 95,
        'tid': '44',
        'sender_id': 8,
      };
      final alert = ReplyAlert.parse({'payload': jsonEncode(route)})!;
      expect(alert.account, owner.account);
      expect(alert.tid, 44);
      expect(alert.pid, 95);
      expect(ReplyAlert.parse(alert.payload)?.id, alert.id);
      expect(ReplyAlert.parse({...route, 'uid': 9})?.id, isNot(alert.id));
      expect(
        ReplyAlert.parse({...route, 'site_url': 'https://forum.example/x'})?.id,
        isNot(alert.id),
      );
      expect(ReplyAlert.parse({...route, 'sender_id': '7'}), isNull);
      expect(ReplyAlert.parse({...route, 'tid': 0}), isNull);
      expect(ReplyAlert.parse({...route, 'site_url': 'file:///tmp'}), isNull);
      expect(ReplyAlert.parse({'payload': 'malformed'}), isNull);
    },
  );
  for (final guide in [true, false]) {
    test(
      'background reads never request mynotelist, Guide enabled = $guide',
      () async {
        final calls = <Uri>[];
        final dio = Dio();
        addTearDown(dio.close);
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              calls.add(request.uri);
              final module = request.uri.queryParameters['module'];
              final profile = variables(1, 2)..remove('data');
              final data = switch (module) {
                'mythread' =>
                  guide
                      ? {'Variables': variables(1, 2)}
                      : {'error': 'module_not_exists'},
                'profile' => {'Variables': profile},
                _ =>
                  '''<form id="delform"><input name="formhash" value="fresh"><table><tr>
       <th><a href="forum.php?mod=viewthread&amp;tid=44">Topic</a></th>
       <td class="num"><a href="forum.php?mod=viewthread&amp;tid=44">2</a></td>
       <td class="by"><cite>Bob</cite></td></tr></table></form>''',
              };
              handler.resolve(
                Response(
                  requestOptions: request,
                  statusCode: 200,
                  data: data is String ? data : jsonEncode(data),
                ),
              );
            },
          ),
        );
        final result = await ReplyMonitor.read(
          ForumInteractionClient(dio, owner.site),
          7,
        );
        expect(result?.changeSince(owner, snapshot(1, 1).record)?.tid, 44);
        expect(
          calls.map((uri) => uri.queryParameters['module']),
          guide ? ['mythread'] : ['mythread', 'profile', null],
        );
        expect(result?.usedWeb, !guide);
        if (!guide) {
          calls.clear();
          final cached = await ReplyMonitor.read(
            ForumInteractionClient(dio, owner.site),
            7,
            skipGuide: true,
          );
          expect(cached?.usedWeb, isTrue);
          expect(calls.map((uri) => uri.queryParameters['module']), [
            'profile',
            null,
          ]);
        }
        expect(
          calls.every(
            (uri) =>
                uri.path.startsWith('/bbs/') &&
                !uri.toString().contains('notice'),
          ),
          isTrue,
        );
      },
    );
  }
}
