import '../utility/discuz_json.dart';
import 'ForumInteractionClient.dart';
import 'discuz_web_client.dart';

typedef GroupPmRoster = ({
  Map<int, String> members,
  Set<int> removable,
  bool canAdd,
});

Future<ForumReply> startGroupPrivateMessage(
  DiscuzWebClient web,
  int uid, {
  required Iterable<String> recipients,
  required String subject,
  required String message,
  required void Function() requireCurrent,
}) async {
  final names = {
    for (final name in recipients.map((name) => name.trim()))
      name.toLowerCase(): name,
  };
  if (names.length < 2 ||
      names.containsKey('') ||
      subject.trim().isEmpty ||
      message.trim().isEmpty) {
    throw const ForumApiException('forum_form_changed', '');
  }
  final hash = await web.accountHash(uid);
  requireCurrent();
  return web.api.request(
    'sendpm',
    {'pmsubmit': 'yes', 'daterange': 0},
    body: {
      'formhash': hash,
      'type': '1',
      'users[]': names.values.toList(),
      'subject': subject.trim(),
      'message': message.trim(),
    },
  );
}

class GroupPrivateMessages {
  GroupPrivateMessages(ForumInteractionClient api, this.groupId, this.uid)
    : web = DiscuzWebClient(api);

  final DiscuzWebClient web;
  final int groupId, uid;

  Map<String, String> get memberQuery => {
    'mod': 'space',
    'do': 'pm',
    'subop': 'view',
    'plid': '$groupId',
    'type': '1',
    'chatpmmember': '1',
  };

  Future<GroupPmRoster> roster() async {
    final page = await web.read(web.page('home.php', memberQuery));
    final members = <int, String>{};
    final removable = <int>{};
    int? founder;
    bool isAction(String? href, String op, {int? member}) {
      final query = web.siteLink(page.uri, href, 'home.php')?.queryParameters;
      return query?['mod'] == 'spacecp' &&
          query?['ac'] == 'pm' &&
          query?['op'] == op &&
          discuzInt(query?['plid']) == groupId &&
          (member == null || discuzInt(query?['memberuid']) == member);
    }

    for (final row in page.document.querySelectorAll('ul.buddy.cl > li')) {
      final link = row.querySelector('h4 a[href]');
      final profile = web
          .siteLink(page.uri, link?.attributes['href'], 'home.php')
          ?.queryParameters;
      final id = discuzInt(profile?['uid']);
      final username = link?.text.trim() ?? '';
      if (profile?['mod'] != 'space' || id <= 0 || username.isEmpty) continue;
      members[id] = username;
      if (row.querySelector('em.gm') != null) founder = id;
      if (row
          .querySelectorAll('a[href]')
          .any(
            (anchor) =>
                isAction(anchor.attributes['href'], 'kickmember', member: id),
          )) {
        removable.add(id);
      }
    }
    if (!members.containsKey(uid)) {
      web.rejected(page.document, 'group_private_message_unavailable');
    }
    return (
      members: members,
      removable: founder == uid ? removable : <int>{},
      canAdd:
          founder == uid &&
          page.document
              .querySelectorAll('a#a_appendmember')
              .any(
                (anchor) => isAction(anchor.attributes['href'], 'appendmember'),
              ),
    );
  }

  Future<GroupPmRoster> changeMembers({
    int? removeId,
    String? addName,
    required bool Function() isCurrent,
  }) async {
    final current = await roster();
    final remove = removeId != null;
    final name = addName?.trim() ?? '';
    if (!isCurrent() ||
        (remove
            ? !current.removable.contains(removeId)
            : !current.canAdd || name.isEmpty || name.contains(','))) {
      throw const ForumApiException('no_privilege', '');
    }
    bool containsName(GroupPmRoster group) => group.members.values.any(
      (username) => username.toLowerCase() == name.toLowerCase(),
    );
    if (!remove && containsName(current)) return current;
    final hash = await web.accountHash(uid);
    if (!isCurrent()) throw const ForumApiException('account_changed', '');
    final response = await web.read(
      web.page('home.php', {
        'mod': 'spacecp',
        'ac': 'pm',
        'op': remove ? 'kickmember' : 'appendmember',
        'plid': '$groupId',
        if (remove) 'memberuid': '$removeId',
      }),
      body: {
        'formhash': hash,
        if (remove)
          'pmkickmembersubmit': 'yes'
        else ...{
          'pmappendmembersubmit': 'yes',
          'memberusername': name,
        },
      },
    );
    if (!isCurrent()) throw const ForumApiException('account_changed', '');
    final updated = await roster();
    if (remove
        ? updated.members.containsKey(removeId)
        : !containsName(updated)) {
      web.rejected(response.document, 'group_private_message_unavailable');
    }
    return updated;
  }
}
