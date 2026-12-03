import 'package:flutter_test/flutter_test.dart';

import 'package:sat_master_editor/main.dart';

void main() {
  testWidgets('Home screen shows the file picker and master list actions',
      (WidgetTester tester) async {
    await tester.pumpWidget(const SatMasterEditorApp());

    expect(find.text('محرر قنوات الرسيفرات الشامل'), findsOneWidget);
    expect(find.text('اختيار ملف القنوات'), findsOneWidget);
    expect(find.text('إدارة قائمتي الأساسية والتحديث السحابي'), findsOneWidget);
  });
}
