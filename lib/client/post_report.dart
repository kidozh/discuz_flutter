import '../utility/discuz_json.dart';
import 'ForumInteractionClient.dart';
import 'discuz_web_client.dart';

extension PostReport on ForumInteractionClient {
  Future<void> reportPost({
    required int uid,
    required int tid,
    required int pid,
    required int fid,
    required String reason,
    required bool useMobileReport,
    required bool Function() current,
  }) async {
    if (tid <= 0 || pid <= 0 || reason.trim().isEmpty) {
      throw const FormatException('Missing report details');
    }
    if (uid <= 0 || !current()) {
      throw const ForumApiException('account_changed', '');
    }
    final scope = await request('viewthread', {'tid': tid, 'viewpid': pid});
    scope.requireData('postlist');
    final data = scope.variables;
    final thread = discuzMap(data['thread']);
    final board = discuzInt(data['fid'] ?? thread['fid']);
    final hash = discuzString(data['formhash']);
    if (uid != discuzInt(data['member_uid']) || !current()) {
      throw const ForumApiException('account_changed', '');
    }
    if (hash.isEmpty ||
        board <= 0 ||
        (fid > 0 && board != fid) ||
        discuzInt(thread['tid']) != tid ||
        !forumRows(data['postlist'])
            .map(discuzMap)
            .any(
              (row) =>
                  discuzInt(row['tid']) == tid && discuzInt(row['pid']) == pid,
            )) {
      throw const ForumApiException('forum_form_changed', '');
    }
    const query = {
      'inajax': '1',
      'handlekey': 'miscreport120',
      'reportsubmit': 'true',
    };
    final fields = {
      'formhash': hash,
      'rtype': 'post',
      'rid': pid,
      'tid': tid,
      'fid': board,
      'message': reason.trim(),
    };
    if (useMobileReport) {
      final result = await requestV5('report', query, body: fields);
      if (result.code != 'module_not_exists') {
        result.requireSuccess({'report_succeed'});
        return;
      }
      if (!current()) throw const ForumApiException('account_changed', '');
    }

    final web = DiscuzWebClient(this);
    final response = await web.read(
      web.page('misc.php', {'mod': 'report', ...query}),
      body: fields,
      allowRedirect: (_) => false,
    );
    final document = response.document;
    final source = ForumReply.unwrapAjaxResponse(response.source);
    if (source.startsWith('{')) {
      ForumReply.decode(source).requireSuccess({'report_succeed'});
      return;
    }
    if (DiscuzWebClient.hasCaptcha(document.body) ||
        document.querySelector('.alert_error, #messagelogin') != null) {
      web.rejected(document, 'report_parameters_invalid');
    }
    // X3.5 report_succeed sets alert=right and showdialog=1, without
    // a forwarding URL. A generic HTTP 200 or dialog is not confirmation.
    final success = RegExp(
      r"""hideWindow\(['"]miscreport120['"]\);\s*showDialog\('(?:\\.|[^'\\])*',\s*'right',""",
    );
    if (document.querySelector(
              '#messagetext.alert_right, .altw .alert_right',
            ) ==
            null &&
        !document
            .querySelectorAll('script')
            .any((script) => success.hasMatch(script.text))) {
      throw const ForumApiException('invalid_response', '');
    }
  }
}
