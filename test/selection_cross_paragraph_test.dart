// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

/// 跨段落拖选时「每段都缺开头 x 个字符」的回归测试。
///
/// 现象（修复前）：首行从第 x 个字符起选，被选中的每一段都从第 x 个字符开始
/// 选；从末行倒数第 x 个字符起选，末段也相应少 x 个字符。
///
/// 根因见 `src/compat/paragraph.dart` 的 `_SelectableFragment._isEventForThisBlock`：
/// SDK 的 `_initSelection` / `_adjustSelection` 会把**同一个指针坐标**沿段落链
/// 逐个派发，沿途段落在纵向越界的同时套用了首/末段的横坐标。
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart' as widgets;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const Rect _caretPrototype = Rect.fromLTWH(0.0, 0.0, 2.0, 20.0);

const List<String> _lines = <String>[
  'aaaa bbbb cccc dddd',
  'eeee ffff gggg hhhh',
  'iiii jjjj kkkk llll',
  'mmmm nnnn oooo pppp',
];

/// 段落内第 [offset] 个字符的全局坐标。
Offset _positionAt(RenderParagraph paragraph, int offset) {
  return paragraph.localToGlobal(
    paragraph.getOffsetForCaret(TextPosition(offset: offset), _caretPrototype),
  );
}

/// 该段落当前的选区（null 表示这段没被选中）。
(int, int)? _selectionOf(RenderParagraph paragraph) {
  final List<TextSelection> selections = paragraph.selections;
  if (selections.isEmpty) {
    return null;
  }
  return (selections.first.start, selections.first.end);
}

void main() {
  /// 四段文字，末尾补一块空白，保证每段都完整落在视口内。
  Future<List<RenderParagraph>> pumpParagraphs(
    WidgetTester tester, {
    Widget Function(Widget) buildScroller = _noScroll,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SelectionArea(
          child: buildScroller(
            widgets.Column(
              mainAxisSize: widgets.MainAxisSize.min,
              crossAxisAlignment: widgets.CrossAxisAlignment.start,
              children: <Widget>[
                for (final String line in _lines) Text(line),
                const widgets.SizedBox(height: 200),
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

  testWidgets('长按前向拖选：中间各段从段首开始选', (WidgetTester tester) async {
    final List<RenderParagraph> paragraphs = await pumpParagraphs(tester);
    // 首段从第 5 个字符起选。
    final TestGesture gesture = await tester.startGesture(
      _positionAt(paragraphs[0], 5),
      kind: PointerDeviceKind.touch,
    );
    addTearDown(gesture.removePointer);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await gesture.moveTo(_positionAt(paragraphs[3], 12));
    await tester.pump();

    expect(_selectionOf(paragraphs[0]), (5, _lines[0].length));
    // 回归点：中间各段必须整段选中，而不是也从第 5 个字符开始。
    expect(_selectionOf(paragraphs[1]), (0, _lines[1].length));
    expect(_selectionOf(paragraphs[2]), (0, _lines[2].length));
    expect(_selectionOf(paragraphs[3])?.$1, 0);

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('长按前向拖选：从段首起选时同样正确', (WidgetTester tester) async {
    final List<RenderParagraph> paragraphs = await pumpParagraphs(tester);
    final TestGesture gesture = await tester.startGesture(
      _positionAt(paragraphs[0], 0),
      kind: PointerDeviceKind.touch,
    );
    addTearDown(gesture.removePointer);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await gesture.moveTo(_positionAt(paragraphs[3], 12));
    await tester.pump();

    expect(_selectionOf(paragraphs[1]), (0, _lines[1].length));

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('鼠标拖选：中间各段从段首开始选', (WidgetTester tester) async {
    final List<RenderParagraph> paragraphs = await pumpParagraphs(tester);
    final TestGesture gesture = await tester.startGesture(
      _positionAt(paragraphs[0], 5),
      kind: PointerDeviceKind.mouse,
    );
    addTearDown(gesture.removePointer);
    await tester.pump();
    await gesture.moveTo(_positionAt(paragraphs[0], 8));
    await tester.pump();
    await gesture.moveTo(_positionAt(paragraphs[2], 9));
    await tester.pump();

    expect(_selectionOf(paragraphs[1]), (0, _lines[1].length));
    expect(_selectionOf(paragraphs[2])?.$1, 0);

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('反向拖选：中间各段仍然整段选中', (WidgetTester tester) async {
    final List<RenderParagraph> paragraphs = await pumpParagraphs(tester);
    final TestGesture gesture = await tester.startGesture(
      _positionAt(paragraphs[3], 12),
      kind: PointerDeviceKind.touch,
    );
    addTearDown(gesture.removePointer);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await gesture.moveTo(_positionAt(paragraphs[0], 5));
    await tester.pump();

    expect(_selectionOf(paragraphs[1]), (0, _lines[1].length));
    expect(_selectionOf(paragraphs[2]), (0, _lines[2].length));

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('滚动容器内的段落（专栏页形状）同样正确', (WidgetTester tester) async {
    // 专栏文章是 SelectionArea + CustomScrollView + 逐段 HTML 渲染，段落都在
    // 滚动容器里 —— delegate 层级与纯 Column 不同，必须单独覆盖。
    final List<RenderParagraph> paragraphs = await pumpParagraphs(
      tester,
      buildScroller: (Widget child) => widgets.ListView(children: <Widget>[child]),
    );
    final TestGesture gesture = await tester.startGesture(
      _positionAt(paragraphs[0], 5),
      kind: PointerDeviceKind.touch,
    );
    addTearDown(gesture.removePointer);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await gesture.moveTo(_positionAt(paragraphs[1], 12));
    await tester.pump();
    await gesture.moveTo(_positionAt(paragraphs[2], 10));
    await tester.pump();

    expect(_selectionOf(paragraphs[1]), (0, _lines[1].length));

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('逐帧前向拖选（真机式多次 move）：中间各段仍整段选中', (WidgetTester tester) async {
    final List<RenderParagraph> paragraphs = await pumpParagraphs(tester);
    final TestGesture gesture = await tester.startGesture(
      _positionAt(paragraphs[0], 5),
      kind: PointerDeviceKind.touch,
    );
    addTearDown(gesture.removePointer);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    // 真机上 pointer move 是逐帧的：段落会先当端点归属者、再被摊派。归属判断
    // 若依赖「上一帧端点在本段」，就会把「刚当过归属者」的段落误判成归属者。
    for (final (int, int) step in <(int, int)>[
      (0, 8), (1, 5), (1, 12), (2, 5), (2, 13), (3, 4), (3, 12),
    ]) {
      await gesture.moveTo(_positionAt(paragraphs[step.$1], step.$2));
      await tester.pump();
    }
    expect(_selectionOf(paragraphs[1]), (0, _lines[1].length));
    expect(_selectionOf(paragraphs[2]), (0, _lines[2].length));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('拖到所有段落下方（手指离开文本块）：中间各段仍整段选中', (WidgetTester tester) async {
    final List<RenderParagraph> paragraphs = await pumpParagraphs(tester);
    final TestGesture gesture = await tester.startGesture(
      _positionAt(paragraphs[0], 5),
      kind: PointerDeviceKind.touch,
    );
    addTearDown(gesture.removePointer);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    for (final (int, int) step in <(int, int)>[
      (0, 8), (1, 5), (2, 5), (3, 8),
    ]) {
      await gesture.moveTo(_positionAt(paragraphs[step.$1], step.$2));
      await tester.pump();
    }
    // 继续往下，手指离开最后一段（真机上很常见的「拖到底」）。
    final Offset last = _positionAt(paragraphs[3], 8);
    await gesture.moveTo(Offset(last.dx, last.dy + 200));
    await tester.pump();

    expect(_selectionOf(paragraphs[1]), (0, _lines[1].length));
    expect(_selectionOf(paragraphs[2]), (0, _lines[2].length));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('逐帧反向拖选（真机式多次 move）：中间各段仍整段选中', (WidgetTester tester) async {
    final List<RenderParagraph> paragraphs = await pumpParagraphs(tester);
    final TestGesture gesture = await tester.startGesture(
      _positionAt(paragraphs[3], 12),
      kind: PointerDeviceKind.touch,
    );
    addTearDown(gesture.removePointer);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    for (final (int, int) step in <(int, int)>[
      (3, 4), (2, 13), (2, 5), (1, 12), (1, 5), (0, 8),
    ]) {
      await gesture.moveTo(_positionAt(paragraphs[step.$1], step.$2));
      await tester.pump();
    }
    expect(_selectionOf(paragraphs[1]), (0, _lines[1].length));
    expect(_selectionOf(paragraphs[2]), (0, _lines[2].length));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('滚动容器里把手指拖出视口下沿：中间各段仍整段选中', (WidgetTester tester) async {
    final List<RenderParagraph> paragraphs = await pumpParagraphs(
      tester,
      buildScroller: (Widget child) => widgets.ListView(children: <Widget>[child]),
    );
    final TestGesture gesture = await tester.startGesture(
      _positionAt(paragraphs[0], 5),
      kind: PointerDeviceKind.touch,
    );
    addTearDown(gesture.removePointer);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await gesture.moveTo(_positionAt(paragraphs[1], 8));
    await tester.pump();
    await gesture.moveTo(_positionAt(paragraphs[2], 8));
    await tester.pump();
    // 手指拖出视口下沿（真机上继续往下拖的常见形态）。
    await gesture.moveTo(const Offset(100, 700));
    await tester.pump();

    expect(_selectionOf(paragraphs[1]), (0, _lines[1].length));
    expect(_selectionOf(paragraphs[2]), (0, _lines[2].length));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('手指刚滑出行框（合法的纵向拖拽）仍按手指定位', (WidgetTester tester) async {
    final List<RenderParagraph> paragraphs = await pumpParagraphs(tester);
    // 从第 2 段第 2 个字符起，向右下拖出该段最后一行一点点。
    final TestGesture gesture = await tester.startGesture(
      _positionAt(paragraphs[1], 2),
      kind: PointerDeviceKind.touch,
    );
    addTearDown(gesture.removePointer);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await gesture.moveTo(
      Offset(
        _positionAt(paragraphs[1], 5).dx,
        _positionAt(paragraphs[1], _lines[1].length - 1).dy + 6,
      ),
    );
    await tester.pump();

    // 纵向略微拖出时吸附到该行行尾（整行），而不是手指所在的字符 ——
    // 这正是 _adjustDragOffsetKeepX 存在的意义，不能被本次修复削弱。
    expect(_selectionOf(paragraphs[1]), (0, _lines[1].length));

    await gesture.up();
    await tester.pumpAndSettle();
  });
}

Widget _noScroll(Widget child) => child;