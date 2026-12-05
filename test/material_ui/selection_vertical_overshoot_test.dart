import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as shim;

// Ahem：每字符宽 = 字号(14)。宽 160 => 每行 11 个字符左右。
// 行分布大致为：'AAAAA BBBBB ' / 'CCCCC DDDDD ' / 'EEEEE FFFFF ' / 'GGGGG'
const String _text = 'AAAAA BBBBB CCCCC DDDDD EEEEE FFFFF GGGGG';

/// 不放进可滚动容器：越界拖拽会触发自动滚动，坐标会漂移。
Future<void> _pump(WidgetTester tester, ValueChanged<String?> onSel) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 160,
            child: shim.SelectionArea(
              onSelectionChanged: (c) => onSel(c?.plainText),
              child: shim.Text(_text, style: const TextStyle(fontSize: 14)),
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

void main() {
  testWidgets('纵向拖出上边界：端点停在第 1 行手指 x 处，而不是行首', (tester) async {
    String? sel;
    await _pump(tester, (s) => sel = s);
    final Rect r = tester.getRect(find.byType(shim.Text));
    // 手指 x=100 => 第 1 行第 8 个字符附近（字符宽 14）。
    await _mouseDrag(
      tester,
      Offset(r.left + 100, r.top + 40),
      Offset(r.left + 100, r.top - 100),
    );
    expect(sel, isNotNull);
    // 修复前：dx 被吸到段落左缘，端点落到第 1 行行首 => 选中断点从头开始。
    // 修复后：端点停在手指 x 处 => 选中内容从第 1 行第 8 个字符附近开始。
    expect(
      sel!,
      isNot(startsWith('AAAAA')),
      reason: '端点应保留手指的 x（约第 8 个字符），不该落到行首，实际 $sel',
    );
    // 仍必须覆盖到起始行往后，说明没有丢失选区。
    expect(sel, contains('EEEEE'));
  });

  testWidgets('纵向拖出下边界：端点停在最后一行手指 x 处，而不是行尾', (tester) async {
    String? sel;
    await _pump(tester, (s) => sel = s);
    final Rect r = tester.getRect(find.byType(shim.Text));
    // 手指 x=40 => 最后一行第 3 个字符附近。
    await _mouseDrag(
      tester,
      Offset(r.left + 40, r.top + 10),
      Offset(r.left + 40, r.bottom + 100),
    );
    expect(sel, isNotNull);
    // 修复前：dx 被吸到段落右缘，端点落到最后一行行尾 => 该行全被选中（含 GGGGG）。
    // 修复后：端点停在手指 x 处 => 该行只选到前 2~3 个字符。
    expect(
      sel!,
      isNot(contains('GGGGG')),
      reason: '端点应保留手指的 x（约第 3 个字符），不该吸到行尾，实际 $sel',
    );
    // 起点也保留了手指的 x（行中第 3 个字符），而不是被吸到段落左缘（'AAAAA ...'）。
    expect(
      sel,
      isNot(startsWith('AAAAA')),
      reason: '起点应保留手指的 x，不该落到行首，实际 $sel',
    );
    expect(sel, contains('DDDDD'), reason: '应跨过中间行，实际 $sel');
  });

  testWidgets('横向越界行为不变：仍只选到手指所在那一行', (tester) async {
    String? sel;
    await _pump(tester, (s) => sel = s);
    final Rect r = tester.getRect(find.byType(shim.Text));
    await _mouseDrag(
      tester,
      Offset(r.left + 5, r.top + 10),
      Offset(r.right + 300, r.top + 10),
    );
    expect(sel, isNotNull);
    expect(sel!.length, lessThan(_text.length));
    expect(sel, startsWith('AAAAA'));
  });

  testWidgets('纵向越界仍可跨多行', (tester) async {
    String? sel;
    await _pump(tester, (s) => sel = s);
    final Rect r = tester.getRect(find.byType(shim.Text));
    await _mouseDrag(
      tester,
      Offset(r.left + 20, r.top + 10),
      Offset(r.left + 20, r.bottom + 100),
    );
    expect(sel, isNotNull);
    expect(sel!, contains('DDDDD'), reason: '应覆盖到中间行，实际 $sel');
  });
}