import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../client/ForumInteractionClient.dart';
import '../client/group_private_messages.dart';
import '../entity/Discuz.dart';
import '../entity/DiscuzError.dart';
import '../entity/User.dart';
import '../generated/l10n.dart';
import '../provider/DiscuzAndUserNotifier.dart';
import '../utility/NetworkUtils.dart';
import '../utility/PlatformAdaptiveWidgets.dart';
import '../utility/forum_error.dart';
import '../widget/ErrorCard.dart';
import '../widget/UserAvatar.dart';
import 'UserProfilePage.dart';
import 'forum_account_actions.dart';

class GroupPrivateMessageMembersPage extends StatefulWidget {
  const GroupPrivateMessageMembersPage(
    this.forum,
    this.user,
    this.groupId, {
    super.key,
  });

  final Discuz forum;
  final User user;
  final int groupId;

  @override
  State<GroupPrivateMessageMembersPage> createState() =>
      _GroupPrivateMessageMembersState();
}

class _GroupPrivateMessageMembersState
    extends State<GroupPrivateMessageMembersPage> {
  late final Object _session;
  GroupPmRoster? _roster;
  DiscuzError? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _session = context.read<DiscuzAndUserNotifier>().sessionIdentity;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _request();
    });
  }

  bool get _current =>
      mounted &&
      identical(
        context.read<DiscuzAndUserNotifier>().sessionIdentity,
        _session,
      );

  Future<void> _request({int? removeId, String? addName}) async {
    if (_busy || !_current) return;
    final write = removeId != null || addName != null;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final dio = await NetworkUtils.getDioWithPersistCookieJar(widget.user);
      try {
        if (!_current) return;
        final client = GroupPrivateMessages(
          ForumInteractionClient(dio, widget.forum.baseURL),
          widget.groupId,
          widget.user.uid,
        );
        final result = write
            ? await client.changeMembers(
                removeId: removeId,
                addName: addName,
                isCurrent: () => _current,
              )
            : await client.roster();
        if (_current) setState(() => _roster = result);
      } finally {
        dio.close();
      }
    } catch (failure) {
      if (_current)
        setState(
          () => _error = forumRequestError(
            S.of(context),
            failure,
            submitted: write,
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    var name = '';
    final result = await showPlatformDialog<String>(
      context: context,
      builder: (dialog) => PlatformAlertDialog(
        title: Text(S.of(dialog).groupChatAddMember),
        content: PlatformTextField(
          onChanged: (value) => name = value,
          hintText: S.of(dialog).account,
        ),
        actions: [
          PlatformDialogAction(
            onPressed: () => Navigator.pop(dialog),
            child: Text(S.of(dialog).cancel),
          ),
          PlatformDialogAction(
            onPressed: () => Navigator.pop(dialog, name.trim()),
            child: Text(S.of(dialog).forumConfirm),
          ),
        ],
      ),
    );
    if (_current && result != null && result.isNotEmpty)
      await _request(addName: result);
  }

  Future<void> _remove(int id, String name) async {
    final s = S.of(context);
    final confirmed = await showPlatformDialog<bool>(
      context: context,
      builder: (dialog) => PlatformAlertDialog(
        title: Text(s.groupChatRemoveMember),
        content: Text(name),
        actions: [
          PlatformDialogAction(
            onPressed: () => Navigator.pop(dialog),
            child: Text(s.cancel),
          ),
          PlatformDialogAction(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(s.forumConfirm),
          ),
        ],
      ),
    );
    if (_current && confirmed == true) await _request(removeId: id);
  }

  @override
  Widget build(BuildContext context) {
    final account = context.watch<DiscuzAndUserNotifier>();
    final s = S.of(context);
    final roster = _roster;
    final icons = PlatformIcons(context);
    return PlatformScaffold(
      appBar: PlatformAppBar(
        title: Text(s.groupChatMembers),
        trailingActions: [
          PlatformIconButton(
            liquidGlassSymbol: 'safari',
            icon: Icon(
              icons.pick(Icons.open_in_browser, CupertinoIcons.compass),
              semanticLabel: s.navigateToWebPage,
            ),
            onPressed: !_current || _busy
                ? null
                : () =>
                      openForumAccountPage(context, widget.forum, widget.user, {
                        'mod': 'space',
                        'do': 'pm',
                        'subop': 'view',
                        'plid': '${widget.groupId}',
                        'type': '1',
                        'chatpmmember': '1',
                      }),
          ),
          if (roster?.canAdd == true)
            PlatformIconButton(
              liquidGlassSymbol: 'person.badge.plus',
              icon: Icon(
                icons.pick(
                  Icons.person_add_outlined,
                  CupertinoIcons.person_add,
                ),
                semanticLabel: s.groupChatAddMember,
              ),
              onPressed: _current && !_busy ? _add : null,
            ),
        ],
      ),
      iosContentPadding: true,
      body: !identical(account.sessionIdentity, _session)
          ? Center(child: Text(s.forumAccountChanged))
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                if (_busy)
                  const Center(child: PlatformCircularProgressIndicator()),
                if (_error case final failure?)
                  ErrorCard(failure, _request, largeSize: false),
                if (roster != null)
                  for (final entry in roster.members.entries)
                    PlatformListTile(
                      leading: UserAvatar(
                        widget.forum,
                        entry.key,
                        entry.value,
                        size: 34,
                      ),
                      title: Text(entry.value),
                      onTap: () => pushDetailPage(
                        context,
                        platformPageRoute(
                          context: context,
                          builder: (_) => UserProfilePage(
                            widget.forum,
                            widget.user,
                            entry.key,
                          ),
                        ),
                      ),
                      trailing: roster.removable.contains(entry.key)
                          ? PlatformIconButton(
                              icon: Icon(
                                PlatformIcons(context).closeCircled,
                                semanticLabel: s.groupChatRemoveMember,
                              ),
                              onPressed: _busy
                                  ? null
                                  : () => _remove(entry.key, entry.value),
                            )
                          : null,
                    ),
              ],
            ),
    );
  }
}
