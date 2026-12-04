import 'dart:typed_data';

/// Length of the zero-terminated text at [start] in a [fieldLen]-byte field.
int textLength(Uint8List rec, int start, int fieldLen) {
  var n = 0;
  while (n < fieldLen && rec[start + n] != 0) {
    n++;
  }
  return n;
}

/// Writes [encoded] into the [fieldLen]-byte text field at [start] and clears
/// what is left of the old text, up to and including its terminator. Bytes
/// after the old terminator are not touched (they may hold data we do not
/// understand). When the old text was padded with spaces, the new one is
/// padded with spaces to the same length. [encoded] must leave room for a
/// terminator.
void writeTextField(Uint8List rec, int start, int fieldLen, List<int> encoded) {
  if (encoded.length >= fieldLen) {
    throw ArgumentError('Name too long: ${encoded.length} bytes for a $fieldLen-byte field');
  }
  final oldLen = textLength(rec, start, fieldLen);
  final spacePadded = oldLen > 0 && rec[start + oldLen - 1] == 0x20;
  rec.setRange(start, start + encoded.length, encoded);
  var i = encoded.length;
  if (spacePadded) {
    for (; i < oldLen; i++) {
      rec[start + i] = 0x20;
    }
  }
  final clearTo = (oldLen > encoded.length ? oldLen : encoded.length) + 1;
  for (; i < clearTo && i < fieldLen; i++) {
    rec[start + i] = 0;
  }
}

bool isAsciiText(String s) => s.codeUnits.every((c) => c >= 0x20 && c < 0x7F);
