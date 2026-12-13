import 'package:material_ui/material_ui.dart';

import '../JsonResult/CheckPostResult.dart';
import '../entity/DiscuzError.dart';
import '../generated/l10n.dart';
import '../utility/PlatformAdaptiveWidgets.dart';
import '../utility/forum_error.dart';
import '../utility/forum_voice.dart';
import '../utility/forum_composer_capabilities.dart';
import 'ErrorCard.dart';

/// Uses a recent board capability for editing. Sending rechecks the server.
/// Changing account/forum must provide a new key to discard the old grant.
class PostPermissionGate extends StatefulWidget {
  final Future<CheckPostResult> Function() load;
  final bool reply;
  final Widget child;
  final bool fullPage;
  final CheckPostResult? initialPermission;
  final ({String site, int uid, int fid})? voiceScope;
  const PostPermissionGate({
    super.key,
    required this.load,
    required this.reply,
    required this.child,
    this.fullPage = false,
    this.initialPermission,
    this.voiceScope,
  });
  static ForumVoiceOptions? voiceOptionsOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_VoiceOptions>()?.options;

  @override
  State<PostPermissionGate> createState() => _PostPermissionGateState();
}

class _PostPermissionGateState extends State<PostPermissionGate> {
  bool _loading = true;
  bool? _allowed;
  DiscuzError? _serverError;
  ForumVoiceOptions? _voice;
  @override
  void initState() {
    super.initState();
    _load(useCache: true);
  }

  Future<void> _load({bool useCache = false}) async {
    setState(() {
      _loading = true;
      _serverError = null;
    });
    try {
      final scope = widget.voiceScope;
      final initial = useCache ? widget.initialPermission : null;
      if (initial == null && useCache && scope != null) {
        final cached = await ForumComposerCapabilityCache.read(scope);
        if (!mounted) return;
        if (cached != null) {
          setState(() {
            _allowed = widget.reply
                ? cached.permission.allowReply
                : cached.permission.allowPost;
            _voice = canRecordForumVoice ? cached.voice : null;
          });
          return;
        }
      }
      final result = await (initial == null
          ? widget.load()
          : Future.value(initial));
      if (!mounted) return;
      final error = forumResponseError(S.of(context), result);
      if (scope != null) {
        await ForumComposerCapabilityCache.remember(scope, result);
      }
      final allow = result.variables.allowPerm;
      final options =
          error == null &&
              canRecordForumVoice &&
              scope != null &&
              result.variables.member_uid == scope.uid
          ? forumVoiceOptions(allow)
          : null;
      if (!mounted) return;
      setState(() {
        _serverError = error;
        _voice = options;
        _allowed =
            error == null &&
                (scope == null || result.variables.member_uid == scope.uid)
            ? (widget.reply ? allow.allowReply : allow.allowPost)
            : null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _allowed = null;
        _serverError = forumRequestError(S.of(context), error);
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loading && _allowed == true) {
      return _VoiceOptions(_voice, child: widget.child);
    }
    if (!_loading && widget.reply && _allowed == false) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Text(
          S.of(context).replyPermissionDenied,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
    }
    final s = S.of(context);
    final content = Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_loading)
            PlatformCircularProgressIndicator()
          else if (_serverError case final error?)
            ErrorCard(error, _load, largeSize: false)
          else ...[
            Text(
              _allowed == false
                  ? widget.reply
                        ? s.replyPermissionDenied
                        : s.postPermissionDenied
                  : s.postPermissionUnknown,
              textAlign: TextAlign.center,
            ),
            PlatformTextButton(onPressed: _load, child: Text(s.refresh)),
          ],
        ],
      ),
    );
    return widget.fullPage
        ? PlatformScaffold(
            appBar: PlatformAppBar(title: Text(s.pushThreadTitle)),
            body: Center(child: content),
          )
        : content;
  }
}

class _VoiceOptions extends InheritedWidget {
  const _VoiceOptions(this.options, {required super.child});

  final ForumVoiceOptions? options;

  @override
  bool updateShouldNotify(_VoiceOptions oldWidget) =>
      options != oldWidget.options;
}
