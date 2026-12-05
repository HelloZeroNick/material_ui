import 'dart:ui' show BoxHeightStyle, PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as shim;
import 'package:material_ui/src/compat/paragraph.dart' as compat;

Finder get _handles => find.byWidgetPredicate(
  (Widget w) => w is CustomPaint && w.painter is OhosSelectionHandlePainter,
);

Future<void> _pump(WidgetTester tester, String text, {double width = 300}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: shim.SelectionArea(
              child: shim.Text(text, style: const TextStyle(fontSize: 16, height: 1.7)),
            ),
          ),
        ),
      ),
    ),
  );
  for (int i = 0; i < 4; i++) {
    await tester.pump();
  }
}

Future<void> _drag(WidgetTester tester, Rect handle, Offset to) async {
  final TestGesture g = await tester.startGesture(handle.center, kind: PointerDeviceKind.touch);
  await tester.pump(const Duration(milliseconds: 50));
  await g.moveTo(to);
  await tester.pump(const Duration(milliseconds: 50));
  await g.up();
  await tester.pumpAndSettle();
}

void main() {
  tearDown(shim.SelectionMenuConfig.reset);

  testWidgets('止手柄拖过起端：左右手柄可以交换（选区不丢）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      const String fullText = 'AAAAA BBBBB\nCCCCC DDDDD\nEEEEE FFFFF';
      await _pump(tester, fullText);
      final Rect r = tester.getRect(find.byType(shim.Text));
      await tester.longPressAt(Offset(r.left + 4, r.top + 40)); // 第 2 行 “CCCCC”
      await tester.pumpAndSettle();
      expect(SelectionMenuSelectionCache.plainText, 'CCCCC');

      await _drag(tester, tester.getRect(_handles.at(1)), Offset(r.left + 1, r.top + 20));

      // 两端交换后选区仍在（之前被错误地夹成折叠）
      final String? selected = SelectionMenuSelectionCache.plainText;
      expect(selected, isNotEmpty);
      expect(_handles, findsNWidgets(2));

      // 交换成功后两端仍在「选中内容所在的那一行」：首端在首个选中字符左缘、
      // 尾端在末个选中字符右缘。不能再用「两端 dy 必不同」判断——交换后选区
      // 可以整段落在同一行（比如本例的 'AAAAA BBBBB'），那时两端本就同一行。
      final int startOffset = fullText.indexOf(selected!);
      expect(startOffset, isNonNegative);
      final compat.RenderParagraph p =
          tester.allRenderObjects.whereType<compat.RenderParagraph>().first;
      Rect charBox(int offset) => p
          .getBoxesForSelection(
            TextSelection(baseOffset: offset, extentOffset: offset + 1),
            boxHeightStyle: BoxHeightStyle.includeLineSpacingMiddle,
          )
          .first
          .toRect();
      final Rect firstBox = charBox(startOffset);
      final Rect lastBox = charBox(startOffset + selected.length - 1);
      final List<Offset> eps = tester
          .state<SelectableRegionState>(find.byType(SelectableRegion))
          .selectionEndpoints
          .map((e) => e.point)
          .toList();
      expect(eps, hasLength(2));
      expect(
        eps.any(
          (Offset pt) =>
              (pt.dx - firstBox.left).abs() < 1.0 &&
              (pt.dy - firstBox.bottom).abs() < 1.0,
        ),
        isTrue,
        reason: '首端应在首个选中字符所在行 $firstBox，实际 $eps',
      );
      expect(
        eps.any(
          (Offset pt) =>
              (pt.dx - lastBox.right).abs() < 1.0 &&
              (pt.dy - lastBox.bottom).abs() < 1.0,
        ),
        isTrue,
        reason: '尾端应在末个选中字符所在行 $lastBox，实际 $eps',
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('软换行处止手柄贴上一行行尾（不会停在下一行行首）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pump(tester, 'AAAAA BBBBB CCCCC DDDDD EEEEE FFFFF GGGGG', width: 160);
      final Rect r = tester.getRect(find.byType(shim.Text));
      await tester.longPressAt(Offset(r.left + 4, r.top + 10));
      await tester.pumpAndSettle();

      await _drag(tester, tester.getRect(_handles.at(1)), Offset(r.left + 1, r.top + 60));

      final SelectableRegionState st = tester.state<SelectableRegionState>(find.byType(SelectableRegion));
      final List<Offset> eps = st.selectionEndpoints.map((e) => e.point).toList();
      // 止端落在上一行（行高 27.2，第一行 0..27 左右），而不是下一行行首
      expect(eps.last.dy, lessThan(30));
      expect(eps.last.dx, greaterThan(1));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
