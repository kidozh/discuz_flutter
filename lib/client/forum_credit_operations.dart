import 'dart:math' as math;

import '../utility/discuz_json.dart';
import 'ForumInteractionClient.dart';
import 'discuz_web_client.dart';
import 'forum_native_form.dart';

enum ForumCreditOperation { transfer, exchange }

typedef ForumCreditCurrency = ({
  int id,
  String title,
  int balance,
  double ratio,
});
typedef ForumCreditQuote = ({
  int debit,
  int received,
  int fee,
  ForumCreditCurrency from,
  ForumCreditCurrency to,
});

class ForumCreditForm extends ForumNativeForm {
  const ForumCreditForm(
    super.action,
    super.hash,
    super.fields, {
    required super.detail,
    required this.operation,
    required this.tax,
    required this.minimum,
    required this.currencies,
    required this.transferCredit,
  });

  final ForumCreditOperation operation;
  final double tax;
  final int minimum;
  final Map<int, ForumCreditCurrency> currencies;
  final ForumCreditCurrency? transferCredit;

  ForumCreditQuote quote(Map<String, String> values) {
    final transfer = operation == ForumCreditOperation.transfer;
    final amount = int.tryParse(
      (values[transfer ? 'transferamount' : 'exchangeamount'] ?? '').trim(),
    );
    final from =
        transferCredit ?? currencies[int.tryParse(values['fromcredits'] ?? '')];
    final to =
        transferCredit ?? currencies[int.tryParse(values['tocredits'] ?? '')];
    if (amount == null ||
        amount <= 0 ||
        amount > 2147483647 ||
        from == null ||
        to == null ||
        (!transfer && from.id == to.id)) {
      throw const ForumApiException(
        'credits_transaction_amount_invalid',
        '',
        fromForum: true,
      );
    }
    final roundUp = !transfer && to.ratio < from.ratio;
    final converted = transfer
        ? amount.toDouble()
        : amount * to.ratio / from.ratio;
    final charged = converted * (1 + tax);
    final debit = transfer
        ? amount
        : roundUp
        ? charged.ceil()
        : charged.floor();
    final received = transfer ? (amount * (1 - tax)).floor() : amount;
    final fee = transfer
        ? debit - received
        : debit - (roundUp ? converted.ceil() : converted.floor());
    if (debit <= 0 || received <= 0 || debit > 2147483647) {
      throw const ForumApiException(
        'credits_transaction_amount_invalid',
        '',
        fromForum: true,
      );
    }
    if (from.balance - debit < minimum) {
      throw const ForumApiException(
        'credits_transfer_balance_insufficient',
        '',
        fromForum: true,
      );
    }
    return (
      debit: debit,
      received: received,
      fee: math.max(0, fee),
      from: from,
      to: to,
    );
  }
}

class ForumCreditOperations {
  ForumCreditOperations(this.web, this.uid);
  final DiscuzWebClient web;
  final int uid;

  static Map<String, String> query(ForumCreditOperation operation) => {
    'mod': 'spacecp',
    'ac': 'credit',
    'op': operation.name,
  };

  // The standard exchange form exposes the rate in its calculation script.
  // Read the literal value without running any of the site's scripts.
  static double? _exchangeTax(ForumWebPage page) {
    if (page.document.querySelector('form#exchangeform') == null) return null;
    for (final script in page.document.querySelectorAll('script:not([src])')) {
      if (!script.text.contains('exchangecalcredit')) continue;
      final taxes = RegExp(r'\*\s*\(\s*1\s*\+\s*(\d+(?:\.\d+)?)\s*\)')
          .allMatches(script.text)
          .map((m) => double.tryParse(m[1]!))
          .toSet();
      if (taxes.length == 1) return taxes.single;
    }
    return null;
  }

  Future<
    ({
      String hash,
      Map<String, dynamic> space,
      Map<int, Map<String, dynamic>> credits,
    })
  >
  _profile() async {
    final result = await web.api.request('profile', {'uid': uid});
    result.requireData('space');
    final space = discuzMap(result.variables['space']);
    final hash = discuzString(result.variables['formhash']);
    if (discuzInt(result.variables['member_uid']) != uid ||
        discuzInt(space['uid']) != uid ||
        hash.isEmpty) {
      throw const ForumApiException('not_loggedin', '', fromForum: true);
    }
    final ext = result.variables['extcredits'];
    final credits = ext is List
        ? {for (var i = 1; i < ext.length; i++) i: discuzMap(ext[i])}
        : {
            for (final row in discuzMap(ext).entries)
              if (int.tryParse(row.key) case final id?)
                id: discuzMap(row.value),
          };
    return (hash: hash, space: space, credits: credits);
  }

  Future<ForumCreditForm> load(ForumCreditOperation operation) async {
    final profile = await _profile();
    final page = await web.read(web.page('home.php', query(operation)));
    final transfer = operation == ForumCreditOperation.transfer;
    final form = requireForumForm(
      web,
      page,
      'form#' + operation.name + 'form',
      'home.php',
      query(operation),
    );
    final details = form.element.querySelector('td.d');
    if (profile.hash != form.hash ||
        details == null ||
        forumFormInput(form.element, operation.name + 'submit').isEmpty) {
      web.rejected(page.document, 'forum_form_changed');
    }
    final detail = forumText(details);
    final percent = RegExp(r'(\d+(?:[.,]\d+)?)\s*%').firstMatch(detail);
    var tax = transfer ? null : _exchangeTax(page);
    if (transfer && percent == null) {
      // The transfer template omits rates below 1%. Read the exact value from
      // the exchange screen where available to distinguish a zero rate.
      final exchange = await web.read(
        web.page('home.php', query(ForumCreditOperation.exchange)),
      );
      tax = _exchangeTax(exchange);
    }
    if (tax == null && percent != null) {
      final displayed = double.tryParse(percent[1]!.replaceAll(',', '.'));
      if (displayed != null) tax = displayed / 100;
    }
    if (tax == null || !tax.isFinite || tax < 0 || tax >= 1) {
      web.rejected(page.document, 'forum_form_changed');
    }
    final minimumHint = detail.replaceAll(RegExp(r'\d+(?:[.,]\d+)?\s*%'), '');
    final minimum = int.tryParse(
      RegExp(r'-?\d+').firstMatch(minimumHint)?.group(0) ?? '',
    );
    if (minimum == null && transfer)
      web.rejected(page.document, 'forum_form_changed');

    ForumCreditCurrency? currency(int id, double ratio) {
      final label = discuzString(profile.credits[id]?['title']).trim();
      final balance = int.tryParse(
        discuzString(profile.space['extcredits$id']),
      );
      if (id <= 0 || label.isEmpty || balance == null) return null;
      return (id: id, title: label, balance: balance, ratio: ratio);
    }

    final password = readForumField(form.element, 'password', required: true);
    if (password == null || !password.secret)
      web.rejected(page.document, 'forum_form_changed');
    if (transfer) {
      final row = forumText(form.element.querySelector('td.pns'));
      final matches = [
        for (final id in profile.credits.keys)
          if (currency(id, 1) case final credit?)
            if (row.contains(credit.title)) credit,
      ];
      if (matches.length != 1)
        web.rejected(page.document, 'forum_form_changed');
      final amount = readForumField(
        form.element,
        'transferamount',
        required: true,
        numeric: true,
      );
      final recipient = readForumField(form.element, 'to', required: true);
      final message = readForumField(form.element, 'transfermessage');
      if (amount == null || recipient == null)
        web.rejected(page.document, 'forum_form_changed');
      return ForumCreditForm(
        form.action,
        form.hash,
        [recipient, amount, if (message != null) message, password],
        detail: detail,
        operation: operation,
        tax: tax,
        minimum: minimum ?? 0,
        currencies: const {},
        transferCredit: matches.single,
      );
    }

    final all = <int, ForumCreditCurrency>{};
    Map<String, String> options(String id) {
      final choices = <String, String>{};
      for (final option in form.element.querySelectorAll(
        'select#$id option[value]:not([disabled])',
      )) {
        final value = option.attributes['value']!;
        final creditId = int.tryParse(value);
        final ratio = double.tryParse(option.attributes['ratio'] ?? '');
        if (creditId == null || ratio == null || ratio <= 0 || !ratio.isFinite)
          continue;
        final credit = currency(creditId, ratio);
        if (credit != null) {
          all[creditId] = credit;
          choices[value] = forumText(option);
        }
      }
      return choices;
    }

    final from = options('fromcredits_0'), to = options('tocredits');
    final firstTo = to.keys
        .where((id) => from.keys.any((fromId) => fromId != id))
        .firstOrNull;
    final amount = readForumField(
      form.element,
      'exchangeamount',
      required: true,
      numeric: true,
    );
    if (firstTo == null || amount == null)
      web.rejected(page.document, 'forum_form_changed');
    return ForumCreditForm(
      form.action,
      form.hash,
      [
        ForumNativeField(
          'tocredits',
          '',
          value: firstTo,
          choices: to,
          required: true,
        ),
        ForumNativeField(
          'fromcredits',
          '',
          value: from.keys.firstWhere((id) => id != firstTo),
          choices: from,
          required: true,
        ),
        amount,
        password,
      ],
      detail: detail,
      operation: operation,
      tax: tax,
      minimum: minimum ?? 0,
      currencies: all,
      transferCredit: null,
    );
  }

  Future<void> submit(
    ForumCreditForm original,
    Map<String, String> values,
    void Function() requireCurrent,
  ) async {
    final transfer = original.operation == ForumCreditOperation.transfer;
    final before = original.quote(values);
    final fresh = await load(original.operation);
    if (!fresh.matches(original) ||
        fresh.tax != original.tax ||
        fresh.minimum != original.minimum) {
      throw const ForumApiException('forum_form_changed', '', fromForum: true);
    }
    final actual = fresh.quote(values);
    if (actual.debit != before.debit ||
        actual.received != before.received ||
        actual.fee != before.fee ||
        actual.from.id != before.from.id ||
        actual.to.id != before.to.id ||
        actual.from.ratio != before.from.ratio ||
        actual.to.ratio != before.to.ratio ||
        actual.from.title != before.from.title ||
        actual.to.title != before.to.title) {
      throw const ForumApiException('forum_form_changed', '', fromForum: true);
    }
    final body = fresh.body(values);
    final amount = transfer ? 'transferamount' : 'exchangeamount';
    requireCurrent();
    final result = await web.read(
      forumPostAction(fresh.action),
      body: {
        ...body,
        amount: (body[amount] as String).trim(),
        if (transfer) 'to': (body['to'] as String).trim(),
        original.operation.name + 'submit': 'true',
      },
    );
    requireCurrent();
    final profile = await _profile();
    final from = int.tryParse(
      discuzString(profile.space['extcredits' + actual.from.id.toString()]),
    );
    final to = int.tryParse(
      discuzString(profile.space['extcredits' + actual.to.id.toString()]),
    );
    if (from != actual.from.balance - actual.debit ||
        (!transfer && to != actual.to.balance + actual.received)) {
      web.rejected(result.document, 'forum_settings_unconfirmed');
    }
  }
}
