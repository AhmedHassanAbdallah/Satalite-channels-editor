import '../models/receiver_database.dart';

enum CleanReason { test, adult }

class CleanCandidate {
  final Channel channel;
  final CleanReason reason;

  /// What matched (word, fragment or pattern), shown to the user.
  final String matched;

  const CleanCandidate({
    required this.channel,
    required this.reason,
    required this.matched,
  });
}

class _RuleSet {
  final Set<String> words;
  final List<String> contains;
  final List<RegExp> patterns;

  _RuleSet(this.words, this.contains, this.patterns);

  factory _RuleSet.fromJson(Map<String, dynamic> j, String prefix) {
    List<String> list(String k) => [
          for (final s in (j['${prefix}_$k'] as List? ?? const [])) s.toString().toLowerCase(),
        ];
    final patterns = <RegExp>[];
    for (final p in (j['${prefix}_patterns'] as List? ?? const [])) {
      try {
        patterns.add(RegExp(p.toString(), unicode: true, caseSensitive: false));
      } on FormatException {
        // A bad pattern in a downloaded file must not break the scan.
      }
    }
    return _RuleSet(list('words').toSet(), list('contains'), patterns);
  }

  String? match(String name, List<String> tokens, String compact) {
    for (final t in tokens) {
      if (words.contains(t)) return t;
      final m = _wordWithDigits.firstMatch(t);
      if (m != null && words.contains(m.group(1))) return m.group(1);
    }
    for (final c in contains) {
      if (c.isNotEmpty && compact.contains(c)) return c;
    }
    for (final p in patterns) {
      if (p.hasMatch(name)) return p.pattern;
    }
    return null;
  }

  static final _wordWithDigits = RegExp(r'^(\D+)\d+$');
}

/// Finds test and adult channels from the rules in
/// assets/data/channel_filters.json (refreshable from the internet).
/// Nothing is deleted here: the UI shows the candidates for confirmation.
class ChannelCleaner {
  final int version;
  final _RuleSet _test;
  final _RuleSet _adult;

  ChannelCleaner._(this.version, this._test, this._adult);

  factory ChannelCleaner.fromJson(Map<String, dynamic> json) => ChannelCleaner._(
        (json['version'] as num?)?.toInt() ?? 0,
        _RuleSet.fromJson(json, 'test'),
        _RuleSet.fromJson(json, 'adult'),
      );

  static final _splitter = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  /// Adult is checked first: a name matching both is reported as adult.
  CleanCandidate? classify(Channel ch) {
    final lower = ch.name.toLowerCase();
    final tokens = lower.split(_splitter).where((t) => t.isNotEmpty).toList();
    final compact = tokens.join();
    final adult = _adult.match(ch.name, tokens, compact);
    if (adult != null) {
      return CleanCandidate(channel: ch, reason: CleanReason.adult, matched: adult);
    }
    final test = _test.match(ch.name, tokens, compact);
    if (test != null) {
      return CleanCandidate(channel: ch, reason: CleanReason.test, matched: test);
    }
    return null;
  }

  List<CleanCandidate> scan(ReceiverDatabase db) =>
      db.allChannels.map(classify).whereType<CleanCandidate>().toList();
}
