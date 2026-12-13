import 'debate_side_label.dart';
import '../page/post_edit_page.dart';

import 'package:flutter/gestures.dart' show PointerDeviceKind;

import 'post_action_row.dart';
import 'post_copy_menu_option.dart';
import 'post_translation_button.dart';
import 'google_translation_controls.dart';
import '../utility/rating_allowance_cache.dart';
import '../utility/DashboardPreferences.dart';
import '../utility/forum_error.dart';
import 'ErrorCard.dart';
import '../page/PostRatingsPage.dart';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;

import '../client/PostReviewClient.dart';
import '../client/ForumInteractionClient.dart';
import '../page/PostRatingDialog.dart';
import '../entity/SpecialThread.dart';
import '../page/ForumListsPage.dart';

import 'dart:developer';

import 'package:dio/dio.dart';
import 'package:discuz_flutter/JsonResult/ViewThreadResult.dart';
import 'package:discuz_flutter/client/MobileApiClient.dart';
import 'package:discuz_flutter/JsonResult/BaseResult.dart';
import 'package:discuz_flutter/dao/BlockUserDao.dart';
import 'package:discuz_flutter/database/AppDatabase.dart';
import 'package:discuz_flutter/entity/BlockUser.dart';
import 'package:discuz_flutter/entity/Discuz.dart';
import 'package:discuz_flutter/entity/Post.dart';
import 'package:discuz_flutter/entity/User.dart';
import 'package:discuz_flutter/generated/l10n.dart';
import 'package:discuz_flutter/page/ReportContentPage.dart';
import 'package:discuz_flutter/page/UserProfilePage.dart';
import 'package:discuz_flutter/provider/DiscuzAndUserNotifier.dart';
import 'package:discuz_flutter/provider/DiscuzNotificationProvider.dart';
import 'package:discuz_flutter/provider/ReplyPostNotifierProvider.dart';
import 'package:discuz_flutter/provider/TypeSettingNotifierProvider.dart';
import 'package:discuz_flutter/provider/UserPreferenceNotifierProvider.dart';
import 'package:discuz_flutter/utility/AppPlatformIcons.dart';
import 'package:discuz_flutter/utility/FoundationModelFrameworkUtils.dart';
import 'package:discuz_flutter/utility/OnDeviceAiService.dart';
import 'package:discuz_flutter/utility/PostTextUtils.dart';
import 'package:discuz_flutter/utility/ReadingPerformanceProbe.dart';
import 'package:discuz_flutter/utility/TimeDisplayUtils.dart';
import 'package:discuz_flutter/utility/VibrationUtils.dart';
import 'package:discuz_flutter/widget/AttachmentWidget.dart';
import 'package:discuz_flutter/widget/DiscuzHtmlWidget.dart';
import 'package:discuz_flutter/widget/PostCommentWidget.dart';
import 'package:discuz_flutter/widget/post_status_badges.dart';
import 'package:discuz_flutter/widget/reading_glass_sliver_card.dart';
import 'package:discuz_flutter/widget/cupertino_separated_item.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:discuz_flutter/utility/PlatformAdaptiveWidgets.dart';
import 'package:provider/provider.dart';

import '../utility/NetworkUtils.dart';
import '../utility/UserPreferencesUtils.dart';
import 'UserAvatar.dart';
import 'PostSummaryWidget.dart';
import '../utility/post_translation_state.dart';
import '../utility/post_translation_service.dart';

int POST_BLOCKED = 1;
int POST_WARNED = 2;
int POST_REVISED = 4;
int POST_MOBILE = 8;

class PostWidget extends StatelessWidget {
  Post _post;
  Discuz _discuz;
  int _authorId;
  String formhash;
  VoidCallback? onAuthorSelectedCallback;
  final bool authorFilterSelected;
  JumpToPidCallback? jumpToPidCallback;
  Map<String, List<Comment>>? postCommentList;
  bool? ignoreFontCustomization = false;
  int? tid;
  int? fid;
  final bool asSliver;
  final bool showSeparator;
  final VoidCallback? onBodyReady;
  final VoidCallback? onContentChanged;
  final int? commentCount;
  final RewardInfo? reward;
  final DebateSide? debateSide;
  final bool isBestAnswer;
  final int sessionUid;
  final bool canManageRatings;
  final Future<void> Function()? onAddComment;
  final VoidCallback? onAppend;

  PostWidget(
    this._discuz,
    this._post,
    this._authorId,
    this.formhash, {
    super.key,
    this.asSliver = false,
    this.showSeparator = true,
    this.onBodyReady,
    this.onContentChanged,
    this.commentCount,
    this.reward,
    this.debateSide,
    this.isBestAnswer = false,
    this.sessionUid = 0,
    this.canManageRatings = false,
    this.onAddComment,
    this.onAppend,
    this.onAuthorSelectedCallback,
    this.authorFilterSelected = false,
    this.postCommentList,
    this.ignoreFontCustomization,
    this.jumpToPidCallback,
    this.fid,
    this.tid,
  });

  @override
  Widget build(BuildContext context) {
    return PostStatefulWidget(
      this._discuz,
      this._post,
      this._authorId,
      this.formhash,
      onAuthorSelectedCallback: this.onAuthorSelectedCallback,
      authorFilterSelected: authorFilterSelected,
      postCommentList: this.postCommentList,
      ignoreFontCustomization: this.ignoreFontCustomization,
      jumpToPidCallback: this.jumpToPidCallback,
      fid: this.fid,
      tid: this.tid,
      asSliver: asSliver,
      showSeparator: showSeparator,
      onBodyReady: onBodyReady,
      onContentChanged: onContentChanged,
      commentCount: commentCount,
      reward: reward,
      debateSide: debateSide,
      isBestAnswer: isBestAnswer,
      sessionUid: sessionUid,
      canManageRatings: canManageRatings,
      onAddComment: onAddComment,
      onAppend: onAppend,
    );
  }
}

class PostStatefulWidget extends StatefulWidget {
  Post _post;
  Discuz _discuz;
  int _authorId;
  String formhash;
  VoidCallback? onAuthorSelectedCallback;
  final bool authorFilterSelected;
  JumpToPidCallback? jumpToPidCallback;
  Map<String, List<Comment>>? postCommentList;
  bool? ignoreFontCustomization = false;
  int? tid;
  int? fid;
  final bool asSliver;
  final bool showSeparator;
  final VoidCallback? onBodyReady;
  final VoidCallback? onContentChanged;
  final int? commentCount;
  final RewardInfo? reward;
  final DebateSide? debateSide;
  final bool isBestAnswer;
  final int sessionUid;
  final bool canManageRatings;
  final Future<void> Function()? onAddComment;
  final VoidCallback? onAppend;

  PostStatefulWidget(
    this._discuz,
    this._post,
    this._authorId,
    this.formhash, {
    this.asSliver = false,
    this.showSeparator = true,
    this.onBodyReady,
    this.onContentChanged,
    this.commentCount,
    this.reward,
    this.debateSide,
    this.isBestAnswer = false,
    this.sessionUid = 0,
    this.canManageRatings = false,
    this.onAddComment,
    this.onAppend,
    this.onAuthorSelectedCallback,
    this.authorFilterSelected = false,
    this.postCommentList,
    this.ignoreFontCustomization,
    this.jumpToPidCallback,
    this.fid,
    this.tid,
  });

  @override
  PostState createState() {
    return PostState(
      this._discuz,
      this._post,
      this._authorId,
      this.formhash,
      onAuthorSelectedCallback: this.onAuthorSelectedCallback,
      postCommentList: this.postCommentList,
      ignoreFontCustomization: this.ignoreFontCustomization,
      jumpToPidCallback: this.jumpToPidCallback,
      fid: this.fid,
      tid: this.tid,
    );
  }
}

// ignore: must_be_immutable
class PostState extends State<PostStatefulWidget> {
  final _translation = PostTranslationState();
  String? _translationLanguage;
  Object? _autoTranslationKey;

  void _scheduleAutoTranslation() {
    final preferences = context.watch<UserPreferenceNotifierProvider>();
    if (!preferences.autoTranslateEnabled ||
        !PostTranslationService.usesNativeTranslation) {
      _autoTranslationKey = null;
      return;
    }
    final key = (
      _discuz.baseURL,
      _post.pid,
      _post.message,
      widget.sessionUid,
      _targetLanguage,
    );
    if (_autoTranslationKey == key) return;
    _autoTranslationKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      bool current() =>
          mounted &&
          _autoTranslationKey == key &&
          preferences.autoTranslateEnabled &&
          !_translation.busy &&
          _translation.translation == null;
      if (!current()) return;
      try {
        final foreign = await PostTranslationService.isForeignPost(
          _post.message,
          language: _targetLanguage,
          shouldContinue: current,
        );
        if (foreign && current()) await translatePostMessage(automatic: true);
      } catch (_) {
        // Automatic detection is best-effort; manual translation stays available.
      }
    });
  }

  String get _targetLanguage =>
      _translationLanguage ??
      WidgetsBinding.instance.platformDispatcher.locale.toLanguageTag();

  Future<void> _chooseTranslationLanguage() async {
    List<(String, String)> languages;
    try {
      languages = PostTranslationService.usesNativeTranslation
          ? await PostTranslationService.languages(
              displayLocale: Localizations.localeOf(context).toLanguageTag(),
            )
          : [
              ('zh-Hans', '简体中文'),
              ('en', 'English'),
              ('ja', '日本語'),
              ('ko', '한국어'),
              ('fr', 'Français'),
              ('de', 'Deutsch'),
              ('es', 'Español'),
            ];
    } catch (_) {
      if (mounted)
        EasyLoading.showError(S.of(context).translationLanguagesFailed);
      return;
    }
    if (!mounted) return;
    final selected = await showPlatformModalSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.7,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(sheetContext).copyWith(
                dragDevices: {
                  ...ScrollConfiguration.of(sheetContext).dragDevices,
                  PointerDeviceKind.mouse,
                },
              ),
              child: ListView(
                shrinkWrap: true,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(S.of(context).translationLanguage),
                  ),
                  for (final option in <(String, String)>[
                    ('auto', S.of(context).translationAppLanguage),
                    ...languages,
                  ])
                    ListTile(
                      title: Text(option.$2),
                      trailing: (_translationLanguage ?? 'auto') == option.$1
                          ? const Icon(Icons.check)
                          : null,
                      onTap: () => Navigator.of(sheetContext).pop(option.$1),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    setState(() {
      _translationLanguage = selected == 'auto' ? null : selected;
      _bindTranslation();
    });
    if (!_translation.showingTranslation) await translatePostMessage();
  }

  void _bindTranslation() {
    _translation.bind((
      _discuz.baseURL,
      _post.pid,
      _post.message,
      widget.sessionUid,
      _targetLanguage,
      PostTranslationService.usesNativeTranslation
          ? null
          : context
                .read<UserPreferenceNotifierProvider>()
                .appleIntelligenceGuardrail,
    ));
  }

  Post _post;
  Discuz _discuz;
  int _authorId;
  VoidCallback? onAuthorSelectedCallback;
  JumpToPidCallback? jumpToPidCallback;
  Map<String, List<Comment>>? postCommentList;
  bool? ignoreFontCustomization = false;
  String formhash;
  int? tid;
  int? fid;

  String? get _quotaKey {
    final user = context.read<DiscuzAndUserNotifier>().userFor(_discuz);
    return user == null
        ? null
        : RatingAllowanceCache.key(_discuz.baseURL, user.uid, user.auth);
  }

  bool get _quickRating =>
      DashboardPreferences.isKeylol(_discuz.baseURL) &&
      _canReview &&
      (_quotaKey == null ||
          RatingAllowanceCache.available(_quotaKey!) != false);
  void _quotaChanged() {
    if (mounted) setState(() {});
  }

  bool _reviewBusy = false;
  static final Expando<Map<String, int>> _reviews = Expando();
  String _reviewKey(User user) =>
      '${_discuz.baseURL}:${_post.pid}:${user.uid}:${user.auth}';
  int? get _reviewState {
    final account = context.read<DiscuzAndUserNotifier>();
    final user = account.user;
    return user == null ? null : _reviews[account]?[_reviewKey(user)];
  }

  bool get _canReview {
    final account = context.read<DiscuzAndUserNotifier>();
    final user = account.userFor(_discuz);
    return user != null &&
        user.uid > 0 &&
        widget.sessionUid == user.uid &&
        _post.authorId > 0 &&
        _post.authorId != user.uid &&
        _post.pid > 0;
  }

  Future<void> _reviewPost({bool? positive}) async {
    if (positive == null && !DashboardPreferences.isKeylol(_discuz.baseURL))
      return;
    if (_reviewBusy ||
        !_canReview ||
        (positive != null && (_post.first || _reviewState != null)))
      return;
    final account = context.read<DiscuzAndUserNotifier>();
    final user = account.user!;
    final session = account.sessionIdentity;
    final key = _reviewKey(user);
    bool sameAccount() =>
        mounted && identical(session, account.sessionIdentity);
    setState(() => _reviewBusy = true);
    try {
      final client = PostReviewClient(
        ForumInteractionClient(
          await NetworkUtils.getDioWithPersistCookieJar(user),
          _discuz.baseURL,
        ),
      );
      if (!sameAccount()) return;
      if (positive == null) {
        final changed = await showPlatformDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => PostRatingDialog(
            client: client,
            quotaKey: _quotaKey,
            tid: _post.tid,
            pid: _post.pid,
            uid: user.uid,
            sameAccount: sameAccount,
          ),
        );
        if (changed == true && sameAccount()) widget.onContentChanged?.call();
      } else {
        await client.vote(
          _post.tid,
          _post.pid,
          user.uid,
          positive,
          sameAccount,
          useMobileSupport: _discuz.apiVersion >= 5,
        );
        if (sameAccount()) {
          (_reviews[account] ??= {})[key] = positive ? 1 : -1;
          widget.onContentChanged?.call();
        }
      }
    } catch (e) {
      if (!sameAccount()) return;
      if (e is ForumApiException &&
          forumMessageKey(e.code) == 'noreply_voted_error') {
        (_reviews[account] ??= {})[key] = 0;
      } else {
        await showForumActionError(
          context,
          forumRequestError(S.of(context), e, submitted: true),
          dialog: true,
        );
      }
    } finally {
      if (mounted) setState(() => _reviewBusy = false);
    }
  }

  bool isFontStyleIgnored() {
    if (ignoreFontCustomization == null || ignoreFontCustomization == false) {
      return false;
    } else {
      return true;
    }
  }

  List<Comment> getCommentList() {
    if (postCommentList == null) {
      return [];
    }
    String pid = _post.pid.toString();
    if (postCommentList!.containsKey(pid)) {
      return postCommentList![pid]!;
    } else {
      return [];
    }
  }

  PostState(
    this._discuz,
    this._post,
    this._authorId,
    this.formhash, {
    this.onAuthorSelectedCallback,
    this.postCommentList,
    this.ignoreFontCustomization,
    this.jumpToPidCallback,
    this.fid,
    this.tid,
  });

  @override
  void initState() {
    super.initState();
    RatingAllowanceCache.revision.addListener(_quotaChanged);
    RatingAllowanceCache.load();
    if (mounted) {
      _loadDB();
    }
  }

  @override
  void dispose() {
    RatingAllowanceCache.revision.removeListener(_quotaChanged);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant PostStatefulWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A refreshed/cached first post keeps its key; do not retain stale content.
    _post = widget._post;
    _discuz = widget._discuz;
    _authorId = widget._authorId;
    formhash = widget.formhash;
    onAuthorSelectedCallback = widget.onAuthorSelectedCallback;
    postCommentList = widget.postCommentList;
    ignoreFontCustomization = widget.ignoreFontCustomization;
    jumpToPidCallback = widget.jumpToPidCallback;
    tid = widget.tid;
    fid = widget.fid;
  }

  late BlockUserDao _blockUserDao;
  bool isUserBlocked = false;
  String groupTitle = "";
  int groupStar = 0;

  _loadDB() async {
    _blockUserDao = await AppDatabase.getBlockUserDao();
    // need to remove
    groupTitle = await UserPreferencesUtils.getDiscuzGroupNameById(
      _discuz,
      _post.groupId,
    );
    groupStar = await UserPreferencesUtils.getDiscuzGroupStarById(
      _discuz,
      _post.groupId,
    );
    groupTitle = groupTitle.replaceAll(RegExp(r'<.*?>'), "");
    // query whether use get blocked
    if (mounted) {
      List<BlockUser> userBlockedInDB = await _blockUserDao.isUserBlocked(
        _post.authorId,
        _discuz,
      );
      if (!mounted) return;
      if (userBlockedInDB.isEmpty) {
        setState(() {
          this.isUserBlocked = false;
        });
      } else {
        setState(() {
          this.isUserBlocked = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (this.isUserBlocked) {
      // show blocked user interface
      final blocked = ReadingPostCard(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            Text(
              S.of(context).contentPostByBlockUserTitle(_post.author),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                PlatformTextButton(
                  child: Text(S.of(context).unblockContent),
                  onPressed: () async {
                    VibrationUtils.vibrateWithClickIfPossible();
                    setState(() {
                      this.isUserBlocked = false;
                    });
                  },
                ),
                PlatformTextButton(
                  child: Text(S.of(context).unblockUser),
                  onPressed: () async {
                    // unblock user
                    VibrationUtils.vibrateWithClickIfPossible();
                    setState(() {
                      this.isUserBlocked = false;
                    });
                    await _blockUserDao.deleteBlockUserByUid(
                      _post.authorId,
                      _discuz,
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      );
      return CupertinoSeparatedItem(
        enabled: widget.showSeparator,
        sliver: widget.asSliver,
        child: widget.asSliver ? SliverToBoxAdapter(child: blocked) : blocked,
      );
    }

    return Consumer<TypeSettingNotifierProvider>(
      builder: (context, typesetting, _) {
        if (widget.asSliver) {
          return CupertinoSeparatedItem(
            enabled: widget.showSeparator,
            sliver: true,
            child: ReadingGlassSliverCard(
              sliver: getPostContent(
                context,
                typesetting.useCompactParagraph,
                asSliver: true,
              ),
            ),
          );
        }
        // should return the container
        return CupertinoSeparatedItem(
          enabled: widget.showSeparator,
          child: ReadingPostCard(
            child: getPostContent(context, typesetting.useCompactParagraph),
          ),
        );
      },
    );
  }

  Future<void> translatePostMessage({bool automatic = false}) async {
    _bindTranslation();
    if (_translation.busy) return;
    if (_translation.translation != null) {
      setState(_translation.toggle);
      return;
    }
    final preferences = context.read<UserPreferenceNotifierProvider>();
    if (!PostTranslationService.usesNativeTranslation &&
        (!preferences.appleIntelligenceEnabled ||
            !preferences.appleIntelligenceAvailable))
      return;
    final revision = _translation.begin();
    setState(() {});
    bool isCurrent() {
      if (!mounted || (automatic && !preferences.autoTranslateEnabled))
        return false;
      _bindTranslation();
      return _translation.isCurrent(revision);
    }

    try {
      final translatedText = await PostTranslationService.translate(
        _post.message,
        language: _targetLanguage,
        shouldContinue: isCurrent,
        guardrailLevel: FoundationModelFrameworkUtils.guardrailLevelFromName(
          preferences.appleIntelligenceGuardrail,
        ),
      );
      if (!isCurrent() || translatedText.isEmpty) return;
      setState(() => _translation.complete(revision, translatedText));
    } on OnDeviceAiException catch (error) {
      if (!isCurrent() || automatic) return;
      if (error.code == 'translation_unchanged') {
        EasyLoading.showInfo(S.of(context).translationUnchanged);
        return;
      }
      final message = switch (error.code) {
        'translation_source_undetected' =>
          S.of(context).translationSourceUndetected,
        'translation_simulator' => S.of(context).translationSimulator,
        'translation_unavailable' => S.of(context).translationUnavailable,
        'request_too_large' => S.of(context).onDeviceAiRequestTooLarge,
        'model_downloadable' || 'model_downloading' =>
          S.of(context).appleIntelligenceUnavailableModelNotReady,
        _ => S.of(context).onDeviceAiRequestFailed,
      };
      EasyLoading.showError(message);
    } catch (_) {
      if (isCurrent())
        EasyLoading.showError(S.of(context).onDeviceAiRequestFailed);
    } finally {
      if (isCurrent()) setState(() => _translation.finish(revision));
    }
  }

  Widget getPostContent(
    BuildContext context,
    bool compactParagraph, {
    bool asSliver = false,
  }) {
    if (ReadingPerformanceProbe.enabled) {
      ReadingPerformanceProbe.record('post.content', {
        'pid': _post.pid,
        'first': _post.first,
        'number': _post.number,
        'html_chars': _post.message.length,
        'sliver': asSliver,
      });
    }
    _bindTranslation();
    String _html = _translation.showingTranslation
        ? _translation.translation!
        : _post.message;
    log("Original HTML ${_html}");

    if (Provider.of<TypeSettingNotifierProvider>(
      context,
      listen: false,
    ).ignoreCustomFontStyle) {
      // regex
      // _html = _html
      //     .replaceAll(RegExp(r'<font.*?>', multiLine: true), "")
      //     .replaceAll(RegExp(r'</font.*?>'), "")
      //     .replaceAll(RegExp(r'<span style="display:none">.+</span>'), "")
      //     //.replaceAll(RegExp(r'\\n'), '<br />')
      // ;
      _html = PostTextUtils.decodePostMessage(_html);
    }

    if (compactParagraph) {
      _html = _html.replaceAll(RegExp("[\r\n]+"), "");
      _html = _html.replaceAll(
        RegExp(r"<br.?/>(<br.?/>)+", multiLine: true),
        "<br />",
      )
      //.replaceAll(RegExp(r"\s+$"), "")
      //.replaceAll(RegExp(r"[(<br.?/>)]+$"), "")
      ;

      _html = _html.replaceAllMapped(RegExp("<br\\W+/>"), (match) {
        //print("match! ${match.group(0)} ${match.end} ${_html.length}");
        if (_html.length - match.end < 3) {
          return "";
        } else {
          return "<br />";
        }
      });

      // _html = _html.replaceAll(RegExp(r"<br.?/>$"), "");
      _html = _html.replaceAll(RegExp(r"\s+$"), "");
    }

    log("AFTER HTML ${_html}");

    final header = <Widget>[
      getPostHeader(context),
      PostStatusBadges(
        blocked: _post.blocked,
        warned: _post.warned,
        revised: _post.revised,
        reward: widget.reward,
        replyCredit: _post.replycredit,
        winningFloor: _post.rewardFloor,
        isBestAnswer: widget.isBestAnswer,
        onSelectPost: jumpToPidCallback,
      ),
      const SizedBox(height: 8),
      PostSummaryWidget(
        key: ValueKey((_discuz.baseURL, _post.pid, widget.sessionUid)),
        html: _post.message,
      ),
    ];
    const bodyPadding = EdgeInsets.symmetric(horizontal: 6, vertical: 4);
    final body = DiscuzHtmlWidget(
      _discuz,
      _html,
      tid: this.tid,
      pid: _post.pid,
      callback: jumpToPidCallback,
      padding: bodyPadding,
      styleAppSignature: true,
      asSliver: asSliver,
      onBodyReady: widget.onBodyReady,
      onContentChanged: widget.onContentChanged,
    );
    final attachments = _post.attachmentMapper.entries.toList();
    final footer = <Widget>[
      if (PostTranslationService.usesGoogleTranslation)
        GoogleTranslationAttribution(
          translated: _translation.showingTranslation,
        ),
      if (attachments.isNotEmpty)
        Padding(
          padding: bodyPadding.copyWith(top: 8, bottom: 6),
          child: Column(
            spacing: 6,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final entry in attachments)
                AttachmentWidget(
                  _discuz,
                  entry.value,
                  threadId: tid,
                  postId: _post.pid,
                  isListedImage:
                      _post.imageIdList.contains(entry.key) ||
                      _post.imageIdList.contains('${entry.value.aid}'),
                  onContentChanged: widget.onContentChanged,
                ),
            ],
          ),
        ),
      if (getCommentList().length != 0)
        Container(
          padding: EdgeInsets.symmetric(vertical: 8.0, horizontal: 8.0),
          child: Container(
            padding: EdgeInsets.symmetric(vertical: 8.0, horizontal: 4.0),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.all(Radius.circular(8.0)),
              color: Theme.of(context).colorScheme.primaryContainer,
            ),
            child: ListView.builder(
              padding: EdgeInsets.zero,
              itemBuilder: (context, index) {
                Comment comment = getCommentList()[index];
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PostCommentWidget(
                      comment,
                      textColor: Theme.of(context)
                          .colorScheme
                          .onPrimaryContainer,
                    ),
                    if (index != getCommentList().length - 1)
                      if (visualStyle(context) == AppVisualStyle.liquidGlass)
                        const SizedBox(height: 8)
                      else if (!isCupertino(context) ||
                          Theme.of(context).brightness == Brightness.light)
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: Divider(),
                        ),
                  ],
                );
              },
              itemCount: getCommentList().length,
              physics: new NeverScrollableScrollPhysics(),
              shrinkWrap: true,
            ),
          ),
        ),
      if (tid != null && ((widget.commentCount ?? getCommentList().length) > 0))
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: PlatformTextButton(
            onPressed: () => Navigator.push(
              context,
              platformPageRoute(
                context: context,
                builder: (_) => ForumListsPage(
                  discuz: _discuz,
                  user: context.read<DiscuzAndUserNotifier>().userFor(_discuz),
                  tid: tid,
                  pid: _post.pid,
                  onAddComment: widget.onAddComment,
                  onCommentsChanged: widget.onContentChanged,
                ),
              ),
            ),
            child: Text(
              '${S.of(context).forumAllComments}${widget.commentCount == null ? '' : ' (${widget.commentCount})'}',
            ),
          ),
        ),
      if (!_post.first)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: _postActionRow(context),
        ),
    ];
    if (asSliver) {
      return SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Column(mainAxisSize: MainAxisSize.min, children: header),
          ),
          body,
          SliverToBoxAdapter(
            child: Column(mainAxisSize: MainAxisSize.min, children: footer),
          ),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [...header, body, ...footer],
    );
  }

  List<PopupMenuOption> _overflowOptions(Widget action) {
    if (action is Tooltip) return _overflowOptions(action.child!);
    if (action is PlatformPopupMenu) return action.options;
    if (action is PostTranslationButton) {
      return [
        PopupMenuOption(
          label: action.label,
          onTap: (_) {
            if (!action.busy) action.onPressed();
          },
        ),
        PopupMenuOption(
          label: S.of(context).translationLanguage,
          onTap: (_) => action.onChooseLanguage(),
        ),
      ];
    }
    if (action is PlatformIconButton) {
      final icon = action.icon;
      return [
        PopupMenuOption(
          label: icon is Icon ? (icon.semanticLabel ?? '') : '',
          onTap: (_) => action.onPressed?.call(),
        ),
      ];
    }
    return [];
  }

  Widget getPostPopupMenu(
    BuildContext context, {
    List<PopupMenuOption> extraOptions = const [],
  }) {
    final account = context.read<DiscuzAndUserNotifier>();
    final session = account.sessionIdentity;
    final user = account.userFor(_discuz);
    final strings = S.of(context);
    return PlatformPopupMenu(
      icon: Icon(
        PlatformIcons(context).ellipsis,
        size: 18,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      options: [
        postCopyMenuOption(
          context,
          html: _translation.showingTranslation
              ? _translation.translation!
              : _post.message,
        ),
        ...extraOptions,
        if (widget.onAppend case final append?)
          PopupMenuOption(label: strings.forumAppendPost, onTap: (_) => append()),
        if (user != null &&
            user.uid == _post.authorId &&
            _post.pid > 0 &&
            (widget.fid ?? 0) > 0)
          PopupMenuOption(
            label: strings.editPostTitle,
            onTap: (_) async {
              final changed = await Navigator.push<bool>(
                context,
                platformPageRoute(
                  context: context,
                  builder: (_) => PostEditPage(
                    _discuz,
                    user,
                    widget.fid!,
                    _post.tid,
                    _post.pid,
                  ),
                ),
              );
              if (changed == true &&
                  mounted &&
                  identical(session, account.sessionIdentity)) {
                widget.onContentChanged?.call();
              }
            },
          ),
        if (user != null &&
            user.uid == _authorId &&
            !_post.first &&
            _post.pid > 0)
          PopupMenuOption(
            label: strings.manageReplyPin,
            onTap: (_) => _changeReplyPin(user),
          ),
        if (_post.pid > 0 &&
            (DashboardPreferences.isKeylol(_discuz.baseURL) ||
                widget.canManageRatings))
          PopupMenuOption(
            label: S.of(context).postViewRatings,
            onTap: (_) => Navigator.push(
              context,
              platformPageRoute(
                context: context,
                builder: (_) => PostRatingsPage(
                  discuz: _discuz,
                  user: context.read<DiscuzAndUserNotifier>().userFor(_discuz),
                  tid: _post.tid,
                  pid: _post.pid,
                  onChanged: widget.onContentChanged,
                ),
              ),
            ),
          ),
        if (DashboardPreferences.isKeylol(_discuz.baseURL) &&
            _canReview &&
            !_quickRating &&
            !_reviewBusy)
          PopupMenuOption(
            label: S.of(context).postRate,
            onTap: (_) => _reviewPost(),
          ),
        PopupMenuOption(
          label: S.of(context).replyPost,
          onTap: (option) {
            VibrationUtils.vibrateWithClickIfPossible();
            Provider.of<ReplyPostNotifierProvider>(
              context,
              listen: false,
            ).setPost(_post);
          },
        ),
        PopupMenuOption(
          label: S.of(context).viewUserInfo(_post.author),
          onTap: (option) {
            VibrationUtils.vibrateWithClickIfPossible();
            final user = context.read<DiscuzAndUserNotifier>().userFor(_discuz);
            pushDetailPage(
              context,
              platformPageRoute(
                context: context,
                iosTitle: S.of(context).userProfile,
                builder: (context) => UserProfilePage(
                  _discuz,
                  user,
                  _post.authorId,
                  username: _post.author,
                ),
              ),
            );
          },
        ),
        if (onAuthorSelectedCallback != null)
          PopupMenuOption(
            label: widget.authorFilterSelected
                ? S.of(context).seeAllReplies
                : S.of(context).communityOnlyThisAuthor,
            onTap: (_) {
              VibrationUtils.vibrateWithClickIfPossible();
              onAuthorSelectedCallback?.call();
            },
          ),
        if (context
                    .read<DiscuzNotificationProvider>()
                    .baseVariableResult
                    .isModerator ==
                0 &&
            context.read<DiscuzAndUserNotifier>().userFor(_discuz) != null)
          PopupMenuOption(
            label: S.of(context).reportContentTitle(_post.author),
            onTap: (_) => Navigator.push(
              context,
              platformPageRoute(
                context: context,
                iosTitle: S.of(context).reportThreadTooltip,
                builder: (_) => ReportContentPage(
                  _post.author,
                  _post.pid,
                  widget.fid ?? 0,
                  _post.tid,
                  forum: _discuz,
                  session: session,
                ),
              ),
            ),
            material: (context, _) => MaterialPopupMenuOptionData(
              textStyle: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            cupertino: (_, __) =>
                const CupertinoPopupMenuOptionData(isDestructiveAction: true),
          ),
        if (_canReview && !_post.first && _reviewState == null && !_reviewBusy)
          PopupMenuOption(
            label: S.of(context).postAgainst,
            onTap: (_) => _reviewPost(positive: false),
            material: (context, _) => MaterialPopupMenuOptionData(
              textStyle: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            cupertino: (_, __) =>
                const CupertinoPopupMenuOptionData(isDestructiveAction: true),
          ),
        if (!this.isUserBlocked)
          PopupMenuOption(
            label: S.of(context).blockUser,
            onTap: (option) async {
              VibrationUtils.vibrateWithClickIfPossible();
              // block user
              setState(() {
                this.isUserBlocked = true;
              });
              BlockUser blockUser = BlockUser(
                _post.authorId,
                _post.author,
                DateTime.now(),
                _discuz,
              );
              int insertId = await _blockUserDao.insertBlockUser(blockUser);
            },
            material: (context, platform) => MaterialPopupMenuOptionData(
              textStyle: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            cupertino: (context, platform) =>
                CupertinoPopupMenuOptionData(isDestructiveAction: true),
          ),
        if (this.isUserBlocked)
          PopupMenuOption(
            label: S.of(context).unblockUser,
            onTap: (option) {
              VibrationUtils.vibrateWithClickIfPossible();
              setState(() {
                this.isUserBlocked = false;
              });
              _blockUserDao.deleteBlockUserByUid(_post.authorId, _discuz);
            },
            cupertino: (context, platform) =>
                CupertinoPopupMenuOptionData(isDestructiveAction: true),
          ),
      ],
    );
  }

  bool _changingReplyPin = false;

  Future<void> _changeReplyPin(User user) async {
    if (_changingReplyPin) return;
    _changingReplyPin = true;
    final account = context.read<DiscuzAndUserNotifier>();
    final session = account.sessionIdentity;
    final post = _post;
    final strings = S.of(context);
    bool isCurrent() =>
        mounted &&
        identical(session, account.sessionIdentity) &&
        _post.tid == post.tid &&
        _post.pid == post.pid;
    Dio? dio;
    bool submitted = false;
    try {
      dio = await NetworkUtils.getDioWithPersistCookieJar(user);
      final client = ForumInteractionClient(dio, _discuz.baseURL);
      bool? pinned;
      try {
        pinned = await client.replyPinStatus(post.tid, post.pid);
      } catch (_) {
        // Custom templates can omit the per-reply marker.
      }
      if (!isCurrent()) return;
      final choice = await showPlatformDialog<bool>(
        context: context,
        builder: (dialogContext) => PlatformAlertDialog(
          title: Text(strings.manageReplyPin),
          actions: [
            PlatformDialogAction(
              child: Text(strings.cancel),
              onPressed: () => Navigator.pop(dialogContext),
            ),
            for (final target in [true, false])
              if (pinned != target)
                PlatformDialogAction(
                  child: Text(
                    target ? strings.stickReply : strings.unstickReply,
                  ),
                  onPressed: () => Navigator.pop(dialogContext, target),
                ),
          ],
        ),
      );
      if (!isCurrent() || choice == null) return;
      submitted = true;
      await client.setReplyPinned(
        tid: post.tid,
        pid: post.pid,
        uid: user.uid,
        pinned: choice,
        sameAccount: isCurrent,
      );
      if (isCurrent()) {
        EasyLoading.showSuccess(strings.ok);
        widget.onContentChanged?.call();
      }
    } catch (failure) {
      if (isCurrent()) {
        await showForumActionError(
          context,
          forumRequestError(strings, failure, submitted: submitted),
        );
      }
    } finally {
      dio?.close();
      _changingReplyPin = false;
    }
  }

  Widget getUserAvatar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 8),
      child: UserAvatar(_discuz, _post.authorId, _post.author, size: 24),
    );
  }

  List<Widget> _postActions(BuildContext context) {
    final notification = Provider.of<DiscuzNotificationProvider>(context);
    final intelligence = Provider.of<UserPreferenceNotifierProvider>(context);
    final actionColor = Theme.of(context).colorScheme.onSurfaceVariant;
    final state = _reviewState;
    final reviewLabel = state == 1
        ? S.of(context).postSupported
        : state == -1
        ? S.of(context).postOpposed
        : state == 0
        ? S.of(context).postAlreadyReviewed
        : S.of(context).postSupport;
    final actions = <Widget>[
      if (_quickRating)
        Tooltip(
          message: S.of(context).postRate,
          child: PlatformIconButton(
            liquidGlassSymbol: 'star.bubble',
            liquidGlassIconSize: 18,
            icon: Icon(
              isCupertino(context)
                  ? CupertinoIcons.star
                  : Icons.star_outline_rounded,
              size: 18,
              color: actionColor,
              semanticLabel: S.of(context).postRate,
            ),
            onPressed: _reviewBusy ? null : () => _reviewPost(),
          ),
        ),
      if (_canReview && !_post.first)
        Tooltip(
          message: reviewLabel,
          child: PlatformIconButton(
            liquidGlassSymbol: state == -1
                ? 'hand.thumbsdown.fill'
                : state == 1
                ? 'hand.thumbsup.fill'
                : state == 0
                ? 'checkmark'
                : 'hand.thumbsup',
            icon: Icon(
              state == -1
                  ? CupertinoIcons.hand_thumbsdown_fill
                  : state == 1
                  ? CupertinoIcons.hand_thumbsup_fill
                  : state == 0
                  ? CupertinoIcons.check_mark
                  : CupertinoIcons.hand_thumbsup,
              size: 18,
              semanticLabel: reviewLabel,
              color: state == -1
                  ? Theme.of(context).colorScheme.error
                  : state == 1
                  ? Theme.of(context).colorScheme.primary
                  : actionColor,
            ),
            onPressed: _reviewBusy || state != null
                ? null
                : () => _reviewPost(positive: true),
          ),
        ),
      if (widget.onAddComment != null)
        PlatformIconButton(
          liquidGlassSymbol: 'text.bubble',
          liquidGlassIconSize: 18,
          icon: Icon(
            isCupertino(context)
                ? CupertinoIcons.text_bubble
                : Icons.mode_comment_outlined,
            size: 18,
            color: actionColor,
            semanticLabel: S.of(context).postAddComment,
          ),
          onPressed: widget.onAddComment,
        ),
    ];
    _bindTranslation();
    _scheduleAutoTranslation();
    if (PostTranslationService.usesNativeTranslation ||
        (intelligence.appleIntelligenceEnabled &&
            intelligence.appleIntelligenceAvailable) ||
        _translation.translation != null) {
      final label = _translation.busy
          ? S.of(context).postTranslating
          : _translation.showingTranslation
          ? S.of(context).postShowOriginal
          : S.of(context).appleIntelligenceTranslate;
      actions.add(
        PostTranslationButton(
          label: label,
          hint: S.of(context).translationLongPress,
          busy: _translation.busy,
          translated: _translation.showingTranslation,
          onPressed: translatePostMessage,
          onChooseLanguage: _chooseTranslationLanguage,
        ),
      );
    }

    if (notification.baseVariableResult.isModerator != 0 &&
        fid != null &&
        context.read<DiscuzAndUserNotifier>().userFor(_discuz) != null) {
      actions.add(adminPostPopupMenu);
    }

    actions.add(getPostPopupMenu(context));
    return actions;
  }

  WidgetSpan getGroupWidgetSpan(BuildContext context) {
    return WidgetSpan(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          if (groupStar != 0)
            Padding(
              padding: EdgeInsets.only(left: 6.0),
              child: Container(
                color: Theme.of(context).colorScheme.primary,
                padding: EdgeInsets.all(2.0),
                child: Text(
                  "Lv ${groupStar}",
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: Theme.of(context).textTheme.bodySmall?.fontSize,
                  ),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.only(
              right: 6.0,
              left: groupStar == 0 ? 6.0 : 0.0,
            ),
            child: Container(
              color: Theme.of(context).colorScheme.primaryContainer,
              padding: EdgeInsets.all(2.0),
              child: Text(
                groupTitle,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.normal,
                  fontSize: Theme.of(context).textTheme.bodySmall?.fontSize,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget getPostHeader(BuildContext context) {
    if (_post.first) {
      final theme = Theme.of(context);
      const avatarSize = 32.0;
      const avatarGap = 8.0;
      return _postActionRow(
        context,
        metadata: Row(
          children: [
            UserAvatar(_discuz, _post.authorId, _post.author, size: avatarSize),
            const SizedBox(width: avatarGap),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: _post.author,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        if (_authorId == _post.authorId)
                          TextSpan(
                            text: ' ${S.of(context).postAuthorLabel}',
                            style: TextStyle(
                              fontWeight: FontWeight.w300,
                              color: theme.colorScheme.primary,
                              fontSize: 14,
                            ),
                          ),
                      ],
                    ),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  _postTimestamp(context),
                ],
              ),
            ),
          ],
        ),
        metadataLeadingWidth: avatarSize + avatarGap,
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.max,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        getUserAvatar(context),
        Expanded(
          // the author
          child: RichText(
            overflow: TextOverflow.ellipsis,
            text: TextSpan(
              text: "",
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: Theme.of(context).colorScheme.onSurface),
              children: [
                TextSpan(
                  text: _post.author,
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
                ),
                if (widget.debateSide case final side?)
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(start: 6),
                      child: DebateSideLabel(side),
                    ),
                  ),
                if (groupTitle != "") getGroupWidgetSpan(context),
                if (_authorId == _post.authorId)
                  TextSpan(
                    text: ' ' + S.of(context).postAuthorLabel,
                    style: TextStyle(
                      fontWeight: FontWeight.normal,
                      color: Theme.of(context).colorScheme.primary,
                      fontSize: 18,
                    ),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            _post.position.toString(),
            style: TextStyle(
              fontSize: 18,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Widget _postTimestamp(BuildContext context) {
    final theme = Theme.of(context);
    return Text.rich(
      TextSpan(
        text: TimeDisplayUtils.getLocaledTimeDisplay(context, _post.publishAt),
        children: [
          if (_post.status & POST_REVISED != 0)
            TextSpan(
              text: ' · ${S.of(context).editedPost}',
              style: _post.first
                  ? const TextStyle(fontWeight: FontWeight.bold)
                  : null,
            ),
          if (_post.ipLocation.isNotEmpty)
            TextSpan(text: ' ${_post.ipLocation}'),
          if (_post.first && groupTitle.isNotEmpty) getGroupWidgetSpan(context),
        ],
      ),
      style: theme.textTheme.bodyMedium?.copyWith(
        fontSize: 14,
        color: theme.colorScheme.onSurfaceVariant,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _postActionRow(
    BuildContext context, {
    Widget? metadata,
    double metadataLeadingWidth = 0,
  }) {
    return PostActionRow(
      metadata: metadata ?? _postTimestamp(context),
      metadataLeadingWidth: metadataLeadingWidth,
      actions: _postActions(context),
      overflowBuilder: (hidden) => getPostPopupMenu(
        context,
        extraOptions: hidden.expand(_overflowOptions).toList(),
      ),
    );
  }

  Widget get adminPostPopupMenu => PlatformPopupMenu(
    liquidGlassSymbol: 'shield',
    icon: Icon(
      AppPlatformIcons(context).adminPostSolid,
      size: 18,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
    options: [
      PopupMenuOption(
        label: _post.warned
            ? S.of(context).adminUnwarnPost
            : S.of(context).adminWarnPost,
        onTap: (option) {
          VibrationUtils.vibrateWithClickIfPossible();
          toggleAdminWarnRequest();
        },
      ),
      PopupMenuOption(
        label: _post.blocked
            ? S.of(context).adminUnblockPost
            : S.of(context).adminBlockPost,
        onTap: (option) {
          VibrationUtils.vibrateWithClickIfPossible();
          toggleAdminBlockRequest();
        },
      ),
      PopupMenuOption(
        label: S.of(context).adminDeletePost,
        cupertino: (context, platform) =>
            CupertinoPopupMenuOptionData(isDestructiveAction: true),
        onTap: (option) {
          VibrationUtils.vibrateWithClickIfPossible();
          adminDeletePostRequest();
        },
      ),
    ],
  );

  bool isSendingAdminRequest = false;

  Future<void> toggleAdminBlockRequest() => _updatePostModeration(
    (client, fid, post) => client.banPostResult(
      formhash,
      fid,
      post.tid,
      [post.pid],
      post.blocked ? 0 : 1,
      '',
    ),
    POST_BLOCKED,
  );

  Future<void> toggleAdminWarnRequest() => _updatePostModeration(
    (client, fid, post) => client.warnPostResult(
      formhash,
      fid,
      post.tid,
      [post.pid],
      post.warned ? 0 : 1,
      '',
    ),
    POST_WARNED,
  );

  Future<void> adminDeletePostRequest() => _updatePostModeration(
    (client, fid, post) => client.deletePostResult(
      formhash,
      fid,
      post.tid,
      [post.pid],
      post.blocked ? 0 : 1,
      '',
    ),
    POST_BLOCKED,
  );

  Future<void> _updatePostModeration(
    Future<BaseResult> Function(MobileApiClient, int, Post) request,
    int statusFlag,
  ) async {
    final account = context.read<DiscuzAndUserNotifier>();
    final user = account.userFor(_discuz);
    final forumId = fid;
    if (user == null || forumId == null || isSendingAdminRequest) return;
    final session = account.sessionIdentity;
    final post = _post;
    bool isCurrent() =>
        mounted &&
        identical(session, account.sessionIdentity) &&
        identical(post, _post);
    setState(() => isSendingAdminRequest = true);
    try {
      final dio = await NetworkUtils.getDioWithPersistCookieJar(user);
      if (!isCurrent()) return;
      final result = await request(
        MobileApiClient(dio, baseUrl: _discuz.baseURL),
        forumId,
        post,
      );
      if (!isCurrent()) return;
      final message = result.errorResult;
      final strings = S.of(context);
      if (forumMessageKey(message?.key ?? '') == 'admin_succeed') {
        setState(() => post.status ^= statusFlag);
        EasyLoading.showSuccess(message?.content ?? strings.ok);
      } else {
        await showForumActionError(
          context,
          forumResponseError(strings, result) ??
              forumRequestError(
                strings,
                const FormatException(),
                submitted: true,
              ),
        );
      }
    } catch (error) {
      if (isCurrent()) {
        await showForumActionError(
          context,
          forumRequestError(S.of(context), error, submitted: true),
        );
      }
    } finally {
      if (mounted) setState(() => isSendingAdminRequest = false);
    }
  }
}
