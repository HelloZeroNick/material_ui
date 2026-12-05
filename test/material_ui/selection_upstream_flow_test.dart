import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as shim;
import 'package:material_ui/selection_region_ext.dart';

/// 还原成上游菜单写法后的端到端回归：
///
/// app 侧（`SelectionText` / 动态 / 直播 / 评论）现在与上游一样，自己组
/// `buttonItems` 后调 `AdaptiveTextSelectionToolbar.buttonItems(...)`。鸿蒙样式
/// 工具栏与「分享」按钮全靠 shim 接住：
///
/// - `SelectableRegionStateExt`（等价 `selectable_region.patch`）让
///   `state.selectedText` / `state.isUncollapsed` / `state.addLaunchMenuIfNeeded`
///   照上游写法可用；
/// - shim 的 `AdaptiveTextSelectionToolbar` 在同一时刻补分享、换鸿蒙工具栏。
Widget _upstreamMenuBuilder(
  BuildContext context,
  SelectableRegionState state,
) {
  final buttonItems = state.contextMenuButtonItems;
  state.addLaunchMenuIfNeeded(buttonItems, index: 3);
  return shim.AdaptiveTextSelectionToolbar.buttonItems(
    buttonItems: buttonItems,
    anchors: state.contextMenuAnchors,
  );
}

Future<void> _showMenu(WidgetTester tester) async {
  await tester.pumpWidget(
    const MaterialApp(
      home: Scaffold(
        body: shim.SelectionArea(
          contextMenuBuilder: _upstreamMenuBuilder,
          child: Center(child: Text('hello world')),
        ),
      ),
    ),
  );
  // shim 在 SelectionArea 内部多插了一层 SelectionContainer，多泵几帧让注册链稳定。
  for (int i = 0; i < 4; i++) {
    await tester.pump();
  }
  // 按在第一个单词上（正中位置会选中单词之间的空格，分享按钮会因此被过滤掉）。
  await tester.longPressAt(
    tester.getTopLeft(find.text('hello world')) + const Offset(5, 6),
  );
  await tester.pumpAndSettle();
}

/// 鸿蒙平台覆盖必须在测试体内部复位：框架在每个用例结束时会检查 foundation
/// 调试变量是否被改动（tearDown 里复位已经太晚）。
Future<void> _withOhos(Future<void> Function() body) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}

void main() {
  tearDown(shim.SelectionMenuConfig.reset);

  testWidgets('上游菜单写法在鸿蒙上仍是鸿蒙样式工具栏，并带分享 / 站内搜索', (tester) async {
    await _withOhos(() async {
      String? searched;
      shim.SelectionMenuConfig.shareText = (_) {};
      shim.SelectionMenuConfig.searchText = (String text) => searched = text;

      await _showMenu(tester);

      expect(tester.takeException(), isNull);
      // 鸿蒙样式工具栏（而不是 SDK 的 Material 菜单）。
      expect(find.byType(OhosTextSelectionToolbar), findsOneWidget);
      // 分享由 shim 的兼容工具栏补上（label 来自 SDK 本地化）。
      expect(find.text('Share'), findsOneWidget);
      // 打开/站内搜索由等价 patch 的扩展按上游逻辑插入。
      expect(find.text('站内搜索'), findsOneWidget);

      await tester.tap(find.text('站内搜索'));
      await tester.pumpAndSettle();
      expect(searched, 'hello');
    });
  });

  testWidgets('点分享拿到的是当前选中文字', (tester) async {
    await _withOhos(() async {
      final List<String> shared = <String>[];
      shim.SelectionMenuConfig.shareText = shared.add;

      await _showMenu(tester);
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();

      expect(shared, <String>['hello']);
    });
  });
}
