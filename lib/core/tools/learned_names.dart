import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../arabize/arabizer.dart';

/// Arabic names the user typed by hand. Auto-arabize uses them before
/// anything else, so a correction made once applies to every file after it.
/// Keys are [Arabizer.learnedKey]s (Latin names, and `ar:` keys for Arabic
/// ones); several keys can point to one rename. Kept on this phone only.
class LearnedNames {
  LearnedNames._();
  static final LearnedNames instance = LearnedNames._();

  static const _kMap = 'learned_names';
  static const _kLabels = 'learned_names_labels';
  final Map<String, String> _map = {};

  /// Key -> the name as it was written (keys are normalised), for showing.
  final Map<String, String> _labels = {};

  Map<String, String> get map => Map.unmodifiable(_map);

  /// Number of names the user chose (one rename can have several keys).
  int get count => _map.values.toSet().length;

  static final RegExp _arabic = RegExp('[؀-ۿ]');

  Future<void>? _loading;

  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_kMap);
      if (raw == null) return;
      (jsonDecode(raw) as Map).forEach((k, v) => _map[k as String] = v as String);
      final labels = p.getString(_kLabels);
      if (labels != null) (jsonDecode(labels) as Map).forEach((k, v) => _labels[k as String] = v as String);
    } catch (_) {
      // A broken entry only loses what was learned.
    }
  }

  /// Remembers the user's rename of [oldName] to [newName] (an Arabic name)
  /// so auto-arabize gives [newName] first from now on: for the old name
  /// (Latin or Arabic), for every name the [dictionary] would give the old
  /// name, and for [newName] itself so it is never "corrected" again.
  /// Renames to a name without Arabic letters are ignored. Returns whether
  /// the rename was kept.
  bool learn(String oldName, String newName, {ChannelNameDictionary? dictionary}) {
    final entries = learnEntries(oldName, newName, dictionary: dictionary);
    if (entries.isEmpty) return false;
    final value = newName.trim();
    // Load first, or the save would drop what was learned before.
    ensureLoaded().then((_) {
      entries.forEach((k, label) {
        _map[k] = value;
        _labels[k] = label;
      });
      _save();
    });
    return true;
  }

  /// The keys [learn] writes for one rename (empty when nothing is kept).
  static Set<String> learnKeys(String oldName, String newName, {ChannelNameDictionary? dictionary}) =>
      learnEntries(oldName, newName, dictionary: dictionary).keys.toSet();

  /// [learnKeys] with the name each key comes from.
  static Map<String, String> learnEntries(String oldName, String newName, {ChannelNameDictionary? dictionary}) {
    final value = newName.trim();
    final old = oldName.trim();
    if (!_arabic.hasMatch(value) || value == old) return const {};
    final keys = <String, String>{};
    void add(String name) {
      final k = Arabizer.learnedKey(name);
      if (k.replaceFirst('ar:', '').length >= 2) keys.putIfAbsent(k, () => name);
    }

    add(old);
    if (dictionary != null) {
      Arabizer(dictionary).dictionaryNamesFor(old).forEach(add);
    }
    add(value);
    return keys;
  }

  /// The personal dictionary: each Arabic name the user chose with the
  /// names it replaces (as they were written; older entries show their key).
  List<LearnedEntry> get entries {
    final byValue = <String, List<String>>{};
    _map.forEach((k, v) {
      final names = byValue.putIfAbsent(v, () => []);
      if (k == Arabizer.learnedKey(v)) return;
      final label = _labels[k] ?? k.replaceFirst('ar:', '');
      if (!names.contains(label)) names.add(label);
    });
    return [
      for (final e in byValue.entries) LearnedEntry(e.key, e.value),
    ]..sort((a, b) => a.arabic.compareTo(b.arabic));
  }

  /// Forgets the Arabic name [arabic] and every name it replaced.
  Future<void> remove(String arabic) async {
    await ensureLoaded();
    final keys = [
      for (final e in _map.entries)
        if (e.value == arabic) e.key
    ];
    for (final k in keys) {
      _map.remove(k);
      _labels.remove(k);
    }
    await _save();
  }

  /// Replaces the chosen name [from] by [to] (it must have Arabic letters)
  /// for every name it replaces. Returns whether it changed.
  Future<bool> change(String from, String to) async {
    final value = to.trim();
    if (!_arabic.hasMatch(value)) return false;
    await ensureLoaded();
    final keys = [
      for (final e in _map.entries)
        if (e.value == from) e.key
    ];
    if (keys.isEmpty) return false;
    final self = Arabizer.learnedKey(from);
    for (final k in keys) {
      if (k == self) {
        _map.remove(k);
        _labels.remove(k);
      } else {
        _map[k] = value;
      }
    }
    final newSelf = Arabizer.learnedKey(value);
    _map[newSelf] = value;
    _labels[newSelf] = value;
    await _save();
    return true;
  }

  /// The name the user chose for [name], if any.
  String? lookup(String name) => _map[Arabizer.learnedKey(name)];

  Future<void> clear() async {
    _map.clear();
    _labels.clear();
    await _save();
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_kMap, jsonEncode(_map));
      await p.setString(_kLabels, jsonEncode(_labels));
    } catch (_) {}
  }
}

/// One Arabic name of the personal dictionary and the names it replaces.
class LearnedEntry {
  final String arabic;
  final List<String> names;

  const LearnedEntry(this.arabic, this.names);
}
