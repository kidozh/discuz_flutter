import 'package:flutter_test/flutter_test.dart';
import 'package:discuz_flutter/client/ForumInteractionClient.dart';

void main() {
  const json = '{"Message":{"messageval":"thread_rate_succeed"}}';
  for (final response in [
    json,
    '\uFEFF$json',
    '<?xml version="1.0"?><root><![CDATA[$json]]></root>',
  ]) {
    test('accepts explicit success in a supported response envelope', () {
      ForumReply.decode(response).requireSuccess({'thread_rate_succeed'});
    });
  }
  for (final entry in {
    '': 'empty_response',
    '<html>thread_rate_succeed</html>': 'unexpected_markup_response',
    '<root><![CDATA[<script>success()</script>]]></root>':
        'unexpected_markup_response',
    '{broken': 'invalid_response_format',
  }.entries) {
    test('does not treat ${entry.value} as success', () {
      expect(
        () => ForumReply.decode(entry.key),
        throwsA(
          isA<ForumApiException>().having((e) => e.code, 'code', entry.value),
        ),
      );
    });
  }
  test('keeps rejection inside AJAX envelope', () {
    final reply = ForumReply.decode(
      '<root><![CDATA[{"Message":{"messageval":"thread_rate_ctrl","messagestr":"额度不足"}}]]></root>',
    );
    expect(
      () => reply.requireSuccess({'thread_rate_succeed'}),
      throwsA(
        isA<ForumApiException>().having((e) => e.message, 'message', '额度不足'),
      ),
    );
  });

  test('reads a forum HTML error inside the XML envelope', () {
    const payload = '''<?xml version="1.0" encoding="utf-8"?>
<root><![CDATA[
<div class="alert_error">抱歉，您没有权限使用管理功能<script>errorhandle_()</script></div>
]]></root>''';
    final failure = ForumReply.tryServerError(payload);
    expect(failure?.code, 'forum_web_message');
    expect(failure?.fromForum, isTrue);
    expect(failure?.message, '抱歉，您没有权限使用管理功能');
    expect(() => ForumReply.decode(payload), throwsA(isA<ForumApiException>()));
  });
}
