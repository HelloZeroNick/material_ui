import 'dart:ui' show BoxHeightStyle, PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as shim;
import 'package:material_ui/src/compat/paragraph.dart' as compat;

// Ahem：fontSize 16 => 每字符 16px；宽度 160 => 每行 10 个字符，
// 软换行按空格回退：'AAAAA ' / 'BBBBB ' / ...
const String _text = 'AAAAA BBBBB CCCCC DDDDD EEEEE FFFFF GGGGG';

Finder get _handles => find.byWidgetPredicate(
  (Widget w) => w is CustomPaint && w.painter is OhosSelectionHandlePainter,
);

compat.RenderParagraph _paragraph(WidgetTester tester) =>
    tester.allRenderObjects.whereType<compat.RenderParagraph>().first;

Rect _charBox(compat.RenderParagraph p, int offset) => p
    .getBoxesForSelection(
      TextSelection(baseOffset: offset, extentOffset: offset + 1),
      boxHeightStyle: BoxHeightStyle.includeLineSpacingMiddle,
    )
    .first
    .toRect();

/// 端点必须落在「有选中内容的那一行」，且首端在首个选中字符左缘、尾端在末个选中字符右缘。
/// 这是原生选区的可视语义；端点在没选中内容的行上（上一版 bug）会在这里失败。
void _expectEndpointsMatchSelection(
  WidgetTester tester, {
  required String fullText,
  required String selected,
}) {
  expect(selected, isNotEmpty);
  final int startOffset = fullText.indexOf(selected);
  expect(startOffset, isNonNegative, reason: '选中文本 $selected 不在原文里');
  expect(
    fullText.indexOf(selected, startOffset + 1),
    -1,
    reason: '测试用的选中文本必须唯一',
  );
  final int endOffset = startOffset + selected.length;
  final compat.RenderParagraph p = _paragraph(tester);
  final Rect firstBox = _charBox(p, startOffset);
  final Rect lastBox = _charBox(p, endOffset - 1);

  final SelectableRegionState st =
      tester.state<SelectableRegionState>(find.byType(SelectableRegion));
  final List<Offset> points =
      st.selectionEndpoints.map((e) => e.point).toList();
  expect(points, hasLength(2));

  final bool hasLeading = points.any(
    (Offset pt) =>
        (pt.dx - firstBox.left).abs() < 1.0 &&
        (pt.dy - firstBox.bottom).abs() < 1.0,
  );
  final bool hasTrailing = points.any(
    (Offset pt) =>
        (pt.dx - lastBox.right).abs() < 1.0 &&
        (pt.dy - lastBox.bottom).abs() < 1.0,
  );
  expect(
    hasLeading,
    isTrue,
    reason: '首端应在首个选中字符所在行 $firstBox，实际 $points',
  );
  expect(
    hasTrailing,
    isTrue,
    reason: '尾端应在末个选中字符所在行 $lastBox，实际 $points',
  );
}

Future<void> _pump(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 160,
            child: shim.SelectionArea(
              child: shim.Text(
                _text,
                style: const TextStyle(fontSize: 16, height: 1.7),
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

Future<void> _touchDrag(WidgetTester tester, Rect handle, Offset to) async {
  final TestGesture g =
      await tester.startGesture(handle.center, kind: PointerDeviceKind.touch);
  await tester.pump(const Duration(milliseconds: 50));
  await g.moveTo(to);
  await tester.pump(const Duration(milliseconds: 50));
  await g.up();
  await tester.pumpAndSettle();
}

void main() {
  tearDown(shim.SelectionMenuConfig.reset);

  testWidgets('正向：止手柄拖到下一行行首 -> 贴上一行行尾', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pump(tester);
      final Rect r = tester.getRect(find.byType(shim.Text));
      await tester.longPressAt(Offset(r.left + 4, r.top + 10));
      await tester.pumpAndSettle();
      expect(SelectionMenuSelectionCache.plainText, 'AAAAA');

      await _touchDrag(
        tester,
        tester.getRect(_handles.at(1)),
        Offset(r.left + 1, r.top + 60),
      );

      final String? selected = SelectionMenuSelectionCache.plainText;
      // 拖到下一行行首 => 选区止于上一行末（含空格）
      _expectEndpointsMatchSelection(
        tester,
        fullText: _text,
        selected: selected!,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('反向（左右手柄交换后）：尾端起端落在边界也不跑到未选中行', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pump(tester);
      final Rect r = tester.getRect(find.byType(shim.Text));
      // 从第 2 行行首往左上拖到第 1 行中部 => 反向选区，尾端（start）落在行边界
      await _mouseDrag(
        tester,
        Offset(r.left + 1, r.top + 40),
        Offset(r.left + 60, r.top + 10),
      );
      final String? selected = SelectionMenuSelectionCache.plainText;
      _expectEndpointsMatchSelection(
        tester,
        fullText: _text,
        selected: selected!,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('反向（左右手柄交换后）：首端止端落在边界也不跑到未选中行', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pump(tester);
      final Rect r = tester.getRect(find.byType(shim.Text));
      // 从第 2 行行尾往左拖回第 2 行行首 => 反向选区，首端（end）落在行边界
      await _mouseDrag(
        tester,
        Offset(r.right - 2, r.top + 40),
        Offset(r.left + 1, r.top + 40),
      );
      final String? selected = SelectionMenuSelectionCache.plainText;
      _expectEndpointsMatchSelection(
        tester,
        fullText: _text,
        selected: selected!,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
  testWidgets('先交换手柄、再继续拖动尾端到边界（用户复现路径）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pump(tester);
      final Rect r = tester.getRect(find.byType(shim.Text));
      // 选中第 2 行的 BBBBB
      await tester.longPressAt(Offset(r.left + 4, r.top + 40));
      await tester.pumpAndSettle();
      expect(SelectionMenuSelectionCache.plainText, 'BBBBB');

      // 止手柄往上拖过起端：交换左右手柄
      await _touchDrag(
        tester,
        tester.getRect(_handles.at(1)),
        Offset(r.left + 40, r.top + 10),
      );
      // 交换成功：选区仍在、且没有被夹成折叠。
      final String? afterSwap = SelectionMenuSelectionCache.plainText;
      expect(afterSwap, isNotNull);
      expect(afterSwap, isNotEmpty);
      // 交换的那一刻就应该正常：两个端点都要落在「有选中内容的那一行」。
      // 具体选到第 1 行的哪几个字符由手指的 x 决定，这里不固定（见本用例末尾）。
      _expectEndpointsMatchSelection(
        tester,
        fullText: _text,
        selected: afterSwap!,
      );

      // 交换后视觉右侧手柄是数据上的 start（尾端）：继续往下拖到第 3 行行首
      final List<Rect> rects = <Rect>[
        tester.getRect(_handles.at(0)),
        tester.getRect(_handles.at(1)),
      ]..sort((a, b) => a.center.dx.compareTo(b.center.dx));
      await _touchDrag(tester, rects.last, Offset(r.left + 1, r.top + 90));

      final String? selected = SelectionMenuSelectionCache.plainText;
      _expectEndpointsMatchSelection(
        tester,
        fullText: _text,
        selected: selected!,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('多行正向选区：两端都在选中内容所在行', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pump(tester);
      final Rect r = tester.getRect(find.byType(shim.Text));
      await _mouseDrag(
        tester,
        Offset(r.left + 40, r.top + 10),
        Offset(r.left + 40, r.top + 60),
      );
      final String? selected = SelectionMenuSelectionCache.plainText;
      _expectEndpointsMatchSelection(
        tester,
        fullText: _text,
        selected: selected!,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('多行反向选区：两端都在选中内容所在行', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pump(tester);
      final Rect r = tester.getRect(find.byType(shim.Text));
      await _mouseDrag(
        tester,
        Offset(r.left + 40, r.top + 60),
        Offset(r.left + 40, r.top + 10),
      );
      final String? selected = SelectionMenuSelectionCache.plainText;
      _expectEndpointsMatchSelection(
        tester,
        fullText: _text,
        selected: selected!,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
