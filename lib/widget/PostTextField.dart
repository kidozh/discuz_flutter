import 'dart:convert';
import 'dart:io';

import 'package:provider/provider.dart';

import '../provider/DiscuzAndUserNotifier.dart';
import '../page/ForumListsPage.dart';
import '../utility/forum_voice.dart';
import '../utility/forum_account_permissions.dart';

import 'package:flutter_easyloading/flutter_easyloading.dart';

import 'forum_voice_message.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:discuz_flutter/entity/Discuz.dart';
import 'package:discuz_flutter/entity/Smiley.dart';
import 'package:discuz_flutter/generated/l10n.dart';
import 'package:discuz_flutter/database/AppDatabase.dart';
import 'package:discuz_flutter/utility/PlatformAdaptiveWidgets.dart';
import 'package:discuz_flutter/utility/post_editor_controller.dart';
import 'package:discuz_flutter/widget/post_image_preview.dart';
import 'package:extended_text_field/extended_text_field.dart';
import 'package:flutter/services.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
// ExtendedTextField 17 still builds its decorator with the SDK Material types.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as legacy;
import 'package:material_ui/material_ui.dart';

class PostTextField extends StatefulWidget {
  final Discuz _discuz;
  final TextEditingController _controller;
  final FocusNode focusNode;
  final bool? expanded;
  final bool embeddedInComposer;

  PostTextField(
    this._discuz,
    this._controller, {
    required this.focusNode,
    this.expanded,
    this.embeddedInComposer = false,
    super.key,
  });

  @override
  PostTextFieldState createState() {
    return PostTextFieldState();
  }
}

class PostTextFieldState extends State<PostTextField> {
  TextEditingController get _controller => widget._controller;
  Discuz get _discuz => widget._discuz;
  FocusNode get focusNode => widget.focusNode;
  bool? get expanded => widget.expanded;
  bool get embeddedInComposer => widget.embeddedInComposer;

  TextSelection? _previousSelection;
  bool _correctingSelection = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_keepSelectionOutsideTokens);
    _previousSelection = _controller.selection;
    _lastText = _controller.text;
  }

  @override
  void didUpdateWidget(PostTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget._controller != _controller) {
      oldWidget._controller.removeListener(_keepSelectionOutsideTokens);
      _controller.addListener(_keepSelectionOutsideTokens);
      _previousSelection = _controller.selection;
    }
  }

  void _keepSelectionOutsideTokens() {
    if (_correctingSelection) return;
    final value = _controller.value;
    final selection = postEditorSelection(
      value.text,
      value.selection,
      previous: _previousSelection,
    );
    final composing =
        PostEditorToken.inText(value.text).any(
          (token) =>
              value.composing.start < token.end &&
              value.composing.end > token.start,
        )
        ? TextRange.empty
        : value.composing;
    _previousSelection = selection;
    if (selection == value.selection && composing == value.composing) return;
    _correctingSelection = true;
    _controller.value = value.copyWith(
      selection: selection,
      composing: composing,
    );
    _correctingSelection = false;
  }

  @override
  void dispose() {
    _controller.removeListener(_keepSelectionOutsideTokens);
    super.dispose();
  }

  bool _pickingFriend = false;
  String _lastText = '';
  void _offerMention(String text) {
    final previous = _lastText;
    _lastText = text;
    final value = _controller.value;
    final cursor = value.selection.extentOffset;
    if (_pickingFriend ||
        !focusNode.hasFocus ||
        !value.selection.isCollapsed ||
        !value.composing.isCollapsed ||
        cursor <= 0 ||
        cursor > text.length ||
        text[cursor - 1] != '@' ||
        (cursor > 1 && RegExp(r'[\w.@+-]').hasMatch(text[cursor - 2])) ||
        text.length != previous.length + 1 ||
        previous != text.replaceRange(cursor - 1, cursor, ''))
      return;
    final account = context.read<DiscuzAndUserNotifier?>();
    final user = account?.userFor(_discuz);
    if (user == null || account == null) return;
    final session = account.sessionIdentity;
    _pickingFriend = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final permissions = await loadForumAccountPermissions(account, _discuz);
        if (!mounted ||
            _controller.text != text ||
            !identical(session, account.sessionIdentity))
          return;
        if (permissions?.mention == false) {
          EasyLoading.showInfo(S.of(context).forumMentionPermissionDenied);
          return;
        }
        final name = await Navigator.push<String>(
          context,
          platformPageRoute(
            context: context,
            builder: (_) => ForumListsPage(
              discuz: _discuz,
              user: user,
              directory: ForumDirectory.friends,
              pickFriend: true,
            ),
          ),
        );
        if (!mounted ||
            !identical(session, account.sessionIdentity) ||
            _controller.text != text)
          return;
        if (name != null) {
          final updated = text.replaceRange(cursor, cursor, '$name ');
          _controller.value = TextEditingValue(
            text: updated,
            selection: TextSelection.collapsed(
              offset: cursor + name.length + 1,
            ),
          );
          _lastText = updated;
        }
        focusNode.requestFocus();
      } finally {
        _pickingFriend = false;
      }
    });
  }

  String? _imagePathFor(PostEditorToken token) {
    final controller = _controller;
    if (controller is PostEditorController) {
      final path = controller.imagePathFor(token.text);
      if (path != null) return path;
    }
    final box = AppDatabase.imageAttachmentBox;
    if (token.isAttachment && !token.isPending && box != null && box.isOpen) {
      for (final attachment in box.values) {
        if (attachment.discuz == _discuz && attachment.aid == token.content) {
          return attachment.path;
        }
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final classicCupertino = visualStyle(context) == AppVisualStyle.cupertino;
    final glassSurface = usesAppleTranslucentSurface(context);
    final seamless = glassSurface || embeddedInComposer;
    final cupertinoTheme = CupertinoTheme.of(context);
    final cupertinoStyle = cupertinoTheme.textTheme.textStyle.copyWith(
      color: CupertinoColors.label.resolveFrom(context),
      fontSize: cupertinoTheme.textTheme.textStyle.fontSize ?? 17,
      textBaseline: TextBaseline.alphabetic,
    );
    final editor = ExtendedTextField(
      controller: _controller,
      onChanged: _offerMention,
      specialTextSpanBuilder: PostSpecialTextSpanBuilder(
        _discuz,
        manageEdits: true,
        imagePathFor: _imagePathFor,
        fileNameFor: _controller is PostEditorController
            ? (_controller as PostEditorController).fileNameFor
            : null,
        filePathFor: _controller is PostEditorController
            ? (_controller as PostEditorController).filePathFor
            : null,
        onRemoveImage: (token) => removePostEditorImage(_controller, token),
        editingValue: () => _controller.value,
        compactImages: expanded == null,
      ),
      inputFormatters: [
        TextInputFormatter.withFunction((oldValue, newValue) {
          _lastText = oldValue.text;
          return newValue;
        }),
        const PostEditorInputFormatter(),
      ],
      strutStyle: const StrutStyle(forceStrutHeight: false),
      selectionControls: classicCupertino
          ? cupertinoTextSelectionHandleControls
          : isCupertino(context)
          ? CupertinoTextSelectionControls()
          : MaterialTextSelectionControls(),
      style: classicCupertino ? cupertinoStyle : null,
      cursorColor: classicCupertino
          ? embeddedInComposer
                ? CupertinoColors.systemBlue.resolveFrom(context)
                : cupertinoTheme.primaryColor
          : null,
      cursorRadius: classicCupertino ? const Radius.circular(2) : null,
      cursorOpacityAnimates: classicCupertino ? true : null,
      keyboardAppearance: classicCupertino
          ? cupertinoTheme.brightness ?? Theme.of(context).brightness
          : null,
      extendedContextMenuBuilder: (context, editable) => classicCupertino
          ? CupertinoAdaptiveTextSelectionToolbar.buttonItems(
              anchors: editable.contextMenuAnchors,
              buttonItems: editable.contextMenuButtonItems,
            )
          : AdaptiveTextSelectionToolbar.buttonItems(
              anchors: editable.contextMenuAnchors,
              buttonItems: editable.contextMenuButtonItems,
            ),
      focusNode: focusNode,
      minLines: expanded == null ? 1 : null,
      maxLines: expanded == null ? 5 : null,
      expands: expanded == null ? false : true,
      decoration: classicCupertino
          ? null
          : legacy.InputDecoration(
              hintText: S.of(context).sendReplyHint,
              border: seamless ? legacy.InputBorder.none : null,
              enabledBorder: seamless ? legacy.InputBorder.none : null,
              focusedBorder: seamless ? legacy.InputBorder.none : null,
              contentPadding: seamless
                  ? const EdgeInsets.symmetric(horizontal: 14, vertical: 10)
                  : null,
            ),
    );

    final textField = MaterialUiCompatibilityBridge(
      child: legacy.Material(type: legacy.MaterialType.transparency, child: editor),
    );
    if (classicCupertino) {
      // Keep ExtendedTextField's smiley / attachment spans and editing model.
      // Only replace the Material decorator with a Cupertino field surface.
      return Theme(
        data: Theme.of(context).copyWith(platform: TargetPlatform.iOS),
        child: Material(
          type: MaterialType.transparency,
          child: Semantics(
            label: S.of(context).sendReplyHint,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: focusNode.requestFocus,
              child: Container(
                key: const ValueKey('cupertino-post-input'),
                constraints: BoxConstraints(
                  minHeight: embeddedInComposer ? 44 : 36,
                ),
                // The message composer owns the single bubble around both the
                // editable text and send button; never draw a second input box.
                decoration: embeddedInComposer
                    ? null
                    : BoxDecoration(
                        color: CupertinoColors.systemBackground.resolveFrom(
                          context,
                        ),
                        border: Border.all(
                          color: CupertinoColors.separator.resolveFrom(context),
                          width: 1 / MediaQuery.devicePixelRatioOf(context),
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                padding: embeddedInComposer
                    ? const EdgeInsetsDirectional.fromSTEB(12, 10, 0, 10)
                    : const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Stack(
                  fit: expanded == null ? StackFit.loose : StackFit.expand,
                  children: [
                    PositionedDirectional(
                      start: 0,
                      end: 0,
                      top: 0,
                      child: ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _controller,
                        builder: (context, value, _) => value.text.isNotEmpty
                            ? const SizedBox.shrink()
                            : ExcludeSemantics(
                                child: IgnorePointer(
                                  child: Text(
                                    S.of(context).sendReplyHint,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: cupertinoStyle.copyWith(
                                      color: CupertinoColors.placeholderText
                                          .resolveFrom(context),
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ),
                    textField,
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (!glassSurface || embeddedInComposer) return textField;
    final radius = BorderRadius.circular(expanded == null ? 18 : 22);
    return usesLiquidGlass(context)
        ? PlatformLiquidGlassSurface(borderRadius: radius, child: textField)
        : PlatformLiquidGlassCard(borderRadius: radius, child: textField);
  }
}

class SmileyText extends SpecialText {
  Discuz _discuz;
  static String smileyStartFlag = "[smiley]";
  static String smileyEndFlag = "[/smiley]";
  int start;

  SmileyText(this._discuz, TextStyle textStyle, {required this.start})
    : super(SmileyText.smileyStartFlag, SmileyText.smileyEndFlag, textStyle);

  get smiley => Smiley.fromJson(jsonDecode(getContent()));

  get smileyCode {
    Smiley smileyObj = smiley;
    return smileyObj.code
        .replaceAll(r"\:", ":")
        .replaceAll(r"\{", "{")
        .replaceAll(r"\}", "}");
  }

  @override
  InlineSpan finishText() {
    return ImageSpan(
      CachedNetworkImageProvider(
        _discuz.baseURL + "/static/image/smiley/" + smiley.relativePath,
      ),
      imageWidth: 20,
      imageHeight: 20,
      start: this.start,
      actualText: toString(),
    );
  }
}

class PostSpecialTextSpanBuilder extends SpecialTextSpanBuilder {
  final Discuz _discuz;
  final bool manageEdits;
  final String? Function(PostEditorToken token)? imagePathFor;
  final String? Function(String aid)? fileNameFor;
  final String? Function(String aid)? filePathFor;
  final void Function(PostEditorToken token)? onRemoveImage;
  final TextEditingValue Function()? editingValue;
  final bool compactImages;
  bool _builtComposingPrefix = false;

  PostSpecialTextSpanBuilder(
    this._discuz, {
    this.manageEdits = false,
    this.imagePathFor,
    this.fileNameFor,
    this.filePathFor,
    this.onRemoveImage,
    this.editingValue,
    this.compactImages = false,
  });

  @override
  SpecialText? createSpecialText(
    String flag, {
    TextStyle? textStyle,
    SpecialTextGestureTapCallback? onTap,
    required int index,
  }) => null;

  @override
  TextSpan build(
    String data, {
    TextStyle? textStyle,
    SpecialTextGestureTapCallback? onTap,
  }) {
    final spans = <InlineSpan>[];
    final value = editingValue?.call();
    int sourceOffset = 0;
    // ExtendedTextField builds the prefix and suffix separately while an IME
    // is composing. Keep image ordinals and remove actions in document offsets.
    if (value != null && value.text == data) {
      _builtComposingPrefix = false;
    } else if (value != null && value.isComposingRangeValid) {
      final before = value.composing.textBefore(value.text);
      final after = value.composing.textAfter(value.text);
      if (data == after && (data != before || _builtComposingPrefix)) {
        sourceOffset = value.composing.end;
        _builtComposingPrefix = false;
      } else if (data == before) {
        _builtComposingPrefix = true;
      }
    }
    int offset = 0;
    int imageNumber = sourceOffset == 0
        ? 0
        : PostEditorToken.inText(value!.text.substring(0, sourceOffset))
              .where((token) => !token.isSmiley && !token.isFile)
              .length;
    for (final localToken in PostEditorToken.inText(data)) {
      final token = PostEditorToken(
        localToken.start + sourceOffset,
        localToken.text,
      );
      if (localToken.start > offset) {
        spans.add(TextSpan(text: data.substring(offset, localToken.start)));
      }
      if (token.isSmiley) {
        try {
          final smiley = Smiley.fromJson(jsonDecode(token.content));
          final span = ImageSpan(
            CachedNetworkImageProvider(
              '${_discuz.baseURL}/static/image/smiley/${smiley.relativePath}',
            ),
            imageWidth: 20,
            imageHeight: 20,
            start: token.start,
            actualText: token.text,
          );
          spans.add(
            manageEdits
                ? ExtendedWidgetSpan(
                    child: span.child,
                    start: token.start,
                    actualText: token.text,
                    alignment: PlaceholderAlignment.middle,
                    deleteAll: false,
                  )
                : span,
          );
        } on FormatException {
          spans.add(TextSpan(text: token.text));
        } on TypeError {
          spans.add(TextSpan(text: token.text));
        }
      } else if (token.isFile) {
        spans.add(
          ExtendedWidgetSpan(
            start: token.start,
            actualText: token.text,
            alignment: PlaceholderAlignment.middle,
            deleteAll: !manageEdits,
            child: _PostFilePreview(
              filename: fileNameFor?.call(token.content),
              localPath: filePathFor?.call(token.content),
              onRemove: onRemoveImage == null
                  ? null
                  : () => onRemoveImage!(token),
            ),
          ),
        );
      } else {
        imageNumber++;
        spans.add(
          ExtendedWidgetSpan(
            start: token.start,
            actualText: token.text,
            alignment: PlaceholderAlignment.bottom,
            style: const TextStyle(height: 1),
            // The formatter handles backward/forward deletion and replacements.
            deleteAll: !manageEdits,
            child: PostImagePreview(
              compact: compactImages,
              localPath: imagePathFor?.call(token),
              url: token.isAttachment ? null : token.content.trim(),
              number: imageNumber,
              onRemove: onRemoveImage == null
                  ? null
                  : () => onRemoveImage!(token),
            ),
          ),
        );
      }
      offset = localToken.end;
    }
    if (offset < data.length) {
      spans.add(TextSpan(text: data.substring(offset)));
    }
    return TextSpan(children: spans, style: textStyle);
  }
}

class _PostFilePreview extends StatelessWidget {
  final String? filename;
  final String? localPath;
  final VoidCallback? onRemove;

  const _PostFilePreview({this.filename, this.localPath, this.onRemove});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final icons = PlatformIcons(context);
    final apple = isCupertino(context);
    final theme = Theme.of(context);
    final fill = apple
        ? CupertinoColors.tertiarySystemFill.resolveFrom(context)
        : theme.colorScheme.surfaceContainerHighest;
    final voice = forumVoiceDuration(filename ?? '');
    final path = localPath;
    final remove = onRemove == null
        ? const SizedBox(width: 10)
        : PlatformIconButton(
            liquidGlassSymbol: 'xmark.circle',
            padding: EdgeInsets.zero,
            liquidGlassButtonSize: 36,
            icon: Icon(
              icons.closeCircled,
              size: 17,
              semanticLabel: s.removeComposerAttachment,
            ),
            onPressed: onRemove,
          );
    if (voice != null && path != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 248),
          child: ForumVoiceMessage(
            key: ValueKey(path),
            localFile: File(path),
            durationHint: voice,
            load: null,
            onRemove: onRemove,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
      child: Container(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(10),
        ),
        padding: const EdgeInsetsDirectional.only(start: 10),
        constraints: const BoxConstraints(maxWidth: 248, minHeight: 44),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              voice == null
                  ? icons.document
                  : icons.pick(Icons.mic_rounded, CupertinoIcons.mic_fill),
              size: 18,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                voice == null
                    ? filename ?? s.composerAttachmentLabel
                    : '${s.voiceMessage} ${voiceTime(voice)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ),
            remove,
          ],
        ),
      ),
    );
  }
}
