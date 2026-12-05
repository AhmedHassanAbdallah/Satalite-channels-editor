import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../arabize/arabizer.dart';

/// Arabic names the user typed by hand for Latin channel names. Auto-arabize
/// uses them before anything else, so a correction made once applies to
/// every file after it. Kept on this phone only.
class LearnedNames {
  LearnedNames._();
  static final LearnedNames instance = LearnedNames._();

  static const _kMap = 'learned_names';
  final Map<String, String> _map = {};

  Map<String, String> get map => Map.unmodifiable(_map);
  int get count => _map.length;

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

  /// Remembers [arabic] for [latin] when a Latin name was renamed to an
  /// Arabic one; anything else is ignored. Returns whether it was kept.
  bool learn(String latin, String arabic) {
    final key = ChannelNameDictionary.latinKey(latin);
    final value = arabic.trim();
    if (key.length < 2 || _arabic.hasMatch(latin) || !_arabic.hasMatch(value)) return false;
    // Load first, or the save would drop what was learned before.
    ensureLoaded().then((_) {
      _map[key] = value;
      _save();
    });
    return true;
  }

  /// The name the user chose for [latin], if any.
  String? lookup(String latin) => _map[ChannelNameDictionary.latinKey(latin)];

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
