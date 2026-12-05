import 'package:flutter/material.dart' as flutter;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart' show Widget;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/src/selection_edge_clamp.dart';

// Ahem 字体：每字符宽 = 字号(14)。SizedBox 宽 160 => 每行约 11.4 个字符。
// 折行结果（实测）：
//   line0 = 'AAAAA BBBBB '  dy  0-20
//   line1 = 'CCCCC DDDDD '  dy 20-40
//   line2 = 'EEEEE FFFFF '  dy 40-60
//   line3 = 'GGGGG'        dy 60-80
const String _text = 'AAAAA BBBBB CCCCC DDDDD EEEEE FFFFF GGGGG';

/// 长按起点落在文字内，随后把指针移到 [to]（相对文字矩形左上角）。
Future<String?> _select(
  WidgetTester tester,
  Widget child, {
  required Offset from,
  required Offset to,
}) async {
  String? selected;
  await tester.pumpWidget(
    flutter.MaterialApp(
      home: flutter.Scaffold(
        body: flutter.Center(
          child: flutter.SizedBox(
            width: 160,
            child: flutter.SelectionArea(
              onSelectionChanged: (c) => selected = c?.plainText,
              child: EdgeClampingSelectionScope(child: child),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final Rect r = tester.getRect(find.byType(flutter.RichText).first);
  final TestGesture g = await tester.startGesture(r.topLeft + from);
  await tester.pump(const Duration(milliseconds: 700));
  await g.moveTo(r.topLeft + to);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await g.up();
  await tester.pumpAndSettle();
  return selected;
}

void main() {
  testWidgets('横向越界：止点落在手指所在那一行', (tester) async {
    final String? s = await _select(
      tester,
      const flutter.Text(_text),
      from: const Offset(5, 30),
      to: const Offset(600, 30),
    );
    expect(s, isNotNull);
    expect(s!.length, lessThan(_text.length), reason: '不能整段选中');
    expect(s, contains('CCCCC'), reason: '必须覆盖手指那一行');
    expect(s, isNot(contains('GGGGG')), reason: '不能拖到后面的行');
  });

  testWidgets('不同行给出不同止点（逐行夹取而非整块）', (tester) async {
    final String? s0 = await _select(
      tester,
      const flutter.Text(_text),
      from: const Offset(5, 10),
      to: const Offset(600, 10),
    );
    final String? s2 = await _select(
      tester,
      const flutter.Text(_text),
      from: const Offset(5, 50),
      to: const Offset(600, 50),
    );
    expect(s0, isNotNull);
    expect(s2, isNotNull);
    // 逐行夹取 => 两行各自停在自己的行尾，内容不同；整块夹取会让两者相同。
    expect(s0, contains('AAAAA'));
    expect(s2, contains('EEEEE'));
    expect(s0, isNot(contains('EEEEE')), reason: '不能跨到第 2 行');
    expect(s2, isNot(contains('AAAAA')), reason: '第 2 行不该包含第 0 行内容');
    expect(s0, isNot(contains('GGGGG')));
    expect(s2, isNot(contains('GGGGG')));
  });

  testWidgets('纵向越界不夹取：保留整段吸附', (tester) async {
    final String? s = await _select(
      tester,
      const flutter.Text(_text),
      from: const Offset(5, 10),
      to: const Offset(5, 400),
    );
    expect(s, _text, reason: '纵向越界必须保留 SDK 的整段吸附');
  });

  testWidgets('跨段落拖选不被夹取打断', (tester) async {
    const String t1 = 'aaaa aaaa';
    const String t2 = 'bbbb bbbb';
    final String? s = await _select(
      tester,
      const flutter.Column(
        mainAxisSize: flutter.MainAxisSize.min,
        crossAxisAlignment: flutter.CrossAxisAlignment.start,
        children: <Widget>[flutter.Text(t1), flutter.Text(t2)],
      ),
      from: const Offset(5, 10),
      to: const Offset(600, 30),
    );
    expect(s, isNotNull);
    expect(s, contains('bbbb'), reason: '应该能继续选到第二段');
  });

  testWidgets('裸 delegate（无段落来源）退化成 SDK 原行为', (tester) async {
    final EdgeClampingSelectionContainerDelegate d =
        EdgeClampingSelectionContainerDelegate();
    await tester.pumpWidget(
      flutter.MaterialApp(
        home: flutter.Scaffold(
          body: flutter.Center(
            child: flutter.SizedBox(
              width: 160,
              child: flutter.SelectionContainer(
                delegate: d,
                child: const flutter.Text(_text),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final Rect r = tester.getRect(find.byType(flutter.RichText));
    d.dispatchSelectionEvent(
      SelectionEdgeUpdateEvent.forStart(globalPosition: r.topLeft + const Offset(5, 10)),
    );
    d.dispatchSelectionEvent(
      SelectionEdgeUpdateEvent.forEnd(globalPosition: r.topLeft + const Offset(600, 10)),
    );
    expect(d.getSelection()?.endOffset, _text.length);
  });
}
