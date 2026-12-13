import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../client/ForumInteractionClient.dart';
import '../client/discuz_web_client.dart';
import '../entity/Discuz.dart';
import '../entity/User.dart';
import '../provider/DiscuzAndUserNotifier.dart';
import '../utility/NetworkUtils.dart';
import '../utility/PlatformAdaptiveWidgets.dart';
import 'InternalWebviewBrowserPage.dart';

class ForumPageSession {
  ForumPageSession(BuildContext context, this.forum)
    : _selection = context.read<DiscuzAndUserNotifier>(),
      _context = context {
    _identity = _selection.sessionIdentity;
    user = _selection.userFor(forum);
  }

  final BuildContext _context;
  final DiscuzAndUserNotifier _selection;
  final Discuz forum;
  late final Object _identity;
  late final User? user;

  bool get current =>
      _context.mounted && identical(_identity, _selection.sessionIdentity);

  void requireCurrent() {
    if (!current) throw const ForumApiException('account_changed', '');
    if (user == null) throw const ForumApiException('not_loggedin', '');
  }

  Future<T> request<T>(
    Future<T> Function(DiscuzWebClient web, int uid) run,
  ) async {
    requireCurrent();
    final dio = await NetworkUtils.getDioWithPersistCookieJar(user!);
    try {
      requireCurrent();
      return await run(
        DiscuzWebClient(ForumInteractionClient(dio, forum.baseURL)),
        user!.uid,
      );
    } finally {
      dio.close();
    }
  }

  Future<void> openWeb(Uri uri) async {
    final member = user;
    if (!current || member == null) return;
    await pushDetailPage<void>(
      _context,
      platformPageRoute(
        context: _context,
        builder: (_) =>
            InternalWebviewBrowserPage(forum, member, uri.toString()),
      ),
    );
  }
}

Future<void> openForumAccountPage(
  BuildContext context,
  Discuz discuz,
  User user,
  Map<String, String> query, {
  String file = 'home.php',
}) => Navigator.of(context).push<void>(
  platformPageRoute(
    context: context,
    builder: (_) => InternalWebviewBrowserPage(
      discuz,
      user,
      Uri.parse(discuz.getBaseURLWithAfterfix())
          .resolve(file)
          .replace(queryParameters: {...query, 'mobile': 'no'})
          .toString(),
    ),
  ),
);
