import 'dart:io' show gzip;
import 'dart:typed_data';

/// Reads the channel list out of a full SPI flash read of a Sunplus DK
/// receiver (the 4 MB "dump" made with a CH341A programmer) and builds a
/// normal db15 file from it, which the db15 plugin then opens and checks.
///
/// Layout, found by signatures only (documented and checked on a real
/// 4 MiB 1506F dump): a block on a 0x1000 boundary starts with EF BE AD DE,
/// then 4 zero bytes, and holds the counts at +16 transponders, +20 TV,
/// +24 radio, +28 satellites, then the 36-byte satellite records at +32.
/// Two gzip blobs, each behind a 4-byte little-endian length, hold the
/// transponder table (36-byte records) and the channel table (records of the
/// database's own size). Channels sit in storage slots; the order lists,
/// pairs of (slot, tag) with tag 0x0102 for TV and 0x0202 for radio, give
/// the order the receiver shows.
class SunplusFlashDump {
  SunplusFlashDump._();

  static const _step = 0x1000;
  static const _sat = 36, _tp = 36;
  static const _tvTag = 0x0102, _radioTag = 0x0202;
  static const _marker = 0xDEADBEEF;
  static const _maxBlob = 8 << 20;
  static const _sizes = [92, 96, 100, 104, 108, 112, 116, 120, 124, 128, 132, 136, 140];

  static int _u16(Uint8List b, int o) => b[o] | (b[o + 1] << 8);
  static int _u32(Uint8List b, int o) => _u16(b, o) | (_u16(b, o + 2) << 16);

  static int _findStore(Uint8List f) {
    for (var at = 0; at + 64 <= f.length; at += _step) {
      if (_u32(f, at) != _marker || _u32(f, at + 4) != 0) continue;
      final sats = _u32(f, at + 28);
      if (sats > 0 && sats < 200) return at;
    }
    return -1;
  }

  /// Whether [f] looks like a flash read holding a channel store.
  static bool looks(Uint8List f) =>
      f.length >= 0x2000 && !(f[0] == 0x64 && f[1] == 0x62 && f[2] == 0x31 && f[3] == 0x35) && _findStore(f) >= 0;

  /// The channel store as db15 file bytes. Throws [FormatException] with an
  /// Arabic message when a piece is missing.
  static Uint8List toDb15(Uint8List f) {
    final store = _findStore(f);
    if (store < 0) throw const FormatException('مالقيناش قنوات محفوظة جوه نسخة الفلاش');
    final tps = _u32(f, store + 16), tvn = _u32(f, store + 20);
    final rn = _u32(f, store + 24), sn = _u32(f, store + 28);
    if (tps > 10000 || tvn > 20000 || rn > 20000 || sn < 1 || sn > 200) {
      throw const FormatException('أعداد القنوات جوه نسخة الفلاش مش منطقية');
    }
    if (store + 32 + sn * _sat > f.length) throw const FormatException('نسخة الفلاش أقصر من جدول الأقمار');

    Uint8List? tpTable, chTable;
    var size = 0, tries = 0;
    for (var p = 4; p + 3 < f.length && (tpTable == null || chTable == null) && tries < 64; p++) {
      if (f[p] != 0x1f || f[p + 1] != 0x8b || f[p + 2] != 0x08) continue;
      final len = _u32(f, p - 4);
      if (len < 20 || len > 0x400000 || p + len > f.length) continue;
      tries++;
      final blob = _gunzip(Uint8List.sublistView(f, p, p + len));
      if (blob == null) continue;
      if (tpTable == null && _looksLikeTransponders(blob, tps)) {
        tpTable = blob;
        continue;
      }
      if (chTable == null) {
        final s = _channelSize(blob, tvn + rn);
        if (s > 0) {
          chTable = blob;
          size = s;
        }
      }
    }
    if (tpTable == null) throw const FormatException('مالقيناش جدول الترددات جوه نسخة الفلاش');
    if (chTable == null) throw const FormatException('مالقيناش جدول القنوات جوه نسخة الفلاش');

    final tvOrder = _findOrder(f, store, _tvTag, tvn);
    final radioOrder = _findOrder(f, store, _radioTag, rn);
    final slots = chTable.length ~/ size;

    final out = BytesBuilder(copy: false);
    final h = Uint8List(24);
    h.setAll(0, [0x64, 0x62, 0x31, 0x35]); // "db15"
    ByteData.sublistView(h)
      ..setUint32(4, 0x153, Endian.little)
      ..setUint32(8, tps, Endian.little)
      ..setUint32(12, tvn, Endian.little)
      ..setUint32(16, rn, Endian.little)
      ..setUint32(20, sn, Endian.little);
    out.add(h);
    out.add(Uint8List.sublistView(f, store + 32, store + 32 + sn * _sat));
    out.add(Uint8List.sublistView(tpTable, 0, tps * _tp));
    for (final slot in [...tvOrder, ...radioOrder]) {
      if (slot >= slots) throw const FormatException('ترتيب القنوات جوه نسخة الفلاش مش سليم');
      out.add(Uint8List.sublistView(chTable, slot * size, slot * size + size));
    }
    return out.toBytes();
  }

  /// The order list for one kind: [count] pairs of (slot, tag).
  static List<int> _findOrder(Uint8List f, int store, int tag, int count) {
    if (count == 0) return const [];
    final end = (f.length - 4) < store + 0x20000 ? f.length - 4 : store + 0x20000;
    for (var at = store + 32; at + count * 4 <= end; at += 4) {
      if (_u16(f, at + 2) != tag) continue;
      if (at >= 4 && _u16(f, at - 2) == tag) continue; // start of a run only
      var k = 0;
      while (k < count && _u16(f, at + k * 4 + 2) == tag) {
        k++;
      }
      if (k < count) continue;
      return [for (var i = 0; i < count; i++) _u16(f, at + i * 4)];
    }
    throw const FormatException('مالقيناش ترتيب القنوات جوه نسخة الفلاش');
  }

  static bool _looksLikeTransponders(Uint8List b, int count) {
    if (count == 0 || b.length % _tp != 0 || b.length < count * _tp) return false;
    // Real lists hold a few odd entries (symbol rate 477, polarity byte 2),
    // so 97 % plausible records are enough, as for db15 files.
    var ok = 0;
    for (var i = 0; i < count; i++) {
      final o = i * _tp;
      final freq = _u16(b, o + 16), sr = _u16(b, o + 18);
      if (freq >= 2000 && freq <= 15000 && sr >= 100 && sr <= 50000 && b[o + 24] <= 2) ok++;
    }
    return ok >= count * 0.97;
  }

  /// The record size at which the table holds exactly [used] channels with
  /// a kind byte (1 TV, 2 radio).
  static int _channelSize(Uint8List b, int used) {
    for (final size in _sizes) {
      if (b.length % size != 0) continue;
      final n = b.length ~/ size;
      if (n < used || n == 0) continue;
      var kinds = 0;
      for (var i = 0; i < n; i++) {
        final k = b[i * size + 1];
        if (k == 1 || k == 2) kinds++;
      }
      if (kinds == used) return size;
    }
    return 0;
  }

  static Uint8List? _gunzip(Uint8List data) {
    try {
      final out = gzip.decode(data);
      return out.length > _maxBlob ? null : Uint8List.fromList(out);
    } catch (_) {
      return null;
    }
  }
}
