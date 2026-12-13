import 'forum_account_actions.dart';
import 'group_private_message_members_page.dart';
import '../client/ForumInteractionClient.dart';
import '../client/private_message_management.dart';
import '../utility/UserPreferencesUtils.dart';
import '../widget/post_settings_sheet.dart';

import 'package:html/parser.dart' show parseFragment;

import 'package:discuz_flutter/utility/app_motion.dart';
import 'package:discuz_flutter/widget/message_composer_surface.dart';

import 'dart:async';
import 'dart:developer';

import 'package:discuz_flutter/JsonResult/PrivateMessageDetailResult.dart';
import 'package:discuz_flutter/client/MobileApiClient.dart';
import 'package:discuz_flutter/database/AppDatabase.dart';
import 'package:discuz_flutter/entity/Discuz.dart';
import 'package:discuz_flutter/entity/DiscuzError.dart';
import 'package:discuz_flutter/entity/PrivateMessageCache.dart';
import 'package:discuz_flutter/entity/User.dart';
import 'package:discuz_flutter/generated/l10n.dart';
import 'package:discuz_flutter/provider/DiscuzAndUserNotifier.dart';
import 'package:discuz_flutter/screen/NullDiscuzScreen.dart';
import 'package:discuz_flutter/screen/NullUserScreen.dart';
import 'package:discuz_flutter/screen/SmileyListScreen.dart';
import 'package:discuz_flutter/utility/AppPlatformIcons.dart';
import 'package:discuz_flutter/utility/EasyRefreshUtils.dart';
import 'package:discuz_flutter/utility/NetworkUtils.dart';
import 'package:discuz_flutter/utility/PlatformAdaptiveWidgets.dart';
import 'package:discuz_flutter/utility/VibrationUtils.dart';
import 'package:discuz_flutter/utility/forum_error.dart';
import 'package:discuz_flutter/utility/private_message_pagination.dart';
import 'package:discuz_flutter/widget/ErrorCard.dart';
import 'package:discuz_flutter/widget/PrivateMessageDetailWidget.dart';
import 'package:discuz_flutter/widget/thread_reply_composer.dart';
import 'package:easy_refresh/easy_refresh.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../utility/forum_account_permissions.dart';

import 'UserProfilePage.dart';

class PrivateMessageDetailScreen extends StatelessWidget {
  final int toUid;
  final String toUsername;
  final Discuz? forum;
  final int? groupId;

  const PrivateMessageDetailScreen(
    this.toUid,
    this.toUsername, {
    this.forum,
    this.groupId,
    super.key,
  });

  @override
  Widget build(BuildContext context) => PrivateMessageDetailPage(
    toUid: toUid,
    toUsername: toUsername,
    forum: forum,
    groupId: groupId,
  );
}

class PrivateMessageDetailPage extends StatefulWidget {
  final int toUid;
  final String toUsername;
  final Discuz? forum;
  final int? groupId;

  const PrivateMessageDetailPage({
    required this.toUid,
    required this.toUsername,
    this.forum,
    this.groupId,
    super.key,
  });

  @override
  State<PrivateMessageDetailPage> createState() => _PrivateMessageDetailState();
}

class _PrivateMessageDetailState extends State<PrivateMessageDetailPage> {
  PrivateMessageDetailResult result = PrivateMessageDetailResult();
  DiscuzError? _error;
  PrivateMessagePagination _pagination = PrivateMessagePagination();
  final ScrollController _messageScrollController = ScrollController(
    keepScrollOffset: false,
  );
  List<PrivateMessageDetail> _messages = [];
  late final EasyRefreshController _refreshController;
  late final TextEditingController _textController;
  final FocusNode _composerFocus = FocusNode(
    debugLabel: 'private-message-input',
  );
  bool _showSmiley = false;
  int? _requestGeneration;
  int _requestId = 0;
  bool _sending = false;
  bool _deleting = false;
  Future<void>? _cacheWrite;
  bool _hasLoaded = false;
  (Object, int)? _accountIdentity;
  int _generation = 0;
  late final Discuz? _forum;
  late final int? _ownerUid;
  final Set<int> _pendingMessageIds = <int>{};
  final Map<int, String> _failedMessages = <int, String>{};

  // Group conversation IDs and peer UIDs occupy separate cache namespaces.
  int get _conversationId =>
      widget.groupId == null ? widget.toUid : -widget.groupId!;

  int? get _groupReplyMessage => widget.groupId == null
      ? null
      : _messages
            .where(
              (message) => message.plid == widget.groupId && message.pmId > 0,
            )
            .firstOrNull
            ?.pmId;

  bool get _canSend =>
      _hasLoaded &&
      !_sending &&
      !_deleting &&
      (widget.groupId == null || _groupReplyMessage != null) &&
      _textController.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    final account = context.read<DiscuzAndUserNotifier>();
    _forum = widget.forum ?? account.discuz;
    _ownerUid = _forum == null ? null : account.userFor(_forum!)?.uid;
    _refreshController = EasyRefreshController();
    _textController = TextEditingController()..addListener(_onTextChanged);
    _composerFocus.addListener(_onComposerFocusChanged);
  }

  void _onComposerFocusChanged() {
    if (_composerFocus.hasFocus && _showSmiley && mounted) {
      setState(() => _showSmiley = false);
    }
  }

  void _toggleSmiley() {
    VibrationUtils.vibrateWithClickIfPossible();
    if (_showSmiley) {
      setState(() => _showSmiley = false);
      _composerFocus.requestFocus();
    } else {
      _composerFocus.unfocus();
      setState(() => _showSmiley = true);
    }
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _textController
      ..removeListener(_onTextChanged)
      ..dispose();
    _refreshController.dispose();
    _messageScrollController.dispose();
    _composerFocus.dispose();
    super.dispose();
  }

  void _ensureInitialized(Discuz discuz, User user, Object session) {
    final identity = (session, _conversationId);
    if (_accountIdentity == identity) return;
    _accountIdentity = identity;
    final generation = ++_generation;
    _pagination = PrivateMessagePagination();
    _messages = [];
    _error = null;
    _hasLoaded = false;
    _sending = false;
    _canSendPrivateMessage = null;
    _pendingMessageIds.clear();
    _failedMessages.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || generation != _generation) return;
      _loadSendPermission(discuz, identity);
      await _loadCachedMessages(discuz, user, generation);
      if (!mounted || generation != _generation) return;
      await _refreshMessages(discuz, generation: generation);
    });
  }

  bool? _canSendPrivateMessage;

  Future<void> _loadSendPermission(Discuz forum, (Object, int) identity) async {
    final account = context.read<DiscuzAndUserNotifier>();
    final permission = await loadForumAccountPermissions(account, forum);
    if (!mounted ||
        _accountIdentity != identity ||
        !identical(account.sessionIdentity, identity.$1))
      return;
    setState(() {
      _canSendPrivateMessage = permission?.sendPrivateMessage;
      if (_canSendPrivateMessage == false) _showSmiley = false;
    });
  }

  Future<void> _loadCachedMessages(
    Discuz discuz,
    User user,
    int generation,
  ) async {
    try {
      final dao = await AppDatabase.getPrivateMessageCacheDao();
      final cached =
          dao
              .findConversation(
                siteKey: discuz.baseURL,
                ownerUid: user.uid,
                peerUid: _conversationId,
              )
              .map((entry) => entry.toMessage())
              .toList()
            ..sort(_compareMessagesNewestFirst);
      if (!mounted ||
          generation != _generation ||
          _hasLoaded ||
          _accountIdentity !=
              (
                context.read<DiscuzAndUserNotifier>().sessionIdentity,
                _conversationId,
              ) ||
          cached.isEmpty)
        return;
      setState(() => _messages = cached);
      unawaited(dao.deleteExpired());
    } catch (error) {
      log('Unable to load private-message cache: $error');
    }
  }

  Future<void> _cacheMessages(
    Discuz discuz,
    User user,
    List<PrivateMessageDetail> messages,
  ) async {
    if (messages.isEmpty) return;
    try {
      final dao = await AppDatabase.getPrivateMessageCacheDao();
      await dao.upsertMessages([
        for (final message in messages)
          PrivateMessageCache.fromMessage(
            siteKey: discuz.baseURL,
            ownerUid: user.uid,
            peerUid: _conversationId,
            message: message,
          ),
      ]);
    } catch (error) {
      log('Unable to cache private messages: $error');
    }
  }

  Future<IndicatorResult> _refreshMessages(
    Discuz discuz, {
    int? generation,
    bool supersede = false,
  }) {
    return _loadMessages(
      discuz,
      generation: generation ?? _generation,
      replace: true,
      supersede: supersede,
    );
  }

  Future<IndicatorResult> _loadMessages(
    Discuz discuz, {
    required int generation,
    bool replace = false,
    bool supersede = false,
  }) async {
    final account = context.read<DiscuzAndUserNotifier>();
    final user = account.userFor(discuz);
    if (user == null ||
        _deleting ||
        generation != _generation ||
        _accountIdentity != (account.sessionIdentity, _conversationId) ||
        (!supersede && _requestGeneration == generation)) {
      return IndicatorResult.fail;
    }
    if (!replace && !_pagination.hasMore) return IndicatorResult.noMore;
    final request = ++_requestId;
    _requestGeneration = generation;
    bool isCurrent() =>
        mounted &&
        generation == _generation &&
        request == _requestId &&
        _accountIdentity == (account.sessionIdentity, _conversationId);
    final requestPage = _pagination.pageFor(latest: replace);
    final showLatest = !_hasLoaded;
    try {
      final dio = await NetworkUtils.getDioWithPersistCookieJar(user);
      if (!isCurrent()) return IndicatorResult.fail;
      final client = MobileApiClient(dio, baseUrl: discuz.baseURL);
      final value = await client.privateMessageDetailResult(
        widget.groupId == null ? widget.toUid : null,
        requestPage,
        groupId: widget.groupId,
        type: widget.groupId == null ? null : 1,
      );
      if (!isCurrent()) return IndicatorResult.fail;
      final error = EasyRefreshUtils.responseError(
        context,
        value,
        user,
        value.variables.member_uid,
      );
      if (error != null) {
        setState(() => _error = error);
        return IndicatorResult.fail;
      }
      if (widget.groupId case final id?) {
        if (value.variables.pmList.any((message) => message.plid != id)) {
          throw const FormatException(
            'Unexpected private message conversation',
          );
        }
      }

      if (_deleting) return IndicatorResult.fail;
      await (_cacheWrite = _cacheMessages(
        discuz,
        user,
        value.variables.pmList,
      ));
      if (!isCurrent()) return IndicatorResult.fail;

      final merged = <String, PrivateMessageDetail>{};
      if (replace) {
        for (final message in _messages) {
          if (message.plid < 0) merged[_messageIdentity(message)] = message;
        }
      } else {
        for (final message in _messages) {
          merged[_messageIdentity(message)] = message;
        }
      }
      for (final message in value.variables.pmList) {
        merged[_messageIdentity(message)] = message;
      }

      setState(() {
        result = value;
        _error = null;
        _hasLoaded = true;
        _messages = merged.values.toList();
        // A reversed list expects index 0 to be the newest item so that it is
        // laid out beside the composer. Never rely on the server's page order:
        // Discuz installations differ on whether each page is ascending or
        // descending, and mixing pages otherwise scrambles the conversation.
        _messages.sort(_compareMessagesNewestFirst);
        _pagination.accept(value.variables);
      });

      if (replace) _refreshController.resetFooter();
      if (showLatest) _scrollToLatest();
      return replace || _pagination.hasMore
          ? IndicatorResult.success
          : IndicatorResult.noMore;
    } catch (error) {
      if (isCurrent()) {
        setState(() => _error = EasyRefreshUtils.requestError(context, error));
      }
      return IndicatorResult.fail;
    } finally {
      if (request == _requestId) _requestGeneration = null;
    }
  }

  void _scrollToLatest() {
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          generation == _generation &&
          _messageScrollController.hasClients) {
        _messageScrollController.jumpTo(0);
      }
    });
  }

  String _messageIdentity(PrivateMessageDetail message) {
    if (message.pmId != 0) return 'pm:${message.pmId}';
    return '${message.plid}|${message.msgFromId}|${message.dateTimeString}|'
        '${message.message}';
  }

  int _compareMessagesNewestFirst(
    PrivateMessageDetail left,
    PrivateMessageDetail right,
  ) {
    final leftTime = _messageTime(left);
    final rightTime = _messageTime(right);
    if (leftTime != null && rightTime != null && leftTime != rightTime) {
      return rightTime.compareTo(leftTime);
    }
    if (left.pmId != 0 && right.pmId != 0 && left.pmId != right.pmId) {
      return right.pmId.compareTo(left.pmId);
    }
    return right.plid.compareTo(left.plid);
  }

  DateTime? _messageTime(PrivateMessageDetail message) {
    final normalized = message.readableString.trim();
    final match = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})\s+(\d{1,2}):(\d{1,2})')
        .firstMatch(normalized);
    if (match == null) return null;
    return DateTime(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
      int.parse(match.group(4)!),
      int.parse(match.group(5)!),
    );
  }

  bool _messagesBelongToSameGroup(
    PrivateMessageDetail first,
    PrivateMessageDetail second,
  ) {
    if (first.msgFromId != second.msgFromId) return false;
    final firstTime = _messageTime(first);
    final secondTime = _messageTime(second);
    if (firstTime == null || secondTime == null) return true;
    return firstTime.difference(secondTime).abs() <= const Duration(minutes: 5);
  }

  bool _shouldShowTimestamp(
    PrivateMessageDetail message,
    PrivateMessageDetail? olderMessage,
  ) {
    if (olderMessage == null) return true;
    final time = _messageTime(message);
    final olderTime = _messageTime(olderMessage);
    if (time == null || olderTime == null) return false;
    return time.difference(olderTime).abs() >= const Duration(minutes: 15) ||
        time.day != olderTime.day ||
        time.month != olderTime.month ||
        time.year != olderTime.year;
  }

  Future<void> _sendMessage(Discuz discuz, {String? retryMessage}) async {
    final message = (retryMessage ?? _textController.text).trim();
    if (_sending ||
        _deleting ||
        !_hasLoaded ||
        message.isEmpty ||
        _canSendPrivateMessage == false)
      return;
    final account = context.read<DiscuzAndUserNotifier>();
    final user = account.userFor(discuz);
    final identity = (account.sessionIdentity, _conversationId);
    bool isCurrent() =>
        mounted && identity == (account.sessionIdentity, _conversationId);
    if (user == null || _accountIdentity != identity) return;
    final formHash = result.variables.formHash;
    final replyTo = _groupReplyMessage;
    if (widget.groupId != null && (replyTo == null || formHash.isEmpty)) return;
    final localId = -DateTime.now().microsecondsSinceEpoch;
    final optimisticMessage = PrivateMessageDetail()
      ..plid = localId
      ..toUid = widget.toUid
      ..msgFromId = user.uid
      ..msgFromName = user.username
      ..message = message
      ..dateTimeString = _formatMessageTime(DateTime.now());
    setState(() {
      _sending = true;
      _showSmiley = false;
      _pendingMessageIds.add(localId);
      _messages.insert(0, optimisticMessage);
    });
    _scrollToLatest();
    if (retryMessage == null) _textController.clear();
    VibrationUtils.vibrateWithClickIfPossible();
    try {
      final dio = await NetworkUtils.getDioWithPersistCookieJar(user);
      if (!isCurrent()) return;
      final client = MobileApiClient(dio, baseUrl: discuz.baseURL);
      final value = await client.sendPrivateMessageResult(
        formHash,
        message,
        widget.groupId == null ? widget.toUid : null,
        replyMessageId: replyTo,
        groupId: widget.groupId,
      );
      if (!isCurrent()) return;
      if (forumMessageKey(value.errorResult?.key ?? '') == 'do_success') {
        setState(() {
          _pendingMessageIds.remove(localId);
          _messages.removeWhere((entry) => entry.plid == localId);
        });
        VibrationUtils.vibrateSuccessfullyIfPossible();
        await _refreshMessages(discuz, supersede: true);
      } else {
        _markMessageFailed(localId, message);
        final strings = S.of(context);
        await showForumActionError(
          context,
          forumResponseError(strings, value) ??
              forumRequestError(
                strings,
                const FormatException(),
                submitted: true,
              ),
        );
      }
    } catch (error) {
      if (isCurrent()) {
        _markMessageFailed(localId, message);
        final strings = S.of(context);
        await showForumActionError(
          context,
          forumRequestError(strings, error, submitted: true),
        );
      }
    } finally {
      if (isCurrent()) setState(() => _sending = false);
    }
  }

  void _markMessageFailed(int localId, String message) {
    if (!mounted) return;
    VibrationUtils.vibrateErrorIfPossible();
    setState(() {
      _pendingMessageIds.remove(localId);
      _failedMessages[localId] = message;
    });
  }

  Future<void> _retryMessage(Discuz discuz, int localId) async {
    final message = _failedMessages[localId];
    if (message == null || _sending) return;
    setState(() {
      _failedMessages.remove(localId);
      _messages.removeWhere((entry) => entry.plid == localId);
    });
    await _sendMessage(discuz, retryMessage: message);
  }

  String _formatMessageTime(DateTime time) {
    String twoDigits(int value) => value.toString().padLeft(2, '0');
    return '${time.year}-${twoDigits(time.month)}-${twoDigits(time.day)} '
        '${twoDigits(time.hour)}:${twoDigits(time.minute)}';
  }

  void _insertSmiley(String rawCode) {
    final code = rawCode
        .substring(1, rawCode.length - 1)
        .replaceAll(r'\:', ':')
        .replaceAll(r'\{', '{');
    final text = _textController.text;
    final selection = _textController.selection;
    final start = selection.start < 0 ? text.length : selection.start;
    final end = selection.end < 0 ? text.length : selection.end;
    final newText = text.replaceRange(start, end, code);
    _textController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: start + code.length),
    );
  }

  Future<void> _showForumActions(Discuz discuz, User user) async {
    final s = S.of(context);
    final account = context.read<DiscuzAndUserNotifier>();
    final session = account.sessionIdentity;
    final target = await showPostSettingsSheet<({bool delete, int? report})>(
      context,
      (sheet) => PostSettingsSheet(
        title: s.manageConversation,
        children: [
          PlatformListTile(
            title: Text(s.manageConversation),
            onTap: () => Navigator.pop(sheet, (delete: false, report: null)),
          ),
          if (widget.groupId == null &&
              _hasLoaded &&
              _messages.any((message) => message.pmId > 0))
            PlatformListTile(
              leading: Icon(PlatformIcons(sheet).delete),
              title: Text(s.deletePrivateConversation),
              onTap: () => Navigator.pop(sheet, (delete: true, report: null)),
            ),
          for (final message in _messages)
            if (message.pmId > 0 &&
                (widget.groupId == null
                    ? message.msgFromId == widget.toUid
                    : message.msgFromId > 0 && message.msgFromId != user.uid))
              PlatformListTile(
                title: Text(s.reportPrivateMessage),
                subtitle: Text(
                  parseFragment(message.message).text?.trim() ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () =>
                    Navigator.pop(sheet, (delete: false, report: message.pmId)),
              ),
        ],
      ),
    );
    if (!mounted ||
        !identical(account.sessionIdentity, session) ||
        target == null)
      return;
    if (target.delete) {
      await _deleteConversation(discuz, user, session);
      return;
    }
    await openForumAccountPage(
      context,
      discuz,
      user,
      target.report == null
          ? {
              'mod': 'space',
              'do': 'pm',
              'subop': 'view',
              if (widget.groupId case final id?) ...{
                'plid': '$id',
                'type': '1',
                'daterange': '1',
              } else
                'touid': '${widget.toUid}',
            }
          : {
              'mod': 'spacecp',
              'ac': 'pm',
              'op': 'pm_report',
              'pmid': '${target.report}',
            },
    );
    if (mounted && identical(account.sessionIdentity, session))
      await _refreshMessages(discuz);
  }

  Future<void> _deleteConversation(
    Discuz discuz,
    User user,
    Object session,
  ) async {
    if (_deleting || _sending) return;
    final s = S.of(context);
    final account = context.read<DiscuzAndUserNotifier>();
    bool current() => mounted && identical(session, account.sessionIdentity);
    var confirmed = false;
    await showPlatformAlert(
      context: context,
      title: s.deletePrivateConversation,
      message: s.deletePrivateConversationConfirm,
      actions: [
        PlatformAlertAction(label: s.cancel, isCancelAction: true),
        PlatformAlertAction(
          label: s.deletePrivateConversation,
          isDestructiveAction: true,
          onPressed: () => confirmed = true,
        ),
      ],
    );
    if (!confirmed || !current() || _sending || _deleting) return;
    setState(() => _deleting = true);
    try {
      final dio = await NetworkUtils.getDioWithPersistCookieJar(user);
      try {
        await PrivateMessageManagement(
          ForumInteractionClient(dio, discuz.baseURL),
          user.uid,
          current,
        ).deleteConversation(widget.toUid);
      } finally {
        dio.close();
      }
      ++_requestId;
      _requestGeneration = null;
      if (current()) setState(() => _messages = []);
      await _cacheWrite;
      final dao = await AppDatabase.getPrivateMessageCacheDao();
      await dao.removeConversation(
        siteKey: discuz.baseURL,
        ownerUid: user.uid,
        peerUid: _conversationId,
      );
      await UserPreferencesUtils.putDiscuzPrivateMessageResultCacheJson(
        discuz,
        user,
        '',
      );
      if (current()) Navigator.of(context).pop();
    } catch (error) {
      if (current()) {
        setState(() => _error = forumRequestError(s, error));
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<DiscuzAndUserNotifier>(
      builder: (context, discuzAndUser, child) {
        final discuz = _forum;
        final user = discuz == null ? null : discuzAndUser.userFor(discuz);
        if (discuz == null) {
          return PlatformScaffold(
            appBar: PlatformAppBar(),
            body: NullDiscuzScreen(),
          );
        }
        if (user == null || user.uid != _ownerUid) {
          return PlatformScaffold(
            appBar: PlatformAppBar(),
            body: NullUserScreen(),
          );
        }
        _ensureInitialized(discuz, user, discuzAndUser.sessionIdentity);

        return PlatformScaffold(
          iosContentPadding: true,
          appBar: PlatformAppBar(
            title: Text(widget.toUsername),
            trailingActions: [
              PlatformIconButton(
                icon: Icon(
                  PlatformIcons(context).ellipsis,
                  semanticLabel: S.of(context).manageConversation,
                ),
                onPressed: _deleting
                    ? null
                    : () => _showForumActions(discuz, user),
              ),

              if (widget.groupId case final id?)
                PlatformIconButton(
                  liquidGlassSymbol: 'person.2',
                  icon: Icon(
                    PlatformIcons(context)
                        .pick(Icons.group_outlined, CupertinoIcons.person_2),
                    semanticLabel: S.of(context).groupChatMembers,
                  ),
                  onPressed: () => pushDetailPage(
                    context,
                    platformPageRoute(
                      context: context,
                      iosTitle: S.of(context).groupChatMembers,
                      builder: (_) =>
                          GroupPrivateMessageMembersPage(discuz, user, id),
                    ),
                  ),
                )
              else
                PlatformIconButton(
                  liquidGlassSymbol: 'person.crop.circle',
                  icon: Icon(
                    AppPlatformIcons(context).userProfileSolid,
                    semanticLabel: S.of(context).userProfile,
                  ),
                  onPressed: () {
                    pushDetailPage(
                      context,
                      platformPageRoute(
                        context: context,
                        iosTitle: S.of(context).userProfile,
                        builder: (context) =>
                            UserProfilePage(discuz, user, widget.toUid),
                      ),
                    );
                  },
                ),
            ],
          ),
          body: PlatformLiquidGlassPageBackdrop(
            child: CupertinoComposerViewport(
              child: Column(
                children: [
                  if (_error != null)
                    ErrorCard(
                      _error!,
                      () => _refreshController.callRefresh(),
                      errorType: _error!.errorType,
                    ),
                  Expanded(
                    child: EasyRefresh(
                      key: ValueKey(_generation),
                      header: EasyRefreshUtils.i18nClassicHeader(context),
                      footer: EasyRefreshUtils.i18nClassicFooter(context),
                      controller: _refreshController,
                      refreshOnStart: false,
                      onRefresh: () => _refreshMessages(discuz),
                      onLoad: () =>
                          _loadMessages(discuz, generation: _generation),
                      child: ListView.builder(
                        controller: _messageScrollController,
                        reverse: true,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: _messages.length,
                        itemBuilder: (context, index) {
                          final message = _messages[index];
                          final newerMessage = index > 0
                              ? _messages[index - 1]
                              : null;
                          final olderMessage = index + 1 < _messages.length
                              ? _messages[index + 1]
                              : null;
                          final groupedWithNewer =
                              newerMessage != null &&
                              _messagesBelongToSameGroup(message, newerMessage);
                          final groupedWithOlder =
                              olderMessage != null &&
                              _messagesBelongToSameGroup(message, olderMessage);
                          final localId = message.plid;
                          return PrivateMessageDetailWidget(
                            discuz,
                            user,
                            message,
                            key: ValueKey(_messageIdentity(message)),
                            groupedWithNewer: groupedWithNewer,
                            groupedWithOlder: groupedWithOlder,
                            showTimestamp: _shouldShowTimestamp(
                              message,
                              olderMessage,
                            ),
                            isPending: _pendingMessageIds.contains(localId),
                            sendFailed: _failedMessages.containsKey(localId),
                            animateEntrance: _pendingMessageIds.contains(
                              localId,
                            ),
                            onRetry: _failedMessages.containsKey(localId)
                                ? () => _retryMessage(discuz, localId)
                                : null,
                          );
                        },
                      ),
                    ),
                  ),
                  if (_canSendPrivateMessage == false)
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          S.of(context).forumPrivateMessagePermissionDenied,
                        ),
                      ),
                    )
                  else if (visualStyle(context) == AppVisualStyle.cupertino)
                    CupertinoPrivateMessageComposer(
                      controller: _textController,
                      focusNode: _composerFocus,
                      panelVisible: _showSmiley,
                      sending: _sending,
                      canSend: _canSend,
                      onTogglePanel: _toggleSmiley,
                      onSend: () => _sendMessage(discuz),
                    )
                  else
                    SafeArea(
                      top: false,
                      bottom: !_showSmiley,
                      child: MessageComposerSurface(
                        margin: EdgeInsets.fromLTRB(
                          8,
                          4,
                          8,
                          isCupertino(context) ? 2 : 8,
                        ),
                        padding: const EdgeInsets.all(6),
                        borderRadius: BorderRadius.circular(24),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            PlatformIconButton(
                              liquidGlassSymbol: _showSmiley
                                  ? 'keyboard'
                                  : 'face.smiling',
                              liquidGlassButtonSize: 44,
                              liquidGlassIconSize: 17,
                              icon: AnimatedSwitcher(
                                duration: AppMotion.duration(context, 140),
                                child: Icon(
                                  _showSmiley
                                      ? PlatformIcons(context).keyboard
                                      : PlatformIcons(context).smiley,
                                  key: ValueKey(_showSmiley),
                                  size: 20,
                                  semanticLabel: S
                                      .of(context)
                                      .emoijButtonTooltip,
                                ),
                              ),
                              onPressed: _toggleSmiley,
                            ),
                            const SizedBox(width: 3),
                            Expanded(
                              child: PlatformTextField(
                                hintText: S.of(context).sendReplyHint,
                                controller: _textController,
                                focusNode: _composerFocus,
                                minLines: 1,
                                maxLines: 4,
                                textInputAction: TextInputAction.newline,
                                onSubmitted: (_) => _sendMessage(discuz),
                              ),
                            ),
                            const SizedBox(width: 5),
                            if (_sending)
                              const SizedBox.square(
                                dimension: 44,
                                child: Center(
                                  child: SizedBox.square(
                                    dimension: 18,
                                    child: PlatformCircularProgressIndicator(),
                                  ),
                                ),
                              )
                            else if (!isCupertino(context))
                              MaterialMessageSendButton(
                                onPressed: _canSend
                                    ? () => _sendMessage(discuz)
                                    : null,
                              )
                            else
                              PlatformIconButton(
                                liquidGlassSymbol: 'arrow.up',
                                liquidGlassButtonSize: 44,
                                liquidGlassIconSize: 17,
                                color: _canSend
                                    ? Theme.of(context).colorScheme.primary
                                    : null,
                                onPressed: _canSend
                                    ? () => _sendMessage(discuz)
                                    : null,
                                icon: Icon(
                                  PlatformIcons(context).upArrow,
                                  size: 20,
                                  color: _canSend
                                      ? (usesLiquidGlass(context)
                                            ? Theme.of(context)
                                                  .colorScheme
                                                  .onPrimary
                                            : Theme.of(context)
                                                  .colorScheme
                                                  .primary)
                                      : Theme.of(context).disabledColor,
                                  semanticLabel: S.of(context).send,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  CupertinoKeyboardAccessory(
                    enabled: visualStyle(context) == AppVisualStyle.cupertino,
                    child: AnimatedSwitcher(
                      duration: AppMotion.duration(context, 200),
                      reverseDuration: AppMotion.duration(context, 140),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      child: _showSmiley
                          ? SafeArea(
                              top: false,
                              child: SmileyListScreen(
                                (smiley) => _insertSmiley(smiley.code),
                              ),
                            )
                          : const SizedBox.shrink(
                              key: ValueKey('private_message_smiley_hidden'),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
