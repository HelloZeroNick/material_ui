import 'support/selection_text.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as shim;

/// 触摸三击：SDK 的 SelectableRegion 只在精确指针（鼠标）下才选整段，
/// shim 的 SelectionArea 补了触摸三击（见 selection_edge_clamp.dart 的 scope）。
const String _text = 'internationalization hello world second sentence here';

Future<void> _pump(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SelectionText(_text, style: const TextStyle(fontSize: 16, height: 1.7)),
      ),
    ),
  );
  for (int i = 0; i < 4; i++) {
    await tester.pump();
  }
}

Future<void> _tapN(WidgetTester tester, int n, Offset pos, PointerDeviceKind kind) async {
  for (int i = 0; i < n; i++) {
    final TestGesture g = await tester.startGesture(pos, kind: kind);
    await g.up();
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pumpAndSettle();
}

void main() {
  tearDown(shim.SelectionMenuConfig.reset);

  testWidgets('触摸三击选中整段并重弹菜单', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      final List<String> shared = <String>[];
      String? searched;
      shim.SelectionMenuConfig.shareText = shared.add;
      shim.SelectionMenuConfig.searchText = (String t) => searched = t;

      await _pump(tester);
      final Offset pos =
          tester.getTopLeft(find.byType(SelectionText)) + const Offset(80, 8);
      await _tapN(tester, 3, pos, PointerDeviceKind.touch);

      print('triple: selected=[${SelectionMenuSelectionCache.plainText}]');
      expect(SelectionMenuSelectionCache.plainText, _text);
      expect(find.byType(OhosTextSelectionToolbar), findsOneWidget);
      expect(find.text('站内搜索'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);

      await tester.tap(find.text('站内搜索'));
      await tester.pumpAndSettle();
      print('search got=[$searched]');
      expect(searched, _text);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('双击仍然只选单词', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      await _pump(tester);
      final Offset pos =
          tester.getTopLeft(find.byType(SelectionText)) + const Offset(80, 8);
      await _tapN(tester, 2, pos, PointerDeviceKind.touch);
      print('double: selected=[${SelectionMenuSelectionCache.plainText}]');
      expect(SelectionMenuSelectionCache.plainText, 'internationalization');
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
  testWidgets('第三击落在选择手柄热区也能选中整段', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    try {
      final List<String> shared = <String>[];
      shim.SelectionMenuConfig.shareText = shared.add;
      shim.SelectionMenuConfig.searchText = (_) {};

      await _pump(tester);
      // 点在第 1 个单词起始处：双击后起手柄就覆盖这个位置（手柄热区 28vp）。
      final Offset pos =
          tester.getTopLeft(find.byType(SelectionText)) + const Offset(3, 10);
      final Finder handles = find.byWidgetPredicate(
        (Widget w) => w is CustomPaint && w.painter is OhosSelectionHandlePainter,
      );
      await _tapN(tester, 2, pos, PointerDeviceKind.touch);
      await tester.pump(const Duration(milliseconds: 20));
      expect(handles, findsNWidgets(2));
      expect(
        handles.evaluate().any((Element e) => tester.getRect(find.byElementPredicate((ee) => ee == e)).contains(pos)),
        isTrue,
        reason: '第三击必须落在手柄热区内，才能复现竞争',
      );

      await _tapN(tester, 1, pos, PointerDeviceKind.touch);
      await tester.pumpAndSettle();
      expect(SelectionMenuSelectionCache.plainText, _text);
      expect(find.byType(OhosTextSelectionToolbar), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
