import '../entity/Discuz.dart';
import 'forum_image_url.dart';
import 'forum_web_location.dart';

({Uri uri, int? boardId})? forumBoardRedirect(Discuz forum, String value) {
  final base = forumBaseUri(forum);
  final location = value.trim().replaceAll('&amp;', '&');
  final target = Uri.tryParse(location);
  if (base == null || target == null || location.isEmpty) return null;
  final uri = base.resolveUri(target);
  if (!{'http', 'https'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  if (isForumWebLocation(base.toString(), uri.toString())) {
    try {
      final query = uri.queryParametersAll;
      if (uri.path == base.resolve('forum.php').path &&
          query['mod']?.singleOrNull == 'forumdisplay' &&
          query.length == 2 &&
          uri.fragment.isEmpty) {
        final fid = int.tryParse(query['fid']?.singleOrNull ?? '');
        if (fid != null && fid > 0) return (uri: uri, boardId: fid);
      }
    } on FormatException {
      return null;
    }
  }
  return (uri: uri, boardId: null);
}
