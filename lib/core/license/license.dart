import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_config.dart';
import '../update/app_update.dart';
import 'license_code.dart';

/// The `license` part of assets/data/app_config.json (the copy in the public
/// repository wins, so the owner changes these without a new version).
class LicenseConfig {
  /// Off: the app is open for everyone.
  final bool enabled;

  /// Also ask for a code in the Google Play build (Play's rules want its own
  /// billing for paid features, so this stays off there by default).
  final bool play;

  /// Free days from the first start on a phone.
  final int trialDays;

  /// Text on the lock screen when the trial or subscription is over.
  final String message;

  /// Where to buy a code: a wa.me / t.me link, a phone number or any URL.
  final String contact;

  /// Who sells the codes, on the contact button ("م. أحمد حسن").
  final String contactName;

  /// Device numbers that may not use the app.
  final Set<String> blocked;

  /// Device numbers that need no code.
  final Set<String> free;

  /// Device number → codes activated before this time are cancelled.
  final Map<String, DateTime> revoked;

  /// Every code activated before this time is cancelled.
  final DateTime? revokeAllBefore;

  const LicenseConfig({
    this.enabled = false,
    this.play = false,
    this.trialDays = 0,
    this.message = '',
    this.contact = '',
    this.contactName = '',
    this.blocked = const {},
    this.free = const {},
    this.revoked = const {},
    this.revokeAllBefore,
  });

  static Set<String> _devices(Object? v) =>
      v is List ? v.map((e) => LicenseCodes.normalizeDevice('$e')).whereType<String>().toSet() : const {};

  static DateTime? _time(Object? v) => v is String && v.trim().isNotEmpty ? DateTime.tryParse(v.trim()) : null;

  factory LicenseConfig.fromConfig(Map<String, dynamic> j) {
    final l = j['license'];
    if (l is! Map) return const LicenseConfig();
    final revoked = <String, DateTime>{};
    final r = l['revoked'];
    if (r is List) {
      for (final e in r) {
        if (e is! Map) continue;
        final id = LicenseCodes.normalizeDevice('${e['id']}');
        final t = _time(e['before']);
        if (id != null && t != null) revoked[id] = t;
      }
    }
    String text(Object? v) => v is String ? v.trim() : '';
    return LicenseConfig(
      enabled: l['enabled'] == true,
      play: l['play'] == true,
      trialDays: l['trial_days'] is num ? (l['trial_days'] as num).toInt().clamp(0, 3650) : 0,
      message: text(l['message']),
      contact: text(l['contact']),
      contactName: text(l['contact_name']),
      blocked: _devices(l['blocked']),
      free: _devices(l['free']),
      revoked: revoked,
      revokeAllBefore: _time(l['revoke_all_before']),
    );
  }
}

enum LicenseState {
  /// Licensing is off (or this device is in `free`).
  open,

  /// The owner's key is on this phone.
  owner,

  /// A valid code.
  active,

  /// Free days left.
  trial,

  /// Locked until a code is entered.
  needCode,

  /// Locked: the device is blocked.
  blocked,
}

class LicenseStatus {
  final LicenseState state;
  final String device;
  final LicenseConfig config;

  /// The stored code (also when licensing is off), null when none is valid.
  final LicenseCode? code;

  /// A code that ran out (state [LicenseState.needCode]).
  final LicenseCode? expired;

  /// Whole days left of the trial.
  final int trialDaysLeft;

  /// The stored code was cancelled by `revoked` / `revoke_all_before`.
  final bool revoked;

  const LicenseStatus(this.state, this.device, this.config,
      {this.code, this.expired, this.trialDaysLeft = 0, this.revoked = false});

  bool get locked => state == LicenseState.needCode || state == LicenseState.blocked;
}

/// What the app may do, from the config, the device and the stored code.
/// Pure, so the rules are tested without a phone.
LicenseStatus evaluateLicense({
  required LicenseConfig config,
  required String device,
  required DateTime now,
  required DateTime firstRun,
  LicenseCode? code,
  DateTime? activatedAt,
  bool owner = false,
  bool playBuild = false,
}) {
  if (owner) return LicenseStatus(LicenseState.owner, device, config, code: code);
  if (config.blocked.contains(device)) return LicenseStatus(LicenseState.blocked, device, config);

  var revoked = false;
  if (code != null && activatedAt != null) {
    final before = config.revoked[device];
    final all = config.revokeAllBefore;
    if ((before != null && activatedAt.isBefore(before)) || (all != null && activatedAt.isBefore(all))) {
      revoked = true;
      code = null;
    }
  }
  final valid = code != null && code.validAt(now) ? code : null;

  if (!config.enabled || (playBuild && !config.play) || config.free.contains(device)) {
    return LicenseStatus(LicenseState.open, device, config, code: valid, revoked: revoked);
  }
  if (valid != null) return LicenseStatus(LicenseState.active, device, config, code: valid);

  final left = firstRun.add(Duration(days: config.trialDays)).difference(now);
  if (left > Duration.zero) {
    return LicenseStatus(LicenseState.trial, device, config,
        trialDaysLeft: (left.inMinutes / (24 * 60)).ceil(), revoked: revoked);
  }
  return LicenseStatus(LicenseState.needCode, device, config, expired: code, revoked: revoked);
}

/// One code the owner made on this phone.
class IssuedCode {
  final String device;
  final LicensePlan plan;
  final DateTime made;
  final DateTime? expires;
  final String code;

  const IssuedCode(this.device, this.plan, this.made, this.expires, this.code);

  Map<String, Object?> toJson() => {
        'd': device,
        'p': plan.letter,
        'm': made.toIso8601String(),
        'e': expires?.toIso8601String(),
        'c': code,
      };

  static IssuedCode? fromJson(Object? j) {
    if (j is! Map) return null;
    final plan = LicensePlan.ofLetter('${j['p']}');
    final made = DateTime.tryParse('${j['m']}');
    if (plan == null || made == null) return null;
    return IssuedCode('${j['d']}', plan, made, j['e'] == null ? null : DateTime.tryParse('${j['e']}'), '${j['c']}');
  }
}

/// The phone's side: device number, stored code, trusted clock, owner key.
class License {
  License._();

  static const String _kCode = 'license_code';
  static const String _kActivated = 'license_activated_at';
  static const String _kFirstRun = 'license_first_run';
  static const String _kLastSeen = 'license_last_seen';
  static const String _kRandomId = 'license_random_id';
  static const String _kOwner = 'license_owner_key';
  static const String _kIssued = 'license_issued';

  static const MethodChannel _channel = MethodChannel('arzoqi/integrity');

  /// The last status, for the gate and the More tab.
  static final ValueNotifier<LicenseStatus?> current = ValueNotifier(null);

  static String? _device;

  /// This phone's number ("K3ZA-BZPW"), from ANDROID_ID (kept across
  /// reinstalls); a random id kept by the app when there is none.
  static Future<String> device() async {
    if (_device != null) return _device!;
    String? id;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        id = await _channel.invokeMethod<String>('androidId');
      } catch (_) {}
    }
    if (id == null || id.isEmpty) {
      final p = await SharedPreferences.getInstance();
      id = p.getString(_kRandomId);
      if (id == null) {
        final r = Random.secure();
        id = List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
        await p.setString(_kRandomId, id);
      }
    }
    return _device = LicenseCodes.deviceNumber(id);
  }

  /// A clock that never goes back: turning the phone's date back does not
  /// stretch a trial or a code. [server] (the time a web server answered
  /// with) moves it forward too.
  static Future<DateTime> trustedNow({DateTime? server}) async {
    final p = await SharedPreferences.getInstance();
    var t = DateTime.now().toUtc().millisecondsSinceEpoch;
    final seen = p.getInt(_kLastSeen) ?? 0;
    if (server != null) t = max(t, server.toUtc().millisecondsSinceEpoch);
    if (t > seen) {
      await p.setInt(_kLastSeen, t);
    } else {
      t = seen;
    }
    return DateTime.fromMillisecondsSinceEpoch(t, isUtc: true);
  }

  static Future<DateTime> _firstRun(SharedPreferences p, DateTime now) async {
    final f = p.getInt(_kFirstRun);
    if (f != null) return DateTime.fromMillisecondsSinceEpoch(f, isUtc: true);
    await p.setInt(_kFirstRun, now.millisecondsSinceEpoch);
    return now;
  }

  /// The status with the saved config; when [online], again with the config
  /// online and the server's clock. Updates [current].
  static Future<LicenseStatus> refresh({bool online = false}) async {
    var status = await _evaluate(await AppConfig.local(), null);
    current.value = status;
    if (online) {
      final r = await AppConfig.online(again: true);
      if (r != null) {
        status = await _evaluate(r.json, r.serverTime);
        current.value = status;
      }
    }
    return status;
  }

  static Future<LicenseStatus> _evaluate(Map<String, dynamic> json, DateTime? server) async {
    final p = await SharedPreferences.getInstance();
    final device = await License.device();
    final now = await trustedNow(server: server);
    final first = await _firstRun(p, now);
    final stored = p.getString(_kCode);
    final code = stored == null ? null : LicenseCodes.verify(stored, device);
    final at = p.getInt(_kActivated);
    final s = evaluateLicense(
      config: LicenseConfig.fromConfig(json),
      device: device,
      now: now,
      firstRun: first,
      code: code,
      activatedAt: at == null ? null : DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
      owner: await ownerKey() != null,
      playBuild: AppUpdate.fromPlayStore,
    );
    if (s.revoked) {
      await p.remove(_kCode);
      await p.remove(_kActivated);
    }
    return s;
  }

  /// Stores [text] when it is a code for this phone that has not run out.
  /// A code that ends sooner than the stored one does not replace it.
  static Future<String?> activate(String text) async {
    final device = await License.device();
    final code = LicenseCodes.verify(text, device);
    if (code == null) {
      return LicenseCodes.clean(text).length < 20
          ? 'الكود ناقص. انسخه كله زي ما وصلك.'
          : 'الكود ده مش صحيح أو مش لرقم الجهاز ده ($device).';
    }
    final now = await trustedNow();
    if (!code.validAt(now)) return 'الكود ده مدته خلصت. اطلب كود جديد.';
    final p = await SharedPreferences.getInstance();
    final old = p.getString(_kCode);
    final oldCode = old == null ? null : LicenseCodes.verify(old, device);
    final keepOld = oldCode != null &&
        oldCode.validAt(now) &&
        (oldCode.lifetime || (!code.lifetime && !code.expires!.isAfter(oldCode.expires!)));
    if (!keepOld) {
      await p.setString(_kCode, code.text);
      await p.setInt(_kActivated, now.millisecondsSinceEpoch);
    }
    await refresh();
    return null;
  }

  // ---------------- owner ----------------

  /// The owner's private key saved on this phone (only after importing the
  /// key file), checked against the app's public key.
  static Future<BigInt?> ownerKey() async {
    final p = await SharedPreferences.getInstance();
    final hex = p.getString(_kOwner);
    if (hex == null) return null;
    final d = BigInt.tryParse(hex, radix: 16);
    return d != null && LicenseCodes.matches(d) ? d : null;
  }

  /// Saves the owner's key from its file; false when it is not the app's key.
  static Future<bool> importOwnerKey(List<int> file) async {
    final d = LicenseCodes.privateKeyFrom(file);
    if (d == null) return false;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kOwner, d.toRadixString(16));
    await refresh();
    return true;
  }

  static Future<void> removeOwnerKey() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_kOwner);
    await refresh();
  }

  /// Makes a code with the owner's key and keeps it in [issued].
  static Future<IssuedCode> issue(String device, LicensePlan plan, {int days = 0}) async {
    final d = await ownerKey();
    if (d == null) throw StateError('no owner key');
    final now = DateTime.now().toUtc();
    final text = LicenseCodes.sign(d, device, plan, now, days: days);
    final code = LicenseCodes.verify(text, device)!;
    final item = IssuedCode(LicenseCodes.normalizeDevice(device)!, plan, now, code.expires, text);
    final p = await SharedPreferences.getInstance();
    final list = [item, ...await issued()].take(200).map((e) => e.toJson()).toList();
    await p.setString(_kIssued, jsonEncode(list));
    return item;
  }

  /// Codes made on this phone, newest first.
  static Future<List<IssuedCode>> issued() async {
    final p = await SharedPreferences.getInstance();
    try {
      final j = jsonDecode(p.getString(_kIssued) ?? '[]');
      return (j as List).map(IssuedCode.fromJson).whereType<IssuedCode>().toList();
    } catch (_) {
      return [];
    }
  }
}
