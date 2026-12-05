import 'support/selection_text.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as shim;

const String _text = 'AAAAAAAAAA\nBBBBBBBBBB\nCCCCCCCCCC\nDDDDDDDDDD';

Future<Rect> _pumpAndSelect(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ListView(
          children: <Widget>[
            const SizedBox(height: 500),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: SelectionText(
                _text,
                style: const TextStyle(fontSize: 14, height: 1.4),
              ),
            ),
            const SizedBox(height: 800),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final Rect r = tester.getRect(find.byType(SelectionText));
  await tester.longPressAt(Offset(r.left + 30, r.top + 10));
  // 不用 pumpAndSettle：工具栏动画可能长期持续。
  for (int i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return r;
}

void main() {
  tearDown(shim.SelectionMenuConfig.reset);

  testWidgets('滚动后工具栏跟随选区移动', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pumpAndSelect(tester);
      expect(find.byType(OhosTextSelectionToolbar), findsOneWidget);

      final Rect before = tester.getRect(find.byType(DecoratedBox).first);

      // 向上滚 150，选区跟着上移，工具栏必须一起走。
      await tester.drag(find.byType(ListView), const Offset(0, -150));
      await tester.pumpAndSettle();

      expect(find.byType(OhosTextSelectionToolbar), findsOneWidget);
      final Rect after = tester.getRect(find.byType(DecoratedBox).first);
      expect(
        (after.top - before.top),
        closeTo(-150, 20),
        reason: '工具栏应跟随滚动上移约 150，实际从 ' +
            before.toString() +
            ' 到 ' +
            after.toString(),
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
