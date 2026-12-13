import 'package:easy_refresh/easy_refresh.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../client/forum_recycle_bin.dart';
import '../entity/Discuz.dart';
import '../entity/DiscuzError.dart';
import '../generated/l10n.dart';
import '../provider/DiscuzAndUserNotifier.dart';
import '../utility/EasyRefreshUtils.dart';
import '../utility/PlatformAdaptiveWidgets.dart';
import '../utility/forum_error.dart';
import '../widget/ErrorCard.dart';
import 'forum_account_actions.dart';
import 'forum_native_form_page.dart';

Future<void> openForumRecycleBin(
  BuildContext context,
  Discuz forum,
  int fid,
) async {
  await pushDetailPage<void>(
    context,
    platformPageRoute(
      context: context,
      builder: (_) => _ForumRecycleBinPage(forum, fid),
    ),
  );
}

class _ForumRecycleBinPage extends StatefulWidget {
  const _ForumRecycleBinPage(this.forum, this.fid);
  final Discuz forum;
  final int fid;

  @override
  State<_ForumRecycleBinPage> createState() => _ForumRecycleBinPageState();
}

class _ForumRecycleBinPageState extends State<_ForumRecycleBinPage> {
  late final ForumPageSession _session;
  final _refresh = EasyRefreshController();
  final _keyword = TextEditingController(), _author = TextEditingController();
  final _rows = <int, ({ForumRecycleEntry entry, Uri page})>{};
  Uri? _next;
  DiscuzError? _error;
  bool _replies = false, _busy = false, _loaded = false;
  String _activeKeyword = '', _activeAuthor = '';
  Map<String, String> _tables = {};
  int _table = 0;

  @override
  void initState() {
    super.initState();
    _session = ForumPageSession(context, widget.forum);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _refresh.dispose();
    _keyword.dispose();
    _author.dispose();
    super.dispose();
  }

  Future<IndicatorResult> _load({bool more = false}) async {
    if (_busy || !_session.current) return IndicatorResult.fail;
    final next = more ? _next : null;
    if (more && next == null) return IndicatorResult.noMore;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final batch = await _session.request(
        (web, uid) =>
            ForumRecycleBinClient(web, uid, widget.fid, _replies).load(
              next: next,
              keyword: _activeKeyword,
              author: _activeAuthor,
              postTable: _table,
              search: _activeKeyword.isNotEmpty || _activeAuthor.isNotEmpty,
            ),
      );
      if (!_session.current) return IndicatorResult.fail;
      setState(() {
        if (!more) _rows.clear();
        for (final row in batch.rows) {
          _rows[row.id] = (entry: row, page: batch.source);
        }
        _next = batch.next == next ? null : batch.next;
        if (!more) _tables = batch.postTables;
        _loaded = true;
      });
      if (!more) _refresh.resetFooter();
      return more && _next == null
          ? IndicatorResult.noMore
          : IndicatorResult.success;
    } catch (failure) {
      if (_session.current)
        setState(() => _error = forumRequestError(S.of(context), failure));
      return IndicatorResult.fail;
    } finally {
      if (_session.current) setState(() => _busy = false);
    }
  }

  Future<void> _search() async {
    FocusScope.of(context).unfocus();
    _activeKeyword = _keyword.text.trim();
    _activeAuthor = _author.text.trim();
    await _load();
  }

  Future<void> _restore(ForumRecycleEntry entry, Uri source) async {
    final s = S.of(context);
    if (!await confirmForumChange(
          context,
          s.forumRecycleRestore,
          entry.title,
        ) ||
        !_session.current ||
        _busy)
      return;
    setState(() {
      _busy = true;
      _error = null;
    });
    var restored = false;
    try {
      await _session.request(
        (web, uid) => ForumRecycleBinClient(
          web,
          uid,
          widget.fid,
          _replies,
        ).restore(entry.id, source, _table, _session.requireCurrent),
      );
      restored = true;
    } catch (failure) {
      if (_session.current) {
        setState(() => _error = forumRequestError(s, failure, submitted: true));
      }
    } finally {
      if (_session.current) setState(() => _busy = false);
    }
    if (restored && _session.current) await _load();
  }

  @override
  Widget build(BuildContext context) {
    context.watch<DiscuzAndUserNotifier>();
    final s = S.of(context);
    final icons = PlatformIcons(context);
    return PlatformScaffold(
      appBar: PlatformAppBar(
        title: Text(s.forumRecycleBin),
        trailingActions: [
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
                          .resolve('forum.php')
                          .replace(
                            queryParameters: {
                              ...ForumRecycleBinClient.query(
                                widget.fid,
                                _replies,
                              ),
                              'mobile': 'no',
                            },
                          ),
                    );
                    if (_session.current) await _load();
                  },
          ),
          PlatformIconButton(
            liquidGlassSymbol: 'magnifyingglass',
            icon: Icon(
              icons.pick(Icons.search, CupertinoIcons.search),
              semanticLabel: s.searchSubmit,
            ),
            onPressed: _busy || !_session.current ? null : _search,
          ),
        ],
      ),
      iosContentPadding: true,
      iosContentBottomPadding: true,
      body: !_session.current
          ? Center(child: Text(s.forumAccountChanged))
          : PlatformLiquidGlassPageBackdrop(
              child: EasyRefresh(
                controller: _refresh,
                header: EasyRefreshUtils.i18nClassicHeader(context),
                footer: EasyRefreshUtils.i18nClassicFooter(context),
                onRefresh: () => _load(),
                onLoad: () => _load(more: true),
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.all(16),
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final value in [false, true])
                          PlatformChoiceChip(
                            label: Text(
                              value
                                  ? s.forumRecycleReplies
                                  : s.forumRecycleThreads,
                            ),
                            selected: value == _replies,
                            onSelected: (_) {
                              if (_busy || value == _replies) return;
                              setState(() {
                                _replies = value;
                                _rows.clear();
                                _tables = {};
                                _table = 0;
                                _loaded = false;
                              });
                              _load();
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_replies && _tables.length > 1)
                      PlatformListTile(
                        title: Text(s.forumRecycleArchive),
                        subtitle: Text(_tables['$_table'] ?? ''),
                        trailing: Icon(icons.forward),
                        onTap: _busy
                            ? null
                            : () async {
                                final chosen = await chooseForumOption(
                                  context,
                                  s.forumRecycleArchive,
                                  _tables,
                                  '$_table',
                                );
                                if (!_session.current || chosen == null) return;
                                setState(
                                  () => _table = int.tryParse(chosen) ?? 0,
                                );
                                await _load();
                              },
                      ),
                    PlatformTextField(
                      controller: _keyword,
                      hintText: s.forumRecycleKeyword,
                      enabled: !_busy,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _search(),
                    ),
                    const SizedBox(height: 8),
                    PlatformTextField(
                      controller: _author,
                      hintText: s.forumRecycleAuthor,
                      enabled: !_busy,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _search(),
                    ),
                    const SizedBox(height: 8),
                    if (_busy)
                      const Center(child: PlatformCircularProgressIndicator()),
                    if (_error case final error?)
                      ErrorCard(error, _load, largeSize: false),
                    if (_loaded && _rows.isEmpty && _error == null)
                      PlatformListTile(title: Text(s.forumEmpty)),
                    for (final row in _rows.values)
                      PlatformCard(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: PlatformListTile(
                          title: Text(row.entry.title),
                          subtitle: row.entry.detail.isEmpty
                              ? null
                              : Text(row.entry.detail),
                          onTap: row.entry.link == null
                              ? null
                              : () => _session.openWeb(row.entry.link!),
                          trailing: row.entry.canRestore
                              ? PlatformIconButton(
                                  liquidGlassSymbol: 'arrow.uturn.backward',
                                  icon: Icon(
                                    icons.pick(
                                      Icons.restore,
                                      CupertinoIcons.arrow_uturn_left,
                                    ),
                                    semanticLabel: s.forumRecycleRestore,
                                  ),
                                  onPressed: _busy
                                      ? null
                                      : () => _restore(row.entry, row.page),
                                )
                              : null,
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}
