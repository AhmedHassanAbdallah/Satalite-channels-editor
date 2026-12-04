import 'package:flutter_test/flutter_test.dart';

import 'package:sat_master_editor/main.dart';

void main() {
  testWidgets('Home screen shows the open-file button and tools', (WidgetTester tester) async {
    await tester.pumpWidget(const SatMasterEditorApp());

    expect(find.text('سات ماستر'), findsOneWidget);
    expect(find.text('افتح ملف القنوات'), findsOneWidget);
    expect(find.text('قائمتي الأساسية'), findsOneWidget);
    expect(find.text('التحديث من الإنترنت'), findsOneWidget);
  });
}
