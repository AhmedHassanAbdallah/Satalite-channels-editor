import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:arzoqi_sat/core/data/app_config.dart';

void main() {
  test('the home banner comes from app_config.json', () {
    final shipped = jsonDecode(File('assets/data/app_config.json').readAsStringSync()) as Map<String, dynamic>;
    expect(AppBanner.fromConfig(shipped), isNull, reason: 'empty text: no banner');
    final b = AppBanner.fromConfig({
      'banner': {'text': '  ملفات   جديدة ', 'sub': 'x' * 300}
    })!;
    expect(b.text, 'ملفات جديدة');
    expect(b.sub.length, AppBanner.maxLength);
    expect(AppBanner.fromConfig({'banner': 'text'}), isNull);
  });
}
