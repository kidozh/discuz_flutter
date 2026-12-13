import 'dart:convert';
import 'dart:math';

import '../utility/DiscuzCheckResponseUtils.dart';
import '../utility/discuz_json.dart';
import 'ForumInteractionClient.dart';

/// Only retain public metadata. v5 check can also include a session formhash.
class ForumSiteInfo {
  ForumSiteInfo._(Map<String, dynamic> data)
    : name = discuzString(data['sitename']),
      software = discuzString(data['truediscuzversion']).isNotEmpty
          ? discuzString(data['truediscuzversion'])
          : discuzString(data['discuzversion']),
      api = int.tryParse(discuzString(data['version'])) ?? 0,
      plugin = discuzString(data['pluginversion']),
      charset = discuzString(data['charset']),
      posts = _count(data['totalposts']),
      topics = _count(data['totalthreads']),
      forums = _count(data['totalforums']),
      members = _count(data['totalmembers']);

  final String name, software, plugin, charset;
  final int api;
  final int? posts, topics, forums, members;

  static int? _count(Object? value) {
    final n = int.tryParse(discuzString(value));
    return n != null && n >= 0 ? n : null;
  }
}

extension ForumSiteInfoClient on ForumInteractionClient {
  Future<Map<String, dynamic>> _check(int version) async {
    final raw = await requestRaw('check', const {}, version: version);
    final data = DiscuzCheckResponseUtils.tryDecode(
      raw is String ? raw : jsonEncode(raw),
      fillDefaults: false,
    );
    if (data == null) {
      throw ForumReply.tryServerError(raw) ??
          const ForumApiException('invalid_response', '');
    }
    return data;
  }

  Future<ForumSiteInfo> siteInfo() async {
    // The official dispatcher clamps to its maximum version. Asking for 5
    // also avoids a cached v4 check after a plugin upgrade.
    try {
      return ForumSiteInfo._(await _check(5));
    } on ForumApiException catch (error) {
      if (!{'module_not_exists', 'param_error'}.contains(error.code)) rethrow;
      return ForumSiteInfo._(await _check(4));
    }
  }

  /// v4 checkcookie writes a temporary testcookie. Only run on user request.
  Future<bool> testForumCookie() async {
    final token = Random.secure().nextInt(0x7fffffff).toString();
    final raw = await requestRaw('checkcookie', {'siteid': token});
    if (raw is! List && !(raw is String && raw.trim() == '[]')) {
      final result = ForumReply.decode(raw);
      if (result.serverError case final failure?) throw failure;
    }
    return discuzString((await _check(4))['testcookie']) == token;
  }
}
