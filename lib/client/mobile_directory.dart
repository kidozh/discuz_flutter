import 'package:html/parser.dart' show parseFragment;

import '../utility/discuz_json.dart';
import 'ForumInteractionClient.dart';

/// Local continuation, never fetched as a URL. Only a validated page number
/// is reused and the caller reconstructs the request for the same resource.
class MobilePage {
  MobilePage(this.api, this.module, {this.id});

  final ForumInteractionClient api;
  final String module;
  final int? id;

  Uri cursor(int page) => api.endpoint.replace(
    queryParameters: {
      'module': module,
      if (id != null) 'id': '$id',
      'page': '$page',
    },
  );

  int? number(Uri? next) {
    if (next == null) return 1;
    final page = discuzInt(next.queryParameters['page']);
    return page > 1 && next == cursor(page) ? page : null;
  }

  static String text(Object? raw) {
    final fragment = parseFragment(discuzString(raw));
    for (final el in fragment.querySelectorAll('script, style, noscript')) {
      el.remove();
    }
    return (fragment.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static Iterable<Map<String, dynamic>> rows(Object? data) {
    if (data is! Map && data is! List) throw const FormatException();
    return forumRows(data).map(discuzMap);
  }
}
