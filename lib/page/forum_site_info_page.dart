import 'package:material_ui/material_ui.dart';
import 'package:html/parser.dart' show parseFragment;
import 'package:provider/provider.dart';

import '../client/ForumInteractionClient.dart';
import '../client/forum_site_info.dart';
import '../entity/Discuz.dart';
import '../entity/DiscuzError.dart';
import '../generated/l10n.dart';
import '../provider/DiscuzAndUserNotifier.dart';
import '../utility/NetworkUtils.dart';
import '../utility/PlatformAdaptiveWidgets.dart';
import '../utility/forum_error.dart';
import '../widget/ErrorCard.dart';

class ForumSiteInfoPage extends StatefulWidget {
  const ForumSiteInfoPage(this.forum, {this.createClient, super.key});
  final Discuz forum;
  final Future<ForumInteractionClient> Function()? createClient;

  @override
  State<ForumSiteInfoPage> createState() => _ForumSiteInfoPageState();
}

class _ForumSiteInfoPageState extends State<ForumSiteInfoPage> {
  late final account = context.read<DiscuzAndUserNotifier>();
  late final Object session;
  ForumSiteInfo? info;
  DiscuzError? failure;
  bool? cookie;
  bool busy = false;
  bool retryCookieCheck = false;
  bool get current => mounted && identical(account.sessionIdentity, session);

  @override
  void initState() {
    super.initState();
    session = account.sessionIdentity;
    load();
  }

  Future<void> load({bool checkCookie = false}) async {
    if (busy || !current) return;
    setState(() {
      busy = true;
      cookie = null;
      failure = null;
      retryCookieCheck = checkCookie;
    });
    final forum = widget.forum;
    try {
      final client =
          await widget.createClient?.call() ??
          ForumInteractionClient(
            await NetworkUtils.getDioWithPersistCookieJar(
              account.userFor(forum),
              guestForum: forum.baseURL,
            ),
            forum.baseURL,
          );
      try {
        if (!current) return;
        if (checkCookie) {
          cookie = await client.testForumCookie();
        } else {
          final result = await client.siteInfo();
          if (!current) return;
          info = result;
          if (forum.apiVersion != result.api &&
              result.api >= 4 &&
              identical(account.discuz, forum)) {
            final previous = forum.apiVersion;
            forum.apiVersion = result.api;
            try {
              if (forum.isInBox) await forum.save();
            } catch (_) {
              forum.apiVersion = previous;
              rethrow;
            }
            if (current) account.setDiscuz(forum);
          }
        }
      } finally {
        if (widget.createClient == null) client.dio.close();
      }
    } catch (error) {
      if (mounted && current) {
        failure = forumRequestError(S.of(context), error);
      }
    } finally {
      if (current) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    context.watch<DiscuzAndUserNotifier>();
    final s = S.of(context);
    final data = info;
    return PlatformScaffold(
      iosContentPadding: true,
      appBar: PlatformAppBar(title: Text(s.forumSiteInfo)),
      body: !current
          ? Center(child: Text(s.forumAccountChanged))
          : ListView(
              padding: const EdgeInsets.symmetric(vertical: 12),
              children: [
                if (data != null) ...[
                  PlatformListTile(
                    title: Text(parseFragment(data.name).text ?? data.name),
                    subtitle: Text(widget.forum.baseURL),
                  ),
                  for (final entry in <String, Object>{
                    s.forumSiteSoftware: data.software,
                    if (data.api > 0) 'API': data.api,
                    if (data.plugin.isNotEmpty)
                      s.forumSiteMobileVersion: data.plugin,
                    if (data.charset.isNotEmpty)
                      s.forumSiteCharset: data.charset,
                    if (data.members != null) s.forumSiteMembers: data.members!,
                    if (data.forums != null) s.forumSiteBoards: data.forums!,
                    if (data.topics != null) s.forumSiteTopics: data.topics!,
                    if (data.posts != null) s.forumSitePosts: data.posts!,
                  }.entries)
                    PlatformListTile(
                      title: Text(entry.key),
                      subtitle: Text('${entry.value}'),
                    ),
                  if (data.api == 4)
                    PlatformListTile(
                      title: Text(s.forumSiteCookieCheck),
                      subtitle: cookie == null
                          ? null
                          : Text(
                              cookie!
                                  ? s.forumSiteCookieOk
                                  : s.forumSiteCookieMissing,
                            ),
                      onTap: busy ? null : () => load(checkCookie: true),
                    ),
                ],
                if (failure case final error?)
                  ErrorCard(
                    error,
                    () => load(checkCookie: retryCookieCheck),
                    largeSize: false,
                  ),
                if (busy)
                  const Center(child: PlatformCircularProgressIndicator()),
              ],
            ),
    );
  }
}
