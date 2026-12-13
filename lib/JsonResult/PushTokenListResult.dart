import 'package:discuz_flutter/converter/SecondToDateTimeConverter.dart';
import 'package:discuz_flutter/converter/StringToBoolConverter.dart';
import 'package:discuz_flutter/converter/StringToIntConverter.dart';
import 'package:json_annotation/json_annotation.dart';

import '../utility/discuz_json.dart';

part 'PushTokenListResult.g.dart';

@JsonSerializable()
class PushTokenListResult {
  String result = "";
  int maxToken = 5;
  String formhash = "";
  List<PushToken> list = [];

  PushTokenListResult();

  factory PushTokenListResult.fromJson(Map<String, dynamic> json) {
    final rows = json['list'];
    // An unrecognised plugin response must not authorize token registration.
    if (rows is! List && rows is! Map) {
      throw const FormatException('Missing device list');
    }
    return _$PushTokenListResultFromJson({
      ...json,
      'result': discuzString(json['result']),
      'formhash': discuzString(json['formhash']),
      'maxToken': int.tryParse(discuzString(json['maxToken'])) ?? 5,
      'list': rows is Map ? rows.values.toList() : rows,
    });
  }
  Map<String, dynamic> toJson() => _$PushTokenListResultToJson(this);
}

@JsonSerializable()
class PushToken {
  @StringToIntConverter()
  int id = 0;
  @StringToIntConverter()
  int uid = 0;
  String username = "";
  String token = "";
  @StringToBoolConverter()
  bool allowPush = true;
  String deviceName = "";
  @SecondToDateTimeConverter()
  DateTime updateAt = DateTime.now();
  String channel = "";

  PushToken();

  factory PushToken.fromJson(Map<String, dynamic> json) => _$PushTokenFromJson({
    ...json,
    for (final field in ['username', 'deviceName', 'channel'])
      field: discuzString(json[field]),
  });
  Map<String, dynamic> toJson() => _$PushTokenToJson(this);
}

@JsonSerializable()
class PostTokenResult {
  String result = "";
  String formhash = "";

  PostTokenResult();

  factory PostTokenResult.fromJson(Map<String, dynamic> json) =>
      _$PostTokenResultFromJson({
        ...json,
        'formhash': discuzString(json['formhash']),
      });
  Map<String, dynamic> toJson() => _$PostTokenResultToJson(this);
}
