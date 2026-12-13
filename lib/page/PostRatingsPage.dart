import '../widget/PostRatingsCard.dart';

import 'package:easy_refresh/easy_refresh.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html;

import '../client/ForumInteractionClient.dart';
import '../client/PostReviewClient.dart';
import '../entity/Discuz.dart';
import '../entity/User.dart';
import '../generated/l10n.dart';
import '../provider/DiscuzAndUserNotifier.dart';
import '../utility/EasyRefreshUtils.dart';
import '../utility/NetworkUtils.dart';
import '../utility/PlatformAdaptiveWidgets.dart';
import '../utility/forum_error.dart';
import '../widget/ErrorCard.dart';
import 'InternalWebviewBrowserPage.dart';
import 'forum_native_form_page.dart';

class PostRatingRecord {
  final String credit, author, date, reason;
  PostRatingRecord(this.credit, this.author, this.date, this.reason);
}

class PostRatings {
  final List<PostRatingRecord> records;
  final String total;
  PostRatings(this.records, this.total);
  static PostRatings parse(String source) {
    final cdata = RegExp(r'<!\[CDATA\[([\s\S]*?)\]\]>').firstMatch(source);
    final doc = html.parse(cdata?.group(1) ?? source);
    final table = doc.querySelector('.floatwrap table.list');
    if (table == null) throw const FormatException('Unsupported rating list');
    final records = <PostRatingRecord>[];
    for (final row in table.querySelectorAll('tr')) {
      if (row.parent?.localName == 'thead') continue;
      final cells = row.children.where((e) => e.localName == 'td').toList();
      if (cells.length != 4) continue;
      records.add(
        PostRatingRecord(
          cells[0].text.trim(),
          cells[1].text.trim(),
          cells[2].text.trim(),
          cells[3].text.trim(),
        ),
      );
    }
    return PostRatings(records, doc.querySelector('.o.pns')?.text.trim() ?? '');
  }
}

class PostRatingsPage extends StatefulWidget {
  final Discuz discuz;
  final User? user;
  final int tid, pid;
  final VoidCallback? onChanged;
  const PostRatingsPage({
    super.key,
    required this.discuz,
    required this.user,
    required this.tid,
    required this.pid,
    this.onChanged,
  });
  @override
  State<PostRatingsPage> createState() => _PostRatingsPageState();
}

class _PostRatingsPageState extends State<PostRatingsPage> {
  late final DiscuzAndUserNotifier _account;
  late final Object _session;
  PostRatings? result;
  RatingRemovalForm? _removal;
  Object? _removalError;
  final _selected = <String>{};
  final _reason = TextEditingController();
  bool loading = false, failed = false;
  bool _selecting = false, _saving = false, _notify = false;
  Uri get url =>
      Uri.parse('${widget.discuz.baseURL.replaceAll(RegExp(r'/+$'), '')}/')
          .resolve('forum.php')
          .replace(
            queryParameters: {
              'mod': 'misc',
              'action': 'viewratings',
              'tid': '${widget.tid}',
              'pid': '${widget.pid}',
            },
          );
  bool get sameAccount =>
      mounted &&
      identical(_session, _account.sessionIdentity) &&
      _account.discuz?.baseURL == widget.discuz.baseURL &&
      _account.userFor(widget.discuz)?.uid == widget.user?.uid;

  void _requireCurrent() {
    if (!sameAccount) throw const ForumApiException('account_changed', '');
  }

  @override
  void initState() {
    super.initState();
    _account = context.read<DiscuzAndUserNotifier>();
    _session = _account.sessionIdentity;
    load();
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<PostRatings> _history(Dio dio) async {
    final response = await dio.getUri<String>(
      url.replace(
        queryParameters: {
          ...url.queryParameters,
          'inajax': '1',
          'infloat': 'yes',
          'mobile': 'no',
        },
      ),
      options: Options(responseType: ResponseType.plain),
    );
    return PostRatings.parse(response.data ?? '');
  }

  Future<IndicatorResult> load() async {
    if (loading || _saving || !sameAccount) return IndicatorResult.fail;
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final dio = await NetworkUtils.getDioWithPersistCookieJar(widget.user);
      try {
        _requireCurrent();
        PostRatings? history;
        try {
          history = await _history(dio);
        } on FormatException {
          // X3.5 returns a message instead of a table after the last rating
          // is removed. The moderator's form still describes an empty list.
        }
        _requireCurrent();
        RatingRemovalForm? removal;
        if (widget.user case final user?) {
          try {
            removal = await PostReviewClient(
              ForumInteractionClient(dio, widget.discuz.baseURL),
            ).removalForm(widget.tid, widget.pid, user.uid, _requireCurrent);
          } catch (_) {
            // Ordinary readers can view ratings even without a removal form.
          }
        }
        _requireCurrent();
        _removal = removal;
        if (history == null && removal == null) {
          throw const FormatException('Unsupported rating list');
        }
        result = history ?? _fromRemoval(removal!);
        return IndicatorResult.success;
      } finally {
        dio.close();
      }
    } catch (_) {
      if (sameAccount) {
        _removal = null;
        failed = true;
      }
      return IndicatorResult.fail;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  PostRatings _fromRemoval(RatingRemovalForm form) => PostRatings([
    for (final row in form.records)
      PostRatingRecord(row.credit, row.author, row.date, row.reason),
  ], '');

  void _beginRemoval() {
    final form = _removal;
    if (form == null || !sameAccount || loading) return;
    setState(() {
      _selected.clear();
      _reason.clear();
      _notify = form.notifyByDefault;
      _removalError = null;
      _selecting = true;
    });
  }

  Future<void> _saveRemoval() async {
    final user = widget.user;
    final form = _removal;
    if (!sameAccount ||
        _saving ||
        user == null ||
        form == null ||
        _selected.isEmpty) {
      return;
    }
    FocusScope.of(context).unfocus();
    final selected = _selected.toSet();
    final s = S.of(context);
    setState(() {
      _saving = true;
      _removalError = null;
    });
    try {
      final confirmed = await confirmForumChange(
        context,
        s.postRemoveRatings,
        [
          s.postRemoveRatingsDetail,
          for (final rating in form.records.where(
            (row) => selected.contains(row.id),
          ))
            '${rating.author} · ${rating.credit}',
        ].join('\n'),
      );
      if (!confirmed || !sameAccount) return;
      final dio = await NetworkUtils.getDioWithPersistCookieJar(user);
      try {
        _requireCurrent();
        final after =
            await PostReviewClient(
              ForumInteractionClient(dio, widget.discuz.baseURL),
            ).removeRatings(
              tid: widget.tid,
              pid: widget.pid,
              uid: user.uid,
              original: form,
              selected: selected,
              reason: _reason.text,
              notify: _notify,
              requireCurrent: _requireCurrent,
            );
        if (!sameAccount) return;
        setState(() {
          _selecting = false;
          _removal = after;
          result = _fromRemoval(after);
          failed = false;
        });
        widget.onChanged?.call();
        if (after.records.isNotEmpty) {
          try {
            final history = await _history(dio);
            if (sameAccount) setState(() => result = history);
          } catch (_) {
            // The verified removal form already contains the remaining rows.
          }
        }
      } finally {
        dio.close();
      }
    } catch (error) {
      if (sameAccount) setState(() => _removalError = error);
    } finally {
      if (sameAccount) setState(() => _saving = false);
    }
  }

  Widget _removalList(S s, RatingRemovalForm form) => ListView(
    padding: const EdgeInsets.all(16),
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    children: [
      if (_removalError case final error?)
        ErrorCard(
          forumRequestError(s, error, submitted: true),
          null,
          largeSize: false,
        ),
      PlatformCard(
        child: Column(
          children: [
            for (final row in form.records)
              PlatformListTile(
                title: Text('${row.author} · ${row.credit}'),
                subtitle: Text(
                  [row.date, if (row.reason.isNotEmpty) row.reason].join(' · '),
                ),
                selected: _selected.contains(row.id),
                trailing: Icon(
                  _selected.contains(row.id)
                      ? PlatformIcons(context).checkMarkCircled
                      : PlatformIcons(context).pick(
                          Icons.radio_button_unchecked,
                          CupertinoIcons.circle,
                        ),
                ),
                onTap: _saving
                    ? null
                    : () => setState(() {
                        if (!_selected.add(row.id)) _selected.remove(row.id);
                      }),
              ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      PlatformTextField(
        controller: _reason,
        hintText: s.moderationReason,
        enabled: !_saving,
      ),
      if (form.canNotify || form.notifyRequired)
        PlatformListTile(
          title: Text(s.postRemoveRatingsNotify),
          trailing: PlatformSwitch(
            value: _notify,
            onChanged: _saving || form.notifyRequired
                ? null
                : (value) => setState(() => _notify = value),
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    context.watch<DiscuzAndUserNotifier>();
    final s = S.of(context);
    final icons = PlatformIcons(context);
    return PlatformScaffold(
      iosContentPadding: true,
      appBar: PlatformAppBar(
        title: Text(_selecting ? s.postRemoveRatings : s.postViewRatings),
        trailingActions: [
          if (_selecting) ...[
            PlatformIconButton(
              liquidGlassSymbol: 'xmark',
              icon: Icon(
                icons.pick(Icons.close, CupertinoIcons.xmark),
                semanticLabel: s.cancel,
              ),
              onPressed: _saving
                  ? null
                  : () => setState(() => _selecting = false),
            ),
            PlatformIconButton(
              liquidGlassSymbol: 'checkmark',
              icon: Icon(icons.checkMark, semanticLabel: s.forumConfirm),
              onPressed: _saving || _selected.isEmpty ? null : _saveRemoval,
            ),
          ] else ...[
            if (_removal?.records.isNotEmpty == true)
              PlatformIconButton(
                liquidGlassSymbol: 'minus.circle',
                icon: Icon(
                  icons.pick(
                    Icons.remove_circle_outline,
                    CupertinoIcons.minus_circle,
                  ),
                  semanticLabel: s.postRemoveRatings,
                ),
                onPressed: !sameAccount || loading || _saving
                    ? null
                    : _beginRemoval,
              ),
            PlatformIconButton(
              liquidGlassSymbol: 'safari',
              icon: Icon(
                icons.pick(Icons.open_in_browser, CupertinoIcons.compass),
                semanticLabel: s.navigateToWebPage,
              ),
              onPressed: !sameAccount
                  ? null
                  : () => Navigator.push(
                      context,
                      platformPageRoute(
                        context: context,
                        builder: (_) => InternalWebviewBrowserPage(
                          widget.discuz,
                          widget.user,
                          url.toString(),
                        ),
                      ),
                    ),
            ),
          ],
        ],
      ),
      body: !sameAccount
          ? Center(child: Text(s.forumAccountChanged))
          : _selecting && _removal != null
          ? _removalList(s, _removal!)
          : EasyRefresh(
              header: EasyRefreshUtils.i18nClassicHeader(context),
              onRefresh: load,
              child: CustomScrollView(
                slivers: [
                  if (result?.records.isNotEmpty == true)
                    PostRatingsCard(
                      total: result!.total,
                      rows: result!.records
                          .map(
                            (record) => [
                              record.credit,
                              record.author,
                              record.date,
                              if (record.reason.isNotEmpty) record.reason,
                            ].join(' · '),
                          )
                          .toList(),
                      asSliver: true,
                    ),
                  if (failed || result?.records.isNotEmpty != true)
                    SliverToBoxAdapter(
                      child: loading && result == null
                          ? const Center(
                              child: PlatformCircularProgressIndicator(),
                            )
                          : Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                failed
                                    ? s.postRatingsUnavailable
                                    : s.forumEmpty,
                              ),
                            ),
                    ),
                ],
              ),
            ),
    );
  }
}
