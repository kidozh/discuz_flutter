import 'forum_collection_forms.dart';
import 'forum_recycle_bin_page.dart';
import 'forum_task_page.dart';
import '../client/forum_settings_forms.dart';
import 'forum_settings_form_page.dart';
import '../client/forum_web_content.dart';
import 'forum_web_content_page.dart';

import 'package:easy_refresh/easy_refresh.dart';

import '../utility/forum_account_permissions.dart';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../client/ForumInteractionClient.dart';
import '../client/discuz_web_client.dart';
import '../client/forum_community.dart';
import '../client/forum_collections.dart';
import '../entity/Discuz.dart';
import '../entity/User.dart';
import '../generated/l10n.dart';
import '../provider/DiscuzAndUserNotifier.dart';
import '../utility/EasyRefreshUtils.dart';
import '../utility/NetworkUtils.dart';
import '../utility/PlatformAdaptiveWidgets.dart';
import '../utility/forum_error.dart';
import '../widget/ErrorCard.dart';
import '../widget/forum_image.dart';
import '../widget/post_settings_sheet.dart';
import 'DisplayForumSliverPage.dart';
import 'InternalWebviewBrowserPage.dart';
import 'UserProfilePage.dart';
import 'ViewThreadSliverPage.dart';

Future<T> withForumCommunity<T>(
  Discuz forum,
  User? user,
  Future<T> Function(ForumCommunityClient client) use,
) async {
  final dio = await NetworkUtils.getDioWithPersistCookieJar(
    user,
    guestForum: forum.baseURL,
  );
  try {
    return await use(
      ForumCommunityClient(
        DiscuzWebClient(ForumInteractionClient(dio, forum.baseURL)),
      ),
    );
  } finally {
    dio.close();
  }
}

Future<void> openCommunity(
  BuildContext context,
  Discuz forum,
  CommunitySection section, {
  Map<String, String> params = const {},
  String? title,
}) => pushDetailPage<void>(
  context,
  platformPageRoute(
    context: context,
    builder: (_) =>
        ForumCommunityPage(forum, section, params: params, title: title),
  ),
);

String _sectionTitle(S s, CommunitySection section) => switch (section) {
  CommunitySection.groups => s.communityGroups,
  CommunitySection.joinedGroups => s.communityJoinedGroups,
  CommunitySection.managedGroups => s.communityManagedGroups,
  CommunitySection.group => s.communityGroups,
  CommunitySection.groupMembers => s.communityMembers,
  CommunitySection.groupRequests => s.communityGroupRequests,
  CommunitySection.groupSearch => s.communityGroupSearch,
  CommunitySection.followingFeed => s.communityFollowingFeed,
  CommunitySection.following => s.communityFollowing,
  CommunitySection.followers => s.communityFollowers,
  CommunitySection.findUsers => s.communityFindUsers,
  CommunitySection.friendRequests => s.friendRequests,
  CommunitySection.myCollections => s.myForumCollections,
  CommunitySection.allCollections => s.browseForumCollections,
  CommunitySection.collection => s.forumCollections,
  CommunitySection.pendingThreads => s.forumModerationThreads,
  CommunitySection.pendingReplies => s.forumModerationReplies,
  CommunitySection.reports => s.forumModerationReports,
  CommunitySection.tasks => s.forumTasksAvailable,
  CommunitySection.activeTasks => s.forumTasksInProgress,
  CommunitySection.completedTasks => s.forumTasksCompleted,
  CommunitySection.failedTasks => s.forumTasksFailed,
  CommunitySection.medals => s.forumMedals,
  CommunitySection.myMedals => s.communityMyMedals,
  CommunitySection.rankings => s.communityRankings,
  CommunitySection.portal => s.communityPortal,
  CommunitySection.myActivities => s.forumMyActivities,
};

class ForumCommunityPage extends StatefulWidget {
  const ForumCommunityPage(
    this.forum,
    this.section, {
    this.params = const {},
    this.title,
    super.key,
  });

  final Discuz forum;
  final CommunitySection section;
  final Map<String, String> params;
  final String? title;

  @override
  State<ForumCommunityPage> createState() => _ForumCommunityPageState();
}

class _ForumCommunityPageState extends State<ForumCommunityPage> {
  late final account = context.read<DiscuzAndUserNotifier>();
  late final session = account.sessionIdentity;
  late final user = account.userFor(widget.forum);
  final search = TextEditingController();
  CommunityPageData? data;
  final items = <CommunityItem>[];
  final loadedPages = <Uri>{};
  final removableCollectionThreads = <int, int>{};
  String keyword = '';
  String activityType = 'orig';
  Map<String, String> get requestParams => {
    ...widget.params,
    if (widget.section == CommunitySection.myActivities && user != null) ...{
      'uid': '${user!.uid}',
      'type': activityType,
    },
  };
  Uri? next;
  Object? error;
  bool mutating = false;
  bool loadingGroupInfo = false;
  bool loading = false;
  int generation = 0;

  bool get mobileGroups => widget.section == CommunitySection.groupSearch &&
      widget.forum.apiVersion >= 5;
  bool get needsQuery => widget.section.searchable && keyword.isEmpty && !mobileGroups;
  bool get current => mounted && identical(session, account.sessionIdentity);

  @override
  void initState() {
    super.initState();
    if (!needsQuery) _load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<IndicatorResult> _load({bool more = false}) async {
    if (!current ||
        needsQuery ||
        (more && loading)) {
      return IndicatorResult.none;
    }
    final target = more ? next : null;
    if (more && target == null) return IndicatorResult.noMore;
    final ticket = ++generation;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await withForumCommunity(
        widget.forum,
        user,
        (client) => client.load(
          widget.section,
          requestParams,
          next: target,
          keyword: keyword,
          useMobileGroups: mobileGroups,
        ),
      );
      if (!current || generation != ticket) return IndicatorResult.fail;
      setState(() {
        data = result;
        if (!more) {
          items.clear();
          loadedPages.clear();
          removableCollectionThreads.clear();
        }
        if (result.collection case final collection?) {
          for (final tid in collection.removableThreads) {
            removableCollectionThreads[tid] = collection.page;
          }
        }
        if (target != null) loadedPages.add(target);
        final previous = items.length;
        final seen = items.map((item) => item.uri).toSet();
        for (final item in result.items) {
          if (item.kind == CommunityTarget.web &&
                  widget.section == CommunitySection.medals ||
              item.kind == CommunityTarget.web &&
                  widget.section == CommunitySection.myMedals ||
              seen.add(item.uri)) {
            items.add(item);
          }
        }
        next = loadedPages.contains(result.next) || (mobileGroups && more && items.length == previous) ? null : result.next;
        loading = false;
      });
      return next == null && more
          ? IndicatorResult.noMore
          : IndicatorResult.success;
    } catch (failure) {
      if (current && generation == ticket) {
        setState(() {
          loading = false;
          error = failure;
        });
      }
      return IndicatorResult.fail;
    }
  }

  Uri _website([String? file, Map<String, String> params = const {}]) =>
      Uri.parse(widget.forum.getBaseURLWithAfterfix())
          .resolve(file ?? widget.section.file)
          .replace(
            queryParameters: {
              if (file == null) ...widget.section.query,
              if (file == null) ...requestParams,
              if (file == null &&
                  keyword.isNotEmpty &&
                  widget.section == CommunitySection.findUsers) ...{
                'username': keyword,
                'searchsubmit': 'yes',
              },
              if (file == null &&
                  keyword.isNotEmpty &&
                  widget.section == CommunitySection.groupSearch)
                'srchtxt': keyword,
              ...params,
              'mobile': 'no',
            },
          );

  Future<void> _web(Uri uri) => pushDetailPage<void>(
    context,
    platformPageRoute(
      context: context,
      builder: (_) =>
          InternalWebviewBrowserPage(widget.forum, user, uri.toString()),
    ),
  );

  Future<void> _open(CommunityItem row) async {
    if (!current) return;
    final forum = widget.forum;
    switch (row.kind) {
      case CommunityTarget.group:
        await openCommunity(
          context,
          forum,
          CommunitySection.group,
          title: row.title,
          params: {'fid': '${row.id}'},
        );
      case CommunityTarget.groupCategory:
        await openCommunity(
          context,
          forum,
          CommunitySection.groups,
          title: row.title,
          params: {
            'gid': ?row.uri.queryParameters['gid'],
            'sgid': ?row.uri.queryParameters['sgid'],
          },
        );
      case CommunityTarget.ranking:
        await openCommunity(
          context,
          forum,
          CommunitySection.rankings,
          title: row.title,
          params: {
            for (final key in ['type', 'view', 'orderby'])
              key: ?row.uri.queryParameters[key],
          },
        );
      case CommunityTarget.collection:
        await openCommunity(
          context,
          forum,
          CommunitySection.collection,
          title: row.title,
          params: {'ctid': '${row.id}'},
        );
      case CommunityTarget.person:
        await pushDetailPage<void>(
          context,
          platformPageRoute(
            context: context,
            builder: (_) =>
                UserProfilePage(forum, user, row.id!, username: row.title),
          ),
        );
      case CommunityTarget.thread:
        if (row.uri.queryParameters.containsKey('modthreadkey')) {
          await _web(row.uri);
          return;
        }
        await pushDetailPage<void>(
          context,
          platformPageRoute(
            context: context,
            builder: (_) => ViewThreadSliverPage(
              forum,
              user,
              row.id!,
              passedSubject: row.title,
              initialPid: row.post,
            ),
          ),
        );
      case CommunityTarget.portalCategory:
        await openCommunity(
          context,
          forum,
          CommunitySection.portal,
          title: row.title,
          params: {'mod': 'list', 'catid': '${row.id}'},
        );
      case CommunityTarget.article:
        if (row.id case final aid?) {
          await openForumContent(
            context,
            widget.forum,
            ForumContentKind.article,
            id: aid,
          );
        }
      case CommunityTarget.task:
        if (row.id case final id?) {
          await openForumTask(context, forum, id, row.title);
          if (current) await _load();
        }
      case CommunityTarget.web:
        await _web(row.uri);
    }
  }

  void _requireCurrent() {
    if (!current) throw const ForumApiException('account_changed', '');
  }

  Future<void> _mutate(
    String title,
    Future<void> Function(ForumCommunityClient, User) apply,
  ) async {
    final member = user;
    if (member == null || !current || mutating) return;
    final confirmed = await _confirmCommunity(context, title);
    if (!current || confirmed != true || mutating) return;
    setState(() => mutating = true);
    try {
      await withForumCommunity(
        widget.forum,
        member,
        (client) => apply(client, member),
      );
    } catch (failure) {
      if (mounted && current) {
        await _communityAlert(
          context,
          title,
          forumRequestError(S.of(context), failure).content,
        );
      }
    } finally {
      if (current) {
        setState(() => mutating = false);
        await _load();
      }
    }
  }

  Widget _section(
    CommunitySection section, {
    Map<String, String> params = const {},
  }) => PlatformListTile(
    title: Text(_sectionTitle(S.of(context), section)),
    trailing: Icon(PlatformIcons(context).forward, size: 17),
    onTap: () => openCommunity(context, widget.forum, section, params: params),
  );

  Future<void> _showGroupInfo(int fid, bool canRead) async {
    if (!current || loadingGroupInfo) return;
    setState(() => loadingGroupInfo = true);
    try {
      final info = await withForumCommunity(
        widget.forum,
        user,
        (client) => client.groupAccess(fid, canRead: canRead),
      );
      if (!mounted || !current) return;
      final s = S.of(context);
      final join = switch (info.join) {
        -1 => s.communityGroupClosed,
        0 => s.communityGroupOpen,
        1 => s.communityGroupInviteOnly,
        2 => s.communityGroupApproval,
        _ => null,
      };
      await _communityAlert(context, s.communityGroupInfo, [
        ?join,
        if (info.public case final visible?)
          visible ? s.communityGroupPublic : s.communityGroupPrivate,
        if (info.categories.isNotEmpty) info.categories.join(' · '),
      ].join('\n'));
    } catch (error) {
      if (mounted && current) {
        await showForumActionError(
          context,
          forumRequestError(S.of(context), error),
        );
      }
    } finally {
      if (current) setState(() => loadingGroupInfo = false);
    }
  }

  List<Widget> _links(CommunityPageData? page) {
    final s = S.of(context);
    final fid = int.tryParse(widget.params['fid'] ?? '');
    return [
      if (widget.section == CommunitySection.groups &&
          widget.params.isEmpty) ...[
        if (user != null) ...[
          _section(CommunitySection.joinedGroups),
          _section(CommunitySection.managedGroups),
        ],
        if (widget.forum.apiVersion >= 5)
          _section(CommunitySection.groupSearch)
        else if (user != null)
          ForumCommunityEntry(widget.forum, CommunitySection.groupSearch),
        if (user != null && page != null)
          FutureBuilder<ForumAccountPermissions?>(
            future: loadForumAccountPermissions(
              context.read<DiscuzAndUserNotifier>(),
              widget.forum,
            ),
            builder: (context, snapshot) {
              final denied = snapshot.data?.createGroup == false;
              if (!denied && !page.canCreate) return const SizedBox.shrink();
              return PlatformListTile(
                title: Text(s.communityCreateGroup),
                subtitle: denied
                    ? Text(s.forumCreateGroupPermissionDenied)
                    : null,
                enabled: !denied,
                onTap: () => _web(
                  _website('forum.php', {'mod': 'group', 'action': 'create'}),
                ),
              );
            },
          ),
      ],
      if (widget.section == CommunitySection.group &&
          page != null &&
          fid != null) ...[
        if (page.detail case final description? when description.isNotEmpty)
          Padding(padding: const EdgeInsets.all(14), child: Text(description)),
        if (page.groupStatus case final status? when status.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Text(status),
          ),
        if (widget.forum.apiVersion >= 5)
          PlatformListTile(
            title: Text(s.communityGroupInfo),
            trailing: loadingGroupInfo
                ? const PlatformCircularProgressIndicator()
                : Icon(PlatformIcons(context).forward, size: 17),
            onTap: () => _showGroupInfo(fid, page.canReadGroup),
          ),
        if (page.canReadGroup) ...[
          PlatformListTile(
            title: Text(s.communityGroupThreads),
            trailing: Icon(PlatformIcons(context).forward, size: 17),
            onTap: () => pushDetailPage<void>(
              context,
              platformPageRoute(
                context: context,
                builder: (_) => DisplayForumSliverPage(
                  widget.forum,
                  user,
                  fid,
                  forumTitle: widget.title ?? page.title,
                ),
              ),
            ),
          ),
          _section(CommunitySection.groupMembers, params: {'fid': '$fid'}),
        ],
        if (user != null && (page.canJoin || page.canLeave))
          PlatformListTile(
            title: Text(
              page.canLeave ? s.communityLeaveGroup : s.communityJoinGroup,
            ),
            onTap: mutating
                ? null
                : () => _mutate(
                    page.canLeave
                        ? s.communityLeaveGroup
                        : s.communityJoinGroup,
                    (client, member) => client.changeGroup(
                      member.uid,
                      fid,
                      !page.canLeave,
                      () => current,
                    ),
                  ),
          ),
        if (user != null && (page.canManage || page.canLeave))
          PlatformListTile(
            title: Text(s.forumInviteFriends),
            onTap: () => openForumSettingsForm(
              context,
              widget.forum,
              ForumSettingsKind.invite,
              fid: fid,
            ),
          ),
        if (page.canManage) ...[
          _section(CommunitySection.groupRequests, params: {'fid': '$fid'}),
          PlatformListTile(
            title: Text(s.communityManageGroup),
            onTap: () async {
              if (await openForumSettingsForm(
                        context,
                        widget.forum,
                        ForumSettingsKind.group,
                        fid: fid,
                      ) ==
                      true &&
                  current)
                await _load();
            },
          ),
        ],
      ],
      if (widget.section == CommunitySection.followingFeed && page != null) ...[
        _section(CommunitySection.following),
        _section(CommunitySection.followers),
      ],
      if (widget.section == CommunitySection.tasks) ...[
        _section(CommunitySection.activeTasks),
        _section(CommunitySection.completedTasks),
        _section(CommunitySection.failedTasks),
      ],
      if (widget.section == CommunitySection.medals)
        _section(CommunitySection.myMedals),
      if (widget.section == CommunitySection.myCollections) ...[
        _section(CommunitySection.allCollections),
      ],
      if (widget.section == CommunitySection.pendingThreads && fid != null) ...[
        _section(CommunitySection.pendingReplies, params: {'fid': '$fid'}),
        _section(CommunitySection.reports, params: {'fid': '$fid'}),
        PlatformListTile(
          title: Text(s.forumModerationRecycleBin),
          onTap: () => openForumRecycleBin(context, widget.forum, fid),
        ),
      ],
    ];
  }

  Future<void> _editCollection([int? id]) async {
    if (!current) return;
    final saved = await openForumCollectionEditor(
      context,
      widget.forum,
      collection: id,
    );
    if (saved == true && current) await _load();
  }

  Widget _row(CommunityItem row) {
    final s = S.of(context);
    final uid = row.id;
    final fid = int.tryParse(widget.params['fid'] ?? '');
    final friend = widget.section == CommunitySection.friendRequests;
    final review =
        widget.section == CommunitySection.groupRequests && fid != null;
    final collection = int.tryParse(widget.params['ctid'] ?? '');
    final collectionPage = removableCollectionThreads[uid];
    return PlatformCard(
      margin: const EdgeInsets.only(top: 6),
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlatformListTile(
            title: Text(row.title),
            subtitle: row.detail == null ? null : Text(row.detail!),
            trailing: widget.section == CommunitySection.collection &&
                    user != null &&
                    uid != null &&
                    collection != null &&
                    collectionPage != null
                ? PlatformIconButton(
                    liquidGlassSymbol: 'minus.circle',
                    icon: Icon(
                      PlatformIcons(context).pick(
                        Icons.remove_circle_outline,
                        CupertinoIcons.minus_circle,
                      ),
                      semanticLabel: s.forumRemoveCollectionThread,
                    ),
                    onPressed: mutating
                        ? null
                        : () => _mutate(
                            s.forumRemoveCollectionThread,
                            (client, member) =>
                                ForumCollectionsClient(client.web, member.uid)
                                    .removeThread(
                                      collection, uid, collectionPage, _requireCurrent,
                                    ),
                          ),
                  )
                : Icon(PlatformIcons(context).forward, size: 17),
            onTap: () => _open(row),
          ),
          if (uid != null && user != null && (friend || review))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  PlatformTextButton(
                    onPressed: mutating
                        ? null
                        : () => _mutate(
                            s.communityIgnore,
                            (client, member) => friend
                                ? client.ignoreFriend(
                                    member.uid,
                                    uid,
                                    () => current,
                                  )
                                : client.reviewGroup(
                                    member.uid,
                                    fid!,
                                    uid,
                                    false,
                                    () => current,
                                  ),
                          ),
                    child: Text(s.communityIgnore),
                  ),
                  PlatformTextButton(
                    onPressed: mutating
                        ? null
                        : () => _mutate(
                            s.communityAccept,
                            (client, member) => friend
                                ? client.friend(
                                    member.uid,
                                    uid,
                                    accept: true,
                                    current: () => current,
                                  )
                                : client.reviewGroup(
                                    member.uid,
                                    fid!,
                                    uid,
                                    true,
                                    () => current,
                                  ),
                          ),
                    child: Text(s.communityAccept),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    context.watch<DiscuzAndUserNotifier>();
    final s = S.of(context);
    final page = data;
    final links = _links(page);
    final failure = error;

    final icons = PlatformIcons(context);
    final id = int.tryParse(widget.params['ctid'] ?? '');
    final collection = user != null && id != null ? page?.collection : null;
    final following = collection?.following;
    final followLabel = following == true
        ? s.forumUnfollowCollection
        : s.forumFollowCollection;
    return PlatformScaffold(
      iosContentPadding: true,
      appBar: PlatformAppBar(
        title: Text(
          widget.title ??
              (widget.section != CommunitySection.myActivities &&
                      page?.title.isNotEmpty == true
                  ? page!.title
                  : _sectionTitle(s, widget.section)),
        ),
        trailingActions: [
          if (widget.section == CommunitySection.myCollections &&
              user != null &&
              page?.canCreate == true)
            PlatformIconButton(
              liquidGlassSymbol: 'plus',
              icon: Icon(icons.add, semanticLabel: s.createForumCollection),
              onPressed: current ? _editCollection : null,
            ),
          if (widget.section.searchable)
            PlatformIconButton(
              liquidGlassSymbol: 'magnifyingglass',
              icon: Icon(
                icons.pick(Icons.search, CupertinoIcons.search),
                semanticLabel: s.searchSubmit,
              ),
              onPressed: current ? _search : null,
            ),
          if (current && (collection?.canEdit == true || following != null))
            PlatformPopupMenu(
              icon: Icon(icons.ellipsis, semanticLabel: s.menuIconTooltip),
              options: [
                if (collection!.canEdit)
                  PopupMenuOption(
                    label: s.forumEditCollection,
                    onTap: (_) => _editCollection(id),
                  ),
                if (following != null && !mutating)
                  PopupMenuOption(
                    label: followLabel,
                    onTap: (_) => _mutate(
                      followLabel,
                      (client, member) =>
                          ForumCollectionsClient(client.web, member.uid)
                              .changeFollow(id!, !following, _requireCurrent),
                    ),
                  ),
                PopupMenuOption(
                  label: s.navigateToWebPage,
                  onTap: (_) => _web(_website()),
                ),
              ],
            )
          else
            PlatformIconButton(
              liquidGlassSymbol: 'globe',
              icon: Icon(icons.globe, semanticLabel: s.navigateToWebPage),
              onPressed: current ? () => _web(_website()) : null,
            ),
        ],
      ),
      body: PlatformLiquidGlassPageBackdrop(
        child: !current
            ? Center(child: Text(s.forumAccountChanged))
            : EasyRefresh(
                header: EasyRefreshUtils.i18nClassicHeader(context),
                footer: EasyRefreshUtils.i18nClassicFooter(context),
                onRefresh: _load,
                onLoad: next == null ? null : () => _load(more: true),
                child: CustomScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                      sliver: SliverList.list(
                        children: [
                          if (widget.section == CommunitySection.myActivities)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: PlatformSegmentedControl(
                                selectedIndex: activityType == 'orig' ? 0 : 1,
                                labels: [
                                  s.forumActivitiesOrganized,
                                  s.forumActivitiesJoined,
                                ],
                                onValueChanged: (index) {
                                  final value = index == 0 ? 'orig' : 'apply';
                                  if (value == activityType || !current) return;
                                  setState(() {
                                    activityType = value;
                                    data = null;
                                    items.clear();
                                    next = null;
                                  });
                                  _load();
                                },
                              ),
                            ),
                          if (widget.section.searchable) ...[
                            PlatformTextField(
                              controller: search,
                              hintText: s.searchKeywordHint,
                              textInputAction: TextInputAction.search,
                              onSubmitted: (_) => _search(),
                            ),
                            const SizedBox(height: 8),
                          ],
                          if (page?.image case final image?)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxHeight: 180,
                                ),
                                child: ForumImage(
                                  forum: widget.forum,
                                  url: image.toString(),
                                  fit: BoxFit.contain,
                                  loading: (_, value) => Center(
                                    child: PlatformCircularProgressIndicator(
                                      value: value,
                                    ),
                                  ),
                                  error: (_) => const SizedBox.shrink(),
                                ),
                              ),
                            ),
                          if (links.isNotEmpty)
                            PlatformCard(child: Column(children: links)),
                          if (failure != null)
                            ErrorCard(
                              forumRequestError(s, failure),
                              _load,
                              largeSize: false,
                            )
                          else if (page == null && !needsQuery)
                            const Padding(
                              padding: EdgeInsets.all(20),
                              child: Center(
                                child: PlatformCircularProgressIndicator(),
                              ),
                            )
                          else if (page != null &&
                              items.isEmpty &&
                              links.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Center(child: Text(s.forumEmpty)),
                            ),
                        ],
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      sliver: SliverList.builder(
                        itemCount: items.length,
                        itemBuilder: (_, index) => _row(items[index]),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  void _search() {
    final query = search.text.trim();
    if (query.isEmpty && !mobileGroups) return;
    FocusScope.of(context).unfocus();
    setState(() {
      keyword = query;
      items.clear();
      data = null;
      next = null;
    });
    _load();
  }
}

Future<bool?> _confirmCommunity(BuildContext context, String title) =>
    showPostSettingsSheet<bool>(
      context,
      (sheet) => PostSettingsSheet(
        title: title,
        children: [
          PlatformListTile(
            title: Text(S.of(sheet).cancel),
            onTap: () => Navigator.of(sheet).pop(false),
          ),
          PlatformListTile(
            title: Text(S.of(sheet).forumConfirm),
            onTap: () => Navigator.of(sheet).pop(true),
          ),
        ],
      ),
    );

class ForumRelationshipActions extends StatefulWidget {
  const ForumRelationshipActions(
    this.forum,
    this.viewer,
    this.uid, {
    super.key,
  });
  final Discuz forum;
  final User viewer;
  final int uid;

  @override
  State<ForumRelationshipActions> createState() =>
      _ForumRelationshipActionsState();
}

class _ForumRelationshipActionsState extends State<ForumRelationshipActions> {
  late final account = context.read<DiscuzAndUserNotifier>();
  late final session = account.sessionIdentity;
  bool? following;
  bool busy = false;
  bool sent = false;

  bool get current => mounted && identical(session, account.sessionIdentity);

  @override
  void initState() {
    super.initState();
    _readFollow();
  }

  Future<void> _readFollow() async {
    try {
      final status = await withForumCommunity(
        widget.forum,
        widget.viewer,
        (client) => client.followStatus(widget.uid),
      );
      if (current) setState(() => following = status);
    } catch (_) {
      if (current) setState(() => following = null);
    }
  }

  Future<void> _action(bool isFollow) async {
    if (!current || busy) return;
    final s = S.of(context);
    final status = following;
    if (isFollow && status == null) return;
    final title = isFollow
        ? (status! ? s.communityUnfollowUser : s.communityFollowUser)
        : s.friendRequest;
    final confirmed = await _confirmCommunity(context, title);
    if (!current || confirmed != true || busy) return;
    setState(() => busy = true);
    try {
      await withForumCommunity(
        widget.forum,
        widget.viewer,
        (client) => isFollow
            ? client.follow(
                widget.viewer.uid,
                widget.uid,
                status!,
                () => current,
              )
            : client.friend(
                widget.viewer.uid,
                widget.uid,
                accept: false,
                current: () => current,
              ),
      );
      if (!current) return;
      if (isFollow) {
        await _readFollow();
      } else {
        setState(() => sent = true);
      }
    } catch (failure) {
      if (mounted && current) {
        await _communityAlert(
          context,
          title,
          forumRequestError(s, failure).content,
        );
      }
    } finally {
      if (current) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Wrap(
      alignment: WrapAlignment.center,
      children: [
        if (following case final status?)
          PlatformTextButton(
            onPressed: busy ? null : () => _action(true),
            child: Text(
              status ? s.communityUnfollowUser : s.communityFollowUser,
            ),
          ),
        PlatformTextButton(
          onPressed: sent || busy ? null : () => _action(false),
          child: Text(sent ? s.communityFriendSent : s.friendRequest),
        ),
      ],
    );
  }
}

class ForumCommunityEntry extends StatefulWidget {
  const ForumCommunityEntry(
    this.forum,
    this.section, {
    this.tileBuilder,
    super.key,
  });
  final Discuz forum;
  final CommunitySection section;
  final Widget Function(String title, IconData icon, VoidCallback onTap)?
  tileBuilder;

  @override
  State<ForumCommunityEntry> createState() => _ForumCommunityEntryState();
}

class _ForumCommunityEntryState extends State<ForumCommunityEntry> {
  Object? session;
  Future<bool>? available;

  @override
  Widget build(BuildContext context) {
    final account = context.watch<DiscuzAndUserNotifier>();
    final user = account.userFor(widget.forum);
    if (widget.section == CommunitySection.followingFeed && user == null) {
      return const SizedBox.shrink();
    }
    if (!identical(session, account.sessionIdentity)) {
      session = account.sessionIdentity;
      available = withForumCommunity(widget.forum, user, (client) async {
        final page = await client.load(widget.section, const {});
        return widget.section != CommunitySection.portal ||
            page.items.isNotEmpty;
      }).catchError((Object _) => false);
    }
    final icons = PlatformIcons(context);
    return FutureBuilder<bool>(
      key: ValueKey(session),
      future: available,
      builder: (context, snapshot) {
        if (snapshot.data != true) return const SizedBox.shrink();
        final title = _sectionTitle(S.of(context), widget.section);
        final icon = switch (widget.section) {
          CommunitySection.groups => icons.groupSolid,
          CommunitySection.groupSearch => icons.pick(
            Icons.search,
            CupertinoIcons.search,
          ),
          CommunitySection.followingFeed => icons.pick(
            Icons.dynamic_feed_outlined,
            CupertinoIcons.person_crop_circle,
          ),
          CommunitySection.rankings => icons.pick(
            Icons.leaderboard_outlined,
            CupertinoIcons.chart_bar,
          ),
          CommunitySection.portal => icons.pick(
            Icons.article_outlined,
            CupertinoIcons.news,
          ),
          _ => icons.forward,
        };
        void open() => openCommunity(context, widget.forum, widget.section);

        final tileBuilder = widget.tileBuilder;
        if (tileBuilder != null) return tileBuilder(title, icon, open);
        return PlatformListTile(
          title: Text(title),
          leading: Icon(icon),
          trailing: Icon(icons.forward, size: 17),
          onTap: open,
        );
      },
    );
  }
}

Future<void> copyForumRss(BuildContext context, Discuz forum, int fid) async {
  final account = context.read<DiscuzAndUserNotifier>();
  final session = account.sessionIdentity;
  final s = S.of(context);
  try {
    final link = await withForumCommunity(
      forum,
      null,
      (client) => client.rssLink(fid),
    );
    if (!context.mounted || !identical(session, account.sessionIdentity)) {
      return;
    }
    if (link == null) {
      await _communityAlert(context, s.communityRss, s.forumApiUnavailable);
      return;
    }
    await Clipboard.setData(ClipboardData(text: link.toString()));
    if (context.mounted && identical(session, account.sessionIdentity)) {
      await _communityAlert(context, s.communityRssCopied);
    }
  } catch (failure) {
    if (!context.mounted || !identical(session, account.sessionIdentity)) {
      return;
    }
    await _communityAlert(
      context,
      s.communityRss,
      forumRequestError(s, failure).content,
    );
  }
}

Future<void> _communityAlert(
  BuildContext context,
  String title, [
  String? message,
]) => showPlatformAlert(
  context: context,
  title: title,
  message: message,
  actions: [
    PlatformAlertAction(
      label: S.of(context).forumConfirm,
      isDefaultAction: true,
    ),
  ],
);
