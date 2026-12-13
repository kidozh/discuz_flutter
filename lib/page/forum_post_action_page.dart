import 'package:flutter/widgets.dart';

import '../client/forum_post_actions.dart';
import '../entity/Discuz.dart';
import '../generated/l10n.dart';
import 'forum_native_form_page.dart';

Future<bool?> openForumPostAction(
  BuildContext context,
  Discuz forum,
  ForumPostAction action,
  int tid, {
  int? pid,
}) {
  final s = S.of(context);
  final append = action == ForumPostAction.append;
  return openForumNativeForm(
    context,
    forum,
    title: append ? s.forumAppendPost : s.forumDebateRuling,
    webPage: Uri.parse(forum.getBaseURLWithAfterfix())
        .resolve('forum.php')
        .replace(
          queryParameters: {
            ...action.query(tid, pid: pid),
            'mobile': 'no',
          },
        ),
    labels: {
      'postappendmessage': s.forumAppendPost,
      'winner': s.forumDebateWinner,
      'bestdebater': s.forumDebateBestSpeaker,
      'umpirepoint': s.forumDebateRuling,
    },
    load: (web, uid) => ForumPostActions(web, uid, tid, pid: pid).load(action),
    save: (web, uid, original, values, requireCurrent) => ForumPostActions(
      web,
      uid,
      tid,
      pid: pid,
    ).submit(action, original, values, requireCurrent),
    review: append
        ? (_, values) => values['postappendmessage']?.trim()
        : (form, values) => [
            form.fields.first.choices[values['winner']],
            values['bestdebater'],
            values['umpirepoint'],
          ].whereType<String>().join('\n'),
  );
}
