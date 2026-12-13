import 'package:html/dom.dart';

import 'ForumInteractionClient.dart';
import 'discuz_web_client.dart';

String forumText(Element? element) =>
    element?.text.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';

class ForumNativeField {
  const ForumNativeField(
    this.name,
    this.label, {
    this.value = '',
    this.choices = const {},
    this.multiline = false,
    this.secret = false,
    this.required = false,
    this.numeric = false,
    this.allowsCustomValue = false,
    this.maxLength,
  });

  final String name, label, value;
  final Map<String, String> choices;
  final bool multiline, secret, required, numeric, allowsCustomValue;
  final int? maxLength;

  bool accepts(String input) =>
      (!required || input.trim().isNotEmpty) &&
      (allowsCustomValue || choices.isEmpty || choices.containsKey(input));
}

class ForumNativeForm {
  const ForumNativeForm(
    this.action,
    this.hash,
    this.fields, {
    this.detail = '',
  });

  final Uri action;
  final String hash;
  final List<ForumNativeField> fields;
  final String detail;

  Map<String, String> get values => {
    for (final field in fields) field.name: field.value,
  };

  bool matches(ForumNativeForm other) =>
      action == other.action &&
      fields.length == other.fields.length &&
      Iterable<int>.generate(fields.length).every((i) {
        final a = fields[i], b = other.fields[i];
        return a.name == b.name &&
            a.value == b.value &&
            a.allowsCustomValue == b.allowsCustomValue &&
            a.maxLength == b.maxLength &&
            a.choices.length == b.choices.length &&
            a.choices.entries.every((e) => b.choices[e.key] == e.value);
      });

  Map<String, dynamic> body(Map<String, String> values) {
    if (values.length != fields.length ||
        fields.any(
          (f) => !values.containsKey(f.name) || !f.accepts(values[f.name]!),
        )) {
      throw const ForumApiException('forum_form_changed', '', fromForum: true);
    }
    return {'formhash': hash, ...values};
  }
}

typedef ForumFormElement = ({Element element, Uri action, String hash});

ForumFormElement requireForumForm(
  DiscuzWebClient web,
  ForumWebPage page,
  String selector,
  String file,
  Map<String, String> route,
) {
  if (page.document.querySelector('#messagetext') != null) {
    web.rejected(page.document, 'forum_api_unavailable');
  }
  final form = page.document.querySelector(selector);
  final action = web.siteLink(page.uri, form?.attributes['action'], file);
  final hash = form?.querySelector('input[name=formhash]')?.attributes['value'];
  if (DiscuzWebClient.hasCaptcha(form)) {
    throw const ForumApiException(
      'forum_security_challenge',
      '',
      fromForum: true,
    );
  }
  if (form == null ||
      form.attributes['method']?.toLowerCase() != 'post' ||
      action == null ||
      route.entries.any((e) => action.queryParameters[e.key] != e.value) ||
      hash == null ||
      hash.isEmpty) {
    web.rejected(page.document, 'forum_form_changed');
  }
  return (element: form, action: action, hash: hash);
}

Map<String, String> forumSelectOptions(Element select) => {
  for (final option in select.querySelectorAll('option[value]:not([disabled])'))
    if (!(option.parent?.attributes.containsKey('disabled') ?? false))
      option.attributes['value']!: forumText(option),
};

ForumNativeField? readForumField(
  Element form,
  String name, {
  String? label,
  bool required = false,
  bool numeric = false,
  int? maxLength,
}) {
  final control = form.querySelector(
    'input[name="$name"]:not([disabled]), '
    'select[name="$name"]:not([disabled]), textarea[name="$name"]:not([disabled])',
  );
  if (control == null || control.attributes.containsKey('readonly'))
    return null;
  final type = control.attributes['type'];
  final choices = switch (control.localName) {
    'select' => forumSelectOptions(control),
    _ when type == 'radio' => {
      for (final radio in form.querySelectorAll(
        'input[name="$name"]:not([disabled])',
      ))
        if (radio.attributes['value'] case final value?)
          value: forumText(radio.parent),
    },
    _ => const <String, String>{},
  };
  final raw = DiscuzWebClient.formFields(form)[name];
  final title =
      label ?? forumText(forumAncestor(control, 'tr')?.querySelector('th'));
  return ForumNativeField(
    name,
    title.isEmpty ? name : title,
    value: type == 'password'
        ? ''
        : raw is String
        ? raw
        : '',
    choices: choices,
    multiline: control.localName == 'textarea',
    secret: type == 'password',
    required: required,
    numeric: numeric,
    maxLength: maxLength,
  );
}

String forumFormInput(Element element, String name) =>
    element.querySelector('input[name="$name"]')?.attributes['value'] ?? '';

Uri forumPostAction(Uri action) => action.replace(
  queryParameters: {...action.queryParameters, 'mobile': 'no'},
);

Element? forumAncestor(Element element, String tag) {
  for (
    Element? parent = element.parent;
    parent != null;
    parent = parent.parent
  ) {
    if (parent.localName == tag) return parent;
  }
  return null;
}
