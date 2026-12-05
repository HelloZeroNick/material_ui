import 'dart:ui' show BoxHeightStyle, PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as shim;
import 'package:material_ui/src/compat/paragraph.dart' as compat;

// 硬换行（视频简介那种多行文本）：宽 100、fontSize 16 => 一行正好 6 个字符。
// 0..5 = 'AAAAAA'，6 = '\n'，7..12 = 'BBBBBB'，13 = '\n'，14..19 = 'CCCCCC'
const String _text = 'AAAAAA\nBBBBBB\nCCCCCC';

compat.RenderParagraph _paragraph(WidgetTester tester) =>
    tester.allRenderObjects.whereType<compat.RenderParagraph>().first;

Rect _charBox(compat.RenderParagraph p, int offset) => p
    .getBoxesForSelection(
      TextSelection(baseOffset: offset, extentOffset: offset + 1),
      boxHeightStyle: BoxHeightStyle.includeLineSpacingMiddle,
    )
    .first
    .toRect();

Future<void> _pump(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 100,
            child: shim.SelectionArea(
              child: shim.Text(
                _text,
                style: const TextStyle(fontSize: 16, height: 1.4),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _mouseDrag(WidgetTester tester, Offset from, Offset to) async {
  final TestGesture g =
      await tester.startGesture(from, kind: PointerDeviceKind.mouse);
  await tester.pump(const Duration(milliseconds: 20));
  await g.moveTo(to);
  await tester.pump(const Duration(milliseconds: 20));
  await g.up();
  await tester.pumpAndSettle();
}

List<Offset> _endpoints(WidgetTester tester) => tester
    .state<SelectableRegionState>(find.byType(SelectableRegion))
    .selectionEndpoints
    .map((e) => e.point)
    .toList();

/// 尾端必须落在「末个选中字符所在行」的行尾，而不是下一行（那行没选中任何字符）。
void _expectTrailingOnLastSelectedChar(WidgetTester tester, int lastCharOffset) {
  final Rect box = _charBox(_paragraph(tester), lastCharOffset);
  final List<Offset> pts = _endpoints(tester);
  expect(pts, hasLength(2));
  final bool ok = pts.any(
    (Offset pt) =>
        (pt.dx - box.right).abs() < 1.5 && (pt.dy - box.bottom).abs() < 1.5,
  );
  expect(
    ok,
    isTrue,
    reason: '尾端应贴在末个选中字符($lastCharOffset)所在行 ' +
        box.toString() +
        ' 的行尾，实际端点 ' +
        pts.toString(),
  );
}

void main() {
  tearDown(shim.SelectionMenuConfig.reset);

  testWidgets('硬换行：从第 2 行拖到第 3 行行首，尾端留在第 2 行行尾', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pump(tester);
      final Rect r = tester.getRect(find.byType(shim.Text));
      // 第 2 行左缘 -> 第 3 行左缘：止端落在紧跟 '\n' 的 offset 14（第 3 行行首）
      await _mouseDrag(
        tester,
        Offset(r.left + 1, r.top + 25),
        Offset(r.left + 1, r.top + 50),
      );
      expect(SelectionMenuSelectionCache.plainText, 'BBBBBB\n');
      // 末个选中字符是 offset 13 的换行符，它属于第 2 行
      _expectTrailingOnLastSelectedChar(tester, 13);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('硬换行反向：从第 3 行拖回第 2 行行首，尾端同样留在第 2 行', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pump(tester);
      final Rect r = tester.getRect(find.byType(shim.Text));
      await _mouseDrag(
        tester,
        Offset(r.left + 1, r.top + 50),
        Offset(r.left + 1, r.top + 25),
      );
      expect(SelectionMenuSelectionCache.plainText, 'BBBBBB\n');
      _expectTrailingOnLastSelectedChar(tester, 13);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('硬换行 + 软换行混合：尾端仍贴在有选中内容的那一行', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pump(tester);
      final Rect r = tester.getRect(find.byType(shim.Text));
      // 第 1 行拖到第 2 行行首（'\n' 在 offset 6）
      await _mouseDrag(
        tester,
        Offset(r.left + 1, r.top + 5),
        Offset(r.left + 1, r.top + 25),
      );
      expect(SelectionMenuSelectionCache.plainText, 'AAAAAA\n');
      _expectTrailingOnLastSelectedChar(tester, 6);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
