import 'package:arzoqi_sat/core/security/app_integrity.dart';
import 'package:arzoqi_sat/ui/integrity_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const play = 'AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99:AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99';

  test('the upload key and the package name make a genuine copy', () {
    final accepted = AppIntegrity.acceptedCerts(playCert: '', playBuild: false);
    expect(accepted, {AppIntegrity.uploadCert});
    expect(
        AppIntegrity.isGenuine('com.arzoqi.sat', [AppIntegrity.uploadCert.toLowerCase()], accepted: accepted), isTrue);
    expect(AppIntegrity.isGenuine('com.arzoqi.sat', ['00' * 32], accepted: accepted), isFalse,
        reason: 're-signed with another key');
    expect(AppIntegrity.isGenuine('com.copy.sat', [AppIntegrity.uploadCert], accepted: accepted), isFalse,
        reason: 'another package name');
  });

  test("the Play build accepts Google's key, or checks only the package without it", () {
    final withKey = AppIntegrity.acceptedCerts(playCert: play, playBuild: true);
    expect(withKey, {AppIntegrity.normalize(play)});
    expect(AppIntegrity.isGenuine('com.arzoqi.sat', [AppIntegrity.normalize(play)], accepted: withKey), isTrue);
    expect(AppIntegrity.isGenuine('com.arzoqi.sat', [AppIntegrity.uploadCert], accepted: withKey), isFalse);

    final noKey = AppIntegrity.acceptedCerts(playCert: '', playBuild: true);
    expect(noKey, isEmpty);
    expect(AppIntegrity.isGenuine('com.arzoqi.sat', ['00' * 32], accepted: noKey), isTrue);
    expect(AppIntegrity.isGenuine('com.copy.sat', ['00' * 32], accepted: noKey), isFalse);

    expect(AppIntegrity.acceptedCerts(playCert: play, playBuild: false), hasLength(2),
        reason: 'the GitHub APK also opens when Play key is known');
  });

  test('the upload certificate is a SHA-256', () {
    expect(AppIntegrity.uploadCert, matches(RegExp(r'^[0-9A-F]{64}$')));
    expect(AppIntegrity.enforced, isFalse, reason: 'only CI release builds check');
  });

  testWidgets('a changed copy shows only the original-app screen', (t) async {
    await t.pumpWidget(MaterialApp(
      home: IntegrityGate(check: () async => false, child: const Text('التطبيق')),
    ));
    await t.pump();
    expect(find.text('التطبيق'), findsNothing);
    expect(find.text('النسخة دي مش أرزقي سات الأصلي'), findsOneWidget);
    expect(find.text('نزّل النسخة الأصلية'), findsOneWidget);
  });

  testWidgets('the original app opens normally', (t) async {
    await t.pumpWidget(MaterialApp(
      home: IntegrityGate(check: () async => true, child: const Text('التطبيق')),
    ));
    await t.pump();
    expect(find.text('التطبيق'), findsOneWidget);
  });
}
