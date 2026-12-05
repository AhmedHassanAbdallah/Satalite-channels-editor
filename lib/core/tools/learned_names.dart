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
  final Map<String, String> _map = {};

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
    final keys = learnKeys(oldName, newName, dictionary: dictionary);
    if (keys.isEmpty) return false;
    final value = newName.trim();
    // Load first, or the save would drop what was learned before.
    ensureLoaded().then((_) {
      for (final k in keys) {
        _map[k] = value;
      }
      _save();
    });
    return true;
  }

  /// The keys [learn] writes for one rename (empty when nothing is kept).
  static Set<String> learnKeys(String oldName, String newName, {ChannelNameDictionary? dictionary}) {
    final value = newName.trim();
    final old = oldName.trim();
    if (!_arabic.hasMatch(value) || value == old) return const {};
    final keys = <String>{};
    void add(String name) {
      final k = Arabizer.learnedKey(name);
      if (k.replaceFirst('ar:', '').length >= 2) keys.add(k);
    }

    add(old);
    if (dictionary != null) {
      Arabizer(dictionary).dictionaryNamesFor(old).forEach(add);
    }
    add(value);
    return keys;
  }

  /// The name the user chose for [name], if any.
  String? lookup(String name) => _map[Arabizer.learnedKey(name)];

  Future<void> clear() async {
    _map.clear();
    await _save();
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_kMap, jsonEncode(_map));
    } catch (_) {}
  }
}
