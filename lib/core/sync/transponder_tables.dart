import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/receiver_database.dart';
import 'cloud_frequency_sync.dart';

/// Transponder lists for any satellite position: the open dtv-scan-tables
/// project (one file per satellite, named like "Nilesat-7.0W"), and lists
/// the user pastes as text.
class TransponderTables {
  static const String _list = 'https://api.github.com/repos/tvheadend/dtv-scan-tables/contents/dvb-s';
  static const String _raw = 'https://raw.githubusercontent.com/tvheadend/dtv-scan-tables/tvheadend/dvb-s/';
  static const Map<String, String> _headers = {'User-Agent': 'SatMasterEditor/0.5'};

  final http.Client _client;
  TransponderTables({http.Client? client}) : _client = client ?? http.Client();

  /// "7.0W" for -7.0, "26.0E" for 26.0.
  static String positionTag(double position) => '${position.abs().toStringAsFixed(1)}${position < 0 ? 'W' : 'E'}';

  /// Table files for [position] (exact, else within 0.5° on the same side).
  static List<String> filesFor(List<String> all, double position) {
    final tag = positionTag(position);
    final exact = all.where((n) => n.endsWith('-$tag')).toList();
    if (exact.isNotEmpty) return exact;
    final near = <String>[];
    final re = RegExp(r'-(\d+(?:\.\d+)?)([EW])$');
    for (final n in all) {
      final m = re.firstMatch(n);
      if (m == null) continue;
      final p = double.parse(m[1]!) * (m[2] == 'W' ? -1 : 1);
      if ((p < 0) == (position < 0) && (p - position).abs() <= 0.5) near.add(n);
    }
    return near;
  }

  /// dtv-scan-tables text: "[name]" blocks with FREQUENCY (kHz),
  /// SYMBOL_RATE (S/s), POLARIZATION, or old "S 11747000 H 27500000 5/6" lines.
  static List<CloudTransponder> parseScanTable(String text) {
    final out = <String, CloudTransponder>{};
    int f = 0, sr = 0;
    var pol = '', fec = 'auto';
    var inBlock = false;
    void flush() {
      if (!inBlock) return;
      _add(out, f, sr, pol, fec);
      f = 0;
      sr = 0;
      pol = '';
      fec = 'auto';
    }

    for (final line in const LineSplitter().convert(text)) {
      final t = line.trim();
      if (t.isEmpty || t.startsWith('#')) continue;
      if (t.startsWith('[')) {
        flush();
        inBlock = true;
        continue;
      }
      final kv = RegExp(r'^([A-Z_]+)\s*=\s*(.+)$').firstMatch(t);
      if (kv != null) {
        switch (kv[1]) {
          case 'FREQUENCY':
            f = int.tryParse(kv[2]!) ?? 0;
          case 'SYMBOL_RATE':
            sr = int.tryParse(kv[2]!) ?? 0;
          case 'POLARIZATION':
            pol = kv[2]!;
          case 'INNER_FEC':
            fec = kv[2]!.toLowerCase().replaceAll('auto', 'auto');
        }
        continue;
      }
      final old = RegExp(r'^S2?\s+(\d+)\s+([HVLR])\s+(\d+)(?:\s+(\S+))?').firstMatch(t);
      if (old != null) _add(out, int.parse(old[1]!), int.parse(old[3]!), old[2]!, old[4] ?? 'auto');
    }
    flush();
    return out.values.toList();
  }

  static void _add(Map<String, CloudTransponder> out, int f, int sr, String pol, String fec) {
    if (f <= 0 || sr <= 0) return;
    final mhz = f > 100000 ? (f / 1000).round() : f;
    final ks = sr > 100000 ? (sr / 1000).round() : sr;
    if (mhz < 3000 || mhz > 15000) return;
    final p = pol.toUpperCase();
    final vertical = p.startsWith('V') || p.startsWith('L');
    out.putIfAbsent('$mhz${vertical ? 'V' : 'H'}', () {
      return CloudTransponder(
        frequencyMhz: mhz,
        polarity: vertical ? Polarity.vertical : Polarity.horizontal,
        symbolRate: ks,
        fec: fec,
      );
    });
  }

  /// Free text, one transponder per line: "11747 H 27500", "11747,V,27500",
  /// "11747 27500 H".
  static List<CloudTransponder> parseFreeText(String text) {
    final out = <String, CloudTransponder>{};
    final a = RegExp(r'(\d{4,5})\D+?([HhVv])\D+?(\d{3,5})');
    final b = RegExp(r'(\d{4,5})\D+?(\d{3,5})\D+?([HhVv])');
    for (final line in const LineSplitter().convert(text)) {
      final m = a.firstMatch(line);
      if (m != null) {
        _add(out, int.parse(m[1]!), int.parse(m[3]!), m[2]!, 'auto');
        continue;
      }
      final n = b.firstMatch(line);
      if (n != null) _add(out, int.parse(n[1]!), int.parse(n[2]!), n[3]!, 'auto');
    }
    return out.values.toList();
  }

  /// Entries of [table] that the satellites [satIds] of [db] do not have
  /// (frequency ±2 MHz, same polarity).
  static List<CloudTransponder> missing(ReceiverDatabase db, Set<int> satIds, List<CloudTransponder> table) {
    final mine = db.transponders.where((t) => satIds.contains(t.satId)).toList();
    return table
        .where((c) => !mine.any((t) => t.polarity == c.polarity && (t.frequencyMhz - c.frequencyMhz).abs() <= 2))
        .toList()
      ..sort((x, y) => x.frequencyMhz.compareTo(y.frequencyMhz));
  }

  Future<File> _cache(String name) async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/scan_tables/${name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}');
  }

  /// Fetch with a 7-day phone cache; the cached copy is used when offline.
  Future<String> _cached(String name, String url) async {
    File? f;
    try {
      f = await _cache(name);
      if (await f.exists() && DateTime.now().difference(await f.lastModified()).inDays < 7) {
        return await f.readAsString();
      }
    } catch (_) {
      f = null; // no storage (tests)
    }
    try {
      final r = await _client.get(Uri.parse(url), headers: _headers).timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}');
      final body = utf8.decode(r.bodyBytes);
      if (f != null) {
        await f.parent.create(recursive: true);
        await f.writeAsString(body);
      }
      return body;
    } catch (_) {
      if (f != null && await f.exists()) return f.readAsString();
      rethrow;
    }
  }

  /// Transponders published for [position]; throws when offline with no cache.
  Future<List<CloudTransponder>> forPosition(double position) async {
    final listing = jsonDecode(await _cached('index.json', '$_list?per_page=500')) as List;
    final names = [for (final e in listing) '${(e as Map)['name']}'];
    final files = filesFor(names, position);
    final all = <String, CloudTransponder>{};
    for (final n in files) {
      for (final t in parseScanTable(await _cached(n, '$_raw${Uri.encodeComponent(n)}'))) {
        all.putIfAbsent('${t.frequencyMhz}${t.polarityLabel}', () => t);
      }
    }
    return all.values.toList()..sort((a, b) => a.frequencyMhz.compareTo(b.frequencyMhz));
  }
}
