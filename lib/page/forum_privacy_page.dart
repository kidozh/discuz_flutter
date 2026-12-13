import 'package:easy_refresh/easy_refresh.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../client/forum_privacy.dart';
import '../entity/Discuz.dart';
import '../entity/DiscuzError.dart';
import '../generated/l10n.dart';
import '../provider/DiscuzAndUserNotifier.dart';
import '../utility/EasyRefreshUtils.dart';
import '../utility/PlatformAdaptiveWidgets.dart';
import '../utility/forum_error.dart';
import '../widget/ErrorCard.dart';
import '../widget/UserAvatar.dart';
import 'UserProfilePage.dart';
import 'forum_account_actions.dart';
import 'forum_native_form_page.dart';

Future<void> openForumPrivacy(BuildContext context, Discuz forum) async {
  await pushDetailPage<void>(
    context,
    platformPageRoute(
      context: context,
      builder: (_) => _ForumPrivacyPage(forum),
    ),
  );
}

Future<bool?> openForumPrivateMessageSettings(
  BuildContext context,
  Discuz forum,
) => _openPrivacyForm(
  context,
  forum,
  ForumPrivacySection.messages,
  S.of(context).forumPmPrivacy,
);

Future<bool?> _openPrivacyForm(
  BuildContext context,
  Discuz forum,
  ForumPrivacySection section,
  String title,
) => openForumNativeForm(
  context,
  forum,
  title: title,
  webPage: Uri.parse(forum.getBaseURLWithAfterfix())
      .resolve('home.php')
      .replace(queryParameters: {...section.query, 'mobile': 'no'}),
  load: (web, uid) => ForumPrivacyClient(web, uid).load(section),
  save: (web, uid, original, values, requireCurrent) => ForumPrivacyClient(
    web,
    uid,
  ).save(section, original, values, requireCurrent),
);

class _ForumPrivacyPage extends StatelessWidget {
  const _ForumPrivacyPage(this.forum);
  final Discuz forum;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final icons = PlatformIcons(context);
    final signedIn =
        context.watch<DiscuzAndUserNotifier>().userFor(forum) != null;
    return PlatformScaffold(
      appBar: PlatformAppBar(title: Text(s.forumPrivacySettings)),
      iosContentPadding: true,
      body: PlatformLiquidGlassPageBackdrop(
        child: !signedIn
            ? Center(child: Text(s.forumSignInRequired))
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  PlatformCard(
                    margin: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (final (section, title, icon) in [
                          (
                            ForumPrivacySection.space,
                            s.forumSpacePrivacy,
                            icons.secure,
                          ),
                          (
                            ForumPrivacySection.relationships,
                            s.forumRelationshipPrivacy,
                            icons.groupSolid,
                          ),
                          (
                            ForumPrivacySection.messages,
                            s.forumPmPrivacy,
                            icons.pick(
                              Icons.mail_outline,
                              CupertinoIcons.envelope,
                            ),
                          ),
                        ])
                          PlatformListTile(
                            leading: Icon(icon),
                            title: Text(title),
                            trailing: Icon(icons.forward, size: 17),
                            onTap: () => _openPrivacyForm(
                              context,
                              forum,
                              section,
                              title,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PlatformCard(
                    margin: EdgeInsets.zero,
                    child: PlatformListTile(
                      leading: Icon(
                        icons.pick(Icons.block, CupertinoIcons.nosign),
                      ),
                      title: Text(s.forumBlacklist),
                      subtitle: Text(s.forumBlacklistDescription),
                      trailing: Icon(icons.forward, size: 17),
                      onTap: () => pushDetailPage<void>(
                        context,
                        platformPageRoute(
                          context: context,
                          builder: (_) => _ForumBlacklistPage(forum),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _ForumBlacklistPage extends StatefulWidget {
  const _ForumBlacklistPage(this.forum);
  final Discuz forum;

  @override
  State<_ForumBlacklistPage> createState() => _ForumBlacklistPageState();
}

class _ForumBlacklistPageState extends State<_ForumBlacklistPage> {
  late final ForumPageSession _session;
  final _users = <int, ({ForumBlockedUser user, int page})>{};
  final _refresh = EasyRefreshController();
  bool _busy = false, _loaded = false, _more = false;
  int _page = 1;
  DiscuzError? _error;

  @override
  void initState() {
    super.initState();
    _session = ForumPageSession(context, widget.forum);
    WidgetsBinding.instance.addPostFrameCallback((_) => _fetch());
  }

  @override
  void dispose() {
    _refresh.dispose();
    super.dispose();
  }

  Future<IndicatorResult> _fetch({bool append = false}) async {
    if (_busy || !_session.current) return IndicatorResult.fail;
    if (append && !_more) return IndicatorResult.noMore;
    final requested = append ? _page + 1 : 1;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final rows = await _session.request(
        (web, uid) => ForumBlacklistClient(web, uid).load(requested),
      );
      if (!_session.current) return IndicatorResult.fail;
      setState(() {
        if (!append) _users.clear();
        for (final user in rows.users) {
          _users[user.id] = (user: user, page: requested);
        }
        _page = requested;
        _more = rows.more;
        _loaded = true;
      });
      if (!append) _refresh.resetFooter();
      return append && !_more
          ? IndicatorResult.noMore
          : IndicatorResult.success;
    } catch (failure) {
      if (_session.current) {
        setState(() => _error = forumRequestError(S.of(context), failure));
      }
      return IndicatorResult.fail;
    } finally {
      if (_session.current) setState(() => _busy = false);
    }
  }

  Future<void> _mutate({String? name, int? remove, int page = 1}) async {
    if (_busy || !_session.current) return;
    final s = S.of(context);
    final confirmed = await confirmForumChange(
      context,
      remove != null ? s.forumUnblockMember : s.forumBlockMember,
      remove != null ? name : s.forumBlacklistSideEffect(name ?? ''),
    );
    if (!confirmed || !_session.current || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    bool changed = false;
    try {
      await _session.request((web, uid) {
        final client = ForumBlacklistClient(web, uid);
        return remove == null
            ? client.add(name!, _session.requireCurrent)
            : client.remove(remove, page, _session.requireCurrent);
      });
      changed = true;
    } catch (failure) {
      if (_session.current) {
        setState(
          () => _error = forumRequestError(
            S.of(context),
            failure,
            submitted: true,
          ),
        );
      }
    } finally {
      if (_session.current) setState(() => _busy = false);
    }
    if (changed && _session.current) await _fetch();
  }

  Future<void> _add() async {
    String name = '';
    final s = S.of(context);
    final result = await showPlatformDialog<String>(
      context: context,
      builder: (dialog) => PlatformAlertDialog(
        title: Text(s.forumBlockMember),
        content: PlatformTextField(
          hintText: s.account,
          onChanged: (text) => name = text.trim(),
        ),
        actions: [
          PlatformDialogAction(
            onPressed: () => Navigator.pop(dialog),
            child: Text(s.cancel),
          ),
          PlatformDialogAction(
            onPressed: () => Navigator.pop(dialog, name),
            child: Text(s.forumConfirm),
          ),
        ],
      ),
    );
    if (_session.current && result != null && result.isNotEmpty)
      await _mutate(name: result);
  }

  @override
  Widget build(BuildContext context) {
    context.watch<DiscuzAndUserNotifier>();
    final s = S.of(context);
    final icons = PlatformIcons(context);
    return PlatformScaffold(
      appBar: PlatformAppBar(
        title: Text(s.forumBlacklist),
        trailingActions: [
          PlatformIconButton(
            icon: Icon(
              icons.pick(Icons.person_add_outlined, CupertinoIcons.person_add),
              semanticLabel: s.forumBlockMember,
            ),
            onPressed: _busy || !_loaded || !_session.current ? null : _add,
          ),
          PlatformIconButton(
            liquidGlassSymbol: 'safari',
            icon: Icon(
              icons.pick(Icons.open_in_browser, CupertinoIcons.compass),
              semanticLabel: s.navigateToWebPage,
            ),
            onPressed: _busy || !_session.current
                ? null
                : () async {
                    await _session.openWeb(
                      Uri.parse(widget.forum.getBaseURLWithAfterfix())
                          .resolve('home.php')
                          .replace(
                            queryParameters: {
                              ...ForumBlacklistClient.query,
                              'mobile': 'no',
                            },
                          ),
                    );
                    if (_session.current) await _fetch();
                  },
          ),
        ],
      ),
      iosContentPadding: true,
      body: !_session.current
          ? Center(child: Text(s.forumAccountChanged))
          : PlatformLiquidGlassPageBackdrop(
              child: EasyRefresh(
                controller: _refresh,
                header: EasyRefreshUtils.i18nClassicHeader(context),
                footer: EasyRefreshUtils.i18nClassicFooter(context),
                onRefresh: () => _fetch(),
                onLoad: () => _fetch(append: true),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_busy && !_loaded)
                      const Center(child: PlatformCircularProgressIndicator()),
                    if (_error case final error?)
                      ErrorCard(error, _fetch, largeSize: false),
                    if (_loaded && _users.isEmpty)
                      PlatformListTile(title: Text(s.forumEmpty)),
                    for (final entry in _users.values)
                      PlatformListTile(
                        leading: UserAvatar(
                          widget.forum,
                          entry.user.id,
                          entry.user.name,
                        ),
                        title: Text(entry.user.name),
                        onTap: () => pushDetailPage<void>(
                          context,
                          platformPageRoute(
                            context: context,
                            builder: (_) => UserProfilePage(
                              widget.forum,
                              _session.user,
                              entry.user.id,
                              username: entry.user.name,
                            ),
                          ),
                        ),
                        trailing: PlatformIconButton(
                          icon: Icon(
                            icons.closeCircled,
                            semanticLabel: s.forumUnblockMember,
                          ),
                          onPressed: _busy
                              ? null
                              : () => _mutate(
                                  name: entry.user.name,
                                  remove: entry.user.id,
                                  page: entry.page,
                                ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}
