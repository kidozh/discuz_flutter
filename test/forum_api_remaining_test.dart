import 'package:dio/dio.dart';
import 'package:discuz_flutter/JsonResult/PrivateMessagePortalResult.dart';
import 'package:discuz_flutter/client/ForumInteractionClient.dart';
import 'package:discuz_flutter/client/MobileApiClient.dart';
import 'package:discuz_flutter/client/group_private_messages.dart';
import 'package:discuz_flutter/page/ModerateThreadPage.dart';
import 'package:flutter_test/flutter_test.dart';

const _site = 'https://forum.example.test/discuz/';

void main() {
  test('moderation uses operation-specific levels and expiration fields', () {
    final date = DateTime(2026, 12, 24);
    expect(moderationFields('stick', 'Reason', level: 2, expires: date), {
      'operations[]': 'stick',
      'modsubmit': 'yes',
      'reason': 'Reason',
      'sticklevel': '2',
      'expirationstick': '2026-12-24',
    });
    expect(
      moderationFields('digest', 'Reason', level: 3, expires: date),
      allOf(
        containsPair('digestlevel', '3'),
        containsPair('expirationdigest', '2026-12-24'),
      ),
    );
    expect(moderationFields('unrecommend', 'Reason', expires: date), {
      'operations[]': 'recommend',
      'modsubmit': 'yes',
      'reason': 'Reason',
      'isrecommend': '0',
    });
    expect(
      moderationFields('bump', 'Reason', expires: date),
      allOf(
        containsPair('operations[]', 'bump'),
        containsPair('expirationbump', '2026-12-24'),
      ),
    );
    expect(moderationFields('down', 'Reason')['operations[]'], 'down');
    expect(
      () => moderationFields('stick', 'Reason', level: 4),
      throwsFormatException,
    );
  });

  test(
    'group rows decode and the read and send requests use group IDs',
    () async {
      final result = PrivateMessagePortalResult.fromJson({
        'Variables': {
          'list': {
            '0': {'plid': '25', 'subject': 'Team', 'isnew': '1', 'touid': '0'},
            '1': {
              'plid': '26',
              'subject': '',
              'touid': '25',
              'tousername': 'Peer',
            },
          },
        },
      });
      expect(result.variables.pmList.first.isGroupConversation, isTrue);
      expect(result.variables.pmList.last.isGroupConversation, isFalse);
      final requests = <RequestOptions>[];
      final dio = Dio();
      addTearDown(dio.close);
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            requests.add(request);
            handler.resolve(
              Response(
                requestOptions: request,
                data: {
                  'Variables': {
                    'member_uid': '7',
                    'list': [
                      {
                        'plid': '25',
                        'pmid': '81',
                        'message': 'hello',
                        'msgfromid': '8',
                      },
                    ],
                  },
                },
              ),
            );
          },
        ),
      );
      final client = MobileApiClient(dio, baseUrl: _site);
      final detail = await client.privateMessageDetailResult(
        null,
        2,
        groupId: 25,
        type: 1,
      );
      expect(detail.variables.pmList.single.plid, 25);
      expect(requests.first.uri.queryParameters, containsPair('plid', '25'));
      expect(requests.first.uri.queryParameters, containsPair('type', '1'));
      expect(requests.first.uri.queryParameters, isNot(contains('touid')));
      await client.sendPrivateMessageResult(
        'hash',
        'hello',
        null,
        replyMessageId: 81,
        groupId: 25,
      );
      expect(requests.last.data, {
        'formhash': 'hash',
        'message': 'hello',
        'pmid': 81,
        'plid': 25,
      });
    },
  );

  test(
    'group member changes require fresh controls and verify the roster',
    () async {
      final requests = <RequestOptions>[];
      var removed = false;
      final dio = Dio();
      addTearDown(dio.close);
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            requests.add(request);
            if (request.uri.queryParameters['module'] == 'profile') {
              handler.resolve(
                Response(
                  requestOptions: request,
                  data: '{"Variables":{"formhash":"hash","member_uid":"7"}}',
                ),
              );
              return;
            }
            if (request.method == 'POST') {
              removed = true;
              handler.resolve(
                Response(
                  requestOptions: request,
                  statusCode: 200,
                  data: '<p>Updated</p>',
                ),
              );
              return;
            }
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 200,
                data:
                    '''
          <a id="a_appendmember" href="home.php?mod=spacecp&amp;ac=pm&amp;op=appendmember&amp;plid=25">Add</a>
          <ul class="buddy cl">
            <li><em class="gm"></em><h4><a href="home.php?mod=space&amp;uid=7">Owner</a></h4></li>
            ${removed ? '' : '''
            <li><h4><a href="home.php?mod=space&amp;uid=8">Peer</a></h4>
            <a href="home.php?mod=spacecp&amp;ac=pm&amp;op=kickmember&amp;plid=25&amp;memberuid=8">Remove</a></li>
            '''}
          </ul>
        ''',
              ),
            );
          },
        ),
      );
      final client = GroupPrivateMessages(
        ForumInteractionClient(dio, _site),
        25,
        7,
      );
      await expectLater(
        client.changeMembers(removeId: 7, isCurrent: () => true),
        throwsA(isA<ForumApiException>()),
      );
      await expectLater(
        client.changeMembers(removeId: 8, isCurrent: () => false),
        throwsA(isA<ForumApiException>()),
      );
      expect(requests.any((request) => request.method == 'POST'), isFalse);
      final updated = await client.changeMembers(
        removeId: 8,
        isCurrent: () => true,
      );
      expect(updated.members, {7: 'Owner'});
      final submit = requests.singleWhere(
        (request) => request.method == 'POST',
      );
      expect(submit.uri.queryParameters, containsPair('memberuid', '8'));
      expect(submit.data, {'formhash': 'hash', 'pmkickmembersubmit': 'yes'});
    },
  );
}
