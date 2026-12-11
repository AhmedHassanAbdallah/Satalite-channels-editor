import '../models/receiver_database.dart';

class MasterListApplyReport {
  final int matchedCount;
  final int unmatchedInReceiverCount;
  final List<MasterListEntry> missingFromReceiver;

  const MasterListApplyReport({
    required this.matchedCount,
    required this.unmatchedInReceiverCount,
    required this.missingFromReceiver,
  });
}

class MasterListEngine {
  static MasterListApplyReport applyMasterList({
    required ReceiverDatabase db,
    required List<MasterListEntry> masterList,
    bool keepUnmatchedAtEnd = true,
  }) {
    // Orders the TV list only (radio entries are for MasterListImport).
    final sortedMaster = [...masterList.where((e) => !e.isRadio)]
      ..sort((a, b) => a.targetOrder.compareTo(b.targetOrder));

    final remaining = [...db.tvChannels];
    final ordered = <Channel>[];
    final missing = <MasterListEntry>[];

    for (final entry in sortedMaster) {
      final idx = _findBestMatchIndex(db, remaining, entry);
      if (idx != -1) {
        final matched = remaining.removeAt(idx);
        matched.name = entry.customName;
        ordered.add(matched);
      } else {
        missing.add(entry);
      }
    }

    final unmatchedCount = remaining.length;
    if (keepUnmatchedAtEnd) {
      ordered.addAll(remaining);
    }

    db.tvChannels
      ..clear()
      ..addAll(ordered);

    return MasterListApplyReport(
      matchedCount: sortedMaster.length - missing.length,
      unmatchedInReceiverCount: unmatchedCount,
      missingFromReceiver: missing,
    );
  }

  static int _findBestMatchIndex(
    ReceiverDatabase db,
    List<Channel> candidates,
    MasterListEntry target,
  ) {
    for (int i = 0; i < candidates.length; i++) {
      final ch = candidates[i];
      final tp = db.findTransponder(ch.tpId);
      if (tp == null) continue;

      final freqMatch = (tp.frequencyMhz - target.frequencyMhz).abs() <= 2;
      final polMatch = tp.polarity == target.polarity;
      final srMatch = (tp.symbolRate - target.symbolRate).abs() <= 50;
      final sidMatch = target.sid == null || ch.sid == target.sid;

      if (freqMatch && polMatch && srMatch && sidMatch) {
        return i;
      }
    }
    return -1;
  }
}
