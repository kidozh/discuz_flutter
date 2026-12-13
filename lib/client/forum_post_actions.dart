import 'package:dio/dio.dart';

import '../entity/Post.dart';
import '../utility/discuz_json.dart';
import 'ForumInteractionClient.dart';
import 'discuz_web_client.dart';
import 'forum_native_form.dart';

enum ForumPostAction {
  append(
    'postappend',
    'postappendform',
    'postappendsubmit',
    'postappend_add_succeed',
  ),
  debate(
    'debateumpire',
    'postform',
    'umpiresubmit',
    'debate_umpire_comment_succeed',
  );

  const ForumPostAction(this.action, this.form, this.submit, this.success);
  final String action, form, submit, success;

  Map<String, String> query(int tid, {int? pid}) => {
    'mod': 'misc',
    'action': action,
    'tid': '$tid',
    if (this == append && pid != null) 'pid': '$pid',
  };
}

class ForumPostActions {
  const ForumPostActions(this.web, this.uid, this.tid, {this.pid});

  final DiscuzWebClient web;
  final int uid, tid;
  final int? pid;

  // Never infer the owner from the first visible row on a later page.
  // If the original post is unavailable, Discuz can still use its native
  // thread notification rule without an explicit recipient.
  static int? ownerPostId({
    required int tid,
    required int uid,
    required int owner,
    required int status,
    required Iterable<Post> posts,
  }) {
    if (tid <= 0 ||
        uid <= 0 ||
        owner <= 0 ||
        owner == uid ||
        !ForumInteractionClient.receivesThreadReplyNotices(status)) {
      return null;
    }
    return posts
        .where(
          (post) =>
              post.first &&
              post.tid == tid &&
              !post.anonymous &&
              post.authorId == owner &&
              post.pid > 0,
        )
        .firstOrNull
        ?.pid;
  }

  /// Discuz signs different recipients for direct replies and quotes.
  /// Only the signed value goes in the POST body. An ordinary reply must
  /// not acquire a quotation, even when it explicitly notifies the owner.
  Future<String?> replyNoticeAuthor(
    int fid,
    String formHash, {
    bool quote = true,
  }) async {
    if (pid == null) return null;
    if (uid <= 0 || formHash.isEmpty) {
      throw const ForumApiException('account_changed', '');
    }
    if (fid <= 0 || tid <= 0 || pid! <= 0) {
      throw const ForumApiException('forum_form_changed', '');
    }
    final route = {
      'mod': 'post',
      'action': 'reply',
      'fid': '$fid',
      'tid': '$tid',
    };
    late final ForumWebPage page;
    try {
      page = await web.read(
        web.page('forum.php', {
          ...route,
          (quote ? 'repquote' : 'reppost'): '$pid',
          'infloat': 'yes',
          'inajax': '1',
        }),
        allowRedirect: (_) => false,
      );
    } on DioException catch (error) {
      // Some API-only forums do not serve the web editor.
      if (!quote || {404, 405, 501}.contains(error.response?.statusCode))
        return null;
      rethrow;
    }
    final form = page.document.querySelector('form#postform');
    if (form == null) {
      if (quote && ForumReply.htmlMessage(page.document) != null) {
        web.rejected(page.document, 'forum_form_changed');
      }
      return null;
    }
    final action = web.siteLink(
      page.uri,
      form.attributes['action'],
      'forum.php',
    );
    final fields = DiscuzWebClient.formFields(form);
    if (fields['formhash'] != formHash) {
      throw const ForumApiException('account_changed', '');
    }
    if (form.attributes['method']?.toLowerCase() != 'post' ||
        action == null ||
        route.entries.any((e) => action.queryParameters[e.key] != e.value) ||
        action.queryParameters['replysubmit'] != 'yes' ||
        fields['reppid'] != '$pid') {
      throw const ForumApiException('forum_form_changed', '');
    }
    final token = fields['noticeauthor'];
    return token is String && token.isNotEmpty ? token : null;
  }

  Future<ForumNativeForm> load(ForumPostAction action) async {
    final hash = await web.accountHash(uid, tid: tid, pid: pid);
    final query = action.query(tid, pid: pid);
    final page = await web.read(web.page('forum.php', query));
    final form = requireForumForm(
      web,
      page,
      'form#${action.form}',
      'forum.php',
      {...query, action.submit: 'yes'},
    );
    if (form.hash != hash ||
        form.element.querySelector('[name="${action.submit}"]') == null) {
      web.rejected(page.document, 'forum_form_changed');
    }
    if (action == ForumPostAction.append) {
      final field = readForumField(
        form.element,
        'postappendmessage',
        required: true,
        maxLength: 200,
      );
      if (field == null || !field.multiline) {
        web.rejected(page.document, 'forum_form_changed');
      }
      return ForumNativeForm(form.action, hash, [field]);
    }
    final winner = readForumField(form.element, 'winner', required: true);
    final candidate = readForumField(
      form.element,
      'bestdebater',
      required: true,
    );
    final comment = readForumField(form.element, 'umpirepoint', required: true);
    if (winner == null ||
        winner.choices.length != 3 ||
        !winner.choices.keys.every({'1', '2', '3'}.contains) ||
        candidate == null ||
        comment == null ||
        !comment.multiline) {
      web.rejected(page.document, 'forum_form_changed');
    }
    final select = forumAncestor(
      form.element.querySelector('input[name=bestdebater]')!,
      'td',
    )?.querySelector('select');
    final choices = select == null
        ? <String, String>{}
        : forumSelectOptions(select);
    choices.remove('');
    return ForumNativeForm(form.action, hash, [
      winner,
      ForumNativeField(
        candidate.name,
        candidate.label,
        value: candidate.value,
        choices: choices,
        required: true,
        allowsCustomValue: true,
      ),
      comment,
    ]);
  }

  Future<void> submit(
    ForumPostAction action,
    ForumNativeForm original,
    Map<String, String> values,
    void Function() requireCurrent,
  ) async {
    final form = await load(action);
    if (!form.matches(original)) {
      throw const ForumApiException('forum_form_changed', '', fromForum: true);
    }
    final cleaned = values.map((key, value) => MapEntry(key, value.trim()));
    final body = form.body(cleaned);
    if (action == ForumPostAction.append &&
        (cleaned['postappendmessage']?.runes.length ?? 0) > 200) {
      throw const ForumApiException('forum_append_too_long', '');
    }
    requireCurrent();
    final result = await web.api.request(
      'forummisc',
      {...action.query(tid, pid: pid), 't': 'output'},
      body: {...body, action.submit: 'yes'},
    );
    result.requireSuccess({action.success});
    requireCurrent();
    if (action == ForumPostAction.debate) {
      final after = await web.api.request('viewthread', {'tid': tid});
      after.requireData('special_debate');
      final debate = discuzMap(after.variables['special_debate']);
      if (discuzInt(after.variables['member_uid']) != uid ||
          discuzString(debate['winner']) != cleaned['winner']) {
        throw const ForumApiException(
          'forum_settings_unconfirmed',
          '',
          fromForum: true,
        );
      }
    }
  }
}
