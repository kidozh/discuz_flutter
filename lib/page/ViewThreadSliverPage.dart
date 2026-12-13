import 'forum_collection_forms.dart';
import '../client/forum_web_content.dart';
import 'forum_web_content_page.dart';
import '../utility/forum_feed_filters.dart';
import '../client/ForumInteractionClient.dart';
import '../client/discuz_web_client.dart';
import '../client/forum_post_actions.dart';
import '../client/favorite_sync.dart';
import '../client/forum_site_features.dart';
import 'forum_feature_links.dart';
import 'forum_browse_page.dart';
import '../utility/discuz_json.dart';
import '../entity/SpecialThread.dart';
import 'rush_winners_page.dart';
import '../widget/debate_side_label.dart';
import '../widget/post_settings_sheet.dart';
import '../utility/post_signature_service.dart';
import '../utility/post_editor_controller.dart';
import '../utility/reply_draft_store.dart';
import '../utility/forum_composer_capabilities.dart';
import '../utility/forum_pending_upload.dart';
import '../widget/cupertino_separated_item.dart';
import '../widget/PostRatingsInline.dart';
import 'PostCommentDialog.dart';
import 'ActivityRegistrationPage.dart';
import 'forum_web_pages.dart';
import 'forum_post_action_page.dart';
import 'ModerateThreadPage.dart';
import '../widget/BestAnswerButton.dart';
import '../widget/ForumInteractionWidgets.dart';
import '../widget/reply_benefits_card.dart';

import 'package:discuz_flutter/utility/app_motion.dart';
import 'package:discuz_flutter/widget/message_composer_surface.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:dio/dio.dart';
import 'package:discuz_flutter/JsonResult/ViewThreadResult.dart';
import 'package:discuz_flutter/client/MobileApiClient.dart';
import 'package:discuz_flutter/dao/FavoriteThreadDao.dart';
import 'package:discuz_flutter/dao/ViewHistoryDao.dart';
import 'package:discuz_flutter/dao/ViewThreadCacheDao.dart';
import 'package:discuz_flutter/dao/ViewThreadScrollDistanceDao.dart';
import 'package:discuz_flutter/utility/ReadingPerformanceProbe.dart';
import 'package:discuz_flutter/utility/latest_value_writer.dart';
import 'package:discuz_flutter/utility/reading_position_restorer.dart';
import 'package:discuz_flutter/utility/reading_page_update.dart';
import 'package:discuz_flutter/utility/reply_submission_controller.dart';
import 'package:discuz_flutter/database/AppDatabase.dart';
import 'package:discuz_flutter/entity/Discuz.dart';
import 'package:discuz_flutter/entity/DiscuzError.dart';
import 'package:discuz_flutter/entity/FavoriteThreadInDatabase.dart';
import 'package:discuz_flutter/entity/ImageAttachment.dart';
import 'package:discuz_flutter/entity/Post.dart';
import 'package:discuz_flutter/entity/Smiley.dart';
import 'package:discuz_flutter/entity/User.dart';
import 'package:discuz_flutter/entity/ViewHistory.dart';
import 'package:discuz_flutter/entity/ViewThreadCache.dart';
import 'package:discuz_flutter/entity/ViewThreadScrollDistance.dart';
import 'package:discuz_flutter/generated/l10n.dart';
import 'package:discuz_flutter/provider/DiscuzAndUserNotifier.dart';
import 'package:discuz_flutter/provider/ReplyPostNotifierProvider.dart';
import 'package:discuz_flutter/screen/EmptyListScreen.dart';
import 'package:discuz_flutter/screen/ExtraFuncInThreadScreen.dart';
import 'package:discuz_flutter/screen/SmileyListScreen.dart';
import 'package:discuz_flutter/utility/AppPlatformIcons.dart';
import 'package:discuz_flutter/utility/NetworkUtils.dart';
import 'package:discuz_flutter/utility/PostTextFieldUtils.dart';
import 'package:discuz_flutter/utility/RewriteRuleUtils.dart';
import 'package:discuz_flutter/utility/ToastUtils.dart';
import 'package:discuz_flutter/utility/URLUtils.dart';
import 'package:discuz_flutter/utility/UserPreferencesUtils.dart';
import 'package:discuz_flutter/utility/VibrationUtils.dart';
import 'package:discuz_flutter/widget/CaptchaWidget.dart';
import 'package:discuz_flutter/widget/ErrorCard.dart';
import 'package:discuz_flutter/widget/LoadingStateWidget.dart';
import 'package:discuz_flutter/widget/PollWidget.dart';
import 'package:discuz_flutter/widget/PostTextField.dart';
import 'package:discuz_flutter/widget/PostWidget.dart';
import 'package:discuz_flutter/widget/ThreadReplyTargetBanner.dart';
import 'package:discuz_flutter/widget/thread_reply_composer.dart';

import '../utility/forum_voice.dart';
import '../widget/forum_voice_recorder.dart';

import 'package:easy_refresh/easy_refresh.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:discuz_flutter/utility/PlatformAdaptiveWidgets.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:share_plus/share_plus.dart';

import '../provider/DiscuzNotificationProvider.dart';
import '../provider/UserPreferenceNotifierProvider.dart';
import '../utility/EasyRefreshUtils.dart';
import '../utility/forum_error.dart';
import '../widget/AppBannerAdWidget.dart';
import '../widget/DiscuzNotificationAppbarIconWidget.dart';
import 'InternalWebviewBrowserPage.dart';
import 'SettingPage.dart';
import '../widget/SpecialThreadCard.dart';
import '../widget/PostPermissionGate.dart';
import '../utility/post_locator.dart';
import 'thread_attachments_page.dart';

class ViewThreadSliverPage extends StatelessWidget {
  Discuz discuz;
  User? user;
  int tid;
  String? passedSubject;
  VoidCallback? onClosed;
  final int? initialPid;
  final bool openLatestReply;

  ViewThreadSliverPage(
    this.discuz,
    this.user,
    this.tid, {
    this.passedSubject,
    this.onClosed,
    this.initialPid,
    this.openLatestReply = false,
  });

  @override
  Widget build(BuildContext context) {
    final account = context.watch<DiscuzAndUserNotifier>();
    final activeUser = account.userFor(discuz);
    return ThreadReplyScope(
      threadIdentity: (discuz.baseURL, activeUser?.uid, tid),
      child: ViewThreadStatefulSliverWidget(
        discuz,
        activeUser,
        tid,
        key: ValueKey((
          discuz.baseURL,
          tid,
          activeUser?.uid,
          account.sessionIdentity,
        )),
        passedSubject: passedSubject,
        onClosed: onClosed,
        initialPid: initialPid,
        openLatestReply: openLatestReply,
      ),
    );
  }
}

class ViewThreadStatefulSliverWidget extends StatefulWidget {
  late final Discuz discuz;
  late final User? user;
  int tid = 0;
  final String? passedSubject;
  VoidCallback? onClosed;
  final int? initialPid;
  final bool openLatestReply;

  ViewThreadStatefulSliverWidget(
    this.discuz,
    this.user,
    this.tid, {
    super.key,
    this.passedSubject,
    this.onClosed,
    this.initialPid,
    this.openLatestReply = false,
  });

  @override
  _ViewThreadSliverState createState() {
    return _ViewThreadSliverState(
      this.discuz,
      this.user,
      this.tid,
      onClosed: onClosed,
    );
  }
}

class _ViewThreadSliverState extends State<ViewThreadStatefulSliverWidget>
    with WidgetsBindingObserver {
  ViewThreadResult _viewThreadResult = ViewThreadResult();
  Future<Map<int, String>>? _replyCreditNames;
  bool _isFirstLoading = true;
  DiscuzError? _error;
  List<Post> _postList = [];
  int _page = 1;
  final _replyController = PostEditorController();
  ReplyDraftStore? _draftStore;
  LatestValueWriter<ReplyDraft>? _draftWriter;
  ReplyPostNotifierProvider? _replyTarget;
  final _draftAttachments = <String, ReplyDraftAttachment>{};
  ForumVoiceOptions? _replyVoice;
  String _observedDraftText = '';
  bool _draftReady = false, _draftEdited = false, _restoringDraft = false;

  final CaptchaController _captchaController = new CaptchaController(
    new CaptchaFields("", "post", ""),
  );

  late final Discuz discuz;
  late final User? user;

  int tid;

  bool historySaved = false;
  VoidCallback? onClosed;
  _ViewThreadSliverState(this.discuz, this.user, this.tid, {this.onClosed});

  final _controller = EasyRefreshController();
  late final _positionWriter = LatestValueWriter<ViewThreadScrollDistance>(
    write: (value) => ReadingPerformanceProbe.measure(
      'readingPosition.submit',
      () => viewThreadScrollDistanceDao!.insertViewThreadScrollDistance(value),
    ),
    onError: (error, stack) =>
        log('Could not save reading position', error: error, stackTrace: stack),
  );
  late final ScrollController _scrollController = ScrollController(
    onAttach: (position) =>
        position.isScrollingNotifier.addListener(_savePositionWhenIdle),
    onDetach: (position) =>
        position.isScrollingNotifier.removeListener(_savePositionWhenIdle),
  );
  final _subjectSliverKey = GlobalKey();
  final _showNavigationTitle = ValueNotifier<bool>(false);
  bool _navigationTitleUpdatePending = false;

  void _updateNavigationTitle() {
    if (_navigationTitleUpdatePending) return;
    _navigationTitleUpdatePending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _navigationTitleUpdatePending = false;
      if (!mounted) return;
      final sliver = _subjectSliverKey.currentContext?.findRenderObject();
      _showNavigationTitle.value =
          sliver is RenderSliver &&
          sliver.geometry != null &&
          sliver.geometry!.scrollExtent > 0 &&
          sliver.constraints.scrollOffset >= sliver.geometry!.scrollExtent;
    });
  }

  final _readingRestorer = ReadingPositionRestorer();
  Completer<void>? _initialReadingLoad;
  late final Object _session;
  bool? _appendAvailable;
  bool _checkingAppend = false;
  bool _savingReplyNotices = false;
  bool _collectionsAvailable = false;
  int _contentGeneration = 0;
  int? _requestGeneration;
  bool _hasMore = true;
  bool _initialPidHandled = false;
  ViewThreadScrollDistance? _readingProgress;
  int? _verifiedReplies;
  bool _locatingPost = false;
  int _locateGeneration = 0;
  bool _focusedPage = false;
  int? _focusedPpp;
  int? _highlightPid;

  bool get _hasLazyFirstPost =>
      isCupertino(context) &&
      _postList.isNotEmpty &&
      _postList.first.first &&
      _postList.first.message.length >= 4000;
  late final ReplySubmissionController _replySubmission;
  SendReplyStatus get _sendReplyStatus => _replySubmission.status;
  ViewThreadQuery viewThreadQuery = ViewThreadQuery();
  DebateSide _replyDebateSide = DebateSide.neutral;
  bool _submittingDebateVote = false;
  Map<String, List<Comment>> postCommentList = {};
  final FocusNode _focusNode = FocusNode(debugLabel: "view_thread_textfield");

  // smiley=1, extra=2 or none = 0
  int dialogStatus = 0;
  List<String> insertedAidList = [];

  ValueNotifier<bool> showExtraButton = ValueNotifier(true);

  final int SHOW_SMILEY_DIALOG = 1;
  final int SHOW_NONE_DIALOG = 0;
  final GlobalKey<ExtraFuncInThreadState> _extraFunctionsKey =
      GlobalKey<ExtraFuncInThreadState>();
  // cache status
  int _initialPage = 1;
  int preCachedItemNum = 0;
  DateTime lastFocusAt = DateTime.now();

  @override
  void initState() {
    super.initState();
    _session = context.read<DiscuzAndUserNotifier>().sessionIdentity;
    if (user case final currentUser?) {
      final account = context.read<DiscuzAndUserNotifier>();
      forumFeatureAvailable(
        _session, discuz, currentUser, ForumSiteFeature.collections,
      ).then((available) {
        if (available && mounted && identical(_session, account.sessionIdentity)) {
          setState(() => _collectionsAvailable = true);
        }
      });
    }
    _replySubmission = ReplySubmissionController(
      _replyController,
      insertedAidList,
    )..addListener(_onReplySubmissionChanged);
    _postAutoScrollController.parentController = _scrollController;
    _postAutoScrollController.addListener(_updateNavigationTitle);
    WidgetsBinding.instance.addObserver(this);
    _loadClient();

    _loadPreference();
    //_invalidateContent();
    bindFocusNode();
    _loadReplyDraft();
    _loadDao();
  }

  Future<void> _loadReplyDraft() async {
    final current = user;
    if (current == null || current.uid <= 0 || tid <= 0) return;
    final store = ReplyDraftStore(
      discuz.siteIdentity,
      current.uid,
      tid,
      title: widget.passedSubject ?? '',
    );
    _draftStore = store;
    _replyTarget = context.read<ReplyPostNotifierProvider?>();
    _draftWriter = LatestValueWriter<ReplyDraft>(
      interval: Duration.zero,
      write: store.write,
      onError: (error, _) => _showDraftError(restoring: false),
    );
    _replyController.addListener(_onDraftTextChanged);
    _replyTarget?.addListener(_saveReplyDraft);
    try {
      final saved = await store.read();
      if (!mounted || saved == null || _draftEdited) return;
      final paths = <String, String>{};
      for (final attachment in saved.attachments) {
        paths[attachment.id] = (await store.file(attachment)).path;
      }
      if (!mounted || _draftEdited) return;
      _restoringDraft = true;
      _draftAttachments.addEntries(
        saved.attachments.map((item) => MapEntry(item.id, item)),
      );
      _replyController.restoreFileNames({
        ...saved.names,
        for (final item in saved.attachments.where((item) => !item.image))
          item.id: item.name,
      });
      for (final attachment in saved.attachments) {
        final path = paths[attachment.id]!;
        if (attachment.image) {
          _replyController.restoreImagePath(attachment.token, path);
        } else {
          _replyController.restoreFilePath(attachment.id, path);
        }
      }
      _observedDraftText = saved.text;
      _replyController.value = TextEditingValue(
        text: saved.text,
        selection: TextSelection.collapsed(offset: saved.text.length),
      );
      _replyTarget?.setPost(saved.quote);
    } catch (_) {
      if (mounted) _showDraftError(restoring: true);
    } finally {
      _restoringDraft = false;
      _draftReady = true;
      if (mounted && _draftEdited) _saveReplyDraft();
    }
  }

  void _showDraftError({required bool restoring}) {
    if (!mounted) return;
    final strings = S.of(context);
    unawaited(
      EasyLoading.showError(
        restoring
            ? strings.replyDraftRestoreFailed
            : strings.replyDraftSaveFailed,
      ),
    );
  }

  void _onDraftTextChanged() {
    if (_observedDraftText == _replyController.text) return;
    _observedDraftText = _replyController.text;
    _saveReplyDraft();
  }

  void _saveReplyDraft() {
    if (_restoringDraft) return;
    _draftEdited = true;
    if (!_draftReady) return;
    _draftStore?.title =
        _viewThreadResult.threadVariables.threadInfo.subject.isNotEmpty
        ? _viewThreadResult.threadVariables.threadInfo.subject
        : widget.passedSubject ?? '';
    final source = _replyController.text;
    final ids = PostEditorToken.inText(source)
        .where((token) => token.isPending)
        .map((token) => token.content)
        .toSet();
    _draftWriter?.schedule(
      ReplyDraft(
        text: source,
        quote: _replyTarget?.post,
        names: _replyController.attachedFileNames,
        attachments: [
          for (final id in ids)
            if (_draftAttachments[id] case final item?) item,
        ],
      ),
    );
  }

  Future<void> _addDraftAttachment(
    String name,
    Stream<List<int>> bytes,
    bool image,
  ) async {
    final store = _draftStore;
    if (store == null) return;
    final account = context.read<DiscuzAndUserNotifier>();
    final item = await store.add(name: name, bytes: bytes, image: image);
    final file = await store.file(item);
    if (!mounted || !identical(_session, account.sessionIdentity)) {
      if (await file.exists()) await file.delete();
      return;
    }
    _draftAttachments[item.id] = item;
    if (image) {
      _replyController.restoreImagePath(item.token, file.path);
    } else {
      _replyController.restoreFileNames({item.id: item.name});
      _replyController.restoreFilePath(item.id, file.path);
    }
    _replyController.insertText(item.token, image: true);
    await _draftWriter?.flush();
  }

  Future<String> _resolveDraftAttachments(
    String text,
    MobileApiClient api,
    S strings,
    int fid,
    int threadId,
    int uid,
    bool Function() isCurrent,
  ) async {
    final tokens = PostEditorToken.inText(text)
        .where((token) => token.isPending);
    final store = _draftStore;
    final uploaded = <String, String>{};
    for (final token in tokens) {
      if (uploaded.containsKey(token.text)) continue;
      final entry = _draftAttachments[token.content];
      if (entry == null || store == null || entry.image != token.isAttachment) {
        throw DiscuzError(
          'attachment_unreadable',
          strings.replyDraftUploadMissing,
        );
      }
      final aid = await uploadPendingForumAttachment(
        api: api,
        strings: strings,
        fid: fid,
        tid: threadId,
        uid: uid,
        file: await store.file(entry),
        capabilityScope: (site: discuz.siteIdentity, uid: uid, fid: fid),
        name: entry.name,
        image: entry.image,
        isCurrent: isCurrent,
      );
      final tag = entry.image ? 'attachimg' : 'attach';
      uploaded[token.text] = '[$tag]$aid[/$tag]';
    }
    return uploaded.isEmpty
        ? text
        : text.replaceAllMapped(
            PostEditorToken.pattern,
            (match) => uploaded[match.group(0)] ?? match.group(0)!,
          );
  }

  void _onReplySubmissionChanged() {
    if (mounted) setState(() {});
  }

  void _loadDao() async {
    FavoriteThreadDao dao = await AppDatabase.getFavoriteThreadDao();
    if (!mounted) return;
    // should check with record first
    setState(() {
      favoriteThreadDao = dao;
    });
  }

  void bindFocusNode() {
    _focusNode.addListener(() {
      //debugDumpFocusTree();
      if (_focusNode.hasFocus) {
        setState(() {
          dialogStatus = SHOW_NONE_DIALOG;
        });
      } else {
        lastFocusAt = DateTime.now();
      }
    });

    _scrollController.addListener(() {
      // remove focus when

      if (_focusNode.hasFocus) {
        DateTime now = DateTime.now();
        if (now.difference(lastFocusAt).inSeconds > 1) {
          print(
            "Unfocus node due to scroll ${now.difference(lastFocusAt).inSeconds}",
          );
          _focusNode.unfocus();
        }
      }
      if (dialogStatus != SHOW_NONE_DIALOG) {
        setState(() {
          dialogStatus = SHOW_NONE_DIALOG;
        });
      }
    });

    _replyController.addListener(() {
      //print("Get reply text ${_replyController.text} ${_replyController.text.isNotEmpty}");
      if (_replyController.text.isNotEmpty) {
        if (showExtraButton.value == true) {
          showExtraButton.value = false;
        }
      } else {
        showExtraButton.value = true;
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _readingRestorer.cancel();
    unawaited(_positionWriter.close());
    _scrollController.dispose();
    _postAutoScrollController.dispose();
    _showNavigationTitle.dispose();
    _focusNode.dispose();
    _replyTarget?.removeListener(_saveReplyDraft);
    _replyController.removeListener(_onDraftTextChanged);
    unawaited(_draftWriter?.close());
    _replySubmission.dispose();
    _replyController.dispose();
    _captchaController.dispose();
    super.dispose();
  }

  void _savePositionWhenIdle() {
    if (_readingRestorer.pending ||
        _locatingPost ||
        !_scrollController.hasClients ||
        _scrollController.positions.any((p) => p.isScrollingNotifier.value)) {
      return;
    }
    _recordReadingPosition();
    unawaited(_positionWriter.flush());
  }

  int? _visiblePostPid() {
    int? bestIndex;
    var bestTop = double.infinity;
    for (final entry in _postAutoScrollController.tagMap.entries) {
      if (!entry.value.mounted || entry.key >= _postList.length) continue;
      final box = entry.value.context.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final RenderObject? viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport is! RenderBox || !viewport.hasSize) continue;
      final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (top + box.size.height > 0 &&
          top < viewport.size.height &&
          top < bestTop) {
        bestIndex = entry.key;
        bestTop = top;
      }
    }
    return bestIndex == null ? null : _postList[bestIndex].pid;
  }

  void _recordReadingPosition({int? pid, bool updatePosition = true}) {
    final dao = viewThreadScrollDistanceDao;
    final replies = _verifiedReplies;
    if (dao == null ||
        replies == null ||
        viewThreadQuery.authorId != 0 ||
        viewThreadQuery.debateSide != null) {
      return;
    }
    final ascend = viewThreadQuery.timeAscend;
    final previous = _readingProgress?.isAscend == ascend
        ? _readingProgress
        : dao.findViewThreadCacheListByDiscuz(
            discuz,
            tid,
            ascend,
            uid: user?.uid ?? 0,
          );
    final visiblePid = updatePosition
        ? pid ??
              _visiblePostPid() ??
              (_hasLazyFirstPost ? _postList.first.pid : null)
        : null;
    final offset = !updatePosition
        ? previous?.offset ?? 0.0
        : (!_focusedPage && _scrollController.hasClients
              ? _scrollController.offset
              : 0.0);
    final checkpoint =
        visiblePid ??
        previous?.pid ??
        (_postList.isEmpty ? null : _postList.first.pid);
    if (previous?.pid == checkpoint &&
        previous?.repliesAtRead == replies &&
        previous?.offset == offset) {
      return;
    }
    final progress = ViewThreadScrollDistance(
      tid,
      offset,
      discuz,
      DateTime.now(),
      ascend,
      uid: user?.uid ?? 0,
      pid: checkpoint,
      repliesAtRead: replies,
    );
    _readingProgress = progress;
    _positionWriter.schedule(progress);
  }

  Future<void> _restoreReadingPositionWhenReady() async {
    if (!_readingRestorer.pending) return;
    await _readingRestorer.restoreWhenReady(
      _scrollController,
      contentSettled: _initialReadingLoad?.future,
    );
    if (!mounted || _readingRestorer.pending || !_scrollController.hasClients) {
      return;
    }
    _savePositionWhenIdle();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      unawaited(_positionWriter.flush());
      unawaited(_draftWriter?.flush());
    }
  }

  bool ignoreFontCustomization = false;

  void _loadPreference() async {
    ignoreFontCustomization =
        await UserPreferencesUtils.getDisableFontCustomizationPreference();
  }

  Future<void> _saveViewHistory(
    DetailedThreadInfo threadInfo,
    String contents,
  ) async {
    // check if needed
    bool allowViewHistory =
        await UserPreferencesUtils.getRecordHistoryEnabled();
    if (!allowViewHistory) {
      historySaved = true;
      return;
    }

    // prepare database

    ViewHistoryDao viewHistoryDao = await AppDatabase.getViewHistoryDao();

    ViewHistory insertViewHistory = ViewHistory(
      threadInfo.subject,
      contents,
      threadInfo.freeMessage,
      "thread",
      threadInfo.tid,
      threadInfo.author,
      threadInfo.authorId,
      discuz,
      DateTime.now(),
    );
    int primaryKey = await viewHistoryDao.insertViewHistory(insertViewHistory);
    print("save history with primary key ${primaryKey}");
    historySaved = true;
  }

  Future<IndicatorResult> _invalidateContent() async {
    var generation = ++_contentGeneration;
    _locateGeneration++;
    _locatingPost = false;
    _readingRestorer.cancel();
    final account = context.read<DiscuzAndUserNotifier>();
    bool isCurrent() =>
        mounted &&
        generation == _contentGeneration &&
        identical(_session, account.sessionIdentity);
    Completer<void>? initialLoad;
    try {
      await _positionWriter.flush();
      if (!isCurrent()) return IndicatorResult.fail;
      final hasCacheDao =
          viewThreadCacheDao != null && viewThreadScrollDistanceDao != null;
      try {
        viewThreadScrollDistanceDao ??=
            await AppDatabase.getViewThreadScrollDistanceDao();
      } catch (error) {
        log('Unable to open reading progress: $error');
      }
      if (!isCurrent()) return IndicatorResult.fail;
      if (!_initialPidHandled &&
          (widget.initialPid != null || widget.openLatestReply)) {
        _initialPidHandled = true;
        final pid = widget.openLatestReply
            ? await _latestReplyPid()
            : widget.initialPid;
        if (!isCurrent()) return IndicatorResult.fail;
        final found = pid != null && await scrollToPid(pid);
        if (found) return IndicatorResult.success;
        if (!mounted ||
            !identical(_session, account.sessionIdentity) ||
            _contentGeneration > generation + 1) {
          return IndicatorResult.fail;
        }
        generation = _contentGeneration;
      }

      var firstPage = 1;
      if (!hasCacheDao) {
        initialLoad = _initialReadingLoad = Completer<void>();
        try {
          final cacheDao = await AppDatabase.getViewThreadCacheDao();
          final distanceDao = viewThreadScrollDistanceDao;
          if (!isCurrent()) return IndicatorResult.fail;
          viewThreadCacheDao = cacheDao;
          final pages = cacheDao.findAllViewThreadCacheListByDiscuz(
            discuz,
            tid,
            viewThreadQuery.timeAscend,
          );
          final posts = <Post>[];
          final comments = <String, List<Comment>>{};
          ViewThreadResult? lastResult;
          for (final page in pages) {
            final result = ViewThreadResult.fromJson(jsonDecode(page.json));
            if (result.getErrorString() != null ||
                result.threadVariables.member_uid != (user?.uid ?? 0) ||
                page.page != firstPage + (lastResult == null ? 0 : 1)) {
              break;
            }
            preCachedItemNum = posts.length;
            posts.addAll(result.threadVariables.postList);
            comments.addAll(result.threadVariables.commentList);
            firstPage = page.page;
            lastResult = result;
          }
          if (lastResult != null && posts.isNotEmpty) {
            final cachedResult = lastResult;
            setState(() {
              _viewThreadResult = cachedResult;
              _postList = posts;
              postCommentList = comments;
              _isFirstLoading = false;
            });
            final offset = distanceDao
                ?.findViewThreadCacheListByDiscuz(
                  discuz,
                  tid,
                  viewThreadQuery.timeAscend,
                  uid: user?.uid ?? 0,
                )
                ?.offset;
            if (offset != null && offset > 0) {
              _readingRestorer.schedule(offset);
              ToastUtils.showSuccessfulToast(
                S.of(context).animateToLastReadingPosition,
              );
            }
          }
        } catch (error) {
          // A cache read failure must not block the network refresh.
          log('Unable to load the thread cache: $error');
          firstPage = 1;
        }
      }
      if (!isCurrent()) return IndicatorResult.fail;
      return await _loadForumContent(
        refreshPage: firstPage,
        clearCache:
            hasCacheDao &&
            viewThreadQuery.authorId == 0 &&
            viewThreadQuery.debateSide == null,
      );
    } catch (error) {
      if (isCurrent())
        setState(() => _error = EasyRefreshUtils.requestError(context, error));
      return IndicatorResult.fail;
    } finally {
      final settlingLoad = initialLoad;
      if (settlingLoad != null && !settlingLoad.isCompleted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!settlingLoad.isCompleted) settlingLoad.complete();
        });
        WidgetsBinding.instance.scheduleFrame();
      }
    }
  }

  void _filterDebate(DebateSide? side) {
    if (side == viewThreadQuery.debateSide) return;
    viewThreadQuery.debateSide = side;
    viewThreadQuery.authorId = 0;
    setNewViewThreadQuery(viewThreadQuery);
  }

  Future<void> _setThreadReplyNotices(User viewer, bool enabled) async {
    final account = context.read<DiscuzAndUserNotifier>();
    bool isCurrent() =>
        mounted &&
        identical(_session, account.sessionIdentity) &&
        account.userFor(discuz)?.uid == viewer.uid;
    if (!isCurrent() || _savingReplyNotices) return;
    final s = S.of(context);
    setState(() => _savingReplyNotices = true);
    try {
      final dio = await NetworkUtils.getDioWithPersistCookieJar(viewer);
      try {
        final status = await ForumInteractionClient(dio, discuz.baseURL)
            .setThreadReplyNotices(
              tid: tid,
              uid: viewer.uid,
              enabled: enabled,
              requireCurrent: () {
                if (!isCurrent()) {
                  throw const ForumApiException('account_changed', '');
                }
              },
            );
        if (!isCurrent()) return;
        setState(() {
          _viewThreadResult.threadVariables.threadInfo.status = '$status';
        });
        EasyLoading.showSuccess(
          enabled ? s.forumReplyNoticesEnabled : s.forumReplyNoticesDisabled,
        );
      } finally {
        dio.close();
      }
    } catch (error) {
      if (mounted && isCurrent()) {
        await showForumActionError(
          context,
          forumRequestError(s, error, submitted: true),
        );
      }
    } finally {
      if (mounted) setState(() => _savingReplyNotices = false);
    }
  }

  Future<void> _voteDebate(DebateSide side) async {
    final viewer = user;
    if (viewer == null || _submittingDebateVote) return;
    final account = context.read<DiscuzAndUserNotifier>();
    final session = account.sessionIdentity;
    bool isCurrent() => mounted && identical(session, account.sessionIdentity);
    final s = S.of(context);
    setState(() => _submittingDebateVote = true);
    try {
      final confirmed = await showPostSettingsSheet<bool>(
        context,
        (sheet) => PostSettingsSheet(
          title: s.debateSupport,
          hasSave: true,
          onSave: () => Navigator.pop(sheet, true),
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: DebateSideLabel(side),
            ),
            const SizedBox(height: 8),
            Text(s.debateSupportConfirm),
          ],
        ),
      );
      if (!isCurrent() || confirmed != true) return;
      final dio = await NetworkUtils.getDioWithPersistCookieJar(viewer);
      try {
        final api = ForumInteractionClient(dio, discuz.baseURL);
        final fresh = await api.request('viewthread', {'tid': tid, 'page': 1});
        fresh.requireData('thread');
        if (!isCurrent()) return;
        final state = DebateInfo.parse(
          fresh.variables['special_debate'],
          viewer: viewer.uid,
        );
        if (discuzInt(fresh.variables['member_uid']) != viewer.uid ||
            state == null ||
            state.voted ||
            state.ended ||
            discuzPermission(discuzMap(fresh.variables['thread'])['closed']) ==
                true) {
          _controller.callRefresh();
          return;
        }
        final result = await api.request(
          'forummisc',
          {'action': 'debatevote', 't': 'output', 'tid': tid},
          body: {'stand': side.wire, 'formhash': fresh.variables['formhash']},
        );
        result.requireSuccess({'debate_poll_succeed'});
      } finally {
        dio.close();
      }
      if (isCurrent()) _controller.callRefresh();
    } catch (error) {
      if (isCurrent())
        await showForumActionError(context, forumRequestError(s, error));
    } finally {
      if (mounted) setState(() => _submittingDebateVote = false);
    }
  }

  Future<void> _openRushWinners() async {
    final account = context.read<DiscuzAndUserNotifier>();
    final session = account.sessionIdentity;
    final pid = await Navigator.push<int>(
      context,
      platformPageRoute(
        context: context,
        builder: (_) => RushWinnersPage(discuz, user, tid),
      ),
    );
    if (mounted && identical(session, account.sessionIdentity) && pid != null) {
      await scrollToPid(pid);
    }
  }

  void _openTrade(int pid) => openForumContent(
    context, discuz, ForumContentKind.tradeItem, id: tid, pid: pid,
  );

  void _setAuthorFilter(int authorId) {
    viewThreadQuery.debateSide = null;
    viewThreadQuery.authorId = authorId;
    setNewViewThreadQuery(viewThreadQuery);
  }

  void setNewViewThreadQuery(ViewThreadQuery viewThreadQuery) {
    _contentGeneration++;
    _locateGeneration++;
    _locatingPost = false;
    _readingRestorer.cancel();
    setState(() {
      _focusedPage = false;
      _focusedPpp = null;
      _initialPage = 1;
      preCachedItemNum = 0;
      this.viewThreadQuery = viewThreadQuery;
      _page = 1;
      _hasMore = true;
      _isFirstLoading = true;
      _error = null;
      _postList = [];
      postCommentList = {};
    });
    _controller.resetFooter();
    _loadForumContent();
  }

  Future<void> _saveViewThreadCache(
    ViewThreadResult result,
    int tid,
    int page,
    bool isAscend,
  ) async {
    // check if needed
    String json = jsonEncode(result);
    ViewThreadCache viewThreadCache = ViewThreadCache(
      tid,
      json,
      discuz,
      DateTime.now(),
      page,
      isAscend,
    );
    await viewThreadCacheDao?.insertViewThreadCache(viewThreadCache);
  }

  Widget _withReplyPermission(User user, Widget child) => PostPermissionGate(
    key: ValueKey(
      '${discuz.baseURL}:$tid:${_viewThreadResult.threadVariables.fid}:${user.uid}',
    ),
    reply: true,
    voiceScope: (
      site: discuz.siteIdentity,
      uid: user.uid,
      fid: _viewThreadResult.threadVariables.fid,
    ),
    load: () async => MobileApiClient(
      await NetworkUtils.getDioWithPersistCookieJar(
        user,
        guestForum: discuz.baseURL,
      ),
      baseUrl: discuz.baseURL,
    ).checkPost(_viewThreadResult.threadVariables.fid, tid),
    child: child,
  );

  void _recordReplyVoice(BuildContext context, ForumVoiceOptions options) {
    if (_draftStore == null || _replyVoice != null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _replyVoice = options;
      dialogStatus = SHOW_NONE_DIALOG;
    });
  }

  Future<void> _sendReply() async {
    final account = context.read<DiscuzAndUserNotifier>();
    final user = account.userFor(discuz);
    if (user == null) return;
    bool isCurrent() => mounted && identical(_session, account.sessionIdentity);
    if (!isCurrent()) return;
    // Capture all mutable request fields before the first async operation.
    final strings = S.of(context);
    final threadHash = _viewThreadResult.threadVariables.formHash;
    final fid = _viewThreadResult.threadVariables.fid;
    final threadId = tid;
    final replyPost = Provider.of<ReplyPostNotifierProvider>(
      context,
      listen: false,
    ).post;
    final replyPid = replyPost?.pid;
    final topic = _viewThreadResult.threadVariables.threadInfo;
    final recipientPid = replyPid ?? ForumPostActions.ownerPostId(
      tid: threadId,
      uid: user.uid,
      owner: topic.authorId,
      status: int.tryParse(topic.status) ?? 0,
      posts: _postList,
    );
    final captchaFields = _captchaController.value;
    final captchaHash = captchaFields?.captchaFormHash ?? '';
    final verification = captchaFields?.verification ?? '';
    if (_captchaController.requiresVerification || captchaHash.isNotEmpty) {
      final missing = captchaFields == null ? strings.captchaRequired : captchaFields.missingInput(strings);
      if (missing != null) {
        EasyLoading.showError(missing);
        return;
      }
    }
    final captchaMod = captchaHash.isEmpty ? '' : 'forum::viewthread';
    String? notifyAuthorMessage;
    if (replyPost != null) {
      final fullTimeString = DateFormat.yMEd().add_jms().format(
        replyPost.publishAt,
      );
      var trimMessage = replyPost.message.replaceAll(RegExp(r"<.*?>"), "");
      if (trimMessage.length > 200) {
        trimMessage = '${trimMessage.substring(0, 100)}...';
      }
      notifyAuthorMessage = strings.replyPostTrimMessage(
        replyPost.pid,
        replyPost.tid,
        replyPost.author,
        fullTimeString,
        trimMessage,
      );
    }

    try {
      final value = await _replySubmission.submit(
        request: (draft) async {
          final dio = await NetworkUtils.getDioWithPersistCookieJar(
            user,
            guestForum: discuz.baseURL,
          );
          try {
            if (!isCurrent()) return null;
            final api = MobileApiClient(dio, baseUrl: discuz.baseURL);
            final permission = await api.checkPost(fid, threadId);
            if (!isCurrent()) return null;
            await ForumComposerCapabilityCache.remember((
              site: discuz.siteIdentity,
              uid: user.uid,
              fid: fid,
            ), permission);
            if (!isCurrent()) return null;
            if (permission.variables.member_uid != 0 &&
                permission.variables.member_uid != user.uid)
              return null;
            final failure = forumResponseError(strings, permission);
            if (failure != null) throw failure;
            if (permission.variables.allowPerm.allowReply != true) {
              throw DiscuzError(
                'reply_permission',
                permission.variables.allowPerm.allowReply == false
                    ? strings.replyPermissionDenied
                    : strings.postPermissionUnknown,
              );
            }
            final formhash = permission.variables.formHash.isNotEmpty
                ? permission.variables.formHash
                : threadHash;
            final noticeAuthor = recipientPid == null
                ? null
                : await ForumPostActions(
                    DiscuzWebClient(ForumInteractionClient(dio, discuz.baseURL)),
                    user.uid,
                    threadId,
                    pid: recipientPid,
                  ).replyNoticeAuthor(fid, formhash, quote: replyPid != null);
            if (!isCurrent()) return null;
            final source = await _resolveDraftAttachments(
              draft.text,
              api,
              strings,
              fid,
              threadId,
              user.uid,
              isCurrent,
            );
            if (!isCurrent()) return null;
            final message = await PostSignatureService.append(
              context,
              PostTextFieldUtils.getPostMessage(source),
            );
            if (!isCurrent()) return null;
            final attachments = {
              if (_viewThreadResult.threadVariables.debate != null)
                'stand':
                    (_viewThreadResult.threadVariables.debate?.sideForAuthor(
                              user.uid,
                            ) ??
                            _replyDebateSide)
                        .wire,
              for (final aid in PostTextFieldUtils.getAttachmentAidList(source))
                'attachnew[$aid][description]': '',
            };
            return await api.sendReplyResult(
              fid,
              threadId,
              formhash,
              replyPid,
              replyPid,
              notifyAuthorMessage,
              message,
              captchaHash,
              captchaMod,
              verification,
              attachments,
              noticeAuthor: noticeAuthor,
              questionHash: captchaFields?.questionHash,
              answer: captchaFields?.questionAnswer,
            );
          } finally {
            dio.close();
          }
        },
        canClear: () => identical(_replyTarget?.post, replyPost),
        succeeded: (value) =>
            forumMessageKey(value?.errorResult?.key ?? '') ==
            'post_reply_succeed',
      );
      if (!isCurrent() || value == null) return;
      final result = value.errorResult;
      final code = forumMessageKey(result?.key ?? '');
      if (code == 'post_reply_succeed') {
        if (_replyController.text.isEmpty &&
            identical(_replyTarget?.post, replyPost)) {
          _replyTarget?.setPost(null);
          await _draftWriter?.flush();
          if (!isCurrent()) return;
        }
        if (captchaHash.isNotEmpty || _captchaController.requiredByServer) {
          _captchaController.reloadCaptcha(requiredByServer: false);
        }
        EasyLoading.showSuccess(result!.content);
        // Fetch the server's copy, including its final floor number and any
        // reward. Older interfaces may omit the PID.
        if (value.postedTid == threadId && value.postedPid > 0) {
          if (await scrollToPid(value.postedPid) || !isCurrent()) return;
        }
        _controller.callRefresh();
      } else {
        if (code == 'submit_seccode_invalid' || code == 'submit_secqaa_invalid') {
          _captchaController.reloadCaptcha(requiredByServer: true);
        }
        final failure = forumResponseError(strings, value);
        await showForumActionError(
          context,
          failure ??
              forumRequestError(
                strings,
                const FormatException(),
                submitted: true,
              ),
        );
      }
    } catch (error) {
      if (!isCurrent()) return;
      VibrationUtils.vibrateErrorIfPossible();
      final failure = forumRequestError(strings, error, submitted: true);
      if (failure.key == 'submit_seccode_invalid' || failure.key == 'submit_secqaa_invalid') {
        _captchaController.reloadCaptcha(requiredByServer: true);
      }
      await showForumActionError(context, failure);
    }
  }

  late Dio dio;
  late MobileApiClient client;
  bool dioLoaded = false;
  Future<void> _loadClient() async {
    dio = await NetworkUtils.getDioWithPersistCookieJar(
      user,
      guestForum: discuz.baseURL,
    );
    if (!mounted) return;
    client = MobileApiClient(dio, baseUrl: discuz.baseURL);

    setState(() {
      dioLoaded = true;
    });
  }

  bool _changingFavorite = false;

  Future<void> _favoriteWithNote() async {
    var note = '';
    final s = S.of(context);
    final saved = await showPostSettingsSheet<bool>(
      context,
      (sheet) => PostSettingsSheet(
        title: s.favoriteWithNote,
        hasSave: true,
        onSave: () => Navigator.pop(sheet, true),
        children: [
          PlatformTextField(
            hintText: s.favoriteNote,
            maxLines: 3,
            onChanged: (value) => note = value,
          ),
        ],
      ),
    );
    if (mounted && saved == true) {
      await _changeFavorite(true, description: note.trim());
    }
  }

  Future<void> _changeFavorite(bool add, {String description = ''}) async {
    if (_changingFavorite) return;
    final account = context.read<DiscuzAndUserNotifier>();
    bool current() => mounted && identical(_session, account.sessionIdentity);
    final uid = user?.uid ?? 0;
    setState(() => _changingFavorite = true);
    Dio? requestDio;
    try {
      final dao = await AppDatabase.getFavoriteThreadDao();
      if (!current()) return;
      final previous = dao.getFavoriteThreadByTid(tid, discuz, uid: uid);
      if (add == (previous != null)) return;
      final variables = _viewThreadResult.threadVariables;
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
          threads: true,
          target: tid,
          add: add,
          formhash: variables.formHash,
          isCurrent: current,
          description: description,
        );
      }
      if (!current()) return;
      final latest = dao.getFavoriteThreadByTid(tid, discuz, uid: uid);
      if (add && latest == null) {
        await dao.insertFavoriteThread(FavoriteThreadInDatabase(
          favid,
          uid,
          tid,
          'tid',
          variables.threadInfo.authorId,
          variables.threadInfo.subject,
          description,
          variables.threadInfo.author,
          variables.threadInfo.replies,
          DateTime.now(),
          discuz,
        ));
      } else if (!add && latest != null) {
        await dao.removeFavoriteThread(latest);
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

  FavoriteThreadDao? favoriteThreadDao;
  ViewThreadCacheDao? viewThreadCacheDao;
  ViewThreadScrollDistanceDao? viewThreadScrollDistanceDao;

  Future<void> checkWithCacheResponse() async {}

  Future<Map<int, String>> _loadReplyCreditNames(int uid) async {
    final dio = await NetworkUtils.getDioWithPersistCookieJar(
      user,
      guestForum: discuz.baseURL,
    );
    try {
      final profile = await MobileApiClient(
        dio,
        baseUrl: discuz.baseURL,
      ).userProfileResult(uid);
      return {
        for (final entry in profile.variables.extendCreditMap.entries)
          if (int.tryParse(entry.key) case final type?) type: entry.value.title,
      };
    } finally {
      dio.close();
    }
  }

  Future<IndicatorResult> _loadForumContent({
    int? refreshPage,
    bool clearCache = false,
  }) async {
    final generation = _contentGeneration;
    if (_locatingPost || _requestGeneration == generation) {
      return IndicatorResult.fail;
    }
    if (refreshPage == null && !_hasMore) return IndicatorResult.noMore;
    final account = context.read<DiscuzAndUserNotifier>();
    bool isCurrent() =>
        mounted &&
        generation == _contentGeneration &&
        identical(_session, account.sessionIdentity);
    if (!isCurrent()) return IndicatorResult.fail;
    _requestGeneration = generation;
    final requestedPage = refreshPage ?? _page;
    final initialPage = refreshPage ?? _initialPage;
    final focused = refreshPage == null && _focusedPage;
    final postsPerPage = focused ? _focusedPpp ?? 15 : 15;
    final timeAscend = viewThreadQuery.timeAscend;
    final authorId = viewThreadQuery.authorId;
    final debateSide = viewThreadQuery.debateSide;
    final query = viewThreadQuery.generateForumQueriesMap();
    Dio? requestDio;
    try {
      requestDio = await NetworkUtils.getDioWithPersistCookieJar(
        user,
        guestForum: discuz.baseURL,
      );
      final value = await MobileApiClient(
        requestDio,
        baseUrl: discuz.baseURL,
      ).viewThreadPage(tid, requestedPage, postsPerPage, query);
      if (!isCurrent()) return IndicatorResult.fail;
      final variables = value.threadVariables;
      final error = EasyRefreshUtils.responseError(
        context,
        value,
        user,
        variables.member_uid,
      );
      final update = ReadingPageUpdate.fromResponse(
        value,
        currentPosts: _postList,
        requestedPage: requestedPage,
        initialPage: initialPage,
        cachedPrefixCount: preCachedItemNum,
      );
      if (ReadingPerformanceProbe.enabled) {
        ReadingPerformanceProbe.record('reading.pageResponse', {
          'page': requestedPage,
          'accepted': error == null && update != null,
          'received_posts': variables.postList.length,
          'current_posts': _postList.length,
        });
      }
      if (error != null || update == null) {
        final displayError =
            error ?? forumRequestError(S.of(context), const FormatException());
        setState(() {
          _isFirstLoading = false;
          if (_postList.isEmpty ||
              requestedPage <= initialPage ||
              displayError.errorType == ErrorType.userExpired) {
            _error = displayError;
          }
        });
        EasyLoading.showError(displayError.content);
        return IndicatorResult.fail;
      }

      final replies = variables.threadInfo.replies;
      if (authorId == 0 &&
          debateSide == null &&
          variables.threadInfo.tid == tid &&
          variables.member_uid == (user?.uid ?? 0)) {
        _verifiedReplies = replies;
      }
      setState(() {
        _viewThreadResult = value;
        final profileUid = user?.uid ?? variables.threadInfo.authorId;
        if (profileUid > 0 &&
            variables.threadInfo.replyCredit > 0 &&
            (variables.threadInfo.creditRule?.creditType ?? 0) > 0) {
          _replyCreditNames ??= _loadReplyCreditNames(profileUid)
              .catchError((Object _) => <int, String>{});
        }
        _isFirstLoading = false;
        _error = null;
        _postList = update.posts;
        _page = update.nextPage;
        if (requestedPage == 1) postCommentList = {};
        postCommentList.addAll(variables.commentList);
        if (refreshPage != null) {
          _initialPage = refreshPage;
          _focusedPage = false;
          _focusedPpp = null;
          if (refreshPage == 1) preCachedItemNum = 0;
        }
        _hasMore =
            variables.postList.isNotEmpty &&
            (focused
                ? hasMoreThreadPages(
                    page: requestedPage,
                    postsPerPage: postsPerPage,
                    replies: replies,
                  )
                : _postList.length < replies + 1);
      });
      final viewer = user;
      if (viewer != null && variables.member_uid == viewer.uid) {
        final ownPost = variables.postList
            .where((post) => post.authorId == viewer.uid && post.pid > 0)
            .firstOrNull;
        if (ownPost != null) unawaited(_checkAppendAvailability(viewer, ownPost.pid));
      }
      if (authorId == 0 && debateSide == null) {
        _recordReadingPosition(updatePosition: false);
      }
      if (refreshPage != null) _controller.resetFooter();

      if (!historySaved &&
          requestedPage == 1 &&
          variables.postList.isNotEmpty) {
        historySaved = true;
        unawaited(
          _saveViewHistory(
            variables.threadInfo,
            variables.postList.first.message,
          ).catchError((Object error) {
            historySaved = false;
            log('Unable to save thread history: $error');
          }),
        );
      }
      if (discuz.isSameSite(account.discuz)) {
        context.read<DiscuzNotificationProvider>()
          ..setNotificationCount(variables.noticeCount)
          ..setBaseVariableResult(variables);
      }

      final rewriteRule = variables.rewriteRule;
      if (rewriteRule.forumDisplay.isNotEmpty) {
        RewriteRuleUtils.putForumDisplayRule(discuz, rewriteRule.forumDisplay);
      }
      if (rewriteRule.viewThread.isNotEmpty) {
        RewriteRuleUtils.putViewThreadRule(discuz, rewriteRule.viewThread);
      }
      if (rewriteRule.userSpace.isNotEmpty) {
        RewriteRuleUtils.putUserProfileRule(discuz, rewriteRule.userSpace);
      }

      if (!focused && authorId == 0 && debateSide == null) {
        try {
          if (clearCache) {
            await viewThreadCacheDao?.deleteAllViewThreadCacheByTid(
              discuz,
              tid,
            );
          }
          if (isCurrent())
            await _saveViewThreadCache(value, tid, requestedPage, timeAscend);
        } catch (error) {
          log('Unable to save the thread cache: $error');
        }
      }
      return refreshPage != null || _hasMore
          ? IndicatorResult.success
          : IndicatorResult.noMore;
    } catch (error) {
      if (!isCurrent()) return IndicatorResult.fail;
      VibrationUtils.vibrateErrorIfPossible();
      final displayError = EasyRefreshUtils.requestError(context, error);
      setState(() {
        _isFirstLoading = false;
        if (_postList.isEmpty || requestedPage <= initialPage)
          _error = displayError;
      });
      if (requestedPage > initialPage)
        EasyLoading.showError(displayError.content);
      return IndicatorResult.fail;
    } finally {
      requestDio?.close();
      if (_requestGeneration == generation) _requestGeneration = null;
    }
  }

  Future<int?> _latestReplyPid() async {
    final account = context.read<DiscuzAndUserNotifier>();
    bool isCurrent() => mounted && identical(_session, account.sessionIdentity);
    try {
      final dio = await NetworkUtils.getDioWithPersistCookieJar(
        user,
        guestForum: discuz.baseURL,
      );
      try {
        final result = await MobileApiClient(
          dio,
          baseUrl: discuz.baseURL,
        ).viewThreadPage(tid, 1, 15, {'ordertype': '1'});
        if (!isCurrent()) return null;
        final variables = result.threadVariables;
        final error = EasyRefreshUtils.responseError(
          context,
          result,
          user,
          variables.member_uid,
        );
        if (error != null) {
          EasyLoading.showError(error.content);
          return null;
        }
        final pid = latestVisiblePostPid(variables.postList, tid: tid);
        if (variables.threadInfo.tid == tid &&
            variables.member_uid == (user?.uid ?? 0) &&
            pid != null) {
          return pid;
        }
      } finally {
        dio.close();
      }
    } catch (error) {
      if (isCurrent()) {
        EasyLoading.showError(
          EasyRefreshUtils.requestError(context, error).content,
        );
      }
      return null;
    }
    if (isCurrent()) EasyLoading.showError(S.of(context).postLocateFailed);
    return null;
  }

  Future<void> _openAttachments() async {
    var purchased = false;
    final pid = await pushDetailPage<int>(
      context,
      platformPageRoute(
        context: context,
        iosTitle: S.of(context).threadAttachments,
        builder: (_) => ThreadAttachmentsPage(
          discuz: discuz,
          user: user,
          tid: tid,
          onPurchased: () => purchased = true,
        ),
      ),
    );
    if (!mounted) return;
    if (purchased) await _invalidateContent();
    if (mounted && pid != null) await scrollToPid(pid);
  }

  Future<bool> scrollToPid(int pid) async {
    if (pid <= 0 || _locatingPost) return false;
    final account = context.read<DiscuzAndUserNotifier>();
    final request = ++_locateGeneration;
    bool isCurrent() =>
        mounted &&
        request == _locateGeneration &&
        identical(_session, account.sessionIdentity);
    _readingRestorer.cancel();
    var index = _postList.indexWhere((post) => post.pid == pid);
    try {
      if (index < 0) {
        final generation = ++_contentGeneration;
        setState(() => _locatingPost = true);
        final dio = await NetworkUtils.getDioWithPersistCookieJar(
          user,
          guestForum: discuz.baseURL,
        );
        final LocatedPostPage located;
        try {
          located = await PostLocator.locate(dio, discuz.baseURL, tid, pid);
        } finally {
          dio.close();
        }
        if (!isCurrent() || generation != _contentGeneration) return false;
        final variables = located.result.threadVariables;
        final error = EasyRefreshUtils.responseError(
          context,
          located.result,
          user,
          variables.member_uid,
        );
        if (error != null) {
          setState(() => _error = error);
          return false;
        }
        if (variables.member_uid != (user?.uid ?? 0)) return false;
        _verifiedReplies = variables.threadInfo.replies;
        setState(() {
          _focusedPage = true;
          _focusedPpp = int.tryParse(located.result.threadVariables.ppp);
          _initialPage = located.page;
          preCachedItemNum = 0;
          _page = located.page + 1;
          _hasMore = hasMoreThreadPages(
            page: located.page,
            postsPerPage: _focusedPpp ?? 15,
            replies: variables.threadInfo.replies,
          );
          viewThreadQuery = ViewThreadQuery();
          _viewThreadResult = located.result;
          _postList = located.result.threadVariables.postList;
          postCommentList = Map.of(located.result.threadVariables.commentList);
          _isFirstLoading = false;
          _error = null;
        });
        index = _postList.indexWhere((post) => post.pid == pid);
        _controller.resetFooter();
      }
      if (!isCurrent()) return false;
      setState(() => _highlightPid = pid);
      await WidgetsBinding.instance.endOfFrame;
      if (!isCurrent() || !_postAutoScrollController.hasClients) return false;
      await _postAutoScrollController.scrollToIndex(
        index,
        preferPosition: AutoScrollPosition.begin,
      );
      if (!isCurrent()) return false;
      _recordReadingPosition(pid: pid);
      unawaited(_positionWriter.flush());
      await _postAutoScrollController.highlight(index);
      return true;
    } catch (_) {
      if (isCurrent()) EasyLoading.showError(S.of(context).postLocateFailed);
      return false;
    } finally {
      if (mounted && request == _locateGeneration)
        setState(() => _locatingPost = false);
    }
  }

  AutoScrollController _postAutoScrollController = AutoScrollController();

  Future<void> _checkAppendAvailability(User viewer, int pid) async {
    if (_appendAvailable != null || _checkingAppend) return;
    _checkingAppend = true;
    final account = context.read<DiscuzAndUserNotifier>();
    Dio? dio;
    bool? available;
    try {
      dio = await NetworkUtils.getDioWithPersistCookieJar(viewer);
      if (!mounted || !identical(_session, account.sessionIdentity)) return;
      final client = ForumPostActions(
        DiscuzWebClient(ForumInteractionClient(dio, discuz.baseURL)),
        viewer.uid, tid, pid: pid,
      );
      await client.load(ForumPostAction.append);
      available = true;
    } on ForumApiException catch (error) {
      available = error.code == 'forum_security_challenge';
    } catch (_) {
      // A temporary network failure can be retried when the thread reloads.
    } finally {
      dio?.close();
      _checkingAppend = false;
      if (available != null && mounted &&
          identical(_session, account.sessionIdentity)) {
        setState(() => _appendAvailable = available);
      }
    }
  }

  Widget _buildReadingPost(int index, {bool asSliver = false}) {
    final post = _postList[index];
    final variables = _viewThreadResult.threadVariables;
    final user = context.watch<DiscuzAndUserNotifier>().userFor(discuz);
    final canComment =
        !_isFirstLoading &&
        _error?.errorType != ErrorType.userExpired &&
        user != null &&
        user.uid > 0 &&
        variables.member_uid == user.uid &&
        variables.commentsEnabled;
    final content = PostWidget(
      discuz,
      post,
      _viewThreadResult.threadVariables.threadInfo.authorId,
      _viewThreadResult.threadVariables.formHash,
      key: ValueKey('reading-post-${post.pid}'),
      // The complete post, including its actions, owns the separator below.
      showSeparator: false,
      sessionUid: _isFirstLoading || _error?.errorType == ErrorType.userExpired
          ? 0
          : variables.member_uid,
      canManageRatings: !_isFirstLoading &&
          _error?.errorType != ErrorType.userExpired &&
          user != null &&
          variables.member_uid == user.uid &&
          variables.isModerator > 0,
      isBestAnswer: variables.reward?.bestPid == post.pid && post.pid > 0,
      onAppend: _appendAvailable == true &&
              user != null &&
              user.uid == variables.member_uid &&
              user.uid == post.authorId &&
              post.pid > 0
          ? () async {
              final result = await openForumPostAction(
                context, discuz, ForumPostAction.append, tid, pid: post.pid,
              );
              if (mounted && result == true) _controller.callRefresh();
            }
          : null,
      reward: post.first ? _viewThreadResult.threadVariables.reward : null,
      onAddComment: !canComment
          ? null
          : () async {
              final changed = await showPlatformDialog<bool>(
                context: context,
                barrierDismissible: false,
                builder: (_) => PostCommentDialog(
                  discuz: discuz,
                  user: user!,
                  tid: tid,
                  pid: post.pid,
                ),
              );
              if (mounted && changed == true) _controller.callRefresh();
            },
      commentCount: int.tryParse(
        '${_viewThreadResult.threadVariables.commentCounts['${post.pid}'] ?? ''}',
      ),
      onContentChanged: () {
        _controller.callRefresh();
      },
      asSliver: asSliver,
      debateSide: post.first || post.anonymous || variables.debate == null
          ? null
          : viewThreadQuery.debateSide ??
                variables.debate!.sideForPost(post.pid),
      onBodyReady: index == 0 ? _restoreReadingPositionWhenReady : null,
      tid: tid,
      fid: _viewThreadResult.threadVariables.fid,
      onAuthorSelectedCallback: post.anonymous || post.authorId <= 0
          ? null
          : () => _setAuthorFilter(
              viewThreadQuery.authorId == post.authorId ? 0 : post.authorId,
            ),
      authorFilterSelected: viewThreadQuery.authorId == post.authorId,
      postCommentList: postCommentList,
      ignoreFontCustomization: ignoreFontCustomization,
      jumpToPidCallback: (pid) {
        scrollToPid(pid);
      },
    );
    if (!post.first) {
      final action = BestAnswerButton(
        discuz: discuz,
        variables: _viewThreadResult.threadVariables,
        post: post,
        onChanged: () {
          _controller.callRefresh();
        },
      );
      return CupertinoSeparatedItem(
        sliver: asSliver,
        child: asSliver
            ? SliverMainAxisGroup(
                slivers: [
                  content,
                  SliverToBoxAdapter(child: action),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [content, action],
              ),
      );
    }
    final feedback = ThreadFeedbackBar(
      key: ValueKey('feedback-$tid'),
      sessionUid: _isFirstLoading || _error?.errorType == ErrorType.userExpired
          ? 0
          : _viewThreadResult.threadVariables.member_uid,
      discuz: discuz,
      tid: tid,
      formhash: _viewThreadResult.threadVariables.formHash,
      voted: _viewThreadResult.threadVariables.threadInfo.recommended,
      positiveCount:
          _viewThreadResult.threadVariables.threadInfo.recommendCount,
      negativeCount:
          _viewThreadResult.threadVariables.threadInfo.disrecommendCount,
    );
    final ratings =
        shouldLoadFirstPostRatings(
          discuz.baseURL,
          variables.threadInfo.views,
          post.first,
        )
        ? PostRatingsInline(
            key: ValueKey(
              'ratings-${discuz.baseURL}-${post.pid}-${user?.uid}-${user?.auth}-$_contentGeneration',
            ),
            discuz: discuz,
            user: user,
            tid: tid,
            pid: post.pid,
            asSliver: asSliver,
          )
        : null;
    return CupertinoSeparatedItem(
      sliver: asSliver,
      child: asSliver
          ? SliverMainAxisGroup(
              slivers: [
                content,
                if (ratings != null) ratings,
                SliverToBoxAdapter(child: feedback),
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [content, if (ratings != null) ratings, feedback],
            ),
    );
  }

  Widget _buildReplyTargetBanner(BuildContext context) {
    return Consumer<ReplyPostNotifierProvider>(
      builder: (context, replyPost, child) {
        final post = replyPost.post;
        if (post == null || _viewThreadResult.threadVariables.member_uid == 0) {
          return const SizedBox.shrink();
        }
        return ThreadReplyTargetBanner(
          author: post.author,
          messageHtml: post.message,
          picturePlaceholder: S.of(context).pictureTagInMessage,
          embeddedInComposer: true,
          onDismiss: () {
            VibrationUtils.vibrateWithClickIfPossible();
            Provider.of<ReplyPostNotifierProvider>(
              context,
              listen: false,
            ).setPost(null);
          },
        );
      },
    );
  }

  void _toggleReplyPanel() {
    VibrationUtils.vibrateWithClickIfPossible();
    if (dialogStatus == SHOW_SMILEY_DIALOG) {
      FocusScope.of(context).requestFocus(_focusNode);
      setState(() => dialogStatus = SHOW_NONE_DIALOG);
    } else {
      FocusScope.of(context).unfocus();
      setState(() => dialogStatus = SHOW_SMILEY_DIALOG);
    }
  }

  @override
  Widget build(BuildContext context) {
    ModalRoute<Object?>? route = ModalRoute.of(context);
    final user = this.user;
    final variables = _viewThreadResult.threadVariables;
    final thread = variables.threadInfo;
    final status = int.tryParse(thread.status);
    final canSetReplyNotices = !_isFirstLoading &&
        !_savingReplyNotices &&
        _error?.errorType != ErrorType.userExpired &&
        user != null &&
        user.uid > 0 &&
        variables.member_uid == user.uid &&
        thread.authorId == user.uid &&
        thread.tid == tid &&
        status != null &&
        (int.tryParse(thread.displayOrder) ?? -1) >= 0;
    final receivesNotices = status != null &&
        ForumInteractionClient.receivesThreadReplyNotices(status);
    final canReviewActivity =
        user != null &&
        variables.member_uid == user.uid &&
        (variables.threadInfo.authorId == user.uid ||
            variables.isModerator > 0 ||
            {1, 2}.contains(variables.groupId));
    final loadedSubject = _viewThreadResult.threadVariables.threadInfo.subject;
    final passedSubject = widget.passedSubject?.trim() ?? '';
    final initialSubject = passedSubject.isEmpty
        ? S.of(context).viewThreadTitle
        : passedSubject;
    final threadSubject = HtmlUnescape().convert(
      loadedSubject.isNotEmpty ? loadedSubject : initialSubject,
    );
    final favoriteThreadInDatabase = favoriteThreadDao?.getFavoriteThreadByTid(
      tid,
      discuz,
      uid: user?.uid ?? 0,
    );
    // A long main post must share the outer viewport to lay out only nearby
    // blocks. Replies and short/Material posts retain their existing box path.
    final lazyFirstPost = _hasLazyFirstPost;
    final threadClosed = _viewThreadResult.threadVariables.threadInfo.closed;
    final showReplyPanel = dialogStatus == SHOW_SMILEY_DIALOG;

    _updateNavigationTitle();
    final previousPageTitle =
        !context
            .watch<UserPreferenceNotifierProvider>()
            .forumDisplay
            .showForumName
        ? ''
        : (route is CupertinoPageRoute<dynamic> &&
              route.previousTitle.value != null)
        ? route.previousTitle.value
        : context.read<DiscuzAndUserNotifier>().discuz?.siteName;
    final adaptiveAppBar = PlatformAppBar(
      automaticallyImplyLeading: this.onClosed == null ? true : false,
      cupertino: (_, __) => CupertinoNavigationBarData(
        heroTag: this.onClosed == null ? null : "viewthread_${tid}",
        transitionBetweenRoutes: false,
        previousPageTitle: previousPageTitle,
      ),
      leading: this.onClosed == null
          ? null
          : PlatformBackButton(
              onPressed: onClosed,
              previousPageTitle: previousPageTitle,
            ),
      // Reveal the compact title only after the full title leaves the viewport.
      title: ValueListenableBuilder<bool>(
        valueListenable: _showNavigationTitle,
        builder: (context, visible, _) => visible
            ? Text(threadSubject, maxLines: 1, overflow: TextOverflow.ellipsis)
            : const SizedBox.shrink(),
      ),
      liquidGlassUseNativeToolbar: false,
      trailingActions: [
        if (hasDiscuzNotification(context))
          buildDiscuzNotificationAppbarIcon(context),
        if (favoriteThreadDao != null)
          PlatformIconButton(
            liquidGlassSymbol: favoriteThreadInDatabase == null
                ? 'heart'
                : 'heart.fill',
            onPressed: () async {
              VibrationUtils.vibrateWithClickIfPossible();
              if (favoriteThreadInDatabase == null) {
                await _changeFavorite(true);
              } else {
                await _changeFavorite(false);
              }
            },
            icon: Icon(
              favoriteThreadInDatabase == null
                  ? PlatformIcons(context).favoriteOutline
                  : PlatformIcons(context).favoriteSolid,
              size: 24,
              color: favoriteThreadInDatabase == null
                  ? null
                  : Theme.of(context).colorScheme.primary,
              semanticLabel: S.of(context).favoriteThreadTooltip,
            ),
          ),
        PlatformIconButton(
          liquidGlassSymbol: viewThreadQuery.timeAscend
              ? 'arrow.up'
              : 'arrow.down',
          icon: Icon(
            viewThreadQuery.timeAscend
                ? PlatformIcons(context).upArrow
                : PlatformIcons(context).downArrow,
            size: 20,
            semanticLabel: viewThreadQuery.timeAscend
                ? S.of(context).sortThreadInAscendOrder
                : S.of(context).sortThreadInDescendOrder,
          ),
          onPressed: () {
            VibrationUtils.vibrateWithClickIfPossible();
            viewThreadQuery.timeAscend = !viewThreadQuery.timeAscend;
            setNewViewThreadQuery(viewThreadQuery);
          },
        ),
        ValueListenableBuilder(
          valueListenable: forumFeedFilters(discuz, user),
          builder: (context, rules, _) {
            final muted = rules.any((rule) => rule['tid'] == tid);
            return PlatformPopupMenu(
          icon: Icon(PlatformIcons(context).ellipsis, size: 24),
          options: [
            if (favoriteThreadDao != null && favoriteThreadInDatabase == null &&
                user != null && variables.member_uid == user.uid)
              PopupMenuOption(
                label: S.of(context).favoriteWithNote,
                onTap: (_) => _favoriteWithNote(),
              ),
            if (canSetReplyNotices)
              PopupMenuOption(
                label: receivesNotices
                    ? S.of(context).forumDisableReplyNotices
                    : S.of(context).forumEnableReplyNotices,
                onTap: (_) => _setThreadReplyNotices(user, !receivesNotices),
              ),
            PopupMenuOption(
              label: muted ? S.of(context).forumUnmuteThread : S.of(context).forumMuteThread,
              onTap: (_) async {
                final store = forumFeedFilters(discuz, user);
                final id = 'thread:$tid';
                try {
                  await (muted
                      ? store.remove(id)
                      : store.put({'id': id, 'tid': tid, 'label': loadedSubject}));
                } catch (_) {
                  if (context.mounted) EasyLoading.showError(S.of(context).forumLocalSaveFailed);
                }
              },
            ),
            if (viewThreadQuery.authorId != 0 || variables.threadInfo.authorId > 0)
              PopupMenuOption(
                label: viewThreadQuery.authorId != 0
                    ? S.of(context).seeAllReplies
                    : S.of(context).communityOnlyThreadAuthor,
                onTap: (_) => _setAuthorFilter(
                  viewThreadQuery.authorId != 0 ? 0 : variables.threadInfo.authorId,
                ),
              ),
            PopupMenuOption(
              label: S.of(context).threadAttachments,
              onTap: (_) => _openAttachments(),
            ),
            if (loadedSubject.isNotEmpty)
              PopupMenuOption(
                label: S.of(context).forumRelatedThreads,
                onTap: (_) => openForumContent(context, discuz, ForumContentKind.relatedThreads, id: tid),
              ),
            if (loadedSubject.isNotEmpty)
              PopupMenuOption(
                label: S.of(context).forumThreadTags,
                onTap: (_) => pushDetailPage(
                  context,
                  platformPageRoute(
                    context: context,
                    builder: (_) => ForumBrowsePage(discuz, tid: tid),
                  ),
                ),
              ),
            if (variables.threadInfo.moderated)
              PopupMenuOption(
                label: S.of(context).threadModerationHistory,
                onTap: (_) => openForumContent(context, discuz, ForumContentKind.moderation, id: tid),
              ),
            if (user != null &&
                variables.member_uid == user.uid &&
                HtmlUnescape().convert(variables.debate?.judge ?? '') == user.username)
              PopupMenuOption(
                label: S.of(context).forumDebateRuling,
                onTap: (_) async {
                  final result = await openForumPostAction(
                    context, discuz, ForumPostAction.debate, tid,
                  );
                  if (mounted && result == true) _controller.callRefresh();
                },
              ),
            if (user != null && variables.member_uid == user.uid &&
                variables.threadInfo.authorId == user.uid &&
                variables.threadInfo.special == 0 && variables.threadInfo.price > 0)
              PopupMenuOption(
                label: S.of(context).threadBuyerHistory,
                onTap: (_) => openForumContent(context, discuz, ForumContentKind.buyers, id: tid),
              ),
            if (_collectionsAvailable && user != null && variables.member_uid == user.uid)
              PopupMenuOption(
                label: S.of(context).addToForumCollection,
                onTap: (_) => openForumCollectionPicker(context, discuz, tid),
              ),
            if (_viewThreadResult.threadVariables.isModerator > 0 &&
                user != null)
              PopupMenuOption(
                label: S.of(context).moderateThread,
                onTap: (_) async {
                  var deleted = false;
                  final changed = await Navigator.push<bool>(
                    context,
                    platformPageRoute(
                      context: context,
                      builder: (_) => ModerateThreadPage(
                        discuz: discuz,
                        user: user!,
                        tid: tid,
                        onTopicDeleted: () => deleted = true,
                      ),
                    ),
                  );
                  if (!mounted || changed != true) return;
                  if (deleted) {
                    if (onClosed case final close?) {
                      close();
                    } else {
                      await Navigator.maybePop(context);
                    }
                  } else {
                    _controller.callRefresh();
                  }
                },
              ),
            PopupMenuOption(
              label: S.of(context).openViaInternalBrowser,
              onTap: (option) {
                VibrationUtils.vibrateWithClickIfPossible();
                Navigator.push(
                  context,
                  platformPageRoute(
                    iosTitle: S.of(context).openViaInternalBrowser,
                    context: context,
                    builder: (context) => InternalWebviewBrowserPage(
                      discuz,
                      user,
                      URLUtils.getViewThreadURL(discuz, tid),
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
                  URLUtils.getViewThreadURL(discuz, tid),
                  subject: _viewThreadResult.threadVariables.threadInfo.subject,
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
            );
          },
        ),
      ],
    );

    return PlatformScaffold(
      appBar: adaptiveAppBar,
      iosContentPadding: true,
      body: CupertinoComposerViewport(
        child: Column(
          mainAxisSize: MainAxisSize.max,
          children: [
            Expanded(
              child: NotificationListener<ScrollStartNotification>(
                onNotification: (notification) {
                  if (notification.depth == 0 &&
                      notification.dragDetails != null) {
                    _readingRestorer.cancel();
                  }
                  return false;
                },
                child: EasyRefresh(
                  header: EasyRefreshUtils.i18nClassicHeader(
                    context,
                    position: IndicatorPosition.locator,
                    safeArea: false,
                  ),
                  footer: EasyRefreshUtils.i18nClassicFooter(
                    context,
                    safeArea: false,
                  ),
                  refreshOnStart: true,
                  controller: _controller,
                  //scrollController: _scrollController,
                  onRefresh: _invalidateContent,
                  onLoad: _loadForumContent,
                  // if first load then should display a loading screen
                  child: SelectionArea(
                    child: CustomScrollView(
                      controller: _postAutoScrollController,
                      slivers: [
                        const HeaderLocator.sliver(),
                        if (!_isFirstLoading &&
                            _viewThreadResult.errorResult == null)
                          SliverToBoxAdapter(
                            key: _subjectSliverKey,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                12,
                                16,
                                12,
                              ),
                              child: Semantics(
                                header: true,
                                child: Text(
                                  threadSubject,
                                  softWrap: true,
                                  overflow: TextOverflow.visible,
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurface,
                                        fontWeight: FontWeight.bold,
                                        height: 1.3,
                                      ),
                                ),
                              ),
                            ),
                          ),
                        if (canSetReplyNotices && !receivesNotices && _error == null)
                          SliverToBoxAdapter(
                            child: PlatformListTile(
                              leading: const Icon(Icons.notifications_off_outlined),
                              title: Text(S.of(context).forumEnableReplyNotices),
                              subtitle: Text(S.of(context).ownerReplyNoticesOff),
                              onTap: () => _setThreadReplyNotices(user, true),
                            ),
                          ),
                        if (_error != null)
                          SliverList(
                            delegate: SliverChildBuilderDelegate((context, _) {
                              return ErrorCard(
                                _error!,
                                () {
                                  _controller.callRefresh();
                                },
                                errorType: _error!.errorType,
                                largeSize: _postList.isEmpty,
                                webpageUrl: URLUtils.getViewThreadURL(
                                  discuz,
                                  tid,
                                ),
                              );
                            }, childCount: 1),
                          ),
                        if (_postList.isEmpty && _error == null)
                          SliverList(
                            delegate: SliverChildBuilderDelegate((
                              context,
                              index,
                            ) {
                              return _isFirstLoading
                                  ? LoadingStateWidget(hintText: initialSubject)
                                  : EmptyListScreen(EmptyItemType.post);
                            }, childCount: 1),
                          ),
                        if (_viewThreadResult.threadVariables.poll != null)
                          SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (context, index) {
                                return PollWidget(
                                  _viewThreadResult.threadVariables.poll!,
                                  _viewThreadResult.threadVariables.formHash,
                                  tid,
                                  _viewThreadResult.threadVariables.fid,
                                  forum: discuz,
                                  onVoted: () => _controller.callRefresh(),
                                );
                              },
                              childCount:
                                  _viewThreadResult.threadVariables.poll != null
                                  ? 1
                                  : 0,
                            ),
                          ),
                        SliverToBoxAdapter(
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            children: [
                              if (_viewThreadResult
                                  .threadVariables
                                  .threadPayRequired)
                                ForumActionButton(
                                  discuz: discuz,
                                  tid: tid,
                                  purchase: true,
                                  label: S.of(context).forumBuyThread,
                                  onChanged: () {
                                    _controller.callRefresh();
                                  },
                                ),
                            ],
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: FutureBuilder<Map<int, String>>(
                            future: _replyCreditNames,
                            builder: (context, names) {
                              final thread =
                                  _viewThreadResult.threadVariables.threadInfo;
                              return ReplyBenefitsCard(
                                pool: thread.replyCredit,
                                credit: thread.creditRule,
                                rush: thread.rushReply,
                                onOpenWinners: _openRushWinners,
                                closed: threadClosed,
                                creditName:
                                    names.data?[thread.creditRule?.creditType],
                              );
                            },
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: SpecialThreadCard(
                            debate: _viewThreadResult.threadVariables.debate,
                            debateFilter: viewThreadQuery.debateSide,
                            onFilterDebate: _filterDebate,
                            onSupportDebate:
                                !threadClosed &&
                                    !_submittingDebateVote &&
                                    !_isFirstLoading &&
                                    user != null &&
                                    _viewThreadResult
                                            .threadVariables
                                            .member_uid ==
                                        user!.uid &&
                                    _viewThreadResult
                                            .threadVariables
                                            .debate
                                            ?.ended ==
                                        false &&
                                    _viewThreadResult
                                            .threadVariables
                                            .debate
                                            ?.voted ==
                                        false
                                ? _voteDebate
                                : null,
                            tradeItems:
                                _viewThreadResult.threadVariables.tradeItems,
                            onOpenTrade: _openTrade,
                            onActivityReview: canReviewActivity
                                ? () => Navigator.push<void>(
                                    context,
                                    platformPageRoute(
                                      context: context,
                                      builder: (_) => ActivityReviewPage(
                                        discuz,
                                        user!,
                                        tid,
                                        onChanged: () {
                                          if (mounted)
                                            _controller.callRefresh();
                                        },
                                      ),
                                    ),
                                  )
                                : null,
                            onActivityRegistration: user == null
                                ? null
                                : () async {
                                    final changed = await Navigator.push<bool>(
                                      context,
                                      platformPageRoute(
                                        context: context,
                                        builder: (_) =>
                                            ActivityRegistrationPage(
                                              discuz: discuz,
                                              user: user!,
                                              tid: tid,
                                            ),
                                      ),
                                    );
                                    if (mounted && changed == true)
                                      _controller.callRefresh();
                                  },
                            activity:
                                _viewThreadResult.threadVariables.activity,
                            threadSort:
                                _viewThreadResult.threadVariables.threadSort,
                            onSelectPost: (pid) {
                              scrollToPid(pid);
                            },
                            onOpenWebsite: () => Navigator.push(
                              context,
                              platformPageRoute(
                                context: context,
                                builder: (_) => InternalWebviewBrowserPage(
                                  discuz,
                                  user,
                                  URLUtils.getViewThreadURL(discuz, tid),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (_locatingPost)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(S.of(context).postLocating),
                            ),
                          ),
                        if (_focusedPage)
                          SliverToBoxAdapter(
                            child: PlatformTextButton(
                              onPressed: () => _controller.callRefresh(),
                              child: Text(S.of(context).postReturnThread),
                            ),
                          ),
                        if (lazyFirstPost) ...[
                          SliverToBoxAdapter(
                            child: AutoScrollTag(
                              key: const ValueKey('lazy-first-post-anchor'),
                              controller: _postAutoScrollController,
                              index: 0,
                              highlightColor: Theme.of(context)
                                  .colorScheme
                                  .primaryContainer,
                              child: SizedBox(
                                height: _highlightPid == _postList.first.pid
                                    ? 4
                                    : 0,
                              ),
                            ),
                          ),
                          _buildReadingPost(0, asSliver: true),
                        ],
                        SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (context, localIndex) {
                              final index =
                                  localIndex + (lazyFirstPost ? 1 : 0);
                              return Column(
                                children: [
                                  AutoScrollTag(
                                    key: ValueKey(index),
                                    controller: _postAutoScrollController,
                                    index: index,
                                    highlightColor: Theme.of(context)
                                        .colorScheme
                                        .primaryContainer,
                                    child: _buildReadingPost(index),
                                  ),
                                  if (index % 10 == 0 && index != 0)
                                    Consumer<UserPreferenceNotifierProvider>(
                                      builder: (context, value, child) {
                                        if (value.signature.includesApp &&
                                            index > 15) {
                                          return Container();
                                        } else {
                                          return const AppBannerAdWidget();
                                        }
                                      },
                                    ),
                                ],
                              );
                            },
                            childCount:
                                _postList.length - (lazyFirstPost ? 1 : 0),
                          ),
                        ),
                        if (!threadClosed &&
                            (user == null ||
                                _viewThreadResult.threadVariables.member_uid ==
                                    0 ||
                                _viewThreadResult.errorResult != null))
                          const SliverSafeArea(
                            top: false,
                            left: false,
                            right: false,
                            sliver: SliverToBoxAdapter(),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // comment parts
            if (threadClosed)
              Container(
                color: Theme.of(context).colorScheme.error
                    .withValues(alpha: 0.1),
                child: SafeArea(
                  top: false,
                  minimum: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        S.of(context).threadIsClosed,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (!threadClosed && _viewThreadResult.errorResult == null)
              Consumer<DiscuzAndUserNotifier>(
                builder: (context, discuzAndUser, child) {
                  final replyUser = discuzAndUser.userFor(discuz);
                  if (replyUser != null &&
                      _viewThreadResult.threadVariables.member_uid ==
                          replyUser.uid) {
                    return _withReplyPermission(
                      replyUser,
                      Container(
                        //padding: EdgeInsets.all(4.0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_viewThreadResult.threadVariables.debate
                                case final debate?)
                              if (!debate.ended)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  child: Wrap(
                                    spacing: 5,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(S.of(context).debateReplySide),
                                      for (final side in DebateSide.values)
                                        PlatformChoiceChip(
                                          label: DebateSideLabel(side),
                                          selected:
                                              (debate.sideForAuthor(
                                                    replyUser.uid,
                                                  ) ??
                                                  _replyDebateSide) ==
                                              side,
                                          onSelected:
                                              debate.sideForAuthor(
                                                    replyUser.uid,
                                                  ) ==
                                                  null
                                              ? (_) => setState(
                                                  () => _replyDebateSide = side,
                                                )
                                              : null,
                                        ),
                                    ],
                                  ),
                                ),
                            // input fields
                            if (_viewThreadResult.threadVariables.member_uid !=
                                0)
                              Column(
                                children: [
                                  if (dioLoaded)
                                    CaptchaWidget(
                                      dio,
                                      discuz,
                                      user,
                                      "post",
                                      captchaController: _captchaController,
                                    ),
                                  if (_replyVoice case final options?)
                                    SafeArea(
                                      top: false,
                                      child: MessageComposerSurface(
                                        margin: const EdgeInsets.fromLTRB(
                                          8,
                                          4,
                                          8,
                                          4,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                        ),
                                        borderRadius: BorderRadius.circular(24),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            _buildReplyTargetBanner(context),
                                            ForumVoiceRecorder(
                                              options: options,
                                              onRecorded: (voice) async {
                                                await _addDraftAttachment(
                                                  voice.name,
                                                  voice.file.openRead(),
                                                  false,
                                                );
                                                return false;
                                              },
                                              onClosed: () => setState(
                                                () => _replyVoice = null,
                                              ),
                                              onSend: () => _sendReply(),
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                  else if (visualStyle(context) ==
                                      AppVisualStyle.cupertino)
                                    CupertinoThreadReplyComposer(
                                      key: const ValueKey(
                                        'thread-reply-composer',
                                      ),
                                      discuz: discuz,
                                      controller: _replyController,
                                      focusNode: _focusNode,
                                      replyTarget: _buildReplyTargetBanner(
                                        context,
                                      ),
                                      panelVisible: showReplyPanel,
                                      sendStatus: _sendReplyStatus,
                                      onTogglePanel: _toggleReplyPanel,
                                      onVoice: (options) =>
                                          _recordReplyVoice(context, options),
                                      onSend: () {
                                        VibrationUtils.vibrateWithClickIfPossible();
                                        _sendReply();
                                      },
                                    )
                                  else
                                    SafeArea(
                                      top: false,
                                      bottom: !showReplyPanel,
                                      child: MessageComposerSurface(
                                        key: const ValueKey(
                                          'thread-reply-composer',
                                        ),
                                        margin: EdgeInsets.fromLTRB(
                                          8,
                                          4,
                                          8,
                                          isCupertino(context) ? 2 : 8,
                                        ),
                                        padding: const EdgeInsets.all(6),
                                        borderRadius: BorderRadius.circular(24),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            _buildReplyTargetBanner(context),
                                            Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.end,
                                              children: [
                                                PlatformIconButton(
                                                  liquidGlassSymbol:
                                                      dialogStatus ==
                                                          SHOW_SMILEY_DIALOG
                                                      ? 'keyboard'
                                                      : 'plus',
                                                  liquidGlassButtonSize: 44,
                                                  liquidGlassIconSize: 17,
                                                  icon: AnimatedSwitcher(
                                                    duration:
                                                        AppMotion.duration(
                                                          context,
                                                          140,
                                                        ),
                                                    child: Icon(
                                                      dialogStatus ==
                                                              SHOW_SMILEY_DIALOG
                                                          ? PlatformIcons(
                                                              context,
                                                            ).keyboard
                                                          : PlatformIcons(
                                                              context,
                                                            ).add,
                                                      key: ValueKey(
                                                        dialogStatus ==
                                                            SHOW_SMILEY_DIALOG,
                                                      ),
                                                      size: 20,
                                                      semanticLabel:
                                                          dialogStatus ==
                                                              SHOW_SMILEY_DIALOG
                                                          ? S
                                                                .of(context)
                                                                .closeKeyboardTooltip
                                                          : S
                                                                .of(context)
                                                                .extraFuncButtonTooltip,
                                                    ),
                                                  ),
                                                  onPressed: () {
                                                    VibrationUtils.vibrateWithClickIfPossible();
                                                    if (dialogStatus ==
                                                        SHOW_SMILEY_DIALOG) {
                                                      FocusScope.of(context)
                                                          .requestFocus(
                                                            _focusNode,
                                                          );
                                                      setState(
                                                        () => dialogStatus =
                                                            SHOW_NONE_DIALOG,
                                                      );
                                                    } else {
                                                      FocusScope.of(context)
                                                          .unfocus();
                                                      setState(
                                                        () => dialogStatus =
                                                            SHOW_SMILEY_DIALOG,
                                                      );
                                                    }
                                                  },
                                                ),
                                                const SizedBox(width: 3),
                                                Expanded(
                                                  child: PostTextField(
                                                    discuz,
                                                    _replyController,
                                                    focusNode: _focusNode,
                                                    embeddedInComposer: true,
                                                  ),
                                                ),
                                                const SizedBox(width: 5),
                                                ValueListenableBuilder<bool>(
                                                  valueListenable:
                                                      showExtraButton,
                                                  builder: (context, showExtra, _) {
                                                    final canSend = !showExtra;
                                                    if (_sendReplyStatus ==
                                                        SendReplyStatus
                                                            .loading) {
                                                      return const SizedBox.square(
                                                        dimension: 44,
                                                        child: Center(
                                                          child: SizedBox.square(
                                                            dimension: 18,
                                                            child:
                                                                PlatformCircularProgressIndicator(),
                                                          ),
                                                        ),
                                                      );
                                                    }
                                                    if (_sendReplyStatus ==
                                                        SendReplyStatus
                                                            .success) {
                                                      return PlatformIconButton(
                                                        liquidGlassSymbol: 'checkmark.circle.fill',
                                                        liquidGlassButtonSize:
                                                            44,
                                                        liquidGlassIconSize: 17,
                                                        icon: Icon(
                                                          AppPlatformIcons(
                                                            context,
                                                          ).checkCircleSolid,
                                                          size: 20,
                                                          color: Theme.of(
                                                            context,
                                                          ).colorScheme.primary,
                                                        ),
                                                        onPressed: null,
                                                      );
                                                    }
                                                    if (_sendReplyStatus ==
                                                        SendReplyStatus.fail) {
                                                      return PlatformIconButton(
                                                        liquidGlassSymbol: 'exclamationmark.triangle',
                                                        liquidGlassButtonSize:
                                                            44,
                                                        liquidGlassIconSize: 17,
                                                        icon: Icon(
                                                          AppPlatformIcons(
                                                            context,
                                                          ).errorOutline,
                                                          size: 20,
                                                          color: Theme.of(
                                                            context,
                                                          ).colorScheme.error,
                                                        ),
                                                        onPressed: null,
                                                      );
                                                    }
                                                    final voice =
                                                        PostPermissionGate.voiceOptionsOf(
                                                          context,
                                                        );
                                                    if (!canSend &&
                                                        voice != null) {
                                                      return ForumVoiceButton(
                                                        onPressed: () =>
                                                            _recordReplyVoice(
                                                              context,
                                                              voice,
                                                            ),
                                                      );
                                                    }
                                                    if (!isCupertino(context)) {
                                                      return MaterialMessageSendButton(
                                                        onPressed: canSend
                                                            ? () {
                                                                VibrationUtils.vibrateWithClickIfPossible();
                                                                _sendReply();
                                                              }
                                                            : null,
                                                      );
                                                    }
                                                    return PlatformIconButton(
                                                      liquidGlassSymbol:
                                                          'arrow.up',
                                                      liquidGlassButtonSize: 44,
                                                      liquidGlassIconSize: 17,
                                                      color: canSend
                                                          ? Theme.of(context)
                                                                .colorScheme
                                                                .primary
                                                          : null,
                                                      icon: Icon(
                                                        PlatformIcons(context)
                                                            .upArrow,
                                                        size: 20,
                                                        color: canSend
                                                            ? (usesLiquidGlass(
                                                                    context,
                                                                  )
                                                                  ? Theme.of(
                                                                          context,
                                                                        )
                                                                        .colorScheme
                                                                        .onPrimary
                                                                  : Theme.of(
                                                                          context,
                                                                        )
                                                                        .colorScheme
                                                                        .primary)
                                                            : Theme.of(
                                                                context,
                                                              ).disabledColor,
                                                        semanticLabel: S
                                                            .of(context)
                                                            .send,
                                                      ),
                                                      onPressed: canSend
                                                          ? () {
                                                              VibrationUtils.vibrateWithClickIfPossible();
                                                              _sendReply();
                                                            }
                                                          : null,
                                                    );
                                                  },
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  CupertinoKeyboardAccessory(
                                    enabled:
                                        visualStyle(context) ==
                                        AppVisualStyle.cupertino,
                                    child: AnimatedSwitcher(
                                      duration: AppMotion.duration(
                                        context,
                                        200,
                                      ),
                                      reverseDuration: AppMotion.duration(
                                        context,
                                        140,
                                      ),
                                      switchInCurve: Curves.easeOutCubic,
                                      switchOutCurve: Curves.easeInCubic,
                                      child: showReplyPanel
                                          ? SafeArea(
                                              top: false,
                                              child: SmileyListScreen(
                                                (smiley) =>
                                                    insertSmiley(smiley),
                                                onAttachmentPressed:
                                                    (aid, path) =>
                                                        _handleReplyWithImage(
                                                          discuz,
                                                          aid,
                                                          path,
                                                        ),
                                                recentActions: [
                                                  SmileyPanelAction(
                                                    icon: PlatformIcons(context)
                                                        .collectionsSolid,
                                                    label: S
                                                        .of(context)
                                                        .addAPhoto,
                                                    onPressed: () =>
                                                        _extraFunctionsKey
                                                            .currentState
                                                            ?.pickImageFromGallery(),
                                                  ),
                                                  SmileyPanelAction(
                                                    icon: PlatformIcons(context)
                                                        .photoCameraSolid,
                                                    label: S
                                                        .of(context)
                                                        .takeAPicture,
                                                    onPressed: () =>
                                                        _extraFunctionsKey
                                                            .currentState
                                                            ?.takePicture(),
                                                  ),
                                                  SmileyPanelAction(
                                                    icon: PlatformIcons(context)
                                                        .attachment,
                                                    label: S
                                                        .of(context)
                                                        .selectAttachmentFile,
                                                    onPressed: () =>
                                                        _extraFunctionsKey
                                                            .currentState
                                                            ?.pickFile(),
                                                  ),
                                                ],
                                              ),
                                            )
                                          : const SizedBox.shrink(
                                              key: ValueKey(
                                                'thread_composer_panel_hidden',
                                              ),
                                            ),
                                    ),
                                  ),
                                  Offstage(
                                    offstage: true,
                                    child: ExtraFuncInThreadScreen(
                                      discuz,
                                      tid,
                                      _viewThreadResult.threadVariables.fid,
                                      key: _extraFunctionsKey,
                                      showHistoricalAttachment: false,
                                      saveDraftAttachment: _addDraftAttachment,
                                      onAttachFile: (aid, name) {
                                        if (mounted) {
                                          _replyController.insertFile(
                                            aid,
                                            name,
                                          );
                                          insertedAidList.add(aid);
                                        }
                                      },
                                      onReplyWithImage: (aid, path) =>
                                          _handleReplyWithImage(
                                            discuz,
                                            aid,
                                            path,
                                          ),
                                      onReplyWithHostedImage:
                                          (imageUrl, path) =>
                                              _handleReplyWithHostedImage(
                                                imageUrl,
                                                path,
                                              ),
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    );
                  } else {
                    return Container(width: 0, height: 0);
                  }
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleReplyWithImage(
    Discuz discuz,
    String aid,
    String path,
  ) async {
    if (!mounted || aid.isEmpty) return;
    _replyController.insertAttachment(aid, path);
    insertedAidList.add(aid);

    final savedInDatabase =
        await UserPreferencesUtils.getRecordHistoryEnabled();
    if (!savedInDatabase) return;

    final imageAttachmentDao = await AppDatabase.getImageAttachmentDao();
    final imageAttachment = imageAttachmentDao
        .findImageAttachmentByDiscuzAndAid(discuz, aid);
    if (imageAttachment != null) {
      imageAttachment.updateAt = DateTime.now();
      imageAttachmentDao.insertImageAttachmentWithKey(
        imageAttachment.key,
        imageAttachment,
      );
    } else {
      imageAttachmentDao.insertImageAttachment(
        ImageAttachment(aid, discuz, path),
      );
    }
  }

  void _handleReplyWithHostedImage(String imageUrl, String path) {
    if (!mounted || imageUrl.isEmpty) return;
    _replyController.insertHostedImage(imageUrl, path);
  }

  void insertSmiley(Smiley smiley) {
    if (!mounted) return;
    _replyController.insertText(
      '${SmileyText.smileyStartFlag}$smiley${SmileyText.smileyEndFlag}',
    );
  }
}

class ViewThreadQuery {
  int authorId = 0;
  bool timeAscend = true;
  DebateSide? debateSide;

  Map<String, String> generateForumQueriesMap() {
    Map<String, String> queriesMap = {};
    if (authorId != 0) {
      queriesMap["authorid"] = authorId.toString();
    }
    if (debateSide case final side?) queriesMap['stand'] = '${side.wire}';
    queriesMap["ordertype"] = timeAscend ? "0" : "1";
    return queriesMap;
  }
}
