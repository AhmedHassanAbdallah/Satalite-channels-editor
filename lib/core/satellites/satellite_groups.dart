import '../models/receiver_database.dart';
import '../sync/cloud_frequency_sync.dart';

/// Satellites received with one dish position (same orbital slot, e.g.
/// Nilesat 7°W + Eutelsat 8°W B) shown and handled as one satellite.
/// Display/filtering only: nothing here is written to the file.
class SatelliteGroup {
  final String key;
  final String label;

  /// Orbital position in degrees (east positive), null when unknown.
  final double? position;
  final List<Satellite> satellites;

  /// The group of channels whose satellite is not recorded in the file.
  final bool isUnknown;

  const SatelliteGroup({
    required this.key,
    required this.label,
    required this.position,
    required this.satellites,
    this.isUnknown = false,
  });

  /// Satellite ids of the group ([unknownSatId] for the "unknown" group).
  Set<int> get satelliteIds => isUnknown ? {unknownSatId} : {for (final s in satellites) s.id};

  static const int unknownSatId = -1;

  /// "Nilesat 201, Eutelsat 8 West B".
  String get membersLabel => satellites.map((s) => s.name.isEmpty ? 'قمر ${s.id + 1}' : s.name).join('، ');
}

class _Slot {
  final double from;
  final double to;
  final String label;

  const _Slot(this.from, this.to, this.label);

  bool contains(double p) => p >= from && p <= to;
}

class SatelliteGrouping {
  final List<SatelliteGroup> groups;
  final Map<Channel, SatelliteGroup> _byChannel;

  SatelliteGrouping._(this.groups, this._byChannel);

  /// Group of [ch] (the "unknown" group when its satellite is not known).
  SatelliteGroup? groupOf(Channel ch) => _byChannel[ch];

  /// Orbital slots that one dish receives in Egypt and around.
  static const List<_Slot> _slots = [
    _Slot(-8.6, -6.4, 'نايل سات 7 غرب'),
    _Slot(-4.5, -3.5, 'عاموس 4 غرب'),
    _Slot(-1.3, -0.3, 'ثور 0.8 غرب'),
    _Slot(6.5, 7.5, 'يوتل سات 7 شرق'),
    _Slot(9.5, 10.5, 'يوتل سات 10 شرق'),
    _Slot(12.5, 13.5, 'هوت بيرد 13 شرق'),
    _Slot(15.5, 16.5, 'يوتل سات 16 شرق'),
    _Slot(18.7, 19.5, 'أسترا 19.2 شرق'),
    _Slot(19.6, 20.5, 'عرب سات 20 شرق'),
    _Slot(21, 22, 'يوتل سات 21.5 شرق'),
    _Slot(25, 27, 'عرب سات / بدر 26 شرق'),
    _Slot(30, 31, 'عرب سات 30.5 شرق'),
    _Slot(35.5, 36.5, 'يوتل سات 36 شرق'),
    _Slot(41.5, 42.5, 'ترك سات 42 شرق'),
    _Slot(45.5, 46.5, 'أذرسبيس 46 شرق'),
    _Slot(52, 53, 'ياه سات 52.5 شرق'),
  ];

  /// Known satellite names (compact lowercase, checked in order) -> position.
  static const List<(String, double)> _knownNames = [
    ('nilesat', -7),
    ('nilsat', -7),
    ('nile', -7),
    ('atlanticbird4', -7),
    ('eutelsat7west', -7),
    ('eutelsat8west', -8),
    ('eutelsat7w', -7),
    ('eutelsat8w', -8),
    ('arabsat5c', 20),
    ('arabsat5a', 30.5),
    ('arabsat', 26),
    ('badr', 26),
    ('eshail', 25.5),
    ('hotbird', 13),
    ('hotbrid', 13),
    ('astra', 19.2),
    ('yahsat', 52.5),
    ('alyah', 52.5),
    ('turksat', 42),
    ('amos', -4),
    ('thor', -0.8),
    ('eutelsat7a', 7),
    ('eutelsat7b', 7),
    ('eutelsat7c', 7),
    ('eutelsat10', 10),
    ('eutelsat16', 16),
    ('eutelsat21', 21.5),
    ('eutelsat36', 36),
    ('azerspace', 46),
    ('نايل', -7),
    ('عربسات', 26),
    ('بدر', 26),
    ('هوتبيرد', 13),
    ('ياهسات', 52.5),
    ('تركسات', 42),
  ];

  static final RegExp _latinPos = RegExp(
    r'(\d{1,3}(?:[.,]\d{1,2})?)\s*°?\s*(east|west|e|w)\b',
    caseSensitive: false,
  );
  static final RegExp _arabicPos = RegExp(r'(\d{1,3}(?:[.,]\d{1,2})?)\s*°?\s*(غرب|شرق)');

  /// Model names whose letter would read as East ("Astra 2E").
  static const List<(String, double)> _modelNames = [
    ('astra1', 19.2),
    ('astra2', 28.2),
    ('astra3', 23.5),
    ('astra4', 4.8),
  ];

  /// Position of a satellite from its name, or null.
  static double? positionFromName(String name) {
    final compact = name.toLowerCase().replaceAll(RegExp(r"[\s\-_.'’°]+"), '');
    for (final (k, p) in _modelNames) {
      if (compact.startsWith(k)) return p;
    }
    // Last match: "Astra 2E/2F 28.2E" names the position at the end.
    final m = _latinPos.allMatches(name).lastOrNull;
    if (m != null) {
      final v = double.tryParse(m.group(1)!.replaceAll(',', '.'));
      if (v != null && v <= 180) return m.group(2)!.toLowerCase().startsWith('w') ? -v : v;
    }
    final a = _arabicPos.firstMatch(name);
    if (a != null) {
      final v = double.tryParse(a.group(1)!.replaceAll(',', '.'));
      if (v != null && v <= 180) return a.group(2) == 'غرب' ? -v : v;
    }
    for (final (k, p) in _knownNames) {
      if (compact.contains(k)) return p;
    }
    return null;
  }

  /// Most of the satellite's frequencies are Nilesat 7°W frequencies.
  static bool _looksLikeNilesat(ReceiverDatabase db, Satellite s, List<CloudTransponder> nilesat) {
    if (nilesat.isEmpty) return false;
    final tps = db.transponders.where((t) => t.satId == s.id).toList();
    if (tps.length < 3) return false;
    final hits = tps
        .where((t) => nilesat.any((n) =>
            (n.frequencyMhz - t.frequencyMhz).abs() <= 3 &&
            n.polarity == t.polarity &&
            (n.symbolRate - t.symbolRate).abs() <= 100))
        .length;
    return hits >= tps.length * 0.6;
  }

  static String _deg(double p) {
    final a = p.abs();
    final n = a == a.roundToDouble() ? a.toInt().toString() : a.toStringAsFixed(1);
    return '$n ${p < 0 ? 'غرب' : 'شرق'}';
  }

  static SatelliteGrouping build(ReceiverDatabase db, {List<CloudTransponder> nilesat = const []}) {
    // 1. Position of each satellite.
    final positions = <Satellite, double?>{};
    for (final s in db.satellites) {
      positions[s] = positionFromName(s.name) ?? s.orbitalPosition ?? (_looksLikeNilesat(db, s, nilesat) ? -7.0 : null);
    }

    // 2. Satellites -> groups, in the order of the satellite table.
    final groupSats = <String, List<Satellite>>{};
    final groupLabel = <String, String>{};
    final groupPos = <String, double?>{};
    final clusterCenters = <String, double>{};
    for (final s in db.satellites) {
      final p = positions[s];
      String key;
      if (p == null) {
        key = 'sat:${s.id}';
        groupLabel[key] = s.name.isEmpty ? 'قمر ${s.id + 1}' : s.name;
      } else {
        final slot = _slots.where((sl) => sl.contains(p)).firstOrNull;
        if (slot != null) {
          key = 'slot:${slot.label}';
          groupLabel[key] = slot.label;
        } else {
          final near = clusterCenters.entries.where((e) => (e.value - p).abs() <= 0.55).firstOrNull;
          if (near != null) {
            key = near.key;
          } else {
            key = 'pos:$p';
            clusterCenters[key] = p;
            groupLabel[key] = '${s.name.isEmpty ? 'قمر' : s.name} ${_deg(p)}';
          }
        }
      }
      groupSats.putIfAbsent(key, () => []).add(s);
      groupPos.putIfAbsent(key, () => p);
    }

    final groups = <SatelliteGroup>[
      for (final e in groupSats.entries)
        SatelliteGroup(
          key: e.key,
          label: groupLabel[e.key]!,
          position: groupPos[e.key],
          satellites: e.value,
        ),
    ];
    final bySatId = <int, SatelliteGroup>{
      for (final g in groups)
        for (final s in g.satellites) s.id: g,
    };

    // 3. Channel -> group.
    final byChannel = <Channel, SatelliteGroup>{};
    SatelliteGroup? unknown;
    for (final ch in db.allChannels) {
      final sat = db.satelliteOfChannel(ch);
      var g = sat == null ? null : bySatId[sat.id];
      if (g == null) {
        unknown ??= const SatelliteGroup(
          key: 'unknown',
          label: 'قمر غير محدد',
          position: null,
          satellites: [],
          isUnknown: true,
        );
        g = unknown;
      }
      byChannel[ch] = g;
    }
    if (unknown != null) groups.add(unknown);
    return SatelliteGrouping._(groups, byChannel);
  }
}
