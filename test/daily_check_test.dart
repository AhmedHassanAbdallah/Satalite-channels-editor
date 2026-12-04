import 'package:flutter_test/flutter_test.dart';
import 'package:sat_master_editor/core/library/daily_check.dart';
import 'package:sat_master_editor/core/library/ready_files.dart';

ReadyFile _f(String name, String sha) =>
    ReadyFile(path: 'g/$name.bin', title: name, group: 'g', size: 1, updated: '', sha: sha);

void main() {
  final a = _f('نايل عربي', '1'), b = _f('نايل كامل', '2'), c = _f('عرب سات', '3');

  test('first run only remembers the catalog', () {
    final (fresh, keys) = DailyCheck.decide([a, b], null, null);
    expect(fresh, isEmpty);
    expect(keys, [a.key, b.key]);
  });

  test('announces files neither seen in the app nor announced before', () {
    final (fresh, keys) = DailyCheck.decide([a, b, c], [a.key], [a.key, b.key]);
    expect(fresh, [c]);
    expect(keys, [a.key, b.key, c.key]);
    final updated = _f('نايل عربي', '9');
    expect(DailyCheck.decide([updated, b], [a.key, b.key], null).$1, [updated], reason: 'new content = new file');
  });

  test('receiver photos are never announced', () {
    const photo = ReadyFile(path: 'g/256.jpg', title: '256', group: 'g', size: 1, updated: '', sha: '5', kind: 'image');
    expect(DailyCheck.decide([photo, a], [], []).$1, [a]);
  });

  test('index entries: photos by kind or by extension', () {
    final files = ReadyFilesCatalog.parse(
      '{"files":[{"path":"g/a b/x.sdx","title":"t"},{"path":"g/p.JPG"},{"path":"g/q.png","kind":"image"}]}',
    );
    expect(files.map((f) => f.isImage), [false, true, true]);
    expect(files.first.url.toString(), endsWith('/ready_files/g/a%20b/x.sdx'));
  });

  test('notification text', () {
    expect(DailyCheck.message([a]).$1, 'ملف جاهز جديد');
    final (title, body) = DailyCheck.message([a, b, c, _f('x', '4')]);
    expect(title, '4 ملفات جاهزة جديدة');
    expect(body, 'نايل عربي، نايل كامل، عرب سات…');
  });
}
