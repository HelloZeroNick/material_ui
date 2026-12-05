import 'support/selection_text.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as shim;

const String _text =
    'AAAAAAAAAA\nBBBBBBBBBB\nCCCCCCCCCC\nDDDDDDDDDD\nEEEEEEEEEE\nFFFFFFFFF';

Finder get _handles => find.byWidgetPredicate(
  (Widget w) => w is CustomPaint && w.painter is OhosSelectionHandlePainter,
);

/// 是否有任一选区手柄当前可见。
bool anyHandleVisible(WidgetTester tester) {
  for (final Element e in find.byType(Visibility).evaluate()) {
    final Visibility v = e.widget as Visibility;
    final bool wrapsHandle = find
        .descendant(
          of: find.byElementPredicate((x) => x == e),
          matching: _handles,
        )
        .evaluate()
        .isNotEmpty;
    if (wrapsHandle && v.visible) {
      return true;
    }
  }
  return false;
}

Future<void> _pump(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Stack(
          children: <Widget>[
            ListView(
              children: <Widget>[
                const SizedBox(height: 200),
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
            // 固定在顶部的浮层：滚动后选区会滑到它下面
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 120,
              child: ColoredBox(color: Color(0xFFFFFFFF)),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  tearDown(shim.SelectionMenuConfig.reset);

  testWidgets('滚动后重新检测：选区滑到固定浮层下面 => 手柄隐藏', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pump(tester);
      final Rect r = tester.getRect(find.byType(SelectionText));
      // 选中第 1 行（此时在浮层下方，正常可见）
      await tester.longPressAt(Offset(r.left + 30, r.top + 10));
      await tester.pumpAndSettle();
      expect(SelectionMenuSelectionCache.plainText, 'AAAAAAAAAA');
      expect(anyHandleVisible(tester), isTrue, reason: '未滚动时该行可见，手柄应显示');

      // 滚动让第 1 行滑到浮层下面
      await tester.drag(find.byType(ListView), const Offset(0, -160));
      await tester.pumpAndSettle();
      expect(
        anyHandleVisible(tester),
        isFalse,
        reason: '滚动后该行被浮层完全盖住，手柄应隐藏',
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('滚动后重新检测：从浮层下面滑出来 => 手柄重新显示', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pump(tester);
      final Rect r = tester.getRect(find.byType(SelectionText));
      // 先把选区滚到浮层下面
      await tester.longPressAt(Offset(r.left + 30, r.top + 10));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -160));
      await tester.pumpAndSettle();
      expect(anyHandleVisible(tester), isFalse, reason: '滚动后应被盖住而隐藏');

      // 再滚回来，应重新显示
      await tester.drag(find.byType(ListView), const Offset(0, 160));
      await tester.pumpAndSettle();
      expect(
        anyHandleVisible(tester),
        isTrue,
        reason: '滚回可见区域后手柄应重新显示',
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
