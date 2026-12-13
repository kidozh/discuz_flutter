import '../utility/forum_feed_filters.dart';
import 'forum_feed_filters_page.dart';
import 'forum_community_page.dart';
import 'ForumListsPage.dart';

import 'dart:async';
import 'dart:developer';

import 'package:dio/dio.dart';
import 'package:discuz_flutter/JsonResult/DisplayForumResult.dart';
import 'package:discuz_flutter/client/MobileApiClient.dart';
import 'package:discuz_flutter/dao/FavoriteForumDao.dart';
import 'package:discuz_flutter/database/AppDatabase.dart';
import 'package:discuz_flutter/entity/Discuz.dart';
import 'package:discuz_flutter/entity/DiscuzError.dart';
import 'package:discuz_flutter/entity/FavoriteForumInDatabase.dart';
import 'package:discuz_flutter/entity/ForumThread.dart';
import 'package:discuz_flutter/entity/User.dart';
import 'package:discuz_flutter/entity/ViewHistory.dart';
import 'package:discuz_flutter/generated/l10n.dart';
import 'package:discuz_flutter/page/InternalWebviewBrowserPage.dart';
import 'package:discuz_flutter/page/PostThreadPage.dart';
import 'package:discuz_flutter/page/ViewThreadSliverPage.dart';
import 'package:discuz_flutter/provider/DiscuzAndUserNotifier.dart';
import 'package:discuz_flutter/provider/SelectedTidNotifierProvider.dart';
import 'package:discuz_flutter/utility/pane_navigation.dart';
import 'package:discuz_flutter/screen/EmptyListScreen.dart';
import 'package:discuz_flutter/utility/AppPlatformIcons.dart';
import 'package:discuz_flutter/utility/NetworkUtils.dart';
import 'package:discuz_flutter/utility/TwoPaneScaffold.dart';
import 'package:discuz_flutter/utility/TwoPaneUtils.dart';
import 'package:discuz_flutter/utility/URLUtils.dart';
import 'package:discuz_flutter/utility/UserPreferencesUtils.dart';
import 'package:discuz_flutter/utility/VibrationUtils.dart';
import 'package:discuz_flutter/widget/AppBannerAdWidget.dart';
import 'package:discuz_flutter/widget/AppPlatformSliverAppbar.dart';
import 'package:discuz_flutter/widget/DiscuzHtmlWidget.dart';
import 'package:discuz_flutter/widget/DiscuzNotificationAppbarIconWidget.dart';
import 'package:discuz_flutter/widget/ErrorCard.dart';
import 'package:discuz_flutter/widget/ForumThreadWidget.dart';
import 'package:discuz_flutter/widget/LoadingStateWidget.dart';
import 'package:easy_refresh/easy_refresh.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:discuz_flutter/utility/PlatformAdaptiveWidgets.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../provider/DiscuzNotificationProvider.dart';
import '../provider/UserPreferenceNotifierProvider.dart';
import '../screen/TwoPaneEmptyScreen.dart';
import '../utility/EasyRefreshUtils.dart';
import '../utility/discuz_json.dart';
import '../utility/forum_error.dart';
import '../utility/forum_board_redirect.dart';
import '../widget/classified_filter_fields.dart';
import '../widget/post_settings_sheet.dart';
import '../client/classified_filters.dart';
import '../client/discuz_web_client.dart';
import '../client/ForumInteractionClient.dart';
import '../client/favorite_sync.dart';
import 'SettingPage.dart';
import 'ModerateThreadPage.dart';
import 'forum_feature_links.dart';

class DisplayForumSliverPage extends StatelessWidget {
  late final Discuz discuz;
  late final User? user;
  int fid = 0;
  String? forumTitle = null;

  DisplayForumSliverPage(this.discuz, this.user, this.fid, {this.forumTitle});

  @override
  Widget build(BuildContext context) {
    // try ios
    return DisplayForumTwoPanePage(discuz, user, fid, forumTitle: forumTitle);
  }
}

class DisplayForumAltSliverPage extends StatelessWidget {
  late final Discuz discuz;
  late final User? user;
  int fid = 0;
  final ThreadSelectionCallback? onSelectTid;
  final ValueChanged<String>? onRedirect;
  String? forumTitle = null;

  DisplayForumAltSliverPage(
    this.discuz,
    this.user,
    this.fid, {
    this.onSelectTid,
    this.onRedirect,
    this.forumTitle,
  });

  @override
  Widget build(BuildContext context) {
    // try ios
    final account = context.watch<DiscuzAndUserNotifier>();
    final activeUser = account.userFor(discuz);
    return DisplayForumSliverStatefulWidget(
      discuz,
      activeUser,
      fid,
      key: ValueKey((
        discuz.baseURL,
        fid,
        activeUser?.uid,
        account.sessionIdentity,
      )),
      onSelectTid: this.onSelectTid,
      onRedirect: onRedirect,
      forumTitle: this.forumTitle,
    );
  }
}

class DisplayForumSliverStatefulWidget extends StatefulWidget {
  late final Discuz discuz;
  late final User? user;
  int fid = 0;

  final ThreadSelectionCallback? onSelectTid;
  final ValueChanged<String>? onRedirect;
  String? forumTitle = null;

  DisplayForumSliverStatefulWidget(
    this.discuz,
    this.user,
    this.fid, {
    super.key,
    this.onSelectTid,
    this.onRedirect,
    this.forumTitle,
  });

  @override
  _DisplayForumSliverState createState() {
    return _DisplayForumSliverState(
      this.discuz,
      this.user,
      this.fid,
      onSelectTid: this.onSelectTid,
      forumTitle: this.forumTitle,
    );
  }
}

class _DisplayForumSliverState extends State<DisplayForumSliverStatefulWidget> {
  DisplayForumResult _displayForumResult = DisplayForumResult();
  DiscuzError? _error;
  DisplayForumQuery _displayForumQuery = DisplayForumQuery();
  List<ForumThread> _forumThreadList = [];
  int _page = 1;
  bool _hasMore = true;
  bool _loading = false;
  bool _unlocking = false;
  bool _recentlyUnlocked = false;
  bool _openingBatchModeration = false;
  bool _openingComposer = false;
  int _requestId = 0;
  late final Object _session;
  Map<String, String>? _appliedQuery;

  late final Discuz discuz;
  late final User? user;
  int fid = 0;

  bool historySaved = false;

  final ThreadSelectionCallback? onSelectTid;
  String? forumTitle = null;

  _DisplayForumSliverState(
    this.discuz,
    this.user,
    this.fid, {
    required this.onSelectTid,
    this.forumTitle,
  });

  final _controller = EasyRefreshController();
  late Dio dio;
  late MobileApiClient client;
  bool _isFirstLoading = true;

  @override
  void initState() {
    super.initState();
    _session = context.read<DiscuzAndUserNotifier>().sessionIdentity;
    _loadClient();
    _loadFavoriteDao();
  }

  Future<void> _loadClient() async {
    dio = await NetworkUtils.getDioWithPersistCookieJar(
      user,
      guestForum: discuz.baseURL,
    );
    client = MobileApiClient(dio, baseUrl: discuz.baseURL);
  }

  Future<void> _loadFavoriteDao() async {
    FavoriteForumDao dao = await AppDatabase.getFavoriteForumDao();
    if (!mounted) return;
    setState(() {
      favoriteForumDao = dao;
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _changingFavorite = false;

  Future<void> _changeFavorite(bool add) async {
    if (_changingFavorite) return;
    final account = context.read<DiscuzAndUserNotifier>();
    bool current() => mounted && identical(_session, account.sessionIdentity);
    final uid = user?.uid ?? 0;
    setState(() => _changingFavorite = true);
    Dio? requestDio;
    try {
      final dao = await AppDatabase.getFavoriteForumDao();
      if (!current()) return;
      final previous = dao.getFavoriteForumByFid(fid, discuz, uid: uid);
      if (add == (previous != null)) return;
      final variables = _displayForumResult.discuzIndexVariables;
      var favid = -1;
      if (user != null && (add || (previous?.favid ?? -1) >= 0)) {
        if (variables.member_uid != uid) {
          throw const ForumApiException('not_loggedin', '', fromForum: true);
        }
        final activeDio = requestDio = await NetworkUtils.getDioWithPersistCookieJar(user);
        favid = await changeServerFavorite(
          ForumInteractionClient(activeDio, discuz.baseURL),
          useMobileFavorite: discuz.apiVersion >= 5,
          uid: uid,
          threads: false,
          target: fid,
          add: add,
          formhash: variables.formHash,
          isCurrent: current,
        );
      }
      if (!current()) return;
      final latest = dao.getFavoriteForumByFid(fid, discuz, uid: uid);
      if (add && latest == null) {
        await dao.insertFavoriteForum(FavoriteForumInDatabase(
          favid,
          uid,
          fid,
          'fid',
          variables.forum.name,
          variables.forum.description,
          DateTime.now(),
          discuz,
        ));
      } else if (!add && latest != null) {
        await dao.removeFavoriteForum(latest);
      }
    } catch (e) {
      if (current()) {
        EasyLoading.showError(forumRequestError(S.of(context), e).content);
      }
    } finally {
      requestDio?.close();
      if (mounted) setState(() => _changingFavorite = false);
    }
  }

  Future<void> _saveViewHistory(ForumDetail forumDetail) async {
    // check if needed
    bool allowViewHistory =
        await UserPreferencesUtils.getRecordHistoryEnabled();
    final dao = await AppDatabase.getViewHistoryDao();
    if (!allowViewHistory) {
      historySaved = true;
      return;
    } else {
      ViewHistory? viewHistory = dao.forumExistInDatabase(discuz, fid);
      print("Found forum $viewHistory");
      if (viewHistory == null &&
          mounted &&
          (forumDetail.description.trim().isNotEmpty ||
              forumDetail.rules.trim().isNotEmpty)) {
        // show rule
        _showInformationBottomSheet(context);
      }
    }

    ViewHistory insertViewHistory = ViewHistory(
      forumDetail.name,
      forumDetail.description,
      forumDetail.rules,
      "forum",
      forumDetail.fid,
      "",
      0,
      discuz,
      DateTime.now(),
    );
    int primaryKey = await dao.insertViewHistory(insertViewHistory);
    print("save history with primary key ${primaryKey}");
    historySaved = true;
  }

  Future<IndicatorResult> _loadForumContent({
    bool refresh = false,
    bool filterChanged = false,
  }) async {
    if (_loading && !filterChanged) return IndicatorResult.fail;
    if (!refresh && !_hasMore) return IndicatorResult.noMore;
    final request = ++_requestId;
    _loading = true;
    final page = refresh ? 1 : _page;
    final query = !refresh && _appliedQuery != null
        ? _appliedQuery!
        : _displayForumQuery.generateForumQueriesMap();
    final account = context.read<DiscuzAndUserNotifier>();
    final currentUser = user;
    bool isCurrent() =>
        mounted &&
        request == _requestId &&
        identical(_session, account.sessionIdentity);
    try {
      final dio = await NetworkUtils.getDioWithPersistCookieJar(
        currentUser,
        guestForum: discuz.baseURL,
      );
      final DisplayForumResult response;
      try {
        response = query.keys.any((key) => key.startsWith('searchoption['))
            ? await ClassifiedFilters(
                DiscuzWebClient(ForumInteractionClient(dio, discuz.baseURL)),
              ).display(fid, page, query)
            : await MobileApiClient(
                dio,
                baseUrl: discuz.baseURL,
              ).displayForumResult(fid.toString(), page, query);
      } finally {
        dio.close();
      }
      if (!isCurrent()) return IndicatorResult.fail;
      final variables = response.discuzIndexVariables;
      final board = variables.forum;
      if (page == 1 &&
          !_recentlyUnlocked &&
          board.password == '1' &&
          !board.threadCountReported &&
          variables.forumThreadList.isEmpty &&
          response.errorResult == null) {
        throw const ForumApiException(
          'forum_passwd_required',
          '',
          fromForum: true,
        );
      }
      final error = EasyRefreshUtils.responseError(
        context,
        response,
        currentUser,
        variables.member_uid,
      );
      if (error == null &&
          widget.onRedirect != null &&
          board.redirectURL.trim().isNotEmpty) {
        widget.onRedirect!(board.redirectURL);
        return IndicatorResult.noMore;
      }
      setState(() {
        _error = error;
        _isFirstLoading = false;
        if (error == null) {
          final threads = variables.forumThreadList;
          _displayForumResult = response;
          _forumThreadList = page == 1
              ? threads
              : [..._forumThreadList, ...threads];
          _page = page + 1;
          _appliedQuery = query;
          final total = variables.forum.getThreadCount();
          _hasMore =
              threads.isNotEmpty &&
              (total <= 0 || _forumThreadList.length < total);
        }
      });
      if (error != null) return IndicatorResult.fail;

      if (page == 1 && !historySaved) {
        historySaved = true;
        unawaited(
          _saveViewHistory(variables.forum).catchError((Object error) {
            historySaved = false;
            log('Unable to save forum history: $error');
          }),
        );
      }
      if (discuz.isSameSite(account.discuz)) {
        context.read<DiscuzNotificationProvider>().setNotificationCount(
          variables.noticeCount,
        );
      }
      if (refresh) _controller.resetFooter();
      return refresh || _hasMore
          ? IndicatorResult.success
          : IndicatorResult.noMore;
    } catch (error) {
      if (!isCurrent()) return IndicatorResult.fail;
      VibrationUtils.vibrateErrorIfPossible();
      setState(() {
        _isFirstLoading = false;
        _error = EasyRefreshUtils.requestError(context, error);
      });
      return IndicatorResult.fail;
    } finally {
      if (request == _requestId) _loading = false;
    }
  }

  Future<void> _unlockBoard() async {
    if (_unlocking) return;
    final account = context.read<DiscuzAndUserNotifier>();
    bool isCurrent() => mounted && identical(_session, account.sessionIdentity);
    if (!isCurrent()) return;
    setState(() => _unlocking = true);
    var candidate = '';
    final strings = S.of(context);
    try {
      final password = await showPostSettingsSheet<String>(context, (sheet) {
        void submit(String value) {
          if (value.isNotEmpty) Navigator.pop(sheet, value);
        }

        return PostSettingsSheet(
          title: strings.boardUnlock,
          hasSave: true,
          onSave: () => submit(candidate),
          children: [
            Text(strings.boardPasswordPrompt),
            const SizedBox(height: 8),
            PlatformTextField(
              autofocus: true,
              obscureText: true,
              textInputAction: TextInputAction.done,
              autocorrect: false,
              hintText: strings.boardPasswordInput,
              onChanged: (value) => candidate = value,
              onSubmitted: submit,
            ),
          ],
        );
      });
      if (!isCurrent() || password == null || password.isEmpty) return;
      final dio = await NetworkUtils.getDioWithPersistCookieJar(
        user,
        guestForum: discuz.baseURL,
      );
      try {
        if (!isCurrent()) return;
        final result = await ForumInteractionClient(
          dio,
          discuz.baseURL,
        ).request('forumdisplay', {'fid': fid}, body: {'pw': password});
        result.requireSuccess({'forum_passwd_correct'});
      } finally {
        dio.close();
      }
      if (isCurrent()) {
        _recentlyUnlocked = true;
        await _loadForumContent(refresh: true, filterChanged: true);
      }
    } on ForumApiException catch (error) {
      if (!isCurrent()) return;
      setState(
        () => _error = DiscuzError(
          'forum_passwd_required',
          forumMessageKey(error.code) == 'forum_passwd_incorrect'
              ? strings.boardPasswordWrong
              : strings.boardPasswordPrompt,
        ),
      );
    } on DioException catch (error) {
      if (isCurrent())
        setState(
          () => _error = DiscuzError(
            'forum_passwd_required',
            forumRequestError(strings, error).content,
          ),
        );
    } finally {
      if (mounted) setState(() => _unlocking = false);
    }
  }

  FavoriteForumDao? favoriteForumDao;

  Future<void> _openBatchModeration(User moderator) async {
    if (_openingBatchModeration) return;
    final account = context.read<DiscuzAndUserNotifier>();
    bool current() => mounted && identical(_session, account.sessionIdentity);
    final variables = _displayForumResult.discuzIndexVariables;
    final limit = int.tryParse(variables.tpp) ?? 0;
    final threads = <int, ForumThread>{};
    final visible = List<ForumThread>.of(_forumThreadList);
    _openingBatchModeration = true;
    Dio? requestDio;
    try {
      for (final thread in visible) {
        if (!current()) return;
        final id = int.tryParse(thread.tid) ?? 0;
        if (id <= 0) continue;
        // Announcements and cross-board sticky threads can appear in this list.
        if ((int.tryParse(thread.displayOrder) ?? 0) > 1) {
          requestDio ??= await NetworkUtils.getDioWithPersistCookieJar(moderator);
          if (!current()) return;
          try {
            await loadModerationScope(
              ForumInteractionClient(requestDio, discuz.baseURL),
              tid: id,
              uid: moderator.uid,
              expectedForum: fid,
            );
          } on ForumApiException {
            continue;
          }
        }
        threads[id] = thread;
      }
      if (!current()) return;
      final s = S.of(context);
      if (threads.isEmpty) {
        EasyLoading.showInfo(s.forumContentUnavailable);
        return;
      }
      final selected = <int>{};
      final ids = await showPostSettingsSheet<List<int>>(
        context,
        (_) => StatefulBuilder(
          builder: (sheet, update) => PostSettingsSheet(
            title: s.batchModeration,
            hasSave: true,
            onSave: selected.isEmpty
                ? null
                : () => Navigator.pop(sheet, selected.toList()),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Text(limit > 0
                    ? s.modSelectionLimit(selected.length, limit)
                    : s.modSelected(selected.length)),
              ),
              for (final entry in threads.entries)
                PlatformListTile(
                  title: Text(entry.value.decodedSubject),
                  selected: selected.contains(entry.key),
                  trailing: selected.contains(entry.key)
                      ? Icon(PlatformIcons(sheet).checkMark)
                      : null,
                  onTap: selected.contains(entry.key) ||
                          limit == 0 ||
                          selected.length < limit
                      ? () => update(() {
                          if (!selected.remove(entry.key)) {
                            selected.add(entry.key);
                          }
                        })
                      : null,
                ),
            ],
          ),
        ),
      );
      if (ids == null || !current()) return;
      final threadTypes = variables.getThreadType();
      final changed = await pushDetailPage<bool>(
        context,
        platformPageRoute(
          context: context,
          iosTitle: s.batchModeration,
          builder: (_) => ModerateThreadPage.batch(
            discuz: discuz,
            user: moderator,
            boardId: fid,
            batchIds: ids,
            boardTypes: threadTypes.idNameMap,
            boardTypeRequired: threadTypes.typeRequired(),
          ),
        ),
      );
      if (changed == true && current()) await _controller.callRefresh();
    } catch (e) {
      if (current()) {
        EasyLoading.showError(forumRequestError(S.of(context), e).content);
      }
    } finally {
      requestDio?.close();
      _openingBatchModeration = false;
    }
  }

  @override
  Widget build(BuildContext context) =>
      withForumFeedFilters(discuz, user, (context, rules) {
        final visibleThreads = _forumThreadList.where(
          (thread) => !hidesForumThread(rules, thread.getTid(), thread.decodedSubject,
              fid: fid, excerpt: thread.message),
        ).toList();
        return _buildForum(context, visibleThreads);
      });

  Widget _buildForum(BuildContext context, List<ForumThread> visibleThreads) {
    ModalRoute<Object?>? route = ModalRoute.of(context);
    final favoriteForumInDatabase = favoriteForumDao?.getFavoriteForumByFid(
      fid,
      discuz,
      uid: user?.uid ?? 0,
    );
    final hasUser = user != null;

    final adaptiveAppBar = PlatformAppBar(
      //middle: Text(S.of(context).forumDisplayTitle),
      trailingActions: [
        if (hasDiscuzNotification(context))
          buildDiscuzNotificationAppbarIcon(context),
        if (favoriteForumDao != null)
          PlatformIconButton(
            liquidGlassSymbol: favoriteForumInDatabase == null
                ? 'heart'
                : 'heart.fill',
            icon: Icon(
              favoriteForumInDatabase == null
                  ? PlatformIcons(context).favoriteOutline
                  : PlatformIcons(context).favoriteSolid,
              size: 24,
              color: favoriteForumInDatabase == null
                  ? null
                  : Theme.of(context).colorScheme.primary,
              semanticLabel: favoriteForumInDatabase == null
                  ? S.of(context).favoriteIconTooltip
                  : S.of(context).unfavoriteIconTooltip,
            ),
            onPressed: () async {
              VibrationUtils.vibrateWithClickIfPossible();
              if (favoriteForumInDatabase == null) {
                await _changeFavorite(true);
              } else {
                await _changeFavorite(false);
              }
            },
          ),
        if (hasUser)
          PlatformIconButton(
            liquidGlassSymbol: 'plus.circle',
            icon: Icon(
              AppPlatformIcons(context).publishPostOutlined,
              size: 24,
              semanticLabel: S.of(context).postThread,
            ),
            onPressed: () async {
              if (_openingComposer) return;
              if (_displayForumResult.discuzIndexVariables.forum.fid != 0) {
                VibrationUtils.vibrateWithClickIfPossible();
                _openingComposer = true;
                try {
                  await openForumPostComposer(context, discuz, fid);
                } finally {
                  _openingComposer = false;
                }
              } else {
                EasyLoading.showInfo(S.of(context).loading);
              }
            },
          ),
        PlatformPopupMenu(
          icon: Icon(PlatformIcons(context).ellipsis, size: 24),
          options: [
            PopupMenuOption(
              label: S.of(context).forumSubBoards,
              onTap: (_) => Navigator.push(
                context,
                platformPageRoute(
                  context: context,
                  builder: (_) => ForumListsPage(
                    discuz: discuz,
                    user: context.read<DiscuzAndUserNotifier>().userFor(discuz),
                    fid: fid,
                    directory: ForumDirectory.subBoards,
                  ),
                ),
              ),
            ),
            PopupMenuOption(
              label: S.of(context).forumInformation,
              onTap: (option) {
                VibrationUtils.vibrateWithClickIfPossible();
                _showInformationBottomSheet(context);
              },
            ),
            PopupMenuOption(
              label: S.of(context).forumSortPosts,
              onTap: (option) {
                VibrationUtils.vibrateWithClickIfPossible();
                _showForumFilterBottomSheet(context);
              },
            ),
            if (user != null &&
                _displayForumResult.discuzIndexVariables.member_uid == user!.uid &&
                _displayForumResult.discuzIndexVariables.isModerator > 0 &&
                _forumThreadList.isNotEmpty)
              PopupMenuOption(
                label: S.of(context).batchModeration,
                onTap: (_) => _openBatchModeration(user!),
              ),
            if (user != null &&
                _displayForumResult.discuzIndexVariables.member_uid == user!.uid &&
                _displayForumResult.discuzIndexVariables.isModerator > 0)
              PopupMenuOption(
                label: S.of(context).forumModerationCenter,
                onTap: (_) => openForumModeration(context, discuz, user!, fid),
              ),
            if (fid > 0)
              PopupMenuOption(
                label: S.of(context).forumContentFilters,
                onTap: (_) => Navigator.push(
                  context,
                  platformPageRoute(
                    context: context,
                    builder: (_) => ForumFeedFiltersPage(
                      discuz, fid: fid,
                      board: _displayForumResult.discuzIndexVariables.forum.name,
                    ),
                  ),
                ),
              ),
            if (fid > 0)
              PopupMenuOption(
                label: S.of(context).communityRss,
                onTap: (_) => copyForumRss(context, discuz, fid),
              ),
            PopupMenuOption(
              label: S.of(context).openViaInternalBrowser,
              onTap: (option) {
                VibrationUtils.vibrateWithClickIfPossible();
                Navigator.push(
                  context,
                  platformPageRoute(
                    context: context,
                    iosTitle: S.of(context).openViaInternalBrowser,
                    builder: (context) => InternalWebviewBrowserPage(
                      discuz,
                      user,
                      URLUtils.getForumDisplayURL(discuz, fid),
                    ),
                  ),
                );
              },
            ),
            PopupMenuOption(
              label: S.of(context).share,
              onTap: (option) {
                VibrationUtils.vibrateWithClickIfPossible();
                Share.share(
                  URLUtils.getForumDisplayURL(discuz, fid),
                  subject: _displayForumResult.discuzIndexVariables.forum.name,
                );
              },
            ),
            PopupMenuOption(
              label: S.of(context).settings,
              onTap: (option) async {
                VibrationUtils.vibrateWithClickIfPossible();
                await pushDetailPage(
                  context,
                  platformPageRoute(
                    iosTitle: S.of(context).settings,
                    context: context,
                    builder: (context) => SettingPage(),
                  ),
                );
              },
            ),
          ],
        ),
      ],
      title: Text(
        context
                .watch<UserPreferenceNotifierProvider>()
                .forumDisplay
                .showForumName
            ? (_displayForumResult.discuzIndexVariables.forum.name.isEmpty
                  ? widget.forumTitle ?? S.of(context).appName
                  : _displayForumResult.discuzIndexVariables.forum.name)
            : S.of(context).appName,
        overflow: TextOverflow.ellipsis,
      ),
      backgroundColor: Theme.of(context).navigationBarTheme.backgroundColor
          ?.withOpacity(0.5),
      cupertino: (context, platform) => CupertinoNavigationBarData(
        previousPageTitle:
            !context
                .watch<UserPreferenceNotifierProvider>()
                .forumDisplay
                .showForumName
            ? ''
            : (route != null &&
                  route is CupertinoPageRoute<dynamic> &&
                  route.previousTitle.value != null)
            ? route.previousTitle.value
            : Provider.of<DiscuzAndUserNotifier>(
                context,
                listen: false,
              ).discuz?.siteName,
      ),
    );

    final error = _error;
    final boardLocked =
        error != null &&
        const {
          'forum_passwd',
          'forum_passwd_required',
          'forum_passwd_incorrect',
        }.contains(forumMessageKey(error.key));
    return PlatformScaffold(
      body: EasyRefresh(
        controller: _controller,
        header: EasyRefreshUtils.i18nClassicHeader(
          context,
          position: IndicatorPosition.locator,
          safeArea: false,
        ),
        footer: EasyRefreshUtils.i18nClassicFooter(context),
        refreshOnStart: true,
        onRefresh: () => _loadForumContent(refresh: true),
        onLoad: boardLocked ? null : _loadForumContent,
        child: CustomScrollView(
          slivers: <Widget>[
            AppPlatformSliverAppBar(
              title: adaptiveAppBar.title,
              leading: adaptiveAppBar.leading,
              pinned: true,
              actions: adaptiveAppBar.trailingActions,
              previousPageTitle: adaptiveAppBar.cupertino
                  ?.call(context, platform(context))
                  .previousPageTitle,
            ),
            const HeaderLocator.sliver(),
            if (error != null)
              SliverToBoxAdapter(
                child: boardLocked
                    ? ErrorCard(
                        error,
                        _unlocking ? null : _unlockBoard,
                        largeSize: false,
                        icon: PlatformIcons(context).secure,
                        actionLabel: S.of(context).boardUnlock,
                      )
                    : ErrorCard(
                        error,
                        () => _controller.callRefresh(),
                        webpageUrl: URLUtils.getForumDisplayURL(discuz, fid),
                      ),
              ),
            // check with sub forum
            if (!boardLocked &&
                _displayForumResult
                    .discuzIndexVariables
                    .subForumList
                    .isNotEmpty)
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    var subForum = _displayForumResult
                        .discuzIndexVariables
                        .subForumList[index];
                    return PlatformCard(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      elevation: 4,
                      child: PlatformListTile(
                        title: Text(
                          subForum.name,
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSecondaryContainer,
                          ),
                        ),
                        leading: Icon(
                          AppPlatformIcons(context).forumOutlined,
                          color: Theme.of(context)
                              .colorScheme
                              .onSecondaryContainer,
                        ),
                        trailing: Icon(
                          AppPlatformIcons(context).goToSolid,
                          color: Theme.of(context)
                              .colorScheme
                              .onSecondaryContainer,
                        ),
                        onTap: () async {
                          VibrationUtils.vibrateWithClickIfPossible();
                          await Navigator.push(
                            context,
                            platformPageRoute(
                              context: context,
                              iosTitle: subForum.name,
                              builder: (context) => DisplayForumTwoPanePage(
                                discuz,
                                user,
                                subForum.fid,
                                forumTitle: subForum.name,
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  },
                  childCount: _displayForumResult
                      .discuzIndexVariables
                      .subForumList
                      .length,
                ),
              ),
            if (!boardLocked && visibleThreads.isEmpty)
              SliverList(
                delegate: SliverChildBuilderDelegate((context, index) {
                  return _isFirstLoading
                      ? LoadingStateWidget(hintText: forumTitle)
                      : EmptyListScreen(EmptyItemType.thread);
                }, childCount: 1),
              ),

            if (!boardLocked &&
                _displayForumResult.discuzIndexVariables.forum.pictureMode)
              SliverPadding(
                padding: const EdgeInsets.all(10),
                sliver: SliverGrid.builder(
                  key: const ValueKey('forum-cover-grid'),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 240,
                    mainAxisExtent: 184,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                  ),
                  itemCount: visibleThreads.length,
                  itemBuilder: (context, index) => ForumThreadWidget(
                    discuz,
                    user,
                    visibleThreads[index],
                    _displayForumResult.discuzIndexVariables.threadType,
                    onSelectTid,
                    pictureTile: true,
                  ),
                ),
              )
            else if (!boardLocked)
              SliverList(
                delegate: SliverChildBuilderDelegate((context, index) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ForumThreadWidget(
                        discuz,
                        user,
                        visibleThreads[index],
                        _displayForumResult.discuzIndexVariables.threadType,
                        onSelectTid,
                        afterTid: index < visibleThreads.length - 1
                            ? visibleThreads[index + 1].getTid()
                            : null,
                      ),
                      if (index % 15 == 0 && index != 0)
                        Consumer<UserPreferenceNotifierProvider>(
                          builder: (context, value, child) {
                            if (value.signature.includesApp && index > 10) {
                              return Container();
                            } else {
                              return const AppBannerAdWidget();
                            }
                          },
                        ),
                    ],
                  );
                }, childCount: visibleThreads.length),
              ),
          ],
        ),
      ),
    );
  }

  void _showInformationBottomSheet(BuildContext context) {
    showPlatformModalSheet(
      //isScrollControlled: false,
      context: context,
      builder: (context) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.65,
          ),
          color: usesLiquidGlass(context)
              ? Colors.transparent
              : Theme.of(context).colorScheme.surface,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.max,
              children: [
                Row(
                  children: [
                    Padding(
                      padding: EdgeInsets.all(8.0),
                      child: Icon(
                        PlatformIcons(context).document,
                        color: Colors.blue,
                      ),
                    ),
                    Expanded(
                      child: DiscuzHtmlWidget(
                        discuz,
                        _displayForumResult
                            .discuzIndexVariables
                            .forum
                            .description,
                      ),
                    ),
                  ],
                ),
                Divider(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.start,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(
                        vertical: 16,
                        horizontal: 8,
                      ),
                      child: Icon(
                        PlatformIcons(context).rule,
                        color: Colors.redAccent,
                      ),
                    ),
                    Expanded(
                      child: DiscuzHtmlWidget(
                        discuz,
                        _displayForumResult.discuzIndexVariables.forum.rules,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showForumFilterBottomSheet(BuildContext context) {
    final sortConfig = _displayForumResult.discuzIndexVariables.threadSorts;
    final categories = discuzMap(sortConfig['types']);
    final defaultSort = discuzInt(sortConfig['defaultshow']);
    List<ThreadTypeInfo> threadTypeList = [];
    if (_displayForumResult.discuzIndexVariables.threadType != null) {
      ThreadType threadType =
          _displayForumResult.discuzIndexVariables.threadType!;
      threadTypeList = threadType.getThreadTypeList();
    }
    final previousQuery = _displayForumQuery.generateForumQueriesMap();
    showPlatformModalSheet(
      context: context,
      material: const MaterialModalSheetData(isScrollControlled: false),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setModalState) {
            final colors = Theme.of(context).colorScheme;
            final sortId = _displayForumQuery.sortId ?? defaultSort;

            Widget filterSection(
              IconData icon,
              String title,
              List<Widget> options,
            ) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: colors.primaryContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            icon,
                            size: 18,
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            title,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  color: colors.onSurface,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      alignment: WrapAlignment.start,
                      spacing: 8,
                      runSpacing: 8,
                      children: options,
                    ),
                  ],
                ),
              );
            }

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: PlatformTextButton(
                    onPressed: () => Navigator.pop(sheetContext),
                    child: Text(S.of(context).forumConfirm),
                  ),
                ),
                if (categories.isNotEmpty) ...[
                  filterSection(
                    PlatformIcons(context).category,
                    S.of(context).specialClassified,
                    [
                      PlatformChoiceChip(
                        label: Text(S.of(context).forumFilterStatusAll),
                        selected: sortId == 0,
                        onSelected: (_) => setModalState(
                          () => _displayForumQuery.setSortId(0),
                        ),
                      ),
                      for (final category in categories.entries)
                        if (discuzInt(category.key) > 0)
                          PlatformChoiceChip(
                            label: Text(discuzString(category.value)),
                            selected: sortId == discuzInt(category.key),
                            onSelected: (selected) => setModalState(
                              () => _displayForumQuery.setSortId(
                                selected ? discuzInt(category.key) : 0,
                              ),
                            ),
                          ),
                    ],
                  ),
                  if (sortId > 0 && categories.containsKey('$sortId'))
                    ClassifiedFilterFields(
                      key: ValueKey(sortId),
                      discuz: discuz,
                      user: user,
                      fid: fid,
                      sortId: sortId,
                      selection: _displayForumQuery.classifiedSelection,
                      onChanged: (values) {
                        _displayForumQuery.sortId = sortId;
                        _displayForumQuery.classifiedQuery = values;
                      },
                    ),
                ],
                if (threadTypeList.isNotEmpty)
                  filterSection(
                    PlatformIcons(context).category,
                    S.of(context).forumFilterTypeIdTitle,
                    [
                      for (final threadTypeInfo in threadTypeList)
                        PlatformChoiceChip(
                          label: Text(threadTypeInfo.typeName),
                          selected:
                              _displayForumQuery.typeId ==
                              threadTypeInfo.typeId,
                          onSelected: (selected) {
                            VibrationUtils.vibrateWithClickIfPossible();
                            setModalState(
                              () => _displayForumQuery.setTypeId(
                                threadTypeInfo.typeId,
                                selected,
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                filterSection(
                  PlatformIcons(context).sort,
                  S.of(context).forumFilterSortByTitle,
                  [
                    PlatformChoiceChip(
                      label: Text(S.of(context).forumDefaultSort),
                      selected: _displayForumQuery.orderBy.isEmpty,
                      onSelected: (_) => setModalState(
                        () => _displayForumQuery.setOrderBy('', true),
                      ),
                    ),
                    PlatformChoiceChip(
                      label: Text(S.of(context).forumFilterSortByLastPost),
                      selected: _displayForumQuery.orderBy == "lastpost",
                      onSelected: (_) {
                        VibrationUtils.vibrateWithClickIfPossible();
                        setModalState(
                          () => _displayForumQuery.setOrderBy("lastpost", true),
                        );
                      },
                    ),
                    PlatformChoiceChip(
                      label: Text(S.of(context).forumFilterSortByNewPost),
                      selected: _displayForumQuery.orderBy == "dateline",
                      onSelected: (selected) {
                        VibrationUtils.vibrateWithClickIfPossible();
                        setModalState(
                          () => _displayForumQuery.setOrderBy(
                            "dateline",
                            selected,
                          ),
                        );
                      },
                    ),
                    PlatformChoiceChip(
                      label: Text(S.of(context).forumFilterSortByView),
                      selected: _displayForumQuery.orderBy == "views",
                      onSelected: (selected) {
                        VibrationUtils.vibrateWithClickIfPossible();
                        setModalState(
                          () =>
                              _displayForumQuery.setOrderBy("views", selected),
                        );
                      },
                    ),
                    PlatformChoiceChip(
                      label: Text(S.of(context).forumFilterSortByHeat),
                      selected: _displayForumQuery.orderBy == "heats",
                      onSelected: (selected) {
                        VibrationUtils.vibrateWithClickIfPossible();
                        setModalState(
                          () =>
                              _displayForumQuery.setOrderBy("heats", selected),
                        );
                      },
                    ),
                    for (final (order, label) in [
                      ('replies', S.of(context).forumFilterSortByReplies),
                      (
                        'recommends',
                        S.of(context).forumFilterSortByRecommendations,
                      ),
                    ])
                      PlatformChoiceChip(
                        label: Text(label),
                        selected: _displayForumQuery.orderBy == order,
                        onSelected: (selected) {
                          VibrationUtils.vibrateWithClickIfPossible();
                          setModalState(
                            () => _displayForumQuery.setOrderBy(order, selected),
                          );
                        },
                      ),
                  ],
                ),
                filterSection(
                  PlatformIcons(context).category,
                  S.of(context).forumFilterSpecialTypeTitle,
                  [
                    PlatformChoiceChip(
                      label: Text(S.of(context).forumTradeThreads),
                      selected: _displayForumQuery.specialType == 'trade',
                      onSelected: (selected) => setModalState(
                        () => _displayForumQuery.setSpecialType('trade', selected),
                      ),
                    ),
                    PlatformChoiceChip(
                      label: Text(S.of(context).forumFilterSpecialTypePoll),
                      selected: _displayForumQuery.specialType == "poll",
                      onSelected: (selected) {
                        VibrationUtils.vibrateWithClickIfPossible();
                        setModalState(
                          () => _displayForumQuery.setSpecialType(
                            "poll",
                            selected,
                          ),
                        );
                      },
                    ),
                    PlatformChoiceChip(
                      label: Text(S.of(context).forumFilterSpecialTypeDebate),
                      selected: _displayForumQuery.specialType == "debate",
                      onSelected: (selected) {
                        VibrationUtils.vibrateWithClickIfPossible();
                        setModalState(
                          () => _displayForumQuery.setSpecialType(
                            "debate",
                            selected,
                          ),
                        );
                      },
                    ),
                    PlatformChoiceChip(
                      label: Text(S.of(context).forumFilterSpecialTypeActivity),
                      selected: _displayForumQuery.specialType == "activity",
                      onSelected: (selected) {
                        VibrationUtils.vibrateWithClickIfPossible();
                        setModalState(
                          () => _displayForumQuery.setSpecialType(
                            "activity",
                            selected,
                          ),
                        );
                      },
                    ),
                    PlatformChoiceChip(
                      label: Text(S.of(context).specialReward),
                      selected: _displayForumQuery.specialType == 'reward',
                      onSelected: (selected) => setModalState(
                        () => _displayForumQuery.setSpecialType('reward', selected),
                      ),
                    ),
                  ],
                ),
                if (_displayForumQuery.specialType == 'reward')
                  filterSection(
                    PlatformIcons(context).checkMarkCircled,
                    S.of(context).forumRewardStatus,
                    [
                      for (final (value, title) in [
                        (0, S.of(context).forumAll),
                        (1, S.of(context).forumRewardUnsolved),
                        (2, S.of(context).forumRewardSolved),
                      ])
                        PlatformChoiceChip(
                          label: Text(title),
                          selected: _displayForumQuery.rewardStatus == value,
                          onSelected: (selected) => setModalState(
                            () => _displayForumQuery.rewardStatus = selected ? value : 0,
                          ),
                        ),
                    ],
                  ),
                filterSection(
                  PlatformIcons(context).timeout,
                  S.of(context).forumFilterTimeTitle,
                  [
                    PlatformChoiceChip(
                      label: Text(S.of(context).forumFilterTimeToday),
                      selected: _displayForumQuery.dateline == 86400,
                      onSelected: (selected) {
                        VibrationUtils.vibrateWithClickIfPossible();
                        setModalState(
                          () => _displayForumQuery.setDateline(86400, selected),
                        );
                      },
                    ),
                    PlatformChoiceChip(
                      label: Text(S.of(context).forumFilterTimeThisWeek),
                      selected: _displayForumQuery.dateline == 604800,
                      onSelected: (selected) {
                        VibrationUtils.vibrateWithClickIfPossible();
                        setModalState(
                          () =>
                              _displayForumQuery.setDateline(604800, selected),
                        );
                      },
                    ),
                    PlatformChoiceChip(
                      label: Text(S.of(context).forumFilterTimeThisMonth),
                      selected: _displayForumQuery.dateline == 2592000,
                      onSelected: (selected) {
                        VibrationUtils.vibrateWithClickIfPossible();
                        setModalState(
                          () =>
                              _displayForumQuery.setDateline(2592000, selected),
                        );
                      },
                    ),
                    PlatformChoiceChip(
                      label: Text(S.of(context).forumFilterTimeThisQuarter),
                      selected: _displayForumQuery.dateline == 7948800,
                      onSelected: (selected) {
                        VibrationUtils.vibrateWithClickIfPossible();
                        setModalState(
                          () =>
                              _displayForumQuery.setDateline(7948800, selected),
                        );
                      },
                    ),
                    PlatformChoiceChip(
                      label: Text(S.of(context).forumFilterTimeThisYear),
                      selected: _displayForumQuery.dateline == 31536000,
                      onSelected: (selected) {
                        VibrationUtils.vibrateWithClickIfPossible();
                        setModalState(
                          () => _displayForumQuery.setDateline(
                            31536000,
                            selected,
                          ),
                        );
                      },
                    ),
                  ],
                ),
                filterSection(
                  PlatformIcons(context).flame,
                  S.of(context).forumFilterStatusTitle,
                  [
                    PlatformChoiceChip(
                      avatar: Icon(PlatformIcons(context).verified),
                      label: Text(S.of(context).forumFilterStatusDigest),
                      selected: _displayForumQuery.filter == "digest",
                      onSelected: (selected) {
                        VibrationUtils.vibrateWithClickIfPossible();
                        setModalState(
                          () => _displayForumQuery.setDigest(selected),
                        );
                      },
                    ),
                    PlatformChoiceChip(
                      avatar: Icon(PlatformIcons(context).flame),
                      label: Text(S.of(context).forumFilterStatusHot),
                      selected: _displayForumQuery.filter == "hot",
                      onSelected: (selected) {
                        VibrationUtils.vibrateWithClickIfPossible();
                        setModalState(
                          () => _displayForumQuery.setHot(selected),
                        );
                      },
                    ),
                    PlatformChoiceChip(
                      avatar: Icon(
                        PlatformIcons(context).pick(
                          Icons.thumb_up_outlined,
                          CupertinoIcons.hand_thumbsup,
                        ),
                      ),
                      label: Text(S.of(context).forumFilterStatusRecommended),
                      selected: _displayForumQuery.filter == 'recommend',
                      onSelected: (selected) {
                        VibrationUtils.vibrateWithClickIfPossible();
                        setModalState(
                          () => _displayForumQuery.setFilter('recommend', selected),
                        );
                      },
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(() {
      if (!mounted ||
          mapEquals(
            previousQuery,
            _displayForumQuery.generateForumQueriesMap(),
          )) {
        return;
      }
      _loadForumContent(refresh: true, filterChanged: true);
    });
  }
}

class DisplayForumActionControls extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        PlatformIconButton(
          liquidGlassSymbol: 'heart',
          icon: Icon(PlatformIcons(context).favoriteOutline),
          onPressed: () {
            // add to favorite
          },
        ),
        PlatformIconButton(
          liquidGlassSymbol: 'info.circle',
          icon: Icon(PlatformIcons(context).info),
          onPressed: () {},
        ),
      ],
    );
  }
}

class DisplayForumQuery {
  int typeId = 0, dateline = 0;
  int rewardStatus = 0;
  int? sortId;
  final classifiedSelection = <String, Set<String>>{};
  Map<String, String> classifiedQuery = {};
  String specialType = "", orderBy = "";
  String filter = "";

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DisplayForumQuery &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId &&
          sortId == other.sortId &&
          mapEquals(classifiedQuery, other.classifiedQuery) &&
          dateline == other.dateline &&
          rewardStatus == other.rewardStatus &&
          specialType == other.specialType &&
          orderBy == other.orderBy &&
          filter == other.filter;

  @override
  int get hashCode =>
      typeId.hashCode ^
      sortId.hashCode ^
      Object.hashAllUnordered(
        classifiedQuery.entries.map((e) => Object.hash(e.key, e.value)),
      ) ^
      dateline.hashCode ^
      rewardStatus.hashCode ^
      specialType.hashCode ^
      orderBy.hashCode ^
      filter.hashCode;

  void setTypeId(int typeId, bool selected) {
    if (selected) {
      this.typeId = typeId;
      if (filter == 'hot') filter = '';
    } else {
      this.typeId = 0;
    }
  }

  void setDateline(int dateline, bool selected) {
    if (selected) {
      this.dateline = dateline;
      if (filter == 'hot') filter = '';
    } else {
      this.dateline = 0;
    }
  }

  void setSpecialType(String specialType, bool selected) {
    rewardStatus = 0;
    if (selected) {
      this.specialType = specialType;
      if (filter == 'hot') filter = '';
    } else {
      this.specialType = "";
    }
  }

  void setOrderBy(String orderBy, bool selected) {
    if (selected) {
      this.orderBy = orderBy;
    } else {
      this.orderBy = "";
    }
  }

  void setFilter(String filter, bool selected) {
    if (selected) {
      this.filter = filter;
    } else {
      this.filter = "";
    }
  }

  void setHot(bool selected) {
    if (selected) {
      this.filter = "hot";
      typeId = dateline = rewardStatus = 0;
      specialType = '';
      if (sortId != null) setSortId(0);
    } else {
      this.filter = "";
    }
  }

  void setSortId(int id) {
    if (sortId == id) return;
    sortId = id;
    classifiedSelection.clear();
    classifiedQuery = {};
    if (id > 0 && filter == 'hot') filter = '';
  }

  void setDigest(bool selected) {
    if (selected) {
      this.filter = "digest";
    } else {
      this.filter = "";
    }
  }

  Map<String, String> generateForumQueriesMap() {
    Map<String, String> forumQueriesMap = {};
    if (typeId != 0) {
      forumQueriesMap["filter"] = "typeid";
      forumQueriesMap["typeid"] = typeId.toString();
    }

    if (specialType != "") {
      forumQueriesMap["filter"] = "specialtype";
      forumQueriesMap["specialtype"] = specialType;
      if (specialType == 'reward' && (rewardStatus == 1 || rewardStatus == 2)) {
        forumQueriesMap['rewardtype'] = '$rewardStatus';
      }
    }

    if (dateline != 0) {
      forumQueriesMap["filter"] = "dateline";
      forumQueriesMap["dateline"] = dateline.toString();
    }

    if (orderBy.isNotEmpty) {
      forumQueriesMap["orderby"] = orderBy;
    }

    if (filter != "") {
      forumQueriesMap["filter"] = filter;
      if (filter == "digest") {
        forumQueriesMap["digest"] = "1";
      }
      if (filter == 'recommend') {
        forumQueriesMap['recommend'] = '1';
      }
    }

    if (sortId case final category?) {
      if (category == 0) {
        forumQueriesMap['sortall'] = '1';
      } else {
        forumQueriesMap['filter'] = 'sortid';
        forumQueriesMap['sortid'] = '$category';
        forumQueriesMap.addAll(classifiedQuery);
      }
    }
    return forumQueriesMap;
  }
}

class DisplayForumTwoPanePage extends StatefulWidget {
  final Discuz discuz;
  final User? user;
  final int fid;
  final String? forumTitle;
  final String redirectURL;

  const DisplayForumTwoPanePage(
    this.discuz,
    this.user,
    this.fid, {
    this.forumTitle,
    this.redirectURL = '',
    super.key,
  });

  @override
  State<DisplayForumTwoPanePage> createState() =>
      _DisplayForumTwoPanePageState();
}

class _DisplayForumTwoPanePageState extends State<DisplayForumTwoPanePage> {
  late int _fid;
  final _visitedBoards = <int>{};
  Uri? _webTarget;
  bool _invalidRedirect = false;

  @override
  void initState() {
    super.initState();
    _resetDestination();
  }

  @override
  void didUpdateWidget(DisplayForumTwoPanePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.discuz.isSameSite(oldWidget.discuz) ||
        widget.fid != oldWidget.fid ||
        widget.redirectURL != oldWidget.redirectURL) {
      _resetDestination();
    }
  }

  void _resetDestination() {
    _fid = widget.fid;
    _visitedBoards
      ..clear()
      ..add(_fid);
    _webTarget = null;
    _invalidRedirect = false;
    if (widget.redirectURL.trim().isNotEmpty) _redirect(widget.redirectURL);
  }

  void _redirect(String value) {
    final destination = forumBoardRedirect(widget.discuz, value);
    if (destination == null) {
      _invalidRedirect = true;
    } else if (destination.boardId case final id?) {
      if (!_visitedBoards.add(id)) {
        _invalidRedirect = true;
      } else {
        _fid = id;
      }
    } else {
      _webTarget = destination.uri;
    }
  }

  void _handleRedirect(String value) => setState(() => _redirect(value));

  @override
  Widget build(BuildContext context) {
    final discuz = widget.discuz;
    final user = widget.user;
    final title = _fid == widget.fid ? widget.forumTitle : null;
    if (_webTarget case final url?) {
      return KeyedSubtree(
        key: ValueKey(url),
        child: InternalWebviewBrowserPage(discuz, user, url.toString()),
      );
    }
    if (_invalidRedirect) {
      final strings = S.of(context);
      return PlatformScaffold(
        appBar: PlatformAppBar(
          title: Text(title ?? strings.forumDisplayTitle),
        ),
        body: Center(child: Text(strings.forumRedirectUnavailable)),
      );
    }
    if (PaneNavigationScope.maybeOf(context)?.isDetail ?? false) {
      return DisplayForumAltSliverPage(
        discuz,
        user,
        _fid,
        forumTitle: title,
        onRedirect: _handleRedirect,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        return DisplayForumTwoPaneStatefulWidget(
          discuz: discuz,
          user: user,
          fid: _fid,
          key: ValueKey((discuz.siteIdentity, _fid)),
          restorationId: "DisplayForumFid",
          type: TwoPaneUtils.getTwoPaneType(constraints),
          forumTitle: title,
          onRedirect: _handleRedirect,
        );
      },
    );
  }
}

class DisplayForumTwoPaneStatefulWidget extends StatefulWidget {
  final String restorationId;
  final TwoPaneType type;

  final Discuz discuz;
  final User? user;
  final int fid;
  final ValueChanged<String>? onRedirect;
  String? forumTitle = null;

  DisplayForumTwoPaneStatefulWidget({
    super.key,
    required this.discuz,
    this.user,
    required this.fid,
    required this.restorationId,
    required this.type,
    this.forumTitle,
    this.onRedirect,
  });

  @override
  State<StatefulWidget> createState() {
    return DisplayForumTwoPaneState(
      this.discuz,
      this.user,
      this.fid,
      forumTitle: this.forumTitle,
    );
  }
}

class DisplayForumTwoPaneState extends State<DisplayForumTwoPaneStatefulWidget>
    with RestorationMixin {
  Discuz discuz;
  User? user;
  int fid;
  int tid = 0;
  String? forumTitle = null;

  DisplayForumTwoPaneState(
    this.discuz,
    this.user,
    this.fid, {
    this.forumTitle,
  }) {
    _currentFid = RestorableInt(fid);
  }

  final RestorableInt _currentTid = RestorableInt(0);
  final RestorableStringN _threadSubject = RestorableStringN(null);
  int _selectionRevision = 0;
  late final RestorableInt _currentFid;

  @override
  String? get restorationId => widget.restorationId;

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_currentTid, "DisplayForumTid");
    registerForRestoration(_threadSubject, 'DisplayThreadSubject');
    registerForRestoration(_currentFid, "DisplayForumFid");
  }

  @override
  void dispose() {
    _currentTid.dispose();
    _threadSubject.dispose();
    _currentFid.dispose();
    super.dispose();
  }

  void _selectThread(int tid, {String? subject}) {
    Provider.of<SelectedTidNotifierProvider>(
      context,
      listen: false,
    ).setTid(tid, discuz);
    setState(() {
      _threadSubject.value = tid == 0
          ? null
          : subject ?? (tid == _currentTid.value ? _threadSubject.value : null);
      _currentTid.value = tid;
      _selectionRevision++;
    });
  }

  @override
  Widget build(BuildContext context) {
    return TwoPaneScaffold(
      type: widget.type,
      detailIdentity: (
        discuz.baseURL,
        user?.uid,
        _currentTid.value,
        _selectionRevision,
      ),
      onCloseDetail: () => _selectThread(0),
      paneProportion: 0.35,
      showDetail: _currentTid.value != 0,
      startPane: DisplayForumAltSliverPage(
        discuz,
        user,
        fid,
        onSelectTid: _selectThread,
        forumTitle: forumTitle,
        onRedirect: widget.onRedirect,
      ),
      endPane: _currentTid.value == 0
          ? TwoPaneEmptyScreen(S.of(context).viewThreadTwoPaneText)
          : KeyedSubtree(
              key: ValueKey(_currentTid.value),
              child: ViewThreadSliverPage(
                discuz,
                user,
                _currentTid.value,
                passedSubject: _threadSubject.value,
                onClosed: () => _selectThread(0),
              ),
            ),
    );
  }
}
