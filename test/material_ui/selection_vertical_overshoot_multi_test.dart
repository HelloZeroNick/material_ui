// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

/// 纵向拖出文本块时，真机形态下的「端点吸附到段落角点」回归测试。
///
/// 之前的单段落用例不够：真实页面是多段文章（段与段相邻）、滚动列表（视口外还有
/// `cacheExtent` 缓存的段落）。归属判断只要被相邻段/离屏段抢走，端点就会退回
/// `SelectionUtils.adjustDragOffset` 的角点吸附，表现为「往前/往后全选」。
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart' as widgets;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const Rect _caretPrototype = Rect.fromLTWH(0.0, 0.0, 2.0, 20.0);
const TextStyle _style = TextStyle(fontSize: 14);

const List<String> _lines = <String>[
  'aaaa bbbb cccc dddd',
  'eeee ffff gggg hhhh',
  'iiii jjjj kkkk llll',
  'mmmm nnnn oooo pppp',
];

Offset _positionAt(RenderParagraph paragraph, int offset) {
  return paragraph.localToGlobal(
    paragraph.getOffsetForCaret(TextPosition(offset: offset), _caretPrototype),
  );
}

(int, int)? _selectionOf(RenderParagraph paragraph) {
  final List<TextSelection> selections = paragraph.selections;
  if (selections.isEmpty) {
    return null;
  }
  return (selections.first.start, selections.first.end);
}

Future<void> _mouseDrag(WidgetTester tester, Offset from, Offset to) async {
  final TestGesture gesture = await tester.startGesture(
    from,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump(const Duration(milliseconds: 20));
  await gesture.moveTo(to);
  await tester.pump(const Duration(milliseconds: 20));
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  Future<List<RenderParagraph>> pumpColumn(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SelectionArea(
          child: widgets.Padding(
            padding: const widgets.EdgeInsets.only(top: 200, bottom: 200),
            child: widgets.Column(
              mainAxisSize: widgets.MainAxisSize.min,
              crossAxisAlignment: widgets.CrossAxisAlignment.start,
              children: <Widget>[
                for (final String line in _lines) Text(line, style: _style),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return tester
        .renderObjectList<RenderParagraph>(find.byType(RichText))
        .toList();
  }

  testWidgets('多段相邻：往上拖出首段上沿，端点停在手指 x 而不是段首', (WidgetTester tester) async {
    final List<RenderParagraph> paragraphs = await pumpColumn(tester);
    // 手指 x 对准第 5 个字符（Ahem 字号 14 => 每字符 14）。
    final Offset from = _positionAt(paragraphs[1], 5);
    await _mouseDrag(
      tester,
      from,
      Offset(from.dx, _positionAt(paragraphs[0], 0).dy - 120),
    );

    final (int, int)? first = _selectionOf(paragraphs[0]);
    expect(first, isNotNull);
    // 修复前：角点吸附 => 首段从 0 开始（往前全选）。
    // 修复后：首段从手指 x 开始（第 5 个字符附近）。
    expect(
      first!.$1,
      closeTo(5, 2),
      reason: '首段起点应保留手指 x（第 5 个字符），不该落到段首，实际 $first',
    );
  });

  testWidgets('多段相邻：往下拖出末段下沿，端点停在手指 x 而不是段尾', (WidgetTester tester) async {
    final List<RenderParagraph> paragraphs = await pumpColumn(tester);
    final Offset from = _positionAt(paragraphs[1], 2);
    await _mouseDrag(
      tester,
      from,
      Offset(
        _positionAt(paragraphs[2], 2).dx,
        _positionAt(paragraphs[3], 0).dy + 160,
      ),
    );

    final (int, int)? last = _selectionOf(paragraphs[3]);
    expect(last, isNotNull);
    // 修复前：角点吸附 => 末段整行被选中（往后全选）。
    // 修复后：末段只选到手指 x（第 2 个字符附近）。
    expect(
      last!.$2,
      lessThan(_lines[3].length),
      reason: '末段终点应保留手指 x，不该吸到段尾，实际 $last',
    );
    // 中间段仍然整段选中（跨段落拖选的既有行为不能回退）。
    expect(_selectionOf(paragraphs[2]), (0, _lines[2].length));
  });

  testWidgets('滚动列表：视口外缓存段落不抢归属，往上拖出首行仍按手指 x', (WidgetTester tester) async {
    final ScrollController controller =
        ScrollController(initialScrollOffset: 200);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SelectionArea(
          child: widgets.ListView(
            controller: controller,
            cacheExtent: 600,
            children: <Widget>[
              for (int i = 0; i < 30; i++)
                Text('line${i.toString().padLeft(2, '0')} $_lines[0]', style: _style),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final List<RenderParagraph> paragraphs =
        tester.renderObjectList<RenderParagraph>(find.byType(RichText)).toList();
    // 屏幕顶部第一段：指针越出视口上沿后，端点应该落在它身上。
    final RenderParagraph top = paragraphs.firstWhere(
      (RenderParagraph p) =>
          (p.localToGlobal(Offset.zero) & p.size).bottom > 0,
    );
    // 从下面一段的中间起手，往上拖出屏幕。
    final RenderParagraph anchor = paragraphs.firstWhere(
      (RenderParagraph p) => p.localToGlobal(Offset.zero).dy > 120,
    );
    final Offset from = _positionAt(anchor, 6);
    await _mouseDrag(
      tester,
      from,
      Offset(from.dx, -200),
    );

    final (int, int)? selection = _selectionOf(top);
    expect(selection, isNotNull);
    expect(
      selection!.$1,
      closeTo(6, 2),
      reason: '视口外缓存的段落不该抢走归属，端点应停在手指 x，实际 $selection',
    );
  });
}
