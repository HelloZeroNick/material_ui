import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as shim;

// 宽 160、字号 14 => 每行 11 字符，4 行：
// L1 'AAAAA BBBBB ' L2 'CCCCC DDDDD ' L3 'EEEEE FFFFF ' L4 'GGGGG'
const String _text = 'AAAAA BBBBB CCCCC DDDDD EEEEE FFFFF GGGGG';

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

Future<void> _drag(WidgetTester tester, Offset from, Offset to) async {
  final TestGesture g =
      await tester.startGesture(from, kind: PointerDeviceKind.mouse);
  await tester.pump(const Duration(milliseconds: 20));
  await g.moveTo(to);
  await tester.pump(const Duration(milliseconds: 20));
  await g.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('x 右超 + y 上超：只往前选到第二行', (tester) async {
    String? sel;
    await _pump(tester, (s) => sel = s);
    final Rect r = tester.getRect(find.byType(shim.Text));
    // 从第 3 行起，向右上角拖出（x 超出右边界、y 超出上边界）
    await _drag(
      tester,
      Offset(r.left + 100, r.top + 60),
      Offset(r.right + 200, r.top - 100),
    );
    expect(sel, isNotNull);
    // 不能把第 1 行也带上；应从第 2 行开始
    expect(sel!, isNot(contains('AAAAA')), reason: '第 1 行不该被选中，实际 \$sel');
    expect(sel, contains('CCCCC'), reason: '应包含第 2 行，实际 \$sel');
  });

  testWidgets('x 左超 + y 下超：只往后选到倒数第二行', (tester) async {
    String? sel;
    await _pump(tester, (s) => sel = s);
    final Rect r = tester.getRect(find.byType(shim.Text));
    // 从第 2 行起，向左下角拖出（x 超出左边界、y 超出下边界）
    await _drag(
      tester,
      Offset(r.left + 40, r.top + 30),
      Offset(r.left - 200, r.bottom + 100),
    );
    expect(sel, isNotNull);
    // 不能把最后一行全带上
    expect(sel!, isNot(contains('GGGGG')), reason: '最后一行不该被选中，实际 \$sel');
    expect(sel, contains('EEEEE'), reason: '应包含倒数第二行，实际 \$sel');
  });

  testWidgets('x 右超 + y 下超（同侧）：仍保留 x', (tester) async {
    String? sel;
    await _pump(tester, (s) => sel = s);
    final Rect r = tester.getRect(find.byType(shim.Text));
    await _drag(
      tester,
      Offset(r.left + 20, r.top + 10),
      Offset(r.right + 200, r.bottom + 100),
    );
    expect(sel, isNotNull);
    expect(sel!, contains('DDDDD'));
  });
}