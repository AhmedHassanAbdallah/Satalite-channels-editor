import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:arzoqi_sat/core/license/license.dart';
import 'package:arzoqi_sat/core/license/license_code.dart';
import 'package:arzoqi_sat/ui/license_screen.dart';
import 'package:flutter/material.dart';

// A key made for these tests only (the app's own key is not in the repository).
const _testPem = '''-----BEGIN PRIVATE KEY-----
MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgO0sqqScdqfztkHnX
iOG9L7UMb0dTxBkky0m14Xv0PfqhRANCAARFfbPitk+yANj7wJNLs8t2z9iE0k0D
HWo2n/G67Js0Q9UDguxvhMAPJkHq11wossB+NO9HSaWCUjVcbk4PgIlv
-----END PRIVATE KEY-----
''';
const _testPub = 'BEV9s+K2T7IA2PvAk0uzy3bP2ITSTQMdajaf8brsmzRD1QOC7G+EwA8mQerXXCiywH4070dJpYJSNVxuTg+AiW8=';

// Made by tool/license_code.py with the test key (monthly at 1765000000 s, lifetime).
const _pyMonthly =
    'MAADX35U2B7X56VHOREZO44RCHGM5I34KVIRMJ5D7FQ2Z6B5D6FYDNHHYBNOTRXPN6AOMSXYHIVSIWDPQJZCHBHWEZXI3QM2C4S2GPMKVD2FLK';
const _pyLifetime =
    'L777777YYCRLVP7F5TCNKQM5YUMQROPLHATW657OKSGR5MWIC5XRVKM7ZUIXA7G3VXTQBS2RP6OVJ37CM6GUICZORMHQGF4JDHWFEPFMHJAAHO';

void main() {
  const dev = 'K3ZA-BZPW';

  test('codes made by the Python tool open in the app', () {
    final m = LicenseCodes.verify(_pyMonthly, dev, key: _testPub)!;
    expect(m.plan, LicensePlan.month);
    expect(m.expires, DateTime.utc(2025, 12, 6, 6).add(const Duration(days: 30)));
    final l = LicenseCodes.verify('l777 777yy-${_pyLifetime.substring(9).toLowerCase()}', 'k3zabzpw', key: _testPub)!;
    expect(l.lifetime, isTrue);
    // Another device, the app's key, a changed letter or end time: refused.
    expect(LicenseCodes.verify(_pyMonthly, 'K3ZA-BZPQ', key: _testPub), isNull);
    expect(LicenseCodes.verify(_pyMonthly, dev), isNull);
    expect(LicenseCodes.verify('Y${_pyMonthly.substring(1)}', dev, key: _testPub), isNull);
    expect(LicenseCodes.verify('MAADX45${_pyMonthly.substring(7)}', dev, key: _testPub), isNull);
    expect(LicenseCodes.verify(_pyMonthly.substring(0, 60), dev, key: _testPub), isNull);
  });

  test('the owner key signs codes for every plan', () {
    final d = LicenseCodes.privateKeyFrom(utf8.encode(_testPem), key: _testPub)!;
    expect(LicenseCodes.privateKeyFrom(utf8.encode(_testPem)), isNull, reason: 'not the app key');
    final now = DateTime.utc(2026, 12, 6, 10, 20);
    for (final p in LicensePlan.values) {
      final code = LicenseCodes.sign(d, dev, p, now, days: 45);
      final c = LicenseCodes.verify(code, dev, key: _testPub)!;
      expect(c.plan, p);
      final days = p == LicensePlan.days ? 45 : p.span;
      expect(c.expires, days < 0 ? isNull : DateTime.utc(2026, 12, 6, 11).add(Duration(days: days)));
      expect(LicenseCodes.verify(code, 'AAAA-AAAA', key: _testPub), isNull);
    }
    final day = LicenseCodes.verify(LicenseCodes.sign(d, dev, LicensePlan.day, now), dev, key: _testPub)!;
    expect(day.validAt(now.add(const Duration(hours: 24))), isTrue);
    expect(day.validAt(now.add(const Duration(hours: 25))), isFalse);
  });

  test('device numbers', () {
    final n = LicenseCodes.deviceNumber('9774d56d682e549c');
    expect(n, matches(RegExp(r'^[A-Z2-7]{4}-[A-Z2-7]{4}$')));
    expect(LicenseCodes.deviceNumber('9774d56d682e549c'), n);
    expect(LicenseCodes.normalizeDevice(' k3za bzpw '), dev);
    expect(LicenseCodes.normalizeDevice('K3ZA-BZP0'), isNull);
    expect(LicenseCodes.normalizeDevice('K3ZA-BZP'), isNull);
  });

  group('rules', () {
    final first = DateTime.utc(2025, 12, 1);
    final code = LicenseCodes.verify(_pyMonthly, dev, key: _testPub)!; // ends 2026-01-05 06:00 UTC
    LicenseStatus eval(Map<String, dynamic> license, DateTime now, {LicenseCode? c, DateTime? at, bool play = false}) =>
        evaluateLicense(
          config: LicenseConfig.fromConfig({'license': license}),
          device: dev,
          now: now,
          firstRun: first,
          code: c,
          activatedAt: at,
          playBuild: play,
        );

    test('off, trial, locked, active, expired', () {
      expect(eval({}, DateTime.utc(2030)).state, LicenseState.open);
      final on = {'enabled': true, 'trial_days': 7};
      final t = eval(on, DateTime.utc(2025, 12, 3, 12));
      expect(t.state, LicenseState.trial);
      expect(t.trialDaysLeft, 5);
      expect(eval(on, DateTime.utc(2026, 12, 8)).state, LicenseState.needCode);
      expect(eval(on, DateTime.utc(2026, 1, 1), c: code, at: DateTime.utc(2025, 12, 7)).state, LicenseState.active);
      final over = eval(on, DateTime.utc(2026, 12, 8), c: code, at: DateTime.utc(2025, 12, 7));
      expect(over.state, LicenseState.needCode);
      expect(over.expired, code);
      expect(over.locked, isTrue);
      // The Play build asks only when the config says so.
      expect(eval(on, DateTime.utc(2026, 12, 8), play: true).state, LicenseState.open);
      expect(eval({...on, 'play': true}, DateTime.utc(2026, 12, 8), play: true).state, LicenseState.needCode);
    });

    test('blocked, free and revoked devices', () {
      final on = {'enabled': true};
      expect(
          eval({
            ...on,
            'blocked': ['k3zabzpw']
          }, DateTime.utc(2026, 1, 1), c: code)
              .state,
          LicenseState.blocked);
      expect(
          eval({
            ...on,
            'free': [dev]
          }, DateTime.utc(2027))
              .state,
          LicenseState.open);
      final r = eval({
        ...on,
        'revoked': [
          {'id': dev, 'before': '2025-12-10'}
        ]
      }, DateTime.utc(2026, 1, 1), c: code, at: DateTime.utc(2025, 12, 7));
      expect(r.state, LicenseState.needCode);
      expect(r.revoked, isTrue);
      // A code activated after the date stays.
      expect(
          eval({...on, 'revoke_all_before': '2025-12-10'}, DateTime.utc(2026, 1, 1),
                  c: code, at: DateTime.utc(2025, 12, 11))
              .state,
          LicenseState.active);
    });

    test('the shipped config', () {
      final j = jsonDecode(File('assets/data/app_config.json').readAsStringSync()) as Map<String, dynamic>;
      final c = LicenseConfig.fromConfig(j);
      expect(c.enabled, isTrue);
      expect(c.trialDays, greaterThan(0));
      expect(c.play, isFalse);
    });
  });

  testWidgets('the lock panel shows the device number and the code field', (tester) async {
    for (final s in [
      const LicenseStatus(LicenseState.needCode, dev,
          LicenseConfig(enabled: true, contact: '+201015421255', contactName: 'م. أحمد حسن')),
      const LicenseStatus(LicenseState.trial, dev, LicenseConfig(enabled: true), trialDaysLeft: 3),
      const LicenseStatus(LicenseState.blocked, dev, LicenseConfig(enabled: true)),
    ]) {
      License.current.value = s;
      await tester.pumpWidget(const MaterialApp(home: LicenseScreen()));
      expect(find.text(dev), findsOneWidget);
      expect(find.text('فعّل'), s.state == LicenseState.blocked ? findsNothing : findsOneWidget);
      if (s.config.contact.isNotEmpty) expect(find.text('اطلب كود من م. أحمد حسن'), findsOneWidget);
    }
    expect(find.text('اطلب كود من المطوّر'), findsNothing);
  });
}
