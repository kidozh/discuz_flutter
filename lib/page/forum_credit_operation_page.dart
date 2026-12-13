import 'package:flutter/widgets.dart';

import '../client/forum_credit_operations.dart';
import '../entity/Discuz.dart';
import '../generated/l10n.dart';
import 'forum_native_form_page.dart';

Future<bool?> openForumCreditOperation(
  BuildContext context,
  Discuz forum,
  ForumCreditOperation type,
) {
  final s = S.of(context);
  final transfer = type == ForumCreditOperation.transfer;
  return openForumNativeForm(
    context,
    forum,
    title: transfer ? s.forumCreditTransfer : s.forumCreditExchange,
    webPage: Uri.parse(forum.getBaseURLWithAfterfix())
        .resolve('home.php')
        .replace(
          queryParameters: {
            ...ForumCreditOperations.query(type),
            'mobile': 'no',
          },
        ),
    labels: {
      'password': s.password,
      'to': s.forumCreditRecipient,
      'transferamount': s.forumCreditDebitAmount,
      'exchangeamount': s.forumCreditReceiveAmount,
      'fromcredits': s.forumCreditDebitType,
      'tocredits': s.forumCreditReceiveType,
    },
    load: (web, uid) => ForumCreditOperations(web, uid).load(type),
    review: (form, values) {
      final quote = (form as ForumCreditForm).quote(values);
      return [
        if (transfer) s.forumCreditRecipient + '  ' + values['to']!.trim(),
        s.forumCreditDebitAmount +
            '  ' +
            quote.debit.toString() +
            ' ' +
            quote.from.title,
        s.forumCreditReceiveAmount +
            '  ' +
            quote.received.toString() +
            ' ' +
            quote.to.title,
        s.forumCreditFee + '  ' + quote.fee.toString() + ' ' + quote.from.title,
      ].join('\n');
    },
    save: (web, uid, form, values, requireCurrent) => ForumCreditOperations(
      web,
      uid,
    ).submit(form as ForumCreditForm, values, requireCurrent),
  );
}
