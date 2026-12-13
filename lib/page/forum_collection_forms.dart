import 'package:flutter/widgets.dart';

import '../client/forum_collections.dart';
import '../entity/Discuz.dart';
import '../generated/l10n.dart';
import 'forum_native_form_page.dart';

Future<bool?> openForumCollectionEditor(
  BuildContext context,
  Discuz forum, {
  int? collection,
}) {
  final s = S.of(context);
  return openForumNativeForm(
    context,
    forum,
    title: collection == null ? s.createForumCollection : s.forumEditCollection,
    webPage: Uri.parse(forum.getBaseURLWithAfterfix())
        .resolve('forum.php')
        .replace(
          queryParameters: {
            ...ForumCollectionsClient.editQuery(collection: collection),
            'mobile': 'no',
          },
        ),
    load: (web, uid) => ForumCollectionsClient(web, uid).editor(collection),
    save: (web, uid, original, values, requireCurrent) =>
        ForumCollectionsClient(
          web,
          uid,
        ).saveEditor(collection, original, values, requireCurrent),
  );
}

Future<bool?> openForumCollectionPicker(
  BuildContext context,
  Discuz forum,
  int tid,
) => openForumNativeForm(
  context,
  forum,
  title: S.of(context).addToForumCollection,
  webPage: Uri.parse(forum.getBaseURLWithAfterfix())
      .resolve('forum.php')
      .replace(
        queryParameters: {
          ...ForumCollectionsClient.editQuery(thread: tid),
          'mobile': 'no',
        },
      ),
  load: (web, uid) => ForumCollectionsClient(web, uid).picker(tid),
  save: (web, uid, original, values, requireCurrent) => ForumCollectionsClient(
    web,
    uid,
  ).addThread(tid, original, values, requireCurrent),
  labels: {
    'ctid': S.of(context).forumCollections,
    'reason': S.of(context).forumCollectionReason,
  },
  secondary: (
    S.of(context).createForumCollection,
    (context) => openForumCollectionEditor(context, forum),
  ),
);
