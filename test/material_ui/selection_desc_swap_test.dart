import 'support/selection_text.dart';
import 'dart:ui' show BoxHeightStyle, PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as shim;
import 'package:material_ui/src/compat/paragraph.dart' as compat;

// 贴近视频简介：硬换行 + 超长行（软换行），逐段包 TextSpan（模拟 buildDesc 的多段结构）。
const String _desc = '这是一段视频简介，用来测试选区手柄的落点。\n'
    '第二行：包含一些较长的文字，让它自然软换行排版出更多行来。\n'
    '第三行：https://www.bilibili.com/video/BV1xx411c7mD 这样的链接。\n'
    '第四行：结束。';

// 贴近评论：多段（含 WidgetSpan 徽标）+ 硬换行正文
const String _comment = 'AAAAAA\nBBBBBB\nCCCCCC DDDDDD EEEEEE FFFFFF';

Finder get _handles => find.byWidgetPredicate(
  (Widget w) => w is CustomPaint && w.painter is OhosSelectionHandlePainter,
);

List<Rect> _handleRects(WidgetTester tester) => _handles
    .evaluate()
    .map((e) => tester.getRect(find.byWidget(e.widget)))
    .toList()
  ..sort((a, b) => a.center.dx.compareTo(b.center.dx));

Future<void> _drag(WidgetTester tester, Offset from, Offset to) async {
  final TestGesture g =
      await tester.startGesture(from, kind: PointerDeviceKind.touch);
  await tester.pump(const Duration(milliseconds: 50));
  await g.moveTo(to);
  await tester.pump(const Duration(milliseconds: 50));
  await g.up();
  await tester.pumpAndSettle();
}

/// 端点必须落在「有选中字符的那一行」：
/// 首端在首个选中字符左缘、尾端在末个选中字符右缘、同一行框下沿。
/// 这是原生选区的可视语义；端点在没选中内容的行上会在这里失败。
void _expectEndpointsInsideSelection(WidgetTester tester, String label) {
  final compat.RenderParagraph p =
      tester.allRenderObjects.whereType<compat.RenderParagraph>().first;
  final SelectableRegionState st =
      tester.state<SelectableRegionState>(find.byType(SelectableRegion));
  final List<Offset> eps = st.selectionEndpoints.map((e) => e.point).toList();
  final String plain = p.text.toPlainText();
  final String? selected = SelectionMenuSelectionCache.plainText;
  expect(selected, isNotNull, reason: label + ': 选区不该丢');
  expect(selected, isNotEmpty, reason: label + ': 选区不该折叠');
  final int startOffset = plain.indexOf(selected!);
  expect(startOffset, isNonNegative, reason: label + ': 选中文本不在原文里');

  Rect charBox(int offset) => p
      .getBoxesForSelection(
        TextSelection(baseOffset: offset, extentOffset: offset + 1),
        boxHeightStyle: BoxHeightStyle.includeLineSpacingMiddle,
      )
      .first
      .toRect();

  final Rect firstBox = charBox(startOffset);
  final Rect lastBox = charBox(startOffset + selected.length - 1);
  expect(eps, hasLength(2));
  expect(
    eps.any(
      (Offset pt) =>
          (pt.dx - firstBox.left).abs() < 1.5 &&
          (pt.dy - firstBox.bottom).abs() < 1.5,
    ),
    isTrue,
    reason: label +
        ': 首端应在首个选中字符所在行 ' +
        firstBox.toString() +
        '，实际 ' +
        eps.toString(),
  );
  expect(
    eps.any(
      (Offset pt) =>
          (pt.dx - lastBox.right).abs() < 1.5 &&
          (pt.dy - lastBox.bottom).abs() < 1.5,
    ),
    isTrue,
    reason: label +
        ': 尾端应在末个选中字符所在行 ' +
        lastBox.toString() +
        '，实际 ' +
        eps.toString(),
  );
}

Future<void> _pumpDesc(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: SelectionText.rich(
              TextSpan(
                children: [
                  TextSpan(text: _desc.substring(0, 20)),
                  TextSpan(
                    text: _desc.substring(20),
                    style: const TextStyle(color: Colors.blue),
                  ),
                ],
              ),
              style: const TextStyle(height: 1.4, fontSize: 16),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpComment(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 160,
            child: SelectionText.rich(
              TextSpan(
                children: [
                  const WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: SizedBox(
                      width: 20,
                      height: 12,
                      child: ColoredBox(color: Colors.red),
                    ),
                  ),
                  const TextSpan(text: ' '),
                  TextSpan(text: _comment),
                ],
              ),
              style: const TextStyle(height: 1.4, fontSize: 16),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  tearDown(shim.SelectionMenuConfig.reset);

  testWidgets('简介：交换手柄后继续拖动，端点不跑到未选中的行', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pumpDesc(tester);
      final Rect r = tester.getRect(find.byType(SelectionText));
      await tester.longPressAt(Offset(r.left + 40, r.top + 30));
      await tester.pumpAndSettle();
      _expectEndpointsInsideSelection(tester, '长按');

      // 右手柄往上拖过起端 => 交换左右手柄
      await _drag(
        tester,
        _handleRects(tester).last.center,
        Offset(r.left + 2, r.top + 8),
      );
      _expectEndpointsInsideSelection(tester, '交换后');

      // 交换后继续拖两端逐行扫过：任何时候端点都必须在有选中内容的那一行
      for (final double y in <double>[8, 30, 55, 80, 105]) {
        await _drag(
          tester,
          _handleRects(tester).first.center,
          Offset(r.left + 2, r.top + y),
        );
        final String? sel = SelectionMenuSelectionCache.plainText;
        if (sel != null && sel.isNotEmpty) {
          _expectEndpointsInsideSelection(tester, '左边拖到 y=' + y.toInt().toString());
        }
      }
      for (final double y in <double>[8, 30, 55, 80, 105]) {
        await _drag(
          tester,
          _handleRects(tester).last.center,
          Offset(r.left + 2, r.top + y),
        );
        final String? sel = SelectionMenuSelectionCache.plainText;
        if (sel != null && sel.isNotEmpty) {
          _expectEndpointsInsideSelection(tester, '右边拖到 y=' + y.toInt().toString());
        }
      }
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('评论：含 WidgetSpan 分片时交换手柄后端点仍正常', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pumpComment(tester);
      final Rect r = tester.getRect(find.byType(SelectionText));
      await tester.longPressAt(Offset(r.left + 20, r.top + 30));
      await tester.pumpAndSettle();
      _expectEndpointsInsideSelection(tester, '长按');

      await _drag(
        tester,
        _handleRects(tester).last.center,
        Offset(r.left + 2, r.top + 8),
      );
      _expectEndpointsInsideSelection(tester, '交换后');

      for (final double y in <double>[8, 30, 55]) {
        await _drag(
          tester,
          _handleRects(tester).first.center,
          Offset(r.left + 2, r.top + y),
        );
        final String? sel = SelectionMenuSelectionCache.plainText;
        if (sel != null && sel.isNotEmpty) {
          _expectEndpointsInsideSelection(tester, '左边拖到 y=' + y.toInt().toString());
        }
      }
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
