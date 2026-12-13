import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../client/forum_settings_forms.dart';
import '../client/group_private_messages.dart';
import '../entity/Discuz.dart';
import '../entity/DiscuzError.dart';
import '../generated/l10n.dart';
import '../provider/DiscuzAndUserNotifier.dart';
import '../utility/PlatformAdaptiveWidgets.dart';
import '../utility/forum_account_permissions.dart';
import '../utility/forum_error.dart';
import '../widget/ErrorCard.dart';
import 'forum_account_actions.dart';

Future<bool?> openGroupMessageComposer(BuildContext context, Discuz forum) =>
    pushDetailPage<bool>(
      context,
      platformPageRoute(
        context: context,
        builder: (_) => _GroupComposePage(forum),
      ),
    );

class _GroupComposePage extends StatefulWidget {
  const _GroupComposePage(this.forum);
  final Discuz forum;

  @override
  State<_GroupComposePage> createState() => _GroupComposePageState();
}

class _GroupComposePageState extends State<_GroupComposePage> {
  late final ForumPageSession _session;
  final _subject = TextEditingController();
  final _message = TextEditingController();
  final _search = TextEditingController();
  Map<int, String> _friends = {};
  final _selected = <String, String>{};
  DiscuzError? _error;
  bool _busy = false, _loaded = false, _allowed = true;

  @override
  void initState() {
    super.initState();
    _session = ForumPageSession(context, widget.forum);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _subject.dispose();
    _message.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_busy || !_session.current) return;
    final selection = context.read<DiscuzAndUserNotifier>();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final permissions = await loadForumAccountPermissions(
        selection,
        widget.forum,
      );
      if (!_session.current) return;
      if (permissions?.sendPrivateMessage == false) {
        setState(() => _allowed = false);
        return;
      }
      final result = await _session.request(forumFriendChoices);
      if (!_session.current) return;
      setState(() {
        _friends = result;
        _loaded = true;
      });
    } catch (failure) {
      if (_session.current)
        setState(() => _error = forumRequestError(S.of(context), failure));
    } finally {
      if (_session.current) setState(() => _busy = false);
    }
  }

  bool get _canSend =>
      _loaded &&
      _selected.length >= 2 &&
      _subject.text.trim().isNotEmpty &&
      _message.text.trim().isNotEmpty;

  void _selectRecipient(String name) {
    setState(() {
      _selected[name.toLowerCase()] = name;
      _search.clear();
    });
  }

  Future<void> _send() async {
    if (_busy || !_canSend || !_session.current) return;
    FocusScope.of(context).unfocus();
    final names = _selected.values.toList();
    final subject = _subject.text.trim(), message = _message.text.trim();
    final s = S.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _session.request(
        (web, uid) => startGroupPrivateMessage(
          web,
          uid,
          recipients: names,
          subject: subject,
          message: message,
          requireCurrent: _session.requireCurrent,
        ),
      );
      if (!_session.current || !mounted) return;
      if (result.code == 'message_send_result') {
        // The server can create a group with a subset of the recipients.
        // Always refresh the inbox instead of offering to send the draft again.
        await showPlatformAlert(
          context: context,
          title: s.forumNewGroupMessage,
          message: forumRequestError(s, result.serverError!).content,
          actions: [PlatformAlertAction(label: s.ok, isDefaultAction: true)],
        );
      } else {
        result.requireSuccess({'do_success'});
      }
      if (_session.current && mounted) Navigator.pop(context, true);
    } catch (failure) {
      if (_session.current) {
        setState(() => _error = forumRequestError(s, failure, submitted: true));
      }
    } finally {
      if (_session.current) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    context.watch<DiscuzAndUserNotifier>();
    final s = S.of(context);
    final username = _search.text.trim();
    final q = username.toLowerCase();
    final canAddUsername =
        username.isNotEmpty &&
        q != _session.user?.username.toLowerCase() &&
        !_selected.containsKey(q) &&
        !_friends.values.any((name) => name.toLowerCase() == q);
    return PlatformScaffold(
      appBar: PlatformAppBar(
        title: Text(s.forumNewGroupMessage),
        trailingActions: [
          PlatformIconButton(
            liquidGlassSymbol: 'paperplane',
            icon: Icon(
              PlatformIcons(context)
                  .pick(Icons.send_outlined, CupertinoIcons.paperplane),
              semanticLabel: s.send,
            ),
            onPressed: _session.current && !_busy && _canSend ? _send : null,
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
                  if (!_allowed)
                    Center(child: Text(s.forumPrivateMessagePermissionDenied)),
                  if (_loaded) ...[
                    PlatformTextField(
                      controller: _subject,
                      hintText: s.forumGroupSubject,
                      enabled: !_busy,
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 10),
                    PlatformTextField(
                      controller: _message,
                      hintText: s.forumGroupFirstMessage,
                      maxLines: 4,
                      enabled: !_busy,
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 14),
                    Text(s.forumGroupRecipients(_selected.length)),
                    const SizedBox(height: 8),
                    PlatformTextField(
                      controller: _search,
                      hintText: s.forumGroupRecipientHint,
                      enabled: !_busy,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) {
                        if (!_busy && canAddUsername)
                          _selectRecipient(username);
                      },
                    ),
                    if (canAddUsername)
                      PlatformListTile(
                        title: Text(s.forumGroupAddRecipient(username)),
                        leading: Icon(PlatformIcons(context).add),
                        onTap: _busy ? null : () => _selectRecipient(username),
                      ),
                    const SizedBox(height: 6),
                    if (_selected.isNotEmpty)
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final recipient in _selected.entries)
                            PlatformChoiceChip(
                              label: Text(recipient.value),
                              selected: true,
                              onSelected: (_) {
                                if (!_busy)
                                  setState(
                                    () => _selected.remove(recipient.key),
                                  );
                              },
                            ),
                        ],
                      ),
                    for (final name in _friends.values.where(
                      (name) => name.toLowerCase().contains(q),
                    ))
                      PlatformListTile(
                        title: Text(name),
                        trailing: Icon(
                          _selected.containsKey(name.toLowerCase())
                              ? PlatformIcons(context).checkMarkCircled
                              : PlatformIcons(context).pick(
                                  Icons.circle_outlined,
                                  CupertinoIcons.circle,
                                ),
                        ),
                        onTap: _busy
                            ? null
                            : () {
                                final key = name.toLowerCase();
                                if (_selected.containsKey(key)) {
                                  setState(() => _selected.remove(key));
                                } else {
                                  _selectRecipient(name);
                                }
                              },
                      ),
                  ],
                ],
              ),
            ),
    );
  }
}
