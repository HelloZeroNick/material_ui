import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as shim;

const String _text = 'AAAAA BBBBB CCCCC DDDDD EEEEE FFFFF GGGGG HHHHH';

Future<({ScrollController controller, Rect textRect})> _pump(
  WidgetTester tester,
) async {
  final ScrollController controller = ScrollController();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          height: 60,
          width: 200,
          child: SingleChildScrollView(
            controller: controller,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: 1200,
              child: shim.SelectionArea(
                child: shim.Text(_text, style: const TextStyle(fontSize: 14)),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (controller: controller, textRect: tester.getRect(find.byType(shim.Text)));
}

/// 分段横向拖动（真实的滑动会更接近这个形状；单步大位移会让 SDK 先赢）。
Future<void> _horizontalDrag(WidgetTester tester, Offset from, {int steps = 15}) async {
  final TestGesture g = await tester.startGesture(from);
  await tester.pump(const Duration(milliseconds: 16));
  for (int i = 0; i < steps; i++) {
    await g.moveBy(const Offset(-10, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await g.up();
  // 不用 pumpAndSettle：已有选区时工具栏/放大镜动画会一直持续，settle 会超时。
  for (int i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  tearDown(shim.SelectionMenuConfig.reset);

  testWidgets('无选区时横向拖拽 => 正常横向滚动', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      final r = await _pump(tester);
      await _horizontalDrag(tester, Offset(r.textRect.left + 150, r.textRect.top + 20));
      expect(
        r.controller.offset,
        greaterThan(100),
        reason: '横向可滚动容器里应当能滑动，实际 offset=' + r.controller.offset.toString(),
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('无选区时横向拖拽不应误产生选区', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      final r = await _pump(tester);
      await _horizontalDrag(tester, Offset(r.textRect.left + 150, r.textRect.top + 20));
      expect(SelectionMenuSelectionCache.plainText, isNull);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('无选区时长按选词仍然可用', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      final r = await _pump(tester);
      await tester.longPressAt(Offset(r.textRect.left + 20, r.textRect.top + 20));
      // 不用 pumpAndSettle：窄容器里工具栏/放大镜会长期重复动画，settle 会超时。
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        SelectionMenuSelectionCache.plainText,
        isNotNull,
        reason: '长按选词不该被滚动守卫影响',
      );
      expect(SelectionMenuSelectionCache.plainText, isNotEmpty);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('已有选区后横向拖拽 => 不再接管滚动（让位给选区操作）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      final r = await _pump(tester);
      // 先建立选区
      await tester.longPressAt(Offset(r.textRect.left + 20, r.textRect.top + 20));
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(SelectionMenuSelectionCache.plainText, isNotNull);
      final double before = r.controller.offset;

      // 有选区时横向拖拽：守卫不应当接管，offset 基本不变
      await _horizontalDrag(tester, Offset(r.textRect.left + 150, r.textRect.top + 20));
      expect(
        (r.controller.offset - before).abs(),
        lessThan(100),
        reason: '已有选区时不该由守卫接管滚动，实际 offset 变化 ' +
            (r.controller.offset - before).toString(),
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
