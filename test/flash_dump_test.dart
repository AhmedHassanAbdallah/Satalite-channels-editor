import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sat_master_editor/plugins/registry.dart';
import 'package:sat_master_editor/plugins/sunplus/sunplus_flash_dump.dart';

/// Builds a flash read the way the receiver stores its channels (store
/// block, gzip tables, order lists, channels in shuffled slots) from a real
/// 36/36/92 db15 file, and checks the list comes back the same.
void main() {
  test('channel list out of a Sunplus flash read', () {
    final src = Uint8List.fromList(File('ready_files/صن بلص داكي/داكي عربي إسلامي.bin').readAsBytesSync());
    final bd = ByteData.sublistView(src);
    final tps = bd.getUint32(8, Endian.little), tv = bd.getUint32(12, Endian.little);
    final radio = bd.getUint32(16, Endian.little), sats = bd.getUint32(20, Endian.little);
    const sat = 36, tp = 36, ch = 92;
    expect(24 + sats * sat + tps * tp + (tv + radio) * ch, lessThanOrEqualTo(src.length));
    final satBytes = src.sublist(24, 24 + sats * sat);
    final tpBytes = src.sublist(24 + sats * sat, 24 + sats * sat + tps * tp);
    final chStart = 24 + sats * sat + tps * tp;
    final n = tv + radio;
    // Slot of channel i: reversed, plus 3 free slots at the start.
    final slots = n + 3;
    final table = Uint8List(slots * ch);
    for (var i = 0; i < n; i++) {
      final slot = slots - 1 - i;
      table.setRange(slot * ch, slot * ch + ch, src.sublist(chStart + i * ch, chStart + i * ch + ch));
    }
    final dump = Uint8List(4 << 20)..fillRange(0, 4 << 20, 0xFF);
    final dv = ByteData.sublistView(dump);
    const store = 0x200000;
    dv.setUint32(store, 0xDEADBEEF, Endian.little);
    dv.setUint32(store + 4, 0, Endian.little);
    dv.setUint32(store + 16, tps, Endian.little);
    dv.setUint32(store + 20, tv, Endian.little);
    dv.setUint32(store + 24, radio, Endian.little);
    dv.setUint32(store + 28, sats, Endian.little);
    dump.setRange(store + 32, store + 32 + satBytes.length, satBytes);
    var at = (store + 32 + satBytes.length + 0xFF) & ~0xFF;
    for (final (count, tag, first) in [(tv, 0x0102, 0), (radio, 0x0202, tv)]) {
      for (var k = 0; k < count; k++) {
        dv.setUint16(at + k * 4, slots - 1 - (first + k), Endian.little);
        dv.setUint16(at + k * 4 + 2, tag, Endian.little);
      }
      at += count * 4 + 16;
    }
    var blobAt = 0x300000;
    for (final blob in [tpBytes, table]) {
      final gz = gzip.encode(blob);
      dv.setUint32(blobAt, gz.length, Endian.little);
      dump.setRange(blobAt + 4, blobAt + 4 + gz.length, gz);
      blobAt = (blobAt + 4 + gz.length + 0xFFF) & ~0xFFF;
    }

    expect(SunplusFlashDump.looks(dump), isTrue);
    expect(SunplusFlashDump.looks(src), isFalse);
    final out = SunplusFlashDump.toDb15(dump);
    final p = pluginForBytes(out)!;
    final a = p.parse(out, fileName: 'x'), b = p.parse(src, fileName: 'y');
    expect(a.tvChannels.map((c) => c.name), b.tvChannels.map((c) => c.name));
    expect(a.radioChannels.map((c) => c.sid), b.radioChannels.map((c) => c.sid));
    expect(a.transponders.length, b.transponders.length);
  });

  test('the GX dump in ready files is not a Sunplus channel store', () {
    final f = Directory('ready_files').listSync(recursive: true).whereType<File>().firstWhere(
          (f) => f.path.endsWith('dump_all.bin'),
        );
    expect(SunplusFlashDump.looks(Uint8List.fromList(f.readAsBytesSync())), isFalse);
  });
}
