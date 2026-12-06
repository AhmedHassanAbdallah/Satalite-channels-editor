import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:pointycastle/export.dart';

/// A subscription length the owner picks when making a code.
enum LicensePlan {
  day('D', 'يوم', 1),
  week('W', 'أسبوع', 7),
  month('M', 'شهر', 30),
  quarter('Q', '3 شهور', 91),
  half('H', '6 شهور', 182),
  year('Y', 'سنة', 365),
  lifetime('L', 'مدى الحياة', -1),
  days('C', 'عدد أيام', 0);

  final String letter;
  final String label;

  /// Days the code lasts from the moment it is made (-1 lifetime, 0 chosen
  /// by the owner).
  final int span;

  const LicensePlan(this.letter, this.label, this.span);

  static LicensePlan? ofLetter(String l) {
    for (final p in values) {
      if (p.letter == l) return p;
    }
    return null;
  }

  /// "اشتراك شهري" and so on.
  String get title => switch (this) {
        day => 'اشتراك يومي',
        week => 'اشتراك أسبوعي',
        month => 'اشتراك شهري',
        quarter => 'اشتراك 3 شهور',
        half => 'اشتراك 6 شهور',
        year => 'اشتراك سنوي',
        lifetime => 'مدى الحياة',
        days => 'اشتراك بالأيام',
      };
}

/// A code that passed the signature check.
class LicenseCode {
  final LicensePlan plan;

  /// End of the subscription (UTC), null for lifetime.
  final DateTime? expires;

  /// The code as stored (upper case, no spaces).
  final String text;

  const LicenseCode(this.plan, this.expires, this.text);

  bool get lifetime => expires == null;

  bool validAt(DateTime now) => expires == null || now.isBefore(expires!);
}

/// Activation codes: one device, one end time, signed with the owner's
/// private ECDSA P-256 key and checked here with the public half, so a code
/// works on its device only and nobody else can make one.
///
/// Code = plan letter + base32(u32 BE end time in hours since 1970 UTC
/// [0xFFFFFFFF lifetime] + signature r‖s [64 bytes]); the signed text is
/// `ARZOQI1|<device>|<letter>|<hours>` (`tool/license_code.py` makes the
/// same codes).
class LicenseCodes {
  LicenseCodes._();

  /// Public half of the owner's key (uncompressed point). The private half is
  /// kept by the owner only (store/PUBLISHING.md), never in the app or the
  /// repositories.
  static const String publicKey =
      'BGIf7tpNh0QcPLfANuGJz8ZURUZUnPfILR/UDjpZYE+VGTFtS5ikQFN76Ov91XNPWYpPmNeQjhCtlv8z+H2Q+J8=';

  static const String _b32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  static const int _lifetime = 0xFFFFFFFF;

  static final ECDomainParameters _curve = ECCurve_secp256r1();

  // ---------------- device number ----------------

  /// The device number shown to the user ("K3ZA-BZPW"): 5 bytes of a hash
  /// of the phone's id, so it says nothing about the phone itself.
  static String deviceNumber(String phoneId) {
    final h = crypto.sha256.convert(utf8.encode('arzoqi-device:$phoneId')).bytes;
    final s = base32(h.sublist(0, 5));
    return '${s.substring(0, 4)}-${s.substring(4)}';
  }

  /// "k3za bzpw" → "K3ZA-BZPW"; null when it is not 8 base32 letters.
  static String? normalizeDevice(String text) {
    final s = text.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (s.length != 8 || unbase32(s) == null) return null;
    return '${s.substring(0, 4)}-${s.substring(4)}';
  }

  // ---------------- base32 ----------------

  static String base32(List<int> data) {
    final sb = StringBuffer();
    var buf = 0, bits = 0;
    for (final b in data) {
      buf = ((buf << 8) | (b & 255)) & 0xFFFF;
      bits += 8;
      while (bits >= 5) {
        sb.write(_b32[(buf >> (bits - 5)) & 31]);
        bits -= 5;
      }
    }
    if (bits > 0) sb.write(_b32[(buf << (5 - bits)) & 31]);
    return sb.toString();
  }

  static Uint8List? unbase32(String s) {
    final out = BytesBuilder();
    var buf = 0, bits = 0;
    for (final ch in s.split('')) {
      final v = _b32.indexOf(ch);
      if (v < 0) return null;
      buf = ((buf << 5) | v) & 0xFFFF;
      bits += 5;
      if (bits >= 8) {
        out.addByte((buf >> (bits - 8)) & 255);
        bits -= 8;
      }
    }
    return out.toBytes();
  }

  // ---------------- codes ----------------

  /// Upper case without spaces, dashes or line breaks.
  static String clean(String code) => code.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  static Uint8List _message(String device, String letter, int hours) =>
      Uint8List.fromList(utf8.encode('ARZOQI1|${normalizeDevice(device)}|$letter|$hours'));

  /// The code when it is signed by the owner for [device], else null (an
  /// expired code is returned too: check [LicenseCode.validAt]).
  static LicenseCode? verify(String code, String device, {String key = publicKey}) {
    try {
      final c = clean(code);
      final plan = c.isEmpty ? null : LicensePlan.ofLetter(c[0]);
      if (plan == null || normalizeDevice(device) == null) return null;
      final body = unbase32(c.substring(1));
      if (body == null || body.length != 68) return null;
      final hours = ByteData.sublistView(body).getUint32(0);
      final pub = ECPublicKey(_curve.curve.decodePoint(base64.decode(key)), _curve);
      final signer = ECDSASigner(SHA256Digest())..init(false, PublicKeyParameter<ECPublicKey>(pub));
      final sig = ECSignature(_int(body.sublist(4, 36)), _int(body.sublist(36, 68)));
      if (!signer.verifySignature(_message(device, plan.letter, hours), sig)) return null;
      final expires = hours == _lifetime ? null : DateTime.fromMillisecondsSinceEpoch(hours * 3600000, isUtc: true);
      return LicenseCode(plan, expires, c);
    } catch (_) {
      return null;
    }
  }

  /// End time in whole hours for a code made at [now] (rounded up).
  static int endHours(LicensePlan plan, DateTime now, {int days = 0}) {
    final span = plan == LicensePlan.days ? days : plan.span;
    if (span < 0) return _lifetime;
    final start = (now.millisecondsSinceEpoch + 3599999) ~/ 3600000;
    return start + span * 24;
  }

  /// A code for [device] signed with the private scalar [d] (the owner's
  /// phone or tool only).
  static String sign(BigInt d, String device, LicensePlan plan, DateTime now, {int days = 0}) {
    if (normalizeDevice(device) == null) throw ArgumentError('device');
    if (plan == LicensePlan.days && days < 1) throw ArgumentError('days');
    final hours = endHours(plan, now, days: days);
    final signer = ECDSASigner(SHA256Digest(), HMac(SHA256Digest(), 64))
      ..init(true, PrivateKeyParameter<ECPrivateKey>(ECPrivateKey(d, _curve)));
    final sig = signer.generateSignature(_message(device, plan.letter, hours)) as ECSignature;
    final body = Uint8List(68);
    ByteData.sublistView(body).setUint32(0, hours);
    body.setAll(4, _bytes(sig.r));
    body.setAll(36, _bytes(sig.s));
    return plan.letter + base32(body);
  }

  // ---------------- the owner's key ----------------

  /// The private scalar of a P-256 key file (PKCS#8 or SEC1, PEM or DER)
  /// when it is the half of [key]; null otherwise.
  static BigInt? privateKeyFrom(List<int> file, {String key = publicKey}) {
    try {
      var der = file;
      final text = latin1.decode(file);
      if (text.contains('-----BEGIN')) {
        final b64 = text.split('\n').where((l) => !l.startsWith('-----')).join().replaceAll(RegExp(r'\s'), '');
        der = base64.decode(b64);
      }
      // ECPrivateKey ::= SEQUENCE { version 1, privateKey OCTET STRING (32) ... }
      const mark = [0x02, 0x01, 0x01, 0x04, 0x20];
      for (var i = 0; i + mark.length + 32 <= der.length; i++) {
        var hit = true;
        for (var j = 0; j < mark.length && hit; j++) {
          hit = der[i + j] == mark[j];
        }
        if (!hit) continue;
        final d = _int(der.sublist(i + mark.length, i + mark.length + 32));
        return matches(d, key: key) ? d : null;
      }
    } catch (_) {}
    return null;
  }

  /// Whether [d] is the private half of [key].
  static bool matches(BigInt d, {String key = publicKey}) {
    final q = (_curve.G * d)!;
    return base64.encode(q.getEncoded(false)) == key;
  }

  static BigInt _int(List<int> b) {
    var v = BigInt.zero;
    for (final x in b) {
      v = (v << 8) | BigInt.from(x);
    }
    return v;
  }

  static List<int> _bytes(BigInt v) {
    final out = List<int>.filled(32, 0);
    for (var i = 31; i >= 0; i--) {
      out[i] = (v & BigInt.from(255)).toInt();
      v = v >> 8;
    }
    return out;
  }
}
