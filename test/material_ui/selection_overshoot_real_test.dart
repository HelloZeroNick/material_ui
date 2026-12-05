import 'support/selection_text.dart';
import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as shim;
import 'package:material_ui/src/compat/paragraph.dart' as compat;

// 视频简介的典型形态：硬换行分段 + 每行都可能被软换行折开。
// 宽 300、字号 14 => 每行约 21 个字符，这里刻意让每段短于一行。
const String _desc = 'AAAAAAAAAA\nCCCCCCCCCC\nEEEEEEEEEE\nGGGGGGGGGG';

Finder get _handles => find.byWidgetPredicate(
  (Widget w) => w is CustomPaint && w.painter is OhosSelectionHandlePainter,
);

compat.RenderParagraph _paragraph(WidgetTester tester) =>
    tester.allRenderObjects.whereType<compat.RenderParagraph>().first;

List<Rect> _handleRects(WidgetTester tester) => _handles
    .evaluate()
    .map((e) => tester.getRect(find.byWidget(e.widget)))
    .toList()
  ..sort((a, b) => a.center.dx.compareTo(b.center.dx));

/// 真实层级：页面里是 CustomScrollView + SliverPadding，简介本身用 SelectionText。
Future<Rect> _pump(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: CustomScrollView(
          slivers: <Widget>[
            const SliverToBoxAdapter(child: SizedBox(height: 260)),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              sliver: SliverToBoxAdapter(
                child: SelectionText(_desc, style: const TextStyle(fontSize: 14)),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tester.getRect(find.byType(SelectionText));
}

Future<void> _handleDrag(WidgetTester tester, Offset from, Offset to) async {
  final TestGesture g =
      await tester.startGesture(from, kind: PointerDeviceKind.touch);
  await tester.pump(const Duration(milliseconds: 50));
  await g.moveTo(to);
  await tester.pump(const Duration(milliseconds: 50));
  await g.up();
  await tester.pumpAndSettle();
}

/// 两个端点都必须落在「有选中字符的那一行」上；同一条规则也保证了手柄不会
/// 被画到没有选中内容的行上。
void _expectEndpointsOnSelectedRows(WidgetTester tester, String label) {
  final String? selected = SelectionMenuSelectionCache.plainText;
  if (selected == null || selected.isEmpty) {
    return;
  }
  final compat.RenderParagraph p = _paragraph(tester);
  final String plain = p.text.toPlainText();
  final int startOffset = plain.indexOf(selected);
  expect(startOffset, isNonNegative, reason: label + ': 选中文本不在原文里');
  final SelectableRegionState st =
      tester.state<SelectableRegionState>(find.byType(SelectableRegion));
  final List<Offset> eps = st.selectionEndpoints.map((e) => e.point).toList();
  expect(eps, hasLength(2));

  Rect charBox(int offset) => p
      .getBoxesForSelection(
        TextSelection(baseOffset: offset, extentOffset: offset + 1),
        boxHeightStyle: BoxHeightStyle.includeLineSpacingMiddle,
      )
      .first
      .toRect();

  final Rect firstBox = charBox(startOffset);
  final Rect lastBox = charBox(startOffset + selected.length - 1);
  expect(
    eps.any(
      (Offset o) =>
          (o.dx - firstBox.left).abs() < 1.5 &&
          (o.dy - firstBox.bottom).abs() < 1.5,
    ),
    isTrue,
    reason: label + ': 首端应在首个选中字符所在行 ' + firstBox.toString() +
        '，实际 ' + eps.toString(),
  );
  expect(
    eps.any(
      (Offset o) =>
          (o.dx - lastBox.right).abs() < 1.5 &&
          (o.dy - lastBox.bottom).abs() < 1.5,
    ),
    isTrue,
    reason: label + ': 尾端应在末个选中字符所在行 ' + lastBox.toString() +
        '，实际 ' + eps.toString(),
  );
}

void main() {
  tearDown(shim.SelectionMenuConfig.reset);

  testWidgets('简介：手柄向右上拖出块外，只往前选到第二行', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      final Rect r = await _pump(tester);
      await tester.longPressAt(Offset(r.left + 60, r.top + 50));
      await tester.pumpAndSettle();
      expect(SelectionMenuSelectionCache.plainText, 'EEEEEEEEEE');

      await _handleDrag(
        tester,
        _handleRects(tester).last.center,
        Offset(r.right + 200, r.top - 300),
      );
      final String? selected =
          SelectionMenuSelectionCache.plainText?.replaceAll('\n', '');
      expect(
        selected,
        isNot(contains('AAAAAAAAAA')),
        reason: '第 1 行不该被选中，实际 ' + selected.toString(),
      );
      expect(
        selected,
        contains('CCCCCCCCCC'),
        reason: '应一直选到第 2 行，实际 ' + selected.toString(),
      );
      _expectEndpointsOnSelectedRows(tester, '右上越界');
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('简介：手柄向左下拖出块外，只往后选到倒数第二行', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      final Rect r = await _pump(tester);
      await tester.longPressAt(Offset(r.left + 60, r.top + 30));
      await tester.pumpAndSettle();

      await _handleDrag(
        tester,
        _handleRects(tester).last.center,
        Offset(r.left - 200, r.bottom + 300),
      );
      final String? selected =
          SelectionMenuSelectionCache.plainText?.replaceAll('\n', '');
      expect(
        selected,
        isNot(contains('GGGGGGGGGG')),
        reason: '最后一行不该被选中，实际 ' + selected.toString(),
      );
      _expectEndpointsOnSelectedRows(tester, '左下越界');
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('简介：纯纵向拖出块外仍按手指 x 定位', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      final Rect r = await _pump(tester);
      await tester.longPressAt(Offset(r.left + 60, r.top + 50));
      await tester.pumpAndSettle();
      await _handleDrag(
        tester,
        _handleRects(tester).last.center,
        Offset(r.left + 60, r.top - 300),
      );
      final String? selected =
          SelectionMenuSelectionCache.plainText?.replaceAll('\n', '');
      expect(selected, isNotNull);
      expect(
        selected,
        isNot('AAAAAAAAAA'),
        reason: '手指 x 在中部，不该整行全选，实际 ' + selected.toString(),
      );
      _expectEndpointsOnSelectedRows(tester, '纯纵向越界');
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
