import '../utility/reply_alert.dart';
import '../utility/reply_monitor.dart';
import '../utility/forum_feed_filters.dart';
import '../client/forum_community.dart';
import '../page/forum_community_page.dart';

import 'dart:async';

import 'package:discuz_flutter/entity/Discuz.dart';
import 'package:discuz_flutter/entity/DiscuzError.dart';
import 'package:discuz_flutter/entity/DiscuzNotification.dart';
import 'package:discuz_flutter/entity/User.dart';
import 'package:discuz_flutter/generated/l10n.dart';
import 'package:discuz_flutter/provider/DiscuzAndUserNotifier.dart';
import 'package:discuz_flutter/screen/NullDiscuzScreen.dart';
import 'package:discuz_flutter/screen/NullUserScreen.dart';
import 'package:discuz_flutter/utility/NetworkUtils.dart';
import 'package:discuz_flutter/utility/PlatformAdaptiveWidgets.dart';
import 'package:discuz_flutter/widget/DiscuzNotificationWidget.dart';
import 'package:discuz_flutter/widget/ErrorCard.dart';
import 'package:discuz_flutter/widget/LoadingStateWidget.dart';
import 'package:easy_refresh/easy_refresh.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../utility/EasyRefreshUtils.dart';
import '../utility/MobileSignUtils.dart';
import '../utility/forum_error.dart';
import '../client/ForumInteractionClient.dart';
import '../client/MobileApiClient.dart';
import '../JsonResult/BaseVariableResult.dart';
import '../JsonResult/UserDiscuzNotificationResult.dart';
import '../provider/DiscuzNotificationProvider.dart';
import '../page/ViewThreadSliverPage.dart';
import '../page/forum_native_form_page.dart';
import 'EmptyListScreen.dart';

enum _NoticeFilter {
  all('all'),
  reply('mypost', 'post'),
  mention('mypost', 'at'),
  comment('mypost', 'pcomment'),
  rating('mypost', 'rate'),
  activity('mypost', 'activity'),
  friend('interactive', 'friend'),
  group('system', null, 'group'),
  system('system');

  const _NoticeFilter(this.view, [this.type, this.localType]);
  final String view;
  final String? type, localType;
  String label(S s) => switch (this) {
    all => s.forumAll,
    reply => s.noticeReplies,
    mention => s.noticeMentions,
    comment => s.noticeReviews,
    rating => s.noticeRatings,
    activity => s.noticeActivities,
    friend => s.friendRequests,
    group => s.communityGroups,
    system => s.noticeSystem,
  };
}

class NotificationScreen extends StatelessWidget {
  const NotificationScreen({this.onSelectTid, super.key});

  final ThreadSelectionCallback? onSelectTid;

  @override
  Widget build(BuildContext context) {
    final account = context.watch<DiscuzAndUserNotifier>();
    return NotificationStatefulWidget(
      key: ValueKey(account.sessionIdentity),
      onSelectTid: onSelectTid,
    );
  }
}

class NotificationStatefulWidget extends StatefulWidget {
  final ThreadSelectionCallback? onSelectTid;

  const NotificationStatefulWidget({this.onSelectTid, super.key});

  @override
  _NotificationState createState() => _NotificationState();
}

class _NotificationState extends State<NotificationStatefulWidget> {
  final _controller = EasyRefreshController();
  DiscuzError? _error;
  int _page = 1;
  int _rawCount = 0;
  bool _hasMore = true;
  int _generation = 0;
  int? _loading;
  _NoticeFilter _filter = _NoticeFilter.all;
  List<DiscuzNotification> _noteList = [];
  bool _isFirstLoading = true;
  bool _markingRead = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<IndicatorResult> _loadPage(
    Discuz discuz,
    User user, {
    bool refresh = false,
  }) async {
    final generation = _generation;
    final filter = _filter;
    if (_loading == generation || _markingRead) return IndicatorResult.fail;
    if (!refresh && !_hasMore) return IndicatorResult.noMore;
    final account = context.read<DiscuzAndUserNotifier>();
    final session = account.sessionIdentity;
    bool isCurrent() =>
        mounted &&
        generation == _generation &&
        identical(session, account.sessionIdentity);
    if (!identical(user, account.user)) return IndicatorResult.fail;
    _loading = generation;
    var page = refresh ? 1 : _page;
    var rawCount = refresh ? 0 : _rawCount;
    try {
      final dio = await NetworkUtils.getDioWithPersistCookieJar(user);
      final rows = <DiscuzNotification>[];
      late UserDiscuzNotificationResult response;
      late bool hasMore;
      DiscuzError? error;
      try {
        final client = MobileApiClient(dio, baseUrl: discuz.baseURL);
        do {
          if (!isCurrent()) return IndicatorResult.fail;
          response = await client.userNotificationResult(
            page,
            view: filter == _NoticeFilter.all ? null : filter.view,
            type: filter.type,
          );
          if (!isCurrent()) return IndicatorResult.fail;
          final variables = response.variables;
          error = EasyRefreshUtils.responseError(
            context,
            response,
            user,
            variables.member_uid,
          );
          if (error != null) break;
          final batch = variables.notificationList;
          rawCount += batch.length;
          final consumed = variables.perPage > 0
              ? page * variables.perPage
              : rawCount;
          hasMore =
              batch.isNotEmpty &&
              (variables.page == 0 || variables.page == page) &&
              consumed < variables.count;
          page++;
          rows.addAll(
            filter.localType == null
                ? batch
                : batch.where((item) => item.type == filter.localType),
          );
        } while (hasMore && rows.isEmpty && filter.localType != null);
      } finally {
        dio.close();
      }
      if (!isCurrent()) return IndicatorResult.fail;
      final variables = response.variables;
      setState(() {
        _error = error;
        _isFirstLoading = false;
        if (error == null) {
          final seen = refresh
              ? <int>{}
              : _noteList.map((row) => row.id).toSet();
          _noteList = [
            if (!refresh) ..._noteList,
            ...rows.where((row) => row.id <= 0 || seen.add(row.id)),
          ];
          _page = page;
          _rawCount = rawCount;
          _hasMore = hasMore;
        }
      });
      if (error != null) return IndicatorResult.fail;
      if (refresh && filter == _NoticeFilter.all && variables.member_uid == user.uid) {
        unawaited(ReplyMonitor.onRead(ReplyAlert(discuz.baseURL, user.uid)));
      }
      unawaited(
        MobileSignUtils.conductMobileSign(
          context,
          discuz,
          user,
          variables.formHash,
        ),
      );
      if (refresh) _controller.resetFooter();
      return refresh || _hasMore
          ? IndicatorResult.success
          : IndicatorResult.noMore;
    } catch (error) {
      if (!isCurrent()) return IndicatorResult.fail;
      setState(() {
        _error = EasyRefreshUtils.requestError(context, error);
        _isFirstLoading = false;
      });
      return IndicatorResult.fail;
    } finally {
      if (_loading == generation) _loading = null;
    }
  }

  Future<void> _markAllRead(Discuz discuz, User user) async {
    if (_markingRead) return;
    final account = context.read<DiscuzAndUserNotifier>();
    final session = account.sessionIdentity;
    bool current() => mounted && identical(session, account.sessionIdentity);
    final s = S.of(context);
    if (!await confirmForumChange(context, s.markAllNoticesRead, null) ||
        !current() ||
        _markingRead)
      return;
    setState(() {
      _markingRead = true;
      _generation++;
      _error = null;
    });
    try {
      final dio = await NetworkUtils.getDioWithPersistCookieJar(user);
      try {
        final counts = await ForumInteractionClient(dio, discuz.baseURL)
            .markAllNoticesRead(user.uid, () {
              if (!current())
                throw const ForumApiException('account_changed', '');
            });
        if (!mounted || !current()) return;
        unawaited(ReplyMonitor.onRead(ReplyAlert(discuz.baseURL, user.uid)));
        context.read<DiscuzNotificationProvider>().setNotificationCount(
          noticeFromJson(counts),
        );
        setState(() {
          for (final row in _noteList) {
            row.isNew = '0';
          }
          _isFirstLoading = false;
        });
      } finally {
        dio.close();
      }
    } catch (error) {
      if (current())
        setState(() => _error = forumRequestError(s, error, submitted: true));
    } finally {
      if (mounted) setState(() => _markingRead = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<DiscuzAndUserNotifier>(
      builder: (context, discuzAndUser, child) {
        if (discuzAndUser.discuz == null) {
          return NullDiscuzScreen();
        } else if (discuzAndUser.user == null) {
          return NullUserScreen();
        } else {
          return PlatformLiquidGlassPageBackdrop(
            child: Column(
              children: [
                SafeArea(
                  bottom: false,
                  child: Row(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            spacing: 8,
                            children: [
                              for (final item in _NoticeFilter.values)
                                PlatformChoiceChip(
                                  label: Text(item.label(S.of(context))),
                                  selected: item == _filter,
                                  onSelected: (_) {
                                    if (item == _filter || _markingRead) return;
                                    setState(() {
                                      _generation++;
                                      _filter = item;
                                      _page = 1;
                                      _rawCount = 0;
                                      _hasMore = true;
                                      _isFirstLoading = true;
                                      _error = null;
                                      _noteList = [];
                                    });
                                    unawaited(
                                      _loadPage(
                                        discuzAndUser.discuz!,
                                        discuzAndUser.user!,
                                        refresh: true,
                                      ),
                                    );
                                  },
                                ),
                            ],
                          ),
                        ),
                      ),
                      PlatformIconButton(
                        liquidGlassSymbol: 'checkmark.circle',
                        icon: Icon(
                          PlatformIcons(context).checkMarkCircled,
                          semanticLabel: S.of(context).markAllNoticesRead,
                        ),
                        onPressed: _markingRead
                            ? null
                            : () => _markAllRead(
                                discuzAndUser.discuz!,
                                discuzAndUser.user!,
                              ),
                      ),
                    ],
                  ),
                ),
                if (_error != null)
                  PlatformCard(
                    margin: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                    child: ErrorCard(
                      _error!,
                      () => _controller.callRefresh(),
                      errorType: _error!.errorType,
                    ),
                  ),
                Expanded(
                  child: getEasyRefreshWidget(
                    discuzAndUser.discuz!,
                    discuzAndUser.user!,
                  ),
                ),
              ],
            ),
          );
        }
      },
    );
  }

  Widget getEasyRefreshWidget(Discuz discuz, User user) {
    return withForumFeedFilters(discuz, user, (context, rules) {
      final muted = rules.map((rule) => rule['tid']).whereType<int>().toSet();
      final visibleNotes = muted.isEmpty
          ? _noteList
          : _noteList
                .where(
                  (row) => !muted.contains(
                    row.threadId ?? row.replyTarget(discuz)?.$1,
                  ),
                )
                .toList();
      return EasyRefresh(
        header: EasyRefreshUtils.i18nClassicHeader(context),
        footer: EasyRefreshUtils.i18nClassicFooter(context),
        refreshOnStart: true,
        controller: _controller,
        onRefresh: () => _loadPage(discuz, user, refresh: true),
        onLoad: () => _loadPage(discuz, user),
        child: CustomScrollView(
          slivers: [
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) => PlatformTextButton(
                  onPressed: () async {
                    await openCommunity(
                      context,
                      discuz,
                      CommunitySection.friendRequests,
                    );
                    if (mounted) await _loadPage(discuz, user, refresh: true);
                  },
                  child: Text(S.of(context).friendRequests),
                ),
                childCount: _filter == _NoticeFilter.friend ? 1 : 0,
              ),
            ),
            if (visibleNotes.isEmpty)
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _isFirstLoading
                      ? LoadingStateWidget(hintText: S.of(context).notification)
                      : EmptyListScreen(EmptyItemType.notification),
                  childCount: 1,
                ),
              ),
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) => DiscuzNotificationWidget(
                  discuz,
                  visibleNotes[index],
                  onSelectTid: widget.onSelectTid,
                  onOpenReply: (tid, pid) => pushDetailPage(
                    context,
                    platformPageRoute(
                      context: context,
                      builder: (_) => ViewThreadSliverPage(
                        discuz,
                        user,
                        tid,
                        initialPid: pid,
                      ),
                    ),
                  ),
                ),
                childCount: visibleNotes.length,
              ),
            ),
            const SliverSafeArea(
              top: false,
              left: false,
              right: false,
              sliver: SliverToBoxAdapter(),
            ),
          ],
        ),
      );
    });
  }
}
