import 'package:easy_refresh/easy_refresh.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../client/forum_tasks.dart';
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

Future<void> openForumTask(
  BuildContext context,
  Discuz forum,
  int id,
  String title,
) async {
  await pushDetailPage<void>(
    context,
    platformPageRoute(
      context: context,
      builder: (_) => _ForumTaskPage(forum, id, title),
    ),
  );
}

class _ForumTaskPage extends StatefulWidget {
  const _ForumTaskPage(this.forum, this.id, this.title);
  final Discuz forum;
  final int id;
  final String title;

  @override
  State<_ForumTaskPage> createState() => _ForumTaskPageState();
}

class _ForumTaskPageState extends State<_ForumTaskPage> {
  late final ForumPageSession _session;
  ForumTaskDetail? _data;
  DiscuzError? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _session = ForumPageSession(context, widget.forum);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<IndicatorResult> _load() => _request(null);

  Future<IndicatorResult> _request(ForumTaskAction? action) async {
    if (_busy || !_session.current) return IndicatorResult.fail;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _session.request((web, uid) {
        final client = ForumTasksClient(web, uid);
        return action == null
            ? client.load(widget.id)
            : client.submit(widget.id, action, _session.requireCurrent);
      });
      if (!_session.current) return IndicatorResult.fail;
      setState(() => _data = result);
      return IndicatorResult.success;
    } catch (failure) {
      if (_session.current) {
        setState(
          () => _error = forumRequestError(
            S.of(context),
            failure,
            submitted: action != null,
          ),
        );
      }
      return IndicatorResult.fail;
    } finally {
      if (_session.current) setState(() => _busy = false);
    }
  }

  Future<void> _act(ForumTaskAction action, String title) async {
    if (await confirmForumChange(context, title, _data?.title) &&
        _session.current) {
      await _request(action);
    }
  }

  @override
  Widget build(BuildContext context) {
    context.watch<DiscuzAndUserNotifier>();
    final s = S.of(context);
    final data = _data;
    final theme = Theme.of(context);
    final icons = PlatformIcons(context);
    final action = data?.draw != null
        ? ForumTaskAction.draw
        : data?.apply != null
        ? ForumTaskAction.apply
        : null;
    final actionLabel = action == ForumTaskAction.draw
        ? s.forumTaskClaim
        : s.forumTaskApply;
    return PlatformScaffold(
      appBar: PlatformAppBar(
        title: Text(widget.title),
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
                          .resolve('home.php')
                          .replace(
                            queryParameters: {
                              ...ForumTasksClient.query(widget.id),
                              'mobile': 'no',
                            },
                          ),
                    );
                    if (_session.current) await _load();
                  },
          ),
          if (action != null)
            PlatformIconButton(
              liquidGlassSymbol: action == ForumTaskAction.draw
                  ? 'gift'
                  : 'plus.circle',
              icon: Icon(
                action == ForumTaskAction.draw
                    ? icons.pick(Icons.card_giftcard, CupertinoIcons.gift)
                    : icons.addCircled,
                semanticLabel: actionLabel,
              ),
              onPressed: _busy || !_session.current
                  ? null
                  : () => _act(action, actionLabel),
            ),
        ],
      ),
      iosContentPadding: true,
      iosContentBottomPadding: true,
      body: !_session.current
          ? Center(child: Text(s.forumAccountChanged))
          : PlatformLiquidGlassPageBackdrop(
              child: EasyRefresh(
                header: EasyRefreshUtils.i18nClassicHeader(context),
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_busy && data == null)
                      const Center(child: PlatformCircularProgressIndicator()),
                    if (_error case final error?)
                      ErrorCard(error, _load, largeSize: false),
                    if (data != null) ...[
                      PlatformCard(
                        padding: const EdgeInsets.all(16),
                        margin: EdgeInsets.zero,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 8,
                          children: [
                            Text(data.title, style: theme.textTheme.titleLarge),
                            if (data.description.isNotEmpty)
                              Text(data.description),
                            if (data.status.isNotEmpty) Text(data.status),
                            if (data.progress case final progress?) ...[
                              Text(
                                s.forumTaskProgress(
                                  progress.toStringAsFixed(
                                    progress == progress.roundToDouble()
                                        ? 0
                                        : 1,
                                  ),
                                ),
                              ),
                              LinearProgressIndicator(value: progress / 100),
                            ],
                          ],
                        ),
                      ),
                      if (data.rules.isNotEmpty)
                        PlatformCard(
                          margin: const EdgeInsets.symmetric(vertical: 12),
                          child: Column(
                            children: [
                              for (final rule in data.rules)
                                PlatformListTile(
                                  title: Text(
                                    rule.label.isEmpty
                                        ? rule.value
                                        : rule.label,
                                  ),
                                  subtitle: rule.label.isEmpty
                                      ? null
                                      : Text(rule.value),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}
