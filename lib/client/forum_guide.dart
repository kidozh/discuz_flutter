import '../utility/discuz_json.dart';
import 'ForumInteractionClient.dart';

/// The official extension classes inherit output() from extends_data. The
/// response key is therefore extends_data, not the requested dz_* identifier.
extension ForumGuideClient on ForumInteractionClient {
  Future<Set<String>> guideSections({bool allowMissing = false}) async {
    final reply = await request('extends', {'check': 1});
    if (allowMissing && reply.code == 'module_not_exists') return const {};
    reply.requireData('extends');
    final list = discuzMap(reply.variables['extends'])['extendlist'];
    if (list is! List && list is! Map) throw const FormatException();
    return forumRows(list)
        .map(discuzMap)
        .map((row) => discuzString(row['identifier']))
        .where((id) => id.isNotEmpty)
        .toSet();
  }

  Future<List<Map<String, dynamic>>> guideThreads(
    String identifier,
    int page,
  ) async {
    final reply = await request('extends', {
      'identifier': identifier,
      'page': page,
    });
    // Retain compatibility with customized plugins using the identifier key.
    final key = reply.variables.containsKey('extends_data')
        ? 'extends_data'
        : identifier;
    reply.requireData(key);
    final list = discuzMap(reply.variables[key])['list'];
    if (list is! List && list is! Map) throw const FormatException();
    return forumRows(list)
        .map(discuzMap)
        .where((row) {
          final type = discuzString(row['clicktype']);
          return type.isEmpty || type == 'tid';
        })
        .map((row) {
          final fields = {
            for (final field in forumRows(row['fields']).map(discuzMap))
              discuzString(field['id']): field['value'],
          };
          return <String, dynamic>{
            'tid': row['clickvalue'] ?? row['id'],
            'subject': row['title'],
            'image': row['image'],
            'author': fields['author'],
            'replies': fields['replies'],
            'views': fields['views'],
            'dateline': fields['dateline'],
          };
        })
        .where((row) => discuzInt(row['tid']) > 0)
        .toList();
  }
}

/// Comsenz's optional v5 plugin exposes the built-in guide views separately
/// from the mobile extensions. The micro community uses forumdisplay rows.
enum NativeGuide {
  hot('hot'),
  unanswered('sofa'),
  newest('newthread'),
  replies('new'),
  digest('digest'),
  microCommunity(null);

  const NativeGuide(this.view);
  final String? view;
}

extension NativeGuideClient on ForumInteractionClient {
  Future<List<Map<String, dynamic>>> nativeGuideThreads(
    NativeGuide guide,
    int page, {
    int? defaultFid,
  }) async {
    final micro = guide == NativeGuide.microCommunity;
    final reply = micro
        ? await request('wsqindex', {'page': page})
        : await requestV5('forumguide', {'view': guide.view, 'page': page});
    final key = micro ? 'forum_threadlist' : 'data';
    reply.requireData(key);
    if (micro &&
        defaultFid != null &&
        discuzInt(discuzMap(reply.variables['forum'])['fid']) != defaultFid) {
      throw const ForumApiException('forum_api_unavailable', '');
    }
    final list = reply.variables[key];
    if (list is! List && list is! Map) throw const FormatException();
    return forumRows(list)
        .map(discuzMap)
        .where(
          (row) =>
              discuzInt(row['tid']) > 0 &&
              discuzString(row['subject']).trim().isNotEmpty,
        )
        .toList();
  }

  Future<List<Map<String, dynamic>>> subBoards(int fid) async {
    if (fid <= 0) throw const FormatException();
    var reply = await request('sublist', {'fid': fid});
    if (reply.code == 'module_not_exists') {
      reply = await request('forumdisplay', {'fid': fid, 'page': 1});
    }
    reply.requireData('sublist');
    final list = reply.variables['sublist'];
    if (list is! List && list is! Map) throw const FormatException();
    final seen = {fid};
    return forumRows(list).map(discuzMap).where((row) {
      final id = discuzInt(row['fid']);
      return id > 0 &&
          discuzString(row['name']).trim().isNotEmpty &&
          seen.add(id);
    }).toList();
  }
}
