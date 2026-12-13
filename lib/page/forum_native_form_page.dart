import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../client/discuz_web_client.dart';
import '../client/forum_native_form.dart';
import '../entity/Discuz.dart';
import '../entity/DiscuzError.dart';
import '../generated/l10n.dart';
import '../provider/DiscuzAndUserNotifier.dart';
import '../utility/PlatformAdaptiveWidgets.dart';
import '../utility/forum_error.dart';
import '../widget/ErrorCard.dart';
import '../widget/post_settings_sheet.dart';
import 'forum_account_actions.dart';

typedef ForumFormLoader = Future<ForumNativeForm> Function(
  DiscuzWebClient web,
  int uid,
);

typedef ForumFormSaver = Future<void> Function(
  DiscuzWebClient web,
  int uid,
  ForumNativeForm original,
  Map<String, String> values,
  VoidCallback requireCurrent,
);
typedef ForumFormPreview = Future<String> Function(
  DiscuzWebClient web,
  int uid,
  Map<String, String> values,
);

Future<bool> confirmForumChange(
  BuildContext context,
  String title,
  String? detail,
) async {
  final s = S.of(context);
  return await showPlatformDialog<bool>(
        context: context,
        builder: (dialog) => PlatformAlertDialog(
          title: Text(title),
          content: detail == null || detail.isEmpty ? null : Text(detail),
          actions: [
            PlatformDialogAction(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(s.cancel),
            ),
            PlatformDialogAction(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(s.forumConfirm),
            ),
          ],
        ),
      ) ??
      false;
}

Future<String?> chooseForumOption(
  BuildContext context,
  String title,
  Map<String, String> options,
  String current,
) => showPostSettingsSheet<String>(
  context,
  (sheet) => PostSettingsSheet(
    title: title,
    children: [
      for (final entry in options.entries)
        PlatformListTile(
          title: Text(entry.value),
          trailing: entry.key == current
              ? Icon(PlatformIcons(sheet).checkMark)
              : null,
          onTap: () => Navigator.pop(sheet, entry.key),
        ),
    ],
  ),
);

Future<bool?> openForumNativeForm(
  BuildContext context,
  Discuz forum, {
  required String title,
  required Uri webPage,
  required ForumFormLoader load,
  required ForumFormSaver save,
  String? Function(ForumNativeForm form, Map<String, String> values)? review,
  ForumFormPreview? prepareReview,
  Map<String, String> labels = const {},
  (String, Future<bool?> Function(BuildContext))? secondary,
}) => pushDetailPage<bool>(
  context,
  platformPageRoute(
    context: context,
    builder: (_) => _ForumNativeFormPage(
      forum,
      title: title,
      webPage: webPage,
      load: load,
      save: save,
      review: review,
      prepareReview: prepareReview,
      labels: labels,
      secondary: secondary,
    ),
  ),
);

class _ForumNativeFormPage extends StatefulWidget {
  const _ForumNativeFormPage(
    this.forum, {
    required this.title,
    required this.webPage,
    required this.load,
    required this.save,
    this.review,
    this.prepareReview,
    required this.labels,
    this.secondary,
  });

  final Discuz forum;
  final String title;
  final Uri webPage;
  final ForumFormLoader load;
  final ForumFormSaver save;
  final String? Function(ForumNativeForm, Map<String, String>)? review;
  final ForumFormPreview? prepareReview;
  final Map<String, String> labels;
  final (String, Future<bool?> Function(BuildContext))? secondary;

  @override
  State<_ForumNativeFormPage> createState() => _ForumNativeFormPageState();
}

class _ForumNativeFormPageState extends State<_ForumNativeFormPage> {
  late final ForumPageSession _session;
  ForumNativeForm? _form;
  DiscuzError? _error;
  bool _busy = true;
  final _inputs = <String, TextEditingController>{};

  @override
  void initState() {
    super.initState();
    _session = ForumPageSession(context, widget.forum);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    for (final controller in _inputs.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    if (!_session.current) return;
    setState(() {
      _busy = true;
      _error = null;
      _form = null;
    });
    try {
      final data = await _session.request(widget.load);
      if (!_session.current) return;
      for (final field in data.fields) {
        _inputs.putIfAbsent(field.name, TextEditingController.new).text =
            field.value;
      }
      setState(() => _form = data);
    } catch (error) {
      if (_session.current) {
        setState(() => _error = forumRequestError(S.of(context), error));
      }
    } finally {
      if (_session.current) setState(() => _busy = false);
    }
  }

  Map<String, String> _values(ForumNativeForm form) => {
    for (final field in form.fields) field.name: _inputs[field.name]!.text,
  };

  Future<void> _save() async {
    final form = _form;
    if (form == null || _busy || !_session.current) return;
    FocusScope.of(context).unfocus();
    final values = _values(form);
    final hasSecret = form.fields.any((f) => f.secret);
    final s = S.of(context);
    var submitted = false;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      form.body(values);
      if (widget.prepareReview != null || widget.review != null) {
        final detail = widget.prepareReview != null
            ? await _session.request(
                (web, uid) => widget.prepareReview!(web, uid, values),
              )
            : widget.review!(form, values);
        if (!mounted || !_session.current) return;
        if (!await confirmForumChange(context, widget.title, detail)) return;
      }
      if (!_session.current) return;
      submitted = true;
      await _session.request(
        (web, uid) =>
            widget.save(web, uid, form, values, _session.requireCurrent),
      );
      if (mounted && _session.current) Navigator.pop(context, true);
    } catch (failure) {
      if (_session.current) {
        final error = forumRequestError(s, failure, submitted: submitted);
        setState(
          () => _error = hasSecret
              ? DiscuzError(
                  error.key,
                  error.content,
                  errorType: error.errorType,
                )
              : error,
        );
      }
    } finally {
      if (_session.current) {
        if (submitted && hasSecret) {
          for (final field in form.fields.where((f) => f.secret)) {
            _inputs[field.name]?.clear();
          }
        }
        setState(() => _busy = false);
      }
    }
  }

  Widget _field(ForumNativeField field) {
    final input = _inputs[field.name]!;
    final label = widget.labels[field.name] ?? field.label;
    if (field.name == 'sendreasonpm' &&
        field.choices.containsKey('0') &&
        field.choices.containsKey('1')) {
      return PlatformListTile(
        title: Text(label),
        trailing: PlatformSwitch(
          value: input.text == '1',
          onChanged: _busy
              ? null
              : (value) => setState(() => input.text = value ? '1' : '0'),
        ),
      );
    }
    Future<void> choose() async {
      final value = await chooseForumOption(
        context,
        label,
        field.choices,
        input.text,
      );
      if (_session.current && value != null) {
        setState(() => input.text = value);
      }
    }

    if (field.choices.isNotEmpty && !field.allowsCustomValue) {
      return PlatformListTile(
        title: Text(label),
        subtitle: Text(field.choices[input.text] ?? ''),
        trailing: Icon(PlatformIcons(context).forward, size: 17),
        onTap: _busy ? null : choose,
      );
    }
    final style = Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          if (field.choices.isNotEmpty)
            Row(
              children: [
                Expanded(child: Text(label, style: style)),
                PlatformIconButton(
                  liquidGlassSymbol: 'list.bullet',
                  icon: Icon(
                    PlatformIcons(context)
                        .pick(Icons.list, CupertinoIcons.list_bullet),
                    semanticLabel: label,
                  ),
                  onPressed: _busy ? null : choose,
                ),
              ],
            )
          else
            Text(label, style: style),
          PlatformTextField(
            controller: input,
            enabled: !_busy,
            obscureText: field.secret,
            maxLines: field.multiline ? 4 : 1,
            maxLength: field.maxLength,
            keyboardType: field.numeric ? TextInputType.number : null,
            autocorrect: !field.secret,
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    context.watch<DiscuzAndUserNotifier>();
    final s = S.of(context);
    final icons = PlatformIcons(context);
    final form = _form;
    final canSave =
        _session.current &&
        !_busy &&
        form != null &&
        form.fields.every((f) => f.accepts(_inputs[f.name]!.text));
    return PlatformScaffold(
      appBar: PlatformAppBar(
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailingActions: [
          if (widget.secondary case final secondary?
              when !_busy && _session.current)
            PlatformPopupMenu(
              icon: Icon(icons.ellipsis, semanticLabel: s.menuIconTooltip),
              options: [
                PopupMenuOption(
                  label: secondary.$1,
                  onTap: (_) async {
                    if (_busy || !_session.current) return;
                    if (await secondary.$2(context) == true &&
                        _session.current) {
                      await _load();
                    }
                  },
                ),
                PopupMenuOption(
                  label: s.navigateToWebPage,
                  onTap: (_) => _openWeb(),
                ),
              ],
            )
          else
            PlatformIconButton(
              liquidGlassSymbol: 'safari',
              icon: Icon(
                icons.pick(Icons.open_in_browser, CupertinoIcons.compass),
                semanticLabel: s.navigateToWebPage,
              ),
              onPressed: _busy || !_session.current ? null : _openWeb,
            ),
          PlatformIconButton(
            liquidGlassSymbol: 'checkmark',
            icon: Icon(
              icons.checkMark,
              semanticLabel: widget.review == null
                  ? s.forumSaveChanges
                  : s.forumConfirm,
            ),
            onPressed: canSave ? _save : null,
          ),
        ],
      ),
      iosContentPadding: true,
      iosContentBottomPadding: true,
      body: !_session.current
          ? Center(child: Text(s.forumAccountChanged))
          : PlatformLiquidGlassPageBackdrop(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.all(16),
                children: [
                  if (_busy)
                    const Center(child: PlatformCircularProgressIndicator()),
                  if (_error case final error?)
                    ErrorCard(error, _load, largeSize: false),
                  if (form != null) ...[
                    if (form.detail.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
                        child: Text(form.detail),
                      ),
                    PlatformCard(
                      margin: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (final field in form.fields) _field(field),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  Future<void> _openWeb() async {
    if (_busy || !_session.current) return;
    await _session.openWeb(widget.webPage);
    if (_session.current) await _load();
  }
}
