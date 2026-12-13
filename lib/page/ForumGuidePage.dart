import '../client/forum_community.dart';
import '../page/forum_community_page.dart';

import 'package:easy_refresh/easy_refresh.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../client/ForumInteractionClient.dart';
import '../client/forum_guide.dart';
import '../entity/Discuz.dart';
import '../entity/DiscuzError.dart';
import '../generated/l10n.dart';
import '../provider/DiscuzAndUserNotifier.dart';
import '../utility/EasyRefreshUtils.dart';
import '../utility/NetworkUtils.dart';
import '../utility/PlatformAdaptiveWidgets.dart';
import '../utility/forum_error.dart';
import '../widget/ErrorCard.dart';
import 'ForumListsPage.dart';
import 'forum_site_info_page.dart';
import 'InternalWebviewBrowserPage.dart';

class ForumGuidePage extends StatefulWidget {
  const ForumGuidePage(this.discuz, {this.createClient, super.key});
  final Discuz discuz;
  final Future<ForumInteractionClient> Function()? createClient;
  @override
  State<ForumGuidePage> createState() => _ForumGuidePageState();
}

class _ForumGuidePageState extends State<ForumGuidePage> {
  Set<String>? supported;
  DiscuzError? error;
  Object? _session;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<IndicatorResult> load() async {
    final account = context.read<DiscuzAndUserNotifier>();
    final session = account.sessionIdentity;
    final ticket = ++_generation;
    final sameSession = identical(_session, session);
    _session = session;
    bool isCurrent() =>
        mounted &&
        ticket == _generation &&
        identical(session, account.sessionIdentity);
    setState(() {
      error = null;
      if (!sameSession) supported = null;
    });
    try {
      final client = widget.createClient != null
          ? await widget.createClient!()
          : ForumInteractionClient(
              await NetworkUtils.getDioWithPersistCookieJar(
                account.userFor(widget.discuz),
                guestForum: widget.discuz.baseURL,
              ),
              widget.discuz.baseURL,
            );
      try {
        final tabs = await client.guideSections(
          allowMissing: widget.discuz.apiVersion >= 5,
        );
        if (!isCurrent()) return IndicatorResult.fail;
        setState(() => supported = tabs);
        return IndicatorResult.success;
      } finally {
        if (widget.createClient == null) client.dio.close();
      }
    } catch (failure) {
      if (isCurrent()) {
        setState(() => error = forumRequestError(S.of(context), failure));
      }
      return IndicatorResult.fail;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = S.of(context);
    final available = supported;
    final account = context.watch<DiscuzAndUserNotifier>();
    final sections = ForumGuideSection.values.where(
      (section) => available?.contains(section.identifier) == true,
    );
    final native = [
      if (widget.discuz.apiVersion >= 5 &&
          (available != null || error != null)) ...[
        NativeGuide.hot,
        NativeGuide.unanswered,
        if (!sections.contains(ForumGuideSection.newest)) NativeGuide.newest,
        if (!sections.contains(ForumGuideSection.digest)) NativeGuide.digest,
        if (!sections.contains(ForumGuideSection.replies)) NativeGuide.replies,
      ],
      if ((int.tryParse(widget.discuz.defaultFid) ?? 0) > 0)
        NativeGuide.microCommunity,
    ];
    final currentSession = identical(_session, account.sessionIdentity);
    return PlatformScaffold(
      iosContentPadding: true,
      appBar: PlatformAppBar(title: Text(strings.forumGuide)),
      body: EasyRefresh(
        header: EasyRefreshUtils.i18nClassicHeader(context),
        onRefresh: load,
        child: ListView(
          children: [
            if (!currentSession)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Center(child: Text(strings.forumAccountChanged)),
              )
            else ...[
              if (error case final failure?)
                ErrorCard(failure, load, largeSize: false)
              else if (available == null)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: PlatformCircularProgressIndicator()),
                )
              else if (sections.isEmpty && native.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Center(child: Text(strings.forumApiUnavailable)),
                ),
              if (error != null ||
                  (available != null && sections.isEmpty && native.isEmpty))
                Center(
                  child: PlatformTextButton(
                    child: Text(strings.navigateToWebPage),
                    onPressed: () => Navigator.push(
                      context,
                      platformPageRoute(
                        context: context,
                        builder: (_) => InternalWebviewBrowserPage(
                          widget.discuz,
                          account.userFor(widget.discuz),
                          '${widget.discuz.getBaseURLWithAfterfix()}forum.php?mod=guide',
                        ),
                      ),
                    ),
                  ),
                ),
              PlatformListTile(
                title: Text(strings.forumSiteInfo),
                trailing: Icon(
                  PlatformIcons(context)
                      .pick(Icons.info_outline, CupertinoIcons.info),
                ),
                onTap: () => Navigator.push(
                  context,
                  platformPageRoute(
                    context: context,
                    builder: (_) => ForumSiteInfoPage(
                      widget.discuz,
                      createClient: widget.createClient,
                    ),
                  ),
                ),
              ),
              if (widget.createClient == null) ...[
                ForumCommunityEntry(widget.discuz, CommunitySection.rankings),
                ForumCommunityEntry(widget.discuz, CommunitySection.portal),
              ],
              for (final (label, extension, view) in [
                for (final guide in sections)
                  (guide.title(strings), guide, null),
                for (final guide in native) (guide.title(strings), null, guide),
              ])
                PlatformListTile(
                  title: Text(label),
                  trailing: Icon(
                    PlatformIcons(
                      context,
                    ).pick(Icons.chevron_right, CupertinoIcons.chevron_forward),
                  ),
                  onTap: () => Navigator.push(
                    context,
                    platformPageRoute(
                      context: context,
                      builder: (_) => ForumListsPage(
                        discuz: widget.discuz,
                        user: account.userFor(widget.discuz),
                        guide: extension,
                        nativeGuide: view,
                        createClient: widget.createClient,
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
