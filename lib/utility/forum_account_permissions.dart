import '../client/ForumInteractionClient.dart';
import '../entity/Discuz.dart';
import '../provider/DiscuzAndUserNotifier.dart';
import 'NetworkUtils.dart';
import 'discuz_json.dart';

typedef ForumAccountPermissions = ({
  bool? mention,
  bool? sendPrivateMessage,
  bool? createGroup,
});

ForumAccountPermissions forumAccountPermissionsFromJson(Object? value) {
  final group = discuzMap(value);
  bool? allowance(String name) {
    final value = group[name];
    final flag = discuzPermission(value);
    final count = int.tryParse(discuzString(value));
    return flag ?? (count != null && count > 0 ? true : null);
  }

  return (
    mention: allowance('allowat'),
    sendPrivateMessage: allowance('allowsendpm'),
    createGroup: allowance('allowbuildgroup'),
  );
}

final _recent =
    Expando<({DateTime expires, Future<ForumAccountPermissions?> load})>();

Future<ForumAccountPermissions?> loadForumAccountPermissions(
  DiscuzAndUserNotifier account,
  Discuz forum,
) {
  final user = account.userFor(forum);
  if (user == null) return Future.value(null);
  final session = account.sessionIdentity;
  final now = DateTime.now();
  final cached = _recent[session];
  if (cached != null && cached.expires.isAfter(now)) return cached.load;

  Future<ForumAccountPermissions?> load() async {
    try {
      final dio = await NetworkUtils.getDioWithPersistCookieJar(user);
      try {
        final result = await ForumInteractionClient(
          dio,
          forum.baseURL,
        ).request('forumindex', const {});
        if (identical(session, account.sessionIdentity) &&
            discuzInt(result.variables['member_uid']) == user.uid) {
          result.requireData('group');
          return forumAccountPermissionsFromJson(result.variables['group']);
        }
      } finally {
        dio.close();
      }
    } catch (_) {
      // The server still checks the action when group hints are unavailable.
    }
    return null;
  }

  final pending = load();
  _recent[session] = (
    expires: now.add(const Duration(minutes: 2)),
    load: pending,
  );
  return pending;
}
