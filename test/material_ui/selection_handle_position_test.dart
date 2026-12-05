import 'support/selection_text.dart';
import 'dart:ui' show BoxHeightStyle;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as shim;
import 'package:material_ui/src/compat/paragraph.dart' as compat;

// 单行长文本（软换行）+ 长按选词：验证手柄 x 贴在词边缘而非行边缘
const String _t = 'AAAAA BBBBB CCCCC DDDDD EEEEE FFFFF GGGGG HHHHH IIIII';

compat.RenderParagraph _p(WidgetTester tester) =>
    tester.allRenderObjects.whereType<compat.RenderParagraph>().first;

void main() {
  tearDown(shim.SelectionMenuConfig.reset);

  testWidgets('handles at word edges (no collapse to line edges)', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 200,
                child: SelectionText(_t, style: const TextStyle(fontSize: 14)),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final Rect r = tester.getRect(find.byType(SelectionText));
      // 长按第 2 行的词（第二行大概从 y=20 开始）
      await tester.longPressAt(Offset(r.left + 20, r.top + 28));
      await tester.pumpAndSettle();
      final String? sel = SelectionMenuSelectionCache.plainText;
      final compat.RenderParagraph p = _p(tester);
      final SelectableRegionState st =
          tester.state<SelectableRegionState>(find.byType(SelectableRegion));
      final List<Offset> eps = st.selectionEndpoints.map((e) => e.point).toList();
      print('sel=[' + (sel ?? 'null') + '] eps=' + eps.toString());
      final int i = p.text.toPlainText().indexOf(sel!);
      final bs = p.getBoxesForSelection(
        TextSelection(baseOffset: i, extentOffset: i + sel.length),
        boxHeightStyle: BoxHeightStyle.includeLineSpacingMiddle,
      );
      final Rect word = bs.first.toRect();
      print('word=' + word.toString());
      expect(eps.any((o) => (o.dx - word.left).abs() < 1.5), isTrue,
          reason: '首端应贴词左缘，实际 ' + eps.toString());
      expect(eps.any((o) => (o.dx - word.right).abs() < 1.5), isTrue,
          reason: '尾端应贴词右缘，实际 ' + eps.toString());
      // 同一行的两个端点 dy 必须一致
      expect((eps[0].dy - eps[1].dy).abs() < 1.5, isTrue,
          reason: '同行端点 dy 应一致，实际 ' + eps.toString());
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
