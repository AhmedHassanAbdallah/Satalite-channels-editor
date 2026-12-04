import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sat_master_editor/core/arabize/arabizer.dart';
import 'package:sat_master_editor/core/library/file_library.dart';
import 'package:sat_master_editor/core/library/ready_files.dart';
import 'package:sat_master_editor/core/logos/channel_logos.dart';

void main() {
  test('My files: save once per content, rename, read and delete', () async {
    final dir = Directory.systemTemp.createTempSync('lib');
    addTearDown(() => dir.deleteSync(recursive: true));
    final lib = FileLibrary(root: dir);
    final a = Uint8List.fromList([1, 2, 3]);
    await lib.save('a.bin', a, formatLabel: 'Sunplus', tv: 5);
    await lib.save('a again.bin', a);
    await lib.save('b.bin', Uint8List.fromList([4, 5]), kind: 'edited');
    final all = await lib.list();
    expect(all.map((e) => e.name), ['b.bin', 'a again.bin']);
    await lib.rename(all.last, 'نايل سات.bin');
    expect((await lib.list()).last.name, 'نايل سات.bin');
    expect(await lib.read(all.last), a);
    await lib.delete(all.first);
    expect((await lib.list()).length, 1);
  });

  test('ready files index', () {
    final files = ReadyFilesCatalog.parse(
      '{"version":1,"files":[{"path":"داكي/نايل عربي.bin","title":"نايل عربي","group":"داكي","size":10,'
      '"sha256":"ab","updated":"2026-12-01"}]}',
    );
    expect(files.single.fileName, 'نايل عربي.bin');
    expect(files.single.key, 'داكي/نايل عربي.bin@ab');
  });

  test('logo lookup ignores quality endings and follows Arabic names', () {
    final dict = ChannelNameDictionary(version: 1, entries: const [
      ArabicNameEntry(latin: ['Al Jazeera'], arabic: ['الجزيرة']),
    ]);
    final logos = ChannelLogos({'aljazeera': 'https://x/aj.png', 'mbc': 'https://x/mbc.png'}, dictionary: dict);
    expect(ChannelLogos.key('Al Jazeera HD'), 'aljazeera');
    expect(logos.urlFor('AL JAZEERA HD'), 'https://x/aj.png');
    expect(logos.urlFor('الجـــزيرة'), 'https://x/aj.png');
    expect(logos.urlFor('MBC 1'), 'https://x/mbc.png');
    expect(logos.urlFor('Unknown'), isNull);
  });
}
