import 'dart:convert';

import 'package:dio/dio.dart';

import 'forum_account_actions.dart';
import 'forum_native_form_page.dart';
import '../widget/post_settings_sheet.dart';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;

import 'DisplayForumSliverPage.dart';
import 'UserProfilePage.dart';
import '../widget/PostCommentWidget.dart';
import '../JsonResult/ViewThreadResult.dart';

import 'package:easy_refresh/easy_refresh.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:html/parser.dart' show parseFragment;

import '../client/ForumInteractionClient.dart';
import '../client/discuz_web_client.dart';
import '../client/forum_guide.dart';
import '../client/forum_moderation_forms.dart';
import '../client/forum_web_content.dart';
import '../entity/Discuz.dart';
import '../entity/DiscuzError.dart';
import '../entity/User.dart';
import '../generated/l10n.dart';
import '../provider/DiscuzAndUserNotifier.dart';
import '../utility/EasyRefreshUtils.dart';
import '../utility/ForumFeedPreferences.dart';
import '../utility/NetworkUtils.dart';
import '../utility/PlatformAdaptiveWidgets.dart';
import '../utility/discuz_json.dart';
import '../utility/forum_error.dart';
import '../widget/ErrorCard.dart';
import '../widget/forum_image.dart';
import 'ViewThreadSliverPage.dart';

enum ForumDirectory {
  friends('friend', 'list'),
  hotForums('hotforum', 'data'),
  pinnedThreads('toplist', 'forum_threadlist'),
  subBoards('sublist', 'sublist');

  const ForumDirectory(this.module, this.field);
  final String module, field;
}

extension NativeGuideLabel on NativeGuide {
  String title(S strings) => switch (this) {
    NativeGuide.hot => strings.hotThread,
    NativeGuide.unanswered => strings.forumGuideSofa,
    NativeGuide.newest => strings.newThread,
    NativeGuide.digest => strings.guideDigest,
    NativeGuide.replies => strings.guideRecentReplies,
    NativeGuide.microCommunity => strings.forumMicroCommunity,
  };
}

enum ForumGuideSection {
  newest('dz_newthread'),
  digest('dz_digest'),
  replies('dz_newreply'),
  photos('dz_newpic');

  const ForumGuideSection(this.identifier);
  final String identifier;

  String title(S strings) => switch (this) {
    newest => strings.newThread,
    digest => strings.guideDigest,
    replies => strings.guideRecentReplies,
    photos => strings.guidePhotos,
  };
}

/// Personal replies are grouped by topic. Comment rows carry their target PID.
class ForumListsPage extends StatefulWidget {
  final Discuz discuz;
  final User? user;
  final String type;
  final int? tid, pid, fid;
  final bool pickFriend;
  final ForumDirectory? directory;
  final ForumGuideSection? guide;
  final NativeGuide? nativeGuide;
  final Future<void> Function()? onAddComment;
  final VoidCallback? onCommentsChanged;
  final Future<ForumInteractionClient> Function()? createClient;
  const ForumListsPage({
    super.key,
    required this.discuz,
    required this.user,
    this.createClient,
    this.type = 'thread',
    this.pickFriend = false,
    this.directory,
    this.guide,
    this.nativeGuide,
    this.onAddComment,
    this.onCommentsChanged,
    this.fid,
    this.tid,
    this.pid,
  });
  @override
  State<ForumListsPage> createState() => _ForumListsPageState();
}

class _ForumListsPageState extends State<ForumListsPage> {
  final _controller = EasyRefreshController();
  final List<Map<String, dynamic>> rows = [];
  int page = 1, generation = 0;
  bool loading = false, more = true;
  bool composing = false;
  bool _failedRefresh = false;
  bool _canDeleteComments = false;
  bool _pickingPersonal = false;
  late String _myType = widget.type;
  String? _myFilter;
  int? _myBoard;
  String? _myBoardName;
  String _myKeyword = '';
  bool _personalWeb = false;
  Uri? _personalNext;
  final _keywordController = TextEditingController();
  DiscuzError? error;
  bool get comments => widget.pid != null;
  bool get isGuide => widget.guide != null || widget.nativeGuide != null;
  bool get boardList => widget.directory == ForumDirectory.hotForums ||
      widget.directory == ForumDirectory.subBoards;
  bool get personal => !comments && widget.directory == null && !isGuide;
  bool get personalComments => personal && _myType == 'postcomment';
  bool get paginated =>
      !boardList &&
      widget.directory != ForumDirectory.pinnedThreads;
  bool get sameAccount {
    final state = context.read<DiscuzAndUserNotifier>();
    return state.discuz?.baseURL == widget.discuz.baseURL &&
        state.user?.uid == widget.user?.uid &&
        state.user?.auth == widget.user?.auth;
  }

  @override
  void initState() {
    super.initState();
    load(refresh: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    _keywordController.dispose();
    super.dispose();
  }

  Future<IndicatorResult> load({bool refresh = false}) async {
    if (!refresh && loading) return IndicatorResult.fail;
    if (!refresh && !more) return IndicatorResult.noMore;
    final ticket = ++generation;
    final requestedPage = refresh ? 1 : page;
    if (personal && refresh) {
      _personalWeb = false;
      _personalNext = null;
    }
    if (comments && refresh) _canDeleteComments = false;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      if (!sameAccount ||
          (!comments &&
              !isGuide &&
              widget.user == null &&
              (widget.directory == null ||
                  widget.directory == ForumDirectory.friends)))
        throw const ForumApiException('account_changed', '');
      final client = widget.createClient != null
          ? await widget.createClient!()
          : ForumInteractionClient(
              await NetworkUtils.getDioWithPersistCookieJar(widget.user, guestForum: widget.discuz.baseURL),
              widget.discuz.baseURL,
            );
      List<Map<String, dynamic>> batch;
      int? total;
      try {
        if (widget.guide case final guide?) {
          batch = await client.guideThreads(guide.identifier, requestedPage);
        } else if (widget.nativeGuide case final guide?) {
          batch = await client.nativeGuideThreads(
            guide, requestedPage, defaultFid: int.tryParse(widget.discuz.defaultFid),
          );
        } else if (widget.directory == ForumDirectory.subBoards) {
          batch = await client.subBoards(widget.fid ?? 0);
        } else if (widget.directory case final directory?) {
          final field = directory.field;
          final result = await client.request(directory.module, {
            'page': requestedPage,
            if (widget.fid != null) 'fid': widget.fid,
          });
          result.requireData(field);
          if (widget.pickFriend &&
              discuzInt(result.variables['member_uid']) != widget.user?.uid) {
            throw const ForumApiException('account_changed', '');
          }
          batch = forumRows(result.variables[field]).map(discuzMap).toList();
          total = int.tryParse(discuzString(result.variables['count']));
        } else if (comments) {
          final result = await client.comments(
            widget.tid!,
            widget.pid!,
            requestedPage,
          );
          batch = forumRows(
            discuzMap(result.variables['comments'])['${widget.pid}'],
          ).map(discuzMap).toList();
          total = int.tryParse(discuzString(result.variables['count']));
          if (refresh &&
              comments &&
              widget.user != null &&
              discuzInt(result.variables['member_uid']) == widget.user!.uid &&
              (discuzPermission(result.variables['ismoderator']) == true ||
                  discuzInt(result.variables['ismoderator']) > 0)) {
            try {
              final account = await client.request('forumindex', const {});
              if (mounted && ticket == generation && sameAccount) {
                _canDeleteComments =
                    discuzInt(account.variables['member_uid']) ==
                        widget.user!.uid &&
                    discuzPermission(
                          discuzMap(account.variables['group'])['allowdelpost'],
                        ) ==
                        true;
              }
            } catch (_) {
              if (mounted && ticket == generation) _canDeleteComments = false;
            }
          }
        } else {
          batch = await _loadPersonal(client, requestedPage, ticket);
        }
        if (!personalComments &&
            (widget.directory == null ||
                widget.directory == ForumDirectory.friends) &&
            mounted &&
            ticket == generation &&
            sameAccount) {
          await _fillMissingNames(client, batch);
        }
      } finally {
        if (widget.createClient == null) client.dio.close();
      }
      if (!mounted || ticket != generation || !sameAccount) {
        return IndicatorResult.fail;
      }
      final idKey = widget.directory == ForumDirectory.friends
          ? 'uid'
          : boardList
          ? 'fid'
          : comments || personalComments
          ? 'id'
          : 'tid';
      if (refresh) rows.clear();
      String identity(Map<String, dynamic> row) {
        final id = discuzString(row[idKey]);
        if (comments && discuzInt(row['id']) <= 0) {
          return jsonEncode([row['pid'], row['authorid'], row['author'], row['dateline'], row['comment']]);
        }
        return id.isNotEmpty || !personalComments
            ? id
            : '${row['tid']}|${row['pid']}|${row['dateline']}|${row['comment']}';
      }

      final ids = rows.map(identity).toSet();
      final previous = rows.length;
      for (final row in batch) {
        final id = identity(row);
        if (id.isNotEmpty && ids.add(id)) rows.add(row);
      }
      // Reply results group posts into threads, so a short batch isn't the end.
      more =
          batch.isNotEmpty &&
          (!personal || !_personalWeb || _personalNext != null) &&
          (!(isGuide || comments || widget.pickFriend) || rows.length > previous) &&
          (total == null || rows.length < total) &&
          paginated;
      page = requestedPage + 1;
      if (refresh) _controller.resetFooter();
      return refresh || more ? IndicatorResult.success : IndicatorResult.noMore;
    } catch (e) {
      if (mounted && ticket == generation && sameAccount) {
        error = forumRequestError(S.of(context), e);
        _failedRefresh = refresh;
      }
      return IndicatorResult.fail;
    } finally {
      if (mounted && ticket == generation) setState(() => loading = false);
    }
  }

  Future<void> _removeComment(Comment comment) async {
    final tid = widget.tid!, pid = widget.pid!;
    if (!_canDeleteComments ||
        !sameAccount ||
        comment.id <= 0 ||
        comment.tid != tid ||
        comment.pid != pid)
      return;
    final s = S.of(context);
    const change = ForumTopicChange.delcomment;
    final saved = await openForumNativeForm(
      context,
      widget.discuz,
      title: s.forumDeleteComment,
      webPage: Uri.parse(widget.discuz.getBaseURLWithAfterfix())
          .resolve('forum.php')
          .replace(
            queryParameters: {
              ...ForumModerationForms.changeQuery(
                change,
                tid,
                comment: comment.id,
              ),
              'mobile': 'no',
            },
          ),
      labels: {
        'reason': s.moderationReason,
        'sendreasonpm': s.forumNotifyModeration,
      },
      review: (_, __) => '${plain(comment.author)}\n${plain(comment.comment)}',
      load: (web, uid) => ForumModerationForms(
        web,
        uid,
        tid,
      ).loadChange(change, comment: comment.id),
      save: (web, uid, form, values, current) =>
          ForumModerationForms(web, uid, tid).saveChange(
            change,
            form,
            values,
            current,
            pid: pid,
            comment: comment.id,
          ),
    );
    if (mounted && sameAccount && saved == true) {
      widget.onCommentsChanged?.call();
      await load(refresh: true);
    }
  }

  Future<List<Map<String, dynamic>>> _loadPersonal(
    ForumInteractionClient client,
    int requestedPage,
    int ticket,
  ) async {
    final type = _myType, status = _myFilter, board = _myBoard;
    final keyword = _myKeyword, uid = widget.user!.uid;
    final next = _personalNext;
    if (!_personalWeb) {
      try {
        return await client.myThreads(
          type,
          requestedPage,
          filter: status,
          uid: uid,
          fid: board,
          keyword: keyword,
        );
      } catch (error) {
        final unavailable = switch (error) {
          ForumApiException(:final code) => {
            'guide_status_off',
            'my_content_unavailable',
            'module_not_exists',
          }.contains(code),
          DioException(:final response) => response?.statusCode == 503,
          _ => false,
        };
        if (type == 'postcomment' || requestedPage != 1 || !unavailable) {
          rethrow;
        }
      }
    }
    final web = DiscuzWebClient(client);
    await web.accountHash(uid);
    if (!mounted || ticket != generation || !sameAccount) {
      throw const ForumApiException('account_changed', '');
    }
    final content = ForumWebContentClient(web);
    final kind = type == 'thread'
        ? ForumContentKind.memberThreads
        : ForumContentKind.memberReplies;
    final target = content.target(kind, id: uid, filter: status);
    final result = await content.read(
      kind,
      target.replace(
        queryParameters: {
          ...target.queryParameters,
          if (board != null) 'fid': '$board',
          if (type == 'thread' && keyword.isNotEmpty) 'searchkey': keyword,
        },
      ),
      next: next,
    );
    if (!mounted || ticket != generation || !sameAccount) {
      throw const ForumApiException('account_changed', '');
    }
    _personalWeb = true;
    _personalNext = result.next;
    const escape = HtmlEscape();
    return [
      for (final row in result.items)
        if (row.thread case final thread?)
          {
            'tid': thread.tid,
            'pid': thread.pid,
            'fid': row.fid,
            'subject': escape.convert(row.title),
            'forumName': escape.convert(row.detail),
          },
    ];
  }

  Future<void> _fillMissingNames(
    ForumInteractionClient client,
    List<Map<String, dynamic>> rows,
  ) async {
    final friends = widget.directory == ForumDirectory.friends;
    final nameKey = friends ? 'username' : 'author';
    final idKey = friends ? 'uid' : 'authorid';
    final missing = rows
        .where(
          (row) =>
              discuzString(row[nameKey]).trim().isEmpty &&
              discuzPermission(row['anonymous']) != true &&
              discuzInt(row[idKey]) > 0,
        )
        .toList();
    if (missing.isEmpty) return;
    try {
      final names = await client.profileNames({
        for (final row in missing) discuzInt(row[idKey]),
      }, uid: widget.user?.uid ?? 0);
      for (final row in missing) {
        final name = names[discuzInt(row[idKey])];
        if (name != null) row[nameKey] = name;
      }
    } catch (_) {
      // Profile enrichment is optional on older mobile plugins.
    }
  }

  Map<String?, String> _statusOptions(S s) => {
    null: s.forumAll,
    'common': s.myContentPublished,
    'aduit': s.myContentPending,
    'close': s.myContentClosed,
    'save': s.myContentServerDrafts,
  };

  void _changePersonal({String? type, String? status}) {
    setState(() {
      if (type != null) {
        _myType = type;
        _myBoard = null;
        _myBoardName = null;
        _myKeyword = '';
      }
      _myFilter = status;
      rows.clear();
      page = 1;
      more = true;
    });
    load(refresh: true);
  }

  Future<void> _pickPersonalFilters() async {
    if (_pickingPersonal) return;
    _pickingPersonal = true;
    final s = S.of(context);
    ForumInteractionClient? client;
    var boards = <Map<String, dynamic>>[];
    try {
      client = widget.createClient != null
          ? await widget.createClient!()
          : ForumInteractionClient(
              await NetworkUtils.getDioWithPersistCookieJar(widget.user, guestForum: widget.discuz.baseURL),
              widget.discuz.baseURL,
            );
      boards = await ForumFeedPreferences.forums(
        ForumFeedPreferences.scope(widget.discuz, widget.user),
        client,
      );
    } catch (error) {
      if (mounted && sameAccount) {
        await showForumActionError(context, forumRequestError(s, error));
      }
    } finally {
      if (widget.createClient == null) client?.dio.close();
      _pickingPersonal = false;
    }
    if (!mounted || !sameAccount || _myType != 'thread') return;
    final options = {
      '': s.forumSearchAllBoards,
      for (final row in boards) discuzString(row['fid']): plain(row['name']),
      if (_myBoard != null && _myBoardName != null) '$_myBoard': _myBoardName!,
    };
    var board = _myBoard?.toString() ?? '';
    _keywordController.text = _myKeyword;
    final saved = await showPostSettingsSheet<bool>(
      context,
      (sheet) => StatefulBuilder(
        builder: (context, update) => PostSettingsSheet(
          title: s.myThreadFilters,
          hasSave: true,
          onSave: () => Navigator.pop(sheet, true),
          children: [
            PlatformTextField(
              controller: _keywordController,
              hintText: s.forumSearchKeyword,
            ),
            PlatformListTile(
              title: Text(s.forumSearchBoard),
              subtitle: Text(options[board]!),
              onTap: () async {
                final next = await chooseForumOption(
                  context,
                  s.forumSearchBoard,
                  options,
                  board,
                );
                if (context.mounted && next != null) update(() => board = next);
              },
            ),
          ],
        ),
      ),
    );
    if (saved != true || !mounted || !sameAccount || _myType != 'thread')
      return;
    _myBoard = int.tryParse(board);
    _myBoardName = _myBoard == null ? null : options[board];
    _myKeyword = _keywordController.text.trim();
    _changePersonal(status: _myFilter);
  }

  Future<void> _pickStatus() async {
    final s = S.of(context);
    final options = _statusOptions(s);
    final selection = await showPostSettingsSheet<MapEntry<String?, String>>(
      context,
      (sheet) => PostSettingsSheet(
        title: s.myContentStatus,
        children: [
          for (final entry in options.entries)
            PlatformListTile(
              title: Text(entry.value),
              trailing: entry.key == _myFilter
                  ? Icon(PlatformIcons(context).checkMark)
                  : null,
              onTap: () => Navigator.pop(sheet, entry),
            ),
        ],
      ),
    );
    if (mounted &&
        sameAccount &&
        selection != null &&
        selection.key != _myFilter) {
      _changePersonal(status: selection.key);
    }
  }

  String plain(Object? value) => parseFragment(discuzString(value)).text ?? '';
  @override
  Widget build(BuildContext context) {
    context.watch<DiscuzAndUserNotifier>();
    final s = S.of(context);
    return PlatformScaffold(
      iosContentPadding: true,
      appBar: PlatformAppBar(
        trailingActions: comments
            ? [
                if (sameAccount &&
                    widget.user != null &&
                    widget.onAddComment != null)
                  PlatformIconButton(
                    liquidGlassSymbol: 'square.and.pencil',
                    icon: Icon(
                      isCupertino(context)
                          ? CupertinoIcons.square_pencil
                          : Icons.edit_outlined,
                      semanticLabel: s.postAddComment,
                    ),
                    onPressed: composing
                        ? null
                        : () async {
                            setState(() => composing = true);
                            try {
                              await widget.onAddComment!();
                              if (mounted && sameAccount)
                                await load(refresh: true);
                            } finally {
                              if (mounted) setState(() => composing = false);
                            }
                          },
                  ),
              ]
            : null,
        title: Text(
          widget.guide != null
              ? widget.guide!.title(s)
              : widget.nativeGuide != null
              ? widget.nativeGuide!.title(s)
              : widget.directory != null
              ? switch (widget.directory!) {
                  ForumDirectory.friends =>
                    widget.pickFriend ? s.mentionFriend : s.friendList,
                  ForumDirectory.hotForums => s.hotForums,
                  ForumDirectory.pinnedThreads => s.pinnedThreads,
                  ForumDirectory.subBoards => s.forumSubBoards,
                }
              : comments
              ? s.forumAllComments
              : s.myContentTitle,
        ),
      ),
      body: !sameAccount
          ? Center(child: Text(s.forumAccountChanged))
          : Column(
              children: [
                if (personal)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        PlatformSegmentedControl(
                          labels: [
                            s.forumMyThreads,
                            s.forumMyReplies,
                            s.myContentComments,
                          ],
                          selectedIndex: [
                            'thread',
                            'reply',
                            'postcomment',
                          ].indexOf(_myType),
                          onValueChanged: (index) {
                            final type = [
                              'thread',
                              'reply',
                              'postcomment',
                            ][index];
                            if (type != _myType) _changePersonal(type: type);
                          },
                        ),
                        if (!personalComments)
                          Wrap(
                            spacing: 8,
                            children: [
                              PlatformChoiceChip(
                                label: Text(
                                  s.myContentStatusValue(
                                    _statusOptions(s)[_myFilter]!,
                                  ),
                                ),
                                selected: _myFilter != null,
                                onSelected: (_) => _pickStatus(),
                              ),
                              if (_myType == 'thread')
                                PlatformChoiceChip(
                                  label: Text(s.myThreadFilters),
                                  selected:
                                      _myBoard != null || _myKeyword.isNotEmpty,
                                  onSelected: (_) => _pickPersonalFilters(),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                if (personal && _myType == 'reply' && error == null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(s.forumReplyThreadsHint),
                  ),
                Expanded(
                  child: EasyRefresh(
                    controller: _controller,
                    header: EasyRefreshUtils.i18nClassicHeader(context),
                    footer: EasyRefreshUtils.i18nClassicFooter(context),
                    onRefresh: () => load(refresh: true),
                    onLoad: paginated ? load : null,
                    child: ListView.builder(
                      padding: comments
                          ? const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 8,
                            )
                          : null,
                      itemCount:
                          rows.length + (rows.isEmpty || error != null ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == rows.length)
                          return Padding(
                            padding: const EdgeInsets.all(16),
                            child: Center(
                              child: error != null
                                  ? ErrorCard(
                                      error!,
                                      () => load(refresh: _failedRefresh),
                                      largeSize: false,
                                    )
                                  : loading
                                  ? const PlatformCircularProgressIndicator()
                                  : Text(s.forumEmpty),
                            ),
                          );
                        final row = rows[index];
                        if (widget.pickFriend &&
                            widget.directory == ForumDirectory.friends) {
                          final name = plain(row['username']);
                          return PlatformListTile(
                            title: Text(name),
                            onTap: name.isEmpty || !sameAccount
                                ? null
                                : () => Navigator.pop(context, name),
                          );
                        }
                        if (widget.directory == ForumDirectory.friends)
                          return PlatformListTile(
                            title: Text(plain(row['username'])),
                            trailing: PlatformIconButton(
                              icon: Icon(
                                PlatformIcons(context).ellipsis,
                                semanticLabel: s.friendManage,
                              ),
                              onPressed: !sameAccount
                                  ? null
                                  : () async {
                                      final id = discuzInt(row['uid']);
                                      final operation =
                                          await showPostSettingsSheet<String>(
                                            context,
                                            (sheet) => PostSettingsSheet(
                                              title: plain(row['username']),
                                              children: [
                                                for (final (op, label) in [
                                                  (
                                                    'changegroup',
                                                    s.friendChangeGroup,
                                                  ),
                                                  (
                                                    'editnote',
                                                    s.friendEditNote,
                                                  ),
                                                  ('request', s.friendRequests),
                                                ])
                                                  PlatformListTile(
                                                    title: Text(label),
                                                    onTap: () => Navigator.pop(
                                                      sheet,
                                                      op,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          );
                                      if (!context.mounted ||
                                          !sameAccount ||
                                          operation == null ||
                                          id <= 0)
                                        return;
                                      await openForumAccountPage(
                                        context,
                                        widget.discuz,
                                        widget.user!,
                                        {
                                          'mod': 'spacecp',
                                          'ac': 'friend',
                                          'op': operation,
                                          if (operation != 'request')
                                            'uid': '$id',
                                        },
                                      );
                                      if (mounted && sameAccount)
                                        await load(refresh: true);
                                    },
                            ),
                            onTap: () => pushDetailPage(
                              context,
                              platformPageRoute(
                                context: context,
                                builder: (_) => UserProfilePage(
                                  widget.discuz,
                                  widget.user,
                                  discuzInt(row['uid']),
                                  username: plain(row['username']),
                                ),
                              ),
                            ),
                          );
                        if (boardList)
                          return PlatformListTile(
                            title: Text(plain(row['name'])),
                            subtitle: Text(
                              '${s.directoryTodayPosts}: ${plain(row['todayposts'])}',
                            ),
                            onTap: () => Navigator.push(
                              context,
                              platformPageRoute(
                                context: context,
                                builder: (_) => DisplayForumSliverPage(
                                  widget.discuz,
                                  widget.user,
                                  discuzInt(row['fid']),
                                  forumTitle: plain(row['name']),
                                ),
                              ),
                            ),
                          );

                        if (comments) {
                          final comment = Comment.fromJson(row);
                          return PostCommentWidget(
                            comment,
                            key: ValueKey(comment.id > 0 ? 'comment-${comment.id}' : 'legacy-comment-$index'),
                            onDelete: _canDeleteComments && comment.id > 0
                                ? () => _removeComment(comment)
                                : null,
                          );
                        }
                        return PlatformListTile(
                          leading:
                              widget.guide == ForumGuideSection.photos &&
                                  discuzString(row['image']).isNotEmpty
                              ? SizedBox(
                                  height: 48,
                                  width: 64,
                                  child: ForumImage(
                                    url: discuzString(row['image']),
                                    forum: widget.discuz,
                                    threadId: discuzInt(row['tid']),
                                    fit: BoxFit.cover,
                                    loading: (_, _) => const SizedBox.shrink(),
                                    error: (_) => Icon(
                                      PlatformIcons(context).unavailableImage,
                                    ),
                                  ),
                                )
                              : null,
                          title: Text(plain(row['subject'])),
                          subtitle: personalComments
                              ? Text(
                                  plain(row['comment']),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                )
                              : _personalWeb
                              ? Text(plain(row['forumName']))
                              : Text(
                                  '${plain(row['author'])} · ${plain(row['replies'])} ${s.forumReplies}',
                                ),
                          onTap: comments
                              ? null
                              : () => pushDetailPage(
                                  context,
                                  platformPageRoute(
                                    context: context,
                                    builder: (_) => ViewThreadSliverPage(
                                      widget.discuz,
                                      widget.user,
                                      discuzInt(row['tid']),
                                      passedSubject: plain(row['subject']),
                                      initialPid:
                                          (personalComments || _personalWeb) &&
                                              discuzInt(row['pid']) > 0
                                          ? discuzInt(row['pid'])
                                          : null,
                                    ),
                                  ),
                                ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
