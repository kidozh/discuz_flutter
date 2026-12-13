import 'package:discuz_flutter/JsonResult/DiscuzIndexResult.dart';
import 'package:discuz_flutter/JsonResult/DisplayForumResult.dart';
import 'package:discuz_flutter/entity/Discuz.dart';
import 'package:discuz_flutter/page/DisplayForumSliverPage.dart';
import 'package:discuz_flutter/utility/forum_account_permissions.dart';
import 'package:discuz_flutter/utility/forum_board_redirect.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final forum = Discuz(
    'https://example.test/bbs/',
    'X3.5',
    'utf-8',
    4,
    '1.0',
    'register',
    false,
    '0',
    '0',
    'QA',
    '1',
    '',
    '2',
  );

  test(
    'server redirect survives the directory cache and sparse detail data',
    () {
      const redirect = 'https://outside.test/landing';
      final entry = Forum.fromJson({
        'fid': '9',
        'name': 'Alias',
        'redirect': redirect,
      });
      expect(Forum.fromJson(entry.toJson()).redirectURL, redirect);
      final detail = DisplayForumResult.fromJson({
        'Variables': {
          'member_uid': '6',
          'forum': {'fid': '9', 'redirect': redirect},
        },
      }).discuzIndexVariables;
      expect(detail.member_uid, 6);
      expect(detail.forum.redirectURL, redirect);
      expect(detail.forumThreadList, isEmpty);
    },
  );

  test(
    'redirect resolves relative and external destinations conservatively',
    () {
      expect(
        forumBoardRedirect(
          forum,
          'forum.php?mod=forumdisplay&amp;fid=4',
        )?.boardId,
        4,
      );
      expect(
        forumBoardRedirect(
          forum,
          'https://example.test/bbs/forum.php?mod=forumdisplay&fid=4',
        )?.boardId,
        4,
      );
      expect(
        forumBoardRedirect(
          forum,
          'https://example.test/other/forum.php?mod=forumdisplay&fid=4',
        )?.boardId,
        isNull,
      );
      final external = forumBoardRedirect(forum, '//external.test/welcome');
      expect(external?.uri.toString(), 'https://external.test/welcome');
      expect(external?.boardId, isNull);
      expect(forumBoardRedirect(forum, 'javascript:void(0)'), isNull);
      expect(
        forumBoardRedirect(forum, 'https://user:pass@example.test/'),
        isNull,
      );
    },
  );

  test(
    'forum sort and recommendation filter use independent server parameters',
    () {
      final query = DisplayForumQuery()..setOrderBy('replies', true);
      expect(query.generateForumQueriesMap(), {'orderby': 'replies'});
      query
        ..setOrderBy('recommends', true)
        ..setFilter('recommend', true);
      expect(query.generateForumQueriesMap(), {
        'orderby': 'recommends',
        'filter': 'recommend',
        'recommend': '1',
      });
      query.setSortId(4);
      expect(query.generateForumQueriesMap(), containsPair('recommend', '1'));
      expect(query.generateForumQueriesMap(), containsPair('filter', 'sortid'));
      query.setFilter('recommend', false);
      expect(query.generateForumQueriesMap().containsKey('recommend'), isFalse);
    },
  );

  test('board default differs from explicit latest reply order', () {
    final query = DisplayForumQuery();
    expect(query.generateForumQueriesMap(), isEmpty);
    query
      ..setOrderBy('lastpost', true)
      ..setSpecialType('trade', true);
    expect(query.generateForumQueriesMap(), {
      'orderby': 'lastpost',
      'filter': 'specialtype',
      'specialtype': 'trade',
    });
    query.setOrderBy('', true);
    expect(query.generateForumQueriesMap(), isNot(contains('orderby')));
  });

  test(
    'group permissions distinguish denial, a nonzero quota, and missing data',
    () {
      final result = forumAccountPermissionsFromJson({
        'allowat': '5',
        'allowsendpm': 0,
        'allowbuildgroup': 'invalid',
      });
      expect(result.mention, isTrue);
      expect(result.sendPrivateMessage, isFalse);
      expect(result.createGroup, isNull);
      expect(forumAccountPermissionsFromJson(null).mention, isNull);
    },
  );
}
