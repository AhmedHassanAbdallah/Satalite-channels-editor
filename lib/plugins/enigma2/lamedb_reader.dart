import 'dart:convert';
import 'dart:typed_data';

import '../../core/models/receiver_database.dart';

/// Enigma2 channel lists (`lamedb`, versions 4 and 5), read only: a source
/// for copying channels into a receiver file of another type ("دمج أو تحويل").
/// The app never writes lamedb.
///
/// v4: a `transponders` section of `namespace:tsid:onid` keys, each followed
/// by a TAB `s freq:sr:pol:fec:position:...` line and `/`; then `services`
/// of `sid:namespace:tsid:onid:type:number` / name / `p:provider,c:..` lines.
/// v5: `t:namespace:tsid:onid,s:freq:sr:pol:fec:position:...` and
/// `s:sid:namespace:tsid:onid:type:number,"name",p:provider,c:..` lines.
/// Frequencies are in kHz, symbol rates in symbols/s, polarisation 0 H,
/// 1 V, 2 L, 3 R, positions in tenths of a degree (West negative).
/// The `c:` cache: 00 video, 01 MPEG audio, 03 PCR, 04 AC3 PID (hex);
/// `C:` CA system ids (encrypted). Service type 2 and 10 are radio.
class Enigma2Lamedb implements ChannelDescribingFormat {
  const Enigma2Lamedb();

  static const String label = 'Enigma2 (lamedb)';

  static bool looksLike(Uint8List d) {
    if (d.length < 16) return false;
    final head = latin1.decode(d.sublist(0, d.length < 32 ? d.length : 32));
    return head.startsWith('eDVB services /');
  }

  /// The list, or null when [bytes] is not a lamedb file.
  static ReceiverDatabase? parse(Uint8List bytes, {String fileName = 'lamedb'}) {
    if (!looksLike(bytes)) return null;
    final lines = const LineSplitter().convert(utf8.decode(bytes, allowMalformed: true));
    final tps = <String, (int, int, Polarity, int)>{}; // key -> (MHz, kS/s, pol, position)
    final services = <(int, String, int, String, String)>[]; // sid, key, type, name, extra

    (int, int, Polarity, int)? frontend(String s) {
      final f = s.split(':');
      if (f.length < 5) return null;
      final freq = int.tryParse(f[0].trim()), sr = int.tryParse(f[1].trim());
      final pol = int.tryParse(f[2].trim()), pos = int.tryParse(f[4].trim());
      if (freq == null || sr == null || pol == null || pos == null) return null;
      return (
        (freq + 500) ~/ 1000,
        (sr + 500) ~/ 1000,
        pol == 1 || pol == 3 ? Polarity.vertical : Polarity.horizontal,
        pos > 1800 ? pos - 3600 : pos,
      );
    }

    String key(String ns, String tsid, String onid) =>
        '${int.tryParse(ns, radix: 16)}:${int.tryParse(tsid, radix: 16)}:${int.tryParse(onid, radix: 16)}';

    var section = '';
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i].trim();
      if (l.startsWith('t:')) {
        // v5 transponder: t:ns:tsid:onid,s:freq:sr:pol:fec:pos:...
        final parts = l.substring(2).split(',');
        final k = parts[0].split(':');
        if (k.length >= 3 && parts.length > 1 && parts[1].startsWith('s:')) {
          final fe = frontend(parts[1].substring(2));
          if (fe != null) tps[key(k[0], k[1], k[2])] = fe;
        }
        continue;
      }
      if (l.startsWith('s:') && section != 'transponders') {
        // v5 service: s:sid:ns:tsid:onid:type:number,"name",p:...
        final comma = l.indexOf(',');
        final f = (comma < 0 ? l.substring(2) : l.substring(2, comma)).split(':');
        if (f.length < 5) continue;
        final rest = comma < 0 ? '' : l.substring(comma + 1);
        final m = RegExp(r'^"((?:[^"\\]|\\.)*)"').firstMatch(rest);
        final name = m?.group(1) ?? '';
        services.add((
          int.tryParse(f[0], radix: 16) ?? 0,
          key(f[1], f[2], f[3]),
          int.tryParse(f[4]) ?? 1,
          name,
          m == null ? rest : rest.substring(m.end),
        ));
        continue;
      }
      if (l == 'transponders' || l == 'services') {
        section = l;
        continue;
      }
      if (l == 'end') {
        section = '';
        continue;
      }
      if (section == 'transponders') {
        final k = l.split(':');
        if (k.length == 3 && i + 1 < lines.length && lines[i + 1].trim().startsWith('s ')) {
          final fe = frontend(lines[i + 1].trim().substring(2));
          if (fe != null) tps[key(k[0], k[1], k[2])] = fe;
          i++;
        }
      } else if (section == 'services') {
        final f = l.split(':');
        if (f.length >= 6 && i + 1 < lines.length) {
          final name = lines[i + 1].trim();
          var extra = '';
          if (i + 2 < lines.length && lines[i + 2].trim().startsWith('p:')) {
            extra = lines[i + 2].trim();
            i++;
          }
          i++;
          services
              .add((int.tryParse(f[0], radix: 16) ?? 0, key(f[1], f[2], f[3]), int.tryParse(f[4]) ?? 1, name, extra));
        }
      }
    }
    if (tps.isEmpty && services.isEmpty) return null;

    // One satellite per orbital position, one transponder per key.
    final satellites = <Satellite>[];
    final satOf = <int, int>{};
    final transponders = <Transponder>[];
    final tpOf = <String, int>{};
    for (final e in tps.entries) {
      final (freq, sr, pol, pos) = e.value;
      final sat = satOf.putIfAbsent(pos, () {
        final a = pos.abs();
        satellites.add(Satellite(
          id: satellites.length,
          name: '${a ~/ 10}.${a % 10}°${pos < 0 ? 'W' : 'E'}',
          rawBytes: Uint8List(0),
          orbitalPosition: pos / 10,
        ));
        return satellites.length - 1;
      });
      tpOf[e.key] = transponders.length;
      transponders.add(Transponder(
        id: transponders.length,
        satId: sat,
        frequencyMhz: freq,
        symbolRate: sr,
        polarity: pol,
        flags: 0,
        rawRecord: Uint8List(0),
      ));
    }

    final tv = <Channel>[], radio = <Channel>[];
    for (final (sid, k, type, name, extra) in services) {
      if (name.isEmpty) continue;
      final cache = <int, int>{};
      var scrambled = false;
      for (final part in extra.split(',')) {
        if (part.startsWith('c:') && part.length >= 6) {
          final id = int.tryParse(part.substring(2, 4), radix: 16);
          final v = int.tryParse(part.substring(4), radix: 16);
          if (id != null && v != null) cache[id] = v;
        } else if (part.startsWith('C:')) {
          scrambled = true;
        }
      }
      final isRadio = type == 2 || type == 10;
      final ch = Channel(
        originalIndex: tv.length + radio.length,
        name: name,
        vpid: cache[0] ?? 0x1FFF,
        pcrPid: cache[3] ?? 0,
        sid: sid,
        pmtPid: 0,
        tpId: tpOf[k] ?? -1,
        isRadio: isRadio,
        rawRecord: Uint8List(0),
        scrambled: scrambled,
        extraJson: {if (cache[1] != null) 'mpeg': cache[1], if (cache[4] != null) 'ac3': cache[4]},
      );
      (isRadio ? radio : tv).add(ch);
    }
    return ReceiverDatabase(
      formatId: 'enigma2_lamedb',
      formatLabel: label,
      sourceFileName: fileName,
      rawFileHeader: Uint8List(0),
      satellites: satellites,
      transponders: transponders,
      tvChannels: tv,
      radioChannels: radio,
      rawTailSection: Uint8List(0),
    );
  }

  /// The PIDs the receiver cached for the service (often none).
  @override
  NewChannelSpec describeChannel(ReceiverDatabase db, Channel ch) {
    final o = ch.extraJson ?? const <String, dynamic>{};
    return basicChannelSpec(ch, audio: [
      if (o['mpeg'] is int) NewAudioTrack(o['mpeg'] as int),
      if (o['ac3'] is int) NewAudioTrack(o['ac3'] as int, codec: AudioCodec.ac3),
    ]);
  }
}
