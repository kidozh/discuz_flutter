import 'NeteaseMusicWidget.dart';
import '../utility/netease_music_embed.dart';
import 'ForumInteractionWidgets.dart';
import '../client/ForumInteractionClient.dart';

import 'package:discuz_flutter/utility/steam_store_link.dart';

import 'dart:developer';

import 'package:chinese_font_library/chinese_font_library.dart';
import 'package:discuz_flutter/entity/Discuz.dart';
import 'package:discuz_flutter/generated/l10n.dart';
import 'package:discuz_flutter/page/FullImagePage.dart';
import 'package:discuz_flutter/provider/ThemeNotifierProvider.dart';
import 'package:discuz_flutter/provider/TypeSettingNotifierProvider.dart';
import 'package:discuz_flutter/utility/PostTextUtils.dart';
import 'package:discuz_flutter/utility/ReadingPerformanceProbe.dart';
import 'package:discuz_flutter/utility/VibrationUtils.dart';
import 'package:discuz_flutter/widget/BilibiliWidget.dart';
import 'package:discuz_flutter/widget/DiscuzAdaptiveTable.dart';
import 'package:discuz_flutter/widget/DiscuzCodeBlock.dart';
import 'package:discuz_flutter/widget/DiscuzQuoteBlock.dart';
import 'package:discuz_flutter/widget/SteamGameWidget.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:discuz_flutter/utility/PlatformAdaptiveWidgets.dart';
import 'package:flutter_widget_from_html/flutter_widget_from_html.dart';
import 'package:html/parser.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:slide_countdown/slide_countdown.dart';

import '../utility/URLUtils.dart';
import '../utility/forum_image_session.dart';
import '../utility/forum_attachment_history.dart';
import '../utility/forum_image_url.dart';
import '../utility/forum_voice.dart';
import 'forum_attachment_download.dart';
import 'forum_image.dart';
import 'forum_voice_message.dart';
import '../utility/material_surface_theme.dart';

typedef void JumpToPidCallback(int pid);

// ignore: must_be_immutable
class DiscuzHtmlWidget extends StatelessWidget {
  String html;
  Discuz discuz;
  JumpToPidCallback? callback;
  int? tid;
  final int? pid;
  final ThreadSelectionCallback? onSelectTid;
  final Color? textColor;
  final EdgeInsetsGeometry padding;
  final bool styleAppSignature;
  final bool inQuote;

  /// Use only as a direct sliver in the page's existing CustomScrollView.
  final bool asSliver;

  /// Called when parsed body content is ready for scroll-position restoration.
  final VoidCallback? onBodyReady;
  final VoidCallback? onContentChanged;

  DiscuzHtmlWidget(
    this.discuz,
    this.html, {
    this.callback,
    this.tid,
    this.pid,
    this.onSelectTid,
    this.textColor,
    this.padding = const EdgeInsets.all(4),
    this.styleAppSignature = false,
    this.inQuote = false,
    this.asSliver = false,
    this.onBodyReady,
    this.onContentChanged,
  });

  @override
  Widget build(BuildContext context) {
    final baseUrl = forumBaseUri(discuz);
    final imageSession = ForumImageSession.of(context, discuz, threadId: tid);
    bool openLink(String url) {
      final target = resolveForumImageUri(baseUrl, url);
      if (!kIsWeb &&
          baseUrl != null &&
          target != null &&
          target.path == baseUrl.resolve('forum.php').path &&
          target.origin == baseUrl.origin &&
          isForumAttachmentUrl(target)) {
        downloadAndOpenForumAttachment(
          context,
          target,
          forum: discuz,
          session: imageSession,
          reference: ForumAttachmentReference.fromUrl(target, tid: tid, pid: pid),
        );
      } else {
        URLUtils.openURL(
          context,
          onSelectTid,
          url,
          callback,
          tid,
          forum: discuz,
        );
      }
      return true;
    }

    final content = Consumer<TypeSettingNotifierProvider>(
      builder: (context, typesetting, _) {
        final colorScheme = Theme.of(context).colorScheme;
        final darkMode = Theme.of(context).brightness == Brightness.dark;
        final effectiveTextColor = textColor ?? colorScheme.onSurface;
        final linkColor = readableForumForeground(
          colorScheme.primary,
          inQuote ? colorScheme.surfaceContainerHighest : colorScheme.surface,
        );
        String cssColor(Color color) =>
            color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2);
        double scalingParameter = typesetting.scalingParameter;
        bool useThinFont = typesetting.useThinFontWeight;
        Typography typography = Typography.material2021();
        String platformName = Provider.of<ThemeNotifierProvider>(
          context,
          listen: false,
        ).platformName;
        TargetPlatform targetPlatform = TargetPlatform.android;
        bool useCompactParagraph = typesetting.useCompactParagraph;

        switch (platformName) {
          case "ios":
            {
              targetPlatform = TargetPlatform.iOS;
              break;
            }
          case "android":
            {
              targetPlatform = TargetPlatform.android;
              break;
            }
          case "":
            {
              targetPlatform = Theme.of(context).platform;
            }
        }

        switch (typesetting.typographyTheme) {
          case "material2014":
            {
              typography = Typography.material2014(platform: targetPlatform);
              break;
            }
          case "material2018":
            {
              typography = Typography.material2018(platform: targetPlatform);
              break;
            }
          case "material2021":
            {
              typography = Typography.material2021(platform: targetPlatform);
              break;
            }
          default:
            {
              typography = Theme.of(context).typography;
            }
        }

        TextTheme textTheme = typography.tall.apply(
          fontFamilyFallback: SystemChineseFont.fontFamilyFallback,
        );
        TextStyle? defaultTextStyle = textTheme.bodyLarge;
        double themeFontSize = defaultTextStyle == null
            ? 14
            : defaultTextStyle.fontSize == null
            ? 14
            : defaultTextStyle.fontSize!;
        final paragraphLineHeight = useCompactParagraph || inQuote
            ? 1.34
            : 1.52;
        final paragraphSpacing = useCompactParagraph ? 0.46 : 0.82;
        final subtleSurface = Color.alphaBlend(
          colorScheme.primary.withValues(alpha: darkMode ? 0.12 : 0.07),
          colorScheme.surface,
        );
        final codeSurface = Color.alphaBlend(
          colorScheme.secondary.withValues(alpha: darkMode ? 0.16 : 0.08),
          colorScheme.surface,
        );
        final subtleBorder = Color.alphaBlend(
          colorScheme.onSurface.withValues(alpha: darkMode ? 0.26 : 0.14),
          colorScheme.surface,
        );
        final mutedText = textColor == null
            ? colorScheme.onSurfaceVariant
            : effectiveTextColor;
        final htmlTextStyle = TextStyle(
          color: effectiveTextColor,
          fontSize: themeFontSize * scalingParameter * (inQuote ? 0.92 : 1),
          fontWeight: useThinFont ? FontWeight.w300 : FontWeight.normal,
          wordSpacing: defaultTextStyle?.wordSpacing,
          letterSpacing: defaultTextStyle?.letterSpacing,
          height: paragraphLineHeight,
          textBaseline: defaultTextStyle?.textBaseline,
        ).useSystemChineseFont();
        final repairedSourceHtml = ReadingPerformanceProbe.measure(
          'html.normalizeTable',
          () => DiscuzTableNormalizer.normalizeHtml(html),
        );
        final normalizedHtml = ReadingPerformanceProbe.measure(
          'html.decodeAndWrapLinks',
          () => PostTextUtils.getDecodedString(
            repairedSourceHtml,
            useCompactParagraph,
            styleAppSignature: styleAppSignature,
          ),
        );
        if (normalizedHtml.trim().isEmpty && onBodyReady != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) onBodyReady!();
          });
        }
        final rendered = HtmlWidget(
          normalizedHtml,
          key: ValueKey((baseUrl, imageSession?.cacheKey, tid)),
          baseUrl: baseUrl,
          renderMode: asSliver ? RenderMode.sliverList : RenderMode.column,
          factoryBuilder: () =>
              _ReadingHtmlWidgetFactory(imageSession, baseUrl, onBodyReady),
          //enableCaching: true,
          onTapUrl: openLink,
          onTapImage: (imageMetaData) {
            for (var source in imageMetaData.sources) {
              _openImage(context, source.url);
              break;
            }
          },
          textStyle: htmlTextStyle,
          // textStyle: Theme.of(context).useSystemChineseFont(Theme.of(context).brightness).textTheme.bodyLarge?..copyWith(
          //   fontSize: 12 * scalingParameter
          // ),
          customStylesBuilder: (element) {
            final styles = <String, String>{};
            final tag = element.localName;

            if (darkMode &&
                const {
                  'body',
                  'div',
                  'p',
                  'span',
                  'font',
                  'table',
                  'tbody',
                  'tr',
                  'td',
                  'th',
                  'ul',
                  'ol',
                  'li',
                  'blockquote',
                }.contains(tag)) {
              styles['color'] = '#${cssColor(effectiveTextColor)}';
              styles['background-color'] = 'transparent';
            }

            switch (tag) {
              case 'body':
              case 'div':
                styles['line-height'] = paragraphLineHeight.toString();
              case 'p':
                styles.addAll({
                  'line-height': paragraphLineHeight.toString(),
                  'margin': '0 0 ${paragraphSpacing}em 0',
                });
              case 'h1':
                styles.addAll({
                  'font-size': '1.55em',
                  'line-height': '1.22',
                  'font-weight': '700',
                  'letter-spacing': '-0.015em',
                  'margin': '1.15em 0 0.55em 0',
                  'color': '#${cssColor(effectiveTextColor)}',
                });
              case 'h2':
                styles.addAll({
                  'font-size': '1.34em',
                  'line-height': '1.25',
                  'font-weight': '700',
                  'letter-spacing': '-0.01em',
                  'margin': '1.05em 0 0.5em 0',
                  'color': '#${cssColor(effectiveTextColor)}',
                });
              case 'h3':
                styles.addAll({
                  'font-size': '1.18em',
                  'line-height': '1.3',
                  'font-weight': '600',
                  'margin': '0.95em 0 0.42em 0',
                  'color': '#${cssColor(effectiveTextColor)}',
                });
              case 'h4':
              case 'h5':
              case 'h6':
                styles.addAll({
                  'font-size': '1.05em',
                  'line-height': '1.35',
                  'font-weight': '600',
                  'margin': '0.85em 0 0.38em 0',
                  'color': '#${cssColor(effectiveTextColor)}',
                });
              case 'strong':
              case 'b':
                styles['font-weight'] = '600';
              case 'a':
                styles.addAll({
                  'color': '#${cssColor(linkColor)}',
                  'font-weight': '500',
                  'text-decoration': 'underline',
                });
              case 'pre':
                styles.addAll({
                  'background-color': 'transparent',
                  'border': 'none',
                  'padding': '0',
                  'margin': '0',
                  'font-family': isCupertino(context) ? 'Menlo' : 'monospace',
                  'font-size': '0.9em',
                  'line-height': '1.45',
                  'white-space': 'pre',
                });
              case 'code':
                if (element.parent?.localName == 'pre') {
                  styles.addAll({
                    'background-color': 'transparent',
                    'border': 'none',
                    'padding': '0',
                    'font-family': isCupertino(context) ? 'Menlo' : 'monospace',
                    'font-size': 'inherit',
                  });
                } else {
                  styles.addAll({
                    'background-color': '#${cssColor(codeSurface)}',
                    'border': '0.04em solid #${cssColor(subtleBorder)}',
                    'border-radius': '0.38em',
                    'padding': '0.11em 0.32em',
                    'color': '#${cssColor(colorScheme.primary)}',
                    'font-family': isCupertino(context) ? 'Menlo' : 'monospace',
                    'font-size': '0.9em',
                    'font-weight': '500',
                  });
                }
              case 'ul':
              case 'ol':
                styles.addAll({
                  'padding-left': '1.45em',
                  'margin': '0.45em 0 ${paragraphSpacing}em 0',
                });
              case 'li':
                styles.addAll({
                  'margin': '0.2em 0',
                  'line-height': paragraphLineHeight.toString(),
                });
              case 'hr':
                styles.addAll({
                  'border': 'none',
                  'border-top': '0.05em solid #${cssColor(subtleBorder)}',
                  'margin': '1.1em 0',
                });
              case 'table':
                styles.addAll({
                  'border': '0.05em solid #${cssColor(subtleBorder)}',
                  'border-radius': '0.55em',
                  'margin': '0.8em 0',
                  'background-color': '#${cssColor(subtleSurface)}',
                });
              case 'th':
                styles.addAll({
                  'font-weight': '600',
                  'background-color': '#${cssColor(codeSurface)}',
                  'padding': '0.5em 0.65em',
                  'border': '0.05em solid #${cssColor(subtleBorder)}',
                });
              case 'td':
                styles.addAll({
                  'padding': '0.5em 0.65em',
                  'border': '0.05em solid #${cssColor(subtleBorder)}',
                });
              case 'img':
                styles.addAll({
                  'max-width': '100%',
                  'height': 'auto',
                  'border-radius': '0.7em',
                  'margin': '0.35em 0',
                });
              case 'figcaption':
                styles.addAll({
                  'color': '#${cssColor(mutedText)}',
                  'font-size': '0.86em',
                  'line-height': '1.35',
                  'margin': '0.35em 0 0.75em 0',
                });
              case 'small':
                styles.addAll({
                  'color': '#${cssColor(mutedText)}',
                  'font-size': '0.86em',
                });
              case 'br':
                styles.addAll({'margin': '0.08em 0', 'display': 'block'});
            }

            if (styleAppSignature &&
                tag == 'p' &&
                element.classes.contains('disfly-post-signature')) {
              styles.addAll({
                'color': '#${cssColor(mutedText)}',
                'font-size': '0.82em',
                'line-height': '1.35',
                'margin': '0.55em 0 0',
              });
            } else if (element.className == "blockcode") {
              styles.addAll({
                "border": "0.05em solid #${cssColor(subtleBorder)}",
                "border-radius": "0.65em",
                "background-color": "#${cssColor(codeSurface)}",
                "color": "#${cssColor(effectiveTextColor)}",
                "padding": "0.8em",
                "margin": "0.8em 0",
                "font-family": isCupertino(context) ? "Menlo" : "monospace",
                "font-size": "0.9em",
                "line-height": "1.45",
              });
            }
            return styles.isEmpty ? null : styles;
          },
          customWidgetBuilder: (element) {
            if (!kIsWeb && baseUrl != null) {
              final tag = element.localName;
              final href = element.attributes['href'];
              final source = tag == 'audio'
                  ? element.attributes['src'] ??
                        element.querySelector('source[src]')?.attributes['src']
                  : tag == 'a' &&
                        (element.text.trim() == href ||
                            element.classes.contains('media'))
                  ? href
                  : null;
              final audio = resolveForumImageUri(baseUrl, source ?? '');
              if (audio != null &&
                  (tag == 'audio' || isForumAudioFile(audio.path))) {
                return ForumVoiceMessage(
                  key: ValueKey((audio, imageSession?.cacheKey)),
                  foreground: textColor,
                  load: () async {
                    final temp = await getTemporaryDirectory();
                    return imageSession?.downloadAttachment(audio, temp) ??
                        downloadForumAttachment(audio, temp, forum: baseUrl);
                  },
                );
              }
            }
            if (element.localName == 'a' && onContentChanged != null) {
              final target = ForumPurchaseTarget.parse(
                discuz.baseURL,
                element.attributes['href'],
                tid,
              );
              if (target != null)
                return ForumActionButton(
                  discuz: discuz,
                  tid: target.tid,
                  aid: target.aid,
                  purchase: true,
                  label: target.aid == null
                      ? S.of(context).forumBuyThread
                      : S.of(context).forumBuyAttachment,
                  onChanged: onContentChanged!,
                );
            }
            // "collapse", "spoil"
            if (element.localName == 'pre' ||
                element.classes.contains('blockcode')) {
              return DiscuzCodeBlock(
                code: DiscuzCodeBlock.extractCode(element),
                language: DiscuzCodeBlock.extractLanguage(element),
                textStyle: htmlTextStyle,
              );
            } else if (element.localName == 'code' &&
                !const {
                  'p',
                  'span',
                  'a',
                  'li',
                  'td',
                  'th',
                  'pre',
                  'h1',
                  'h2',
                  'h3',
                  'h4',
                  'h5',
                  'h6',
                }.contains(element.parent?.localName)) {
              return DiscuzCodeBlock(
                code: DiscuzCodeBlock.extractCode(element),
                language: DiscuzCodeBlock.extractLanguage(element),
                textStyle: htmlTextStyle,
              );
            } else if (element.localName == 'blockquote' ||
                element.classes.contains('quote') ||
                element.classes.contains('reply_wrap')) {
              var quoteHtml = element.innerHtml;
              if (element.classes.contains('quote') &&
                  element.children.length == 1 &&
                  element.children.first.localName == 'blockquote') {
                quoteHtml = element.children.first.innerHtml;
              }
              return DiscuzQuoteBlock(
                child: DiscuzHtmlWidget(
                  discuz,
                  quoteHtml,
                  callback: callback,
                  tid: tid,
                  onSelectTid: onSelectTid,
                  onContentChanged: onContentChanged,
                  textColor: mutedText,
                  padding: EdgeInsets.zero,
                  inQuote: true,
                ),
              );
            } else if (element.localName == 'table') {
              return DiscuzAdaptiveTable(
                element: element,
                textStyle: htmlTextStyle,
                imageSession: imageSession,
                baseUrl: baseUrl,
                onTapUrl: openLink,
                onTapImage: (src) => _openImage(context, src),
              );
            } else if (element.localName == "collapse" ||
                element.localName == "spoil") {
              String title = S.of(context).collapseItem;
              if (element.attributes["title"] != null) {
                title = element.attributes["title"]!;
              }

              return ExpansionTile(
                title: Text(title),
                onExpansionChanged: (bool) {
                  VibrationUtils.vibrateWithClickIfPossible();
                },
                controlAffinity: ListTileControlAffinity.platform,
                children: [
                  DiscuzHtmlWidget(discuz, element.innerHtml, tid: tid),
                ],
                collapsedBackgroundColor: Theme.of(context).colorScheme.primary,
                collapsedTextColor: Theme.of(context).colorScheme.onPrimary,
                collapsedIconColor: Theme.of(context).colorScheme.onPrimary,
                backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                textColor: Theme.of(context).colorScheme.onPrimaryContainer,
                iconColor: Theme.of(context).colorScheme.onPrimaryContainer,
              );
            } else if (element.localName == "countdown") {
              String timeString = "";
              if (element.attributes["time"] != null) {
                DateTime? datetime = DateTime.tryParse(timeString);

                if (datetime != null) {
                  // most of them located in Asia/Shanghai
                  Duration duration = datetime.difference(DateTime.now());

                  log("get time string ${timeString} ${datetime}");
                  return Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: PlatformListTile(
                      leading: Icon(PlatformIcons(context).timeout),
                      title: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SlideCountdown(
                            duration: duration,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onPrimary,
                              fontWeight: FontWeight.bold,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.all(
                                Radius.circular(20),
                              ),
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            separatorType: SeparatorType.title,
                            durationTitle: DurationTitle(
                              days: S.of(context).day,
                              hours: S.of(context).hour,
                              minutes: S.of(context).minute,
                              seconds: S.of(context).second,
                            ),
                          ),
                        ],
                      ),
                      subtitle:
                          DateTime.now().timeZoneOffset != Duration(hours: 8)
                          ? Text(S.of(context).countDownTimeZoneNotify)
                          : null,
                    ),
                  );
                } else {
                  return Text(S.of(context).brokenCountDown);
                }
              } else {
                return Text(S.of(context).brokenCountDown);
              }
            } else if (element.attributes["href"] != null &&
                element.attributes["href"]!.startsWith(
                  "https://www.bilibili.com",
                )) {
              return BilibiliWidget(element.attributes["href"]!);
            }
            if (element.localName == 'iframe') {
              final music = NeteaseMusicEmbed.parse(element.attributes['src']);
              if (music != null)
                return NeteaseMusicWidget(
                  music,
                  key: ValueKey('netease-${music.songId}'),
                );
            }
            final steamLink = element.localName == 'a'
                ? element.attributes['href']
                : element.localName == 'iframe'
                ? element.attributes['src']
                : null;
            if (steamAppId(steamLink) != null) {
              return SteamGameWidget(steamLink!);
            }
            return null;
          },
        );
        return asSliver
            ? ReadingPerformanceProbe.sliverLayout(
                'html.sliverLayout',
                rendered,
              )
            : ReadingPerformanceProbe.layout('html.layout', rendered);
      },
    );
    // Sliver bodies share the thread page's selection region so selection can
    // span lazily built paragraphs without introducing a nested scroll view.
    if (asSliver) {
      return SliverPadding(padding: padding, sliver: content);
    }
    final body = Container(
      width: double.infinity,
      padding: padding,
      child: content,
    );
    // Reuse an outer region for quotes and replies; standalone HTML (such as
    // private messages) also supports selecting just part of its text.
    return SelectionContainer.maybeOf(context) == null
        ? SelectionArea(child: body)
        : body;
  }

  void _openImage(BuildContext context, String src) {
    VibrationUtils.vibrateWithClickIfPossible();
    final base = forumBaseUri(discuz);
    final preview = resolveForumImageUri(base, src)?.toString() ?? src;
    final sources = _imageSources(base);
    var selected = preview;
    for (final (thumbnail, original) in sources) {
      if (thumbnail == preview) {
        selected = original;
        break;
      }
    }
    final images = sources.map((source) => source.$2).toList();
    if (!images.contains(selected)) images.insert(0, selected);
    final fallbackUrls = {
      for (final (thumbnail, original) in sources)
        if (thumbnail != original) original: thumbnail,
    };
    Navigator.push(
      context,
      platformPageRoute(
        iosTitle: S.of(context).viewPicture,
        context: context,
        builder: (context) => FullImagePage(
          selected,
          images,
          forum: discuz,
          threadId: tid,
          fallbackUrls: fallbackUrls,
        ),
      ),
    );
  }

  List<String> getAllImageSrcList() =>
      _imageSources(forumBaseUri(discuz)).map((source) => source.$2).toList();

  List<(String, String)> _imageSources(Uri? base) {
    String resolve(String url) =>
        resolveForumImageUri(base, url)?.toString() ?? url;
    final sources = <(String, String)>[];
    for (final element in parse(html).getElementsByTagName('img')) {
      final preview = forumHtmlImageSource(element);
      if (preview == null) continue;
      final original = forumHtmlImageSource(element, original: true) ?? preview;
      sources.add((resolve(preview), resolve(original)));
    }
    return sources;
  }
}

/// Keep only visited blocks alive: expansion state, media and horizontal table
/// offsets survive scrolling away. Unvisited blocks are still laid out lazily.
class _ReadingHtmlWidgetFactory extends ForumHtmlImageFactory {
  final VoidCallback? onBodyReady;
  _ReadingHtmlWidgetFactory(
    ForumImageSession? imageSession,
    Uri? baseUrl,
    this.onBodyReady,
  ) : super(imageSession, baseUrl: baseUrl);

  @override
  Widget buildBodyWidget(BuildContext context, Widget child) {
    final body = super.buildBodyWidget(context, child);
    if (onBodyReady != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) onBodyReady!();
      });
    }
    if (body is! SliverList || body.delegate is! SliverChildBuilderDelegate) {
      return body;
    }
    final delegate = body.delegate as SliverChildBuilderDelegate;
    // Keep the canonical RenderMode.sliverList: version 0.17.3 uses identity
    // equality to choose sliver placeholders during asynchronous HTML parsing.
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        delegate.builder,
        childCount: delegate.childCount,
        addAutomaticKeepAlives: true,
        addRepaintBoundaries: delegate.addRepaintBoundaries,
        addSemanticIndexes: delegate.addSemanticIndexes,
      ),
    );
  }

  @override
  Widget buildAnchorBodyItem(BuildContext context, int index, Widget widget) =>
      _RetainedReadingBlock(
        child: super.buildAnchorBodyItem(context, index, widget),
      );
}

class _RetainedReadingBlock extends StatefulWidget {
  final Widget child;
  const _RetainedReadingBlock({required this.child});
  @override
  State<_RetainedReadingBlock> createState() => _RetainedReadingBlockState();
}

class _RetainedReadingBlockState extends State<_RetainedReadingBlock>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
