import 'package:flutter/material.dart' hide SelectionArea;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/src/selection_edge_clamp.dart';
import 'package:material_ui/src/selection_menu.dart';

Future<void> _pump(WidgetTester tester, SelectionContainerDelegate delegate) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 200,
            child: SelectionContainer(
              delegate: delegate,
              child: const Text('alpha beta gamma'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  for (int i = 0; i < 4; i++) {
    await tester.pump();
  }
}

void main() {
  setUp(SelectionMenuConfig.reset);
  tearDown(() {
    SelectionMenuConfig.reset();
    SelectionMenuSelectionCache.record(null);
  });

  testWidgets('选区事件后缓存能读到选中文字', (tester) async {
    final EdgeClampingSelectionContainerDelegate delegate =
        EdgeClampingSelectionContainerDelegate();
    await _pump(tester, delegate);

    final Rect rect = tester.getRect(find.byType(RichText));
    delegate.dispatchSelectionEvent(
      SelectionEdgeUpdateEvent.forStart(globalPosition: rect.centerLeft + const Offset(4, 0)),
    );
    delegate.dispatchSelectionEvent(
      SelectionEdgeUpdateEvent.forEnd(globalPosition: rect.centerLeft + const Offset(90, 0)),
    );

    final String? cached = SelectionMenuSelectionCache.plainText;
    expect(cached, isNotNull);
    expect(cached, isNotEmpty);

    delegate.dispatchSelectionEvent(const ClearSelectionEvent());
    expect(SelectionMenuSelectionCache.plainText, isNull);
  });

  testWidgets('移动端：分享追加在末尾，回调收到选中文字', (tester) async {
    final List<String> shared = <String>[];
    SelectionMenuConfig.shareText = shared.add;

    final List<ContextMenuButtonItem> items = ensureSelectionMenuButtons(
      <ContextMenuButtonItem>[
        ContextMenuButtonItem(
          type: ContextMenuButtonType.copy,
          onPressed: () {},
        ),
        ContextMenuButtonItem(
          type: ContextMenuButtonType.selectAll,
          onPressed: () {},
        ),
      ],
      selectedTextOf: () => 'hello',
      hideToolbar: () {},
      platform: TargetPlatform.ohos,
    );

    // 应用注入的项统一排在 SDK 自带项之后（原生项在前，不被挤进折叠区）。
    expect(items[0].type, ContextMenuButtonType.copy);
    expect(items[1].type, ContextMenuButtonType.selectAll);
    expect(items[2].type, ContextMenuButtonType.share);

    items[2].onPressed!();
    expect(shared, <String>['hello']);
  });

  testWidgets('桌面端不插分享按钮', (tester) async {
    SelectionMenuConfig.shareText = (_) {};

    final List<ContextMenuButtonItem> items = ensureSelectionMenuButtons(
      <ContextMenuButtonItem>[
        ContextMenuButtonItem(type: ContextMenuButtonType.copy, onPressed: () {}),
      ],
      selectedTextOf: () => 'hello',
      hideToolbar: () {},
      platform: TargetPlatform.windows,
    );

    expect(
      items.where((i) => i.type == ContextMenuButtonType.share),
      isEmpty,
    );
  });

  testWidgets('带 scheme 的选中内容给「打开」，否则给「站内搜索」', (tester) async {
    String? opened;
    String? searched;
    SelectionMenuConfig.openLink = (String t) => opened = t;
    SelectionMenuConfig.searchText = (String t) => searched = t;

    final List<ContextMenuButtonItem> linkItems = ensureSelectionMenuButtons(
      <ContextMenuButtonItem>[
        ContextMenuButtonItem(type: ContextMenuButtonType.copy, onPressed: () {}),
      ],
      selectedTextOf: () => 'https://www.bilibili.com/video/BV1xx',
      hideToolbar: () {},
      platform: TargetPlatform.ohos,
    );
    final ContextMenuButtonItem link = linkItems.firstWhere((i) => i.label == '打开');
    link.onPressed!();
    expect(opened, 'https://www.bilibili.com/video/BV1xx');

    final List<ContextMenuButtonItem> textItems = ensureSelectionMenuButtons(
      <ContextMenuButtonItem>[
        ContextMenuButtonItem(type: ContextMenuButtonType.copy, onPressed: () {}),
      ],
      selectedTextOf: () => '哔哩哔哩',
      hideToolbar: () {},
      platform: TargetPlatform.ohos,
    );
    final ContextMenuButtonItem search = textItems.firstWhere((i) => i.label == '站内搜索');
    search.onPressed!();
    expect(searched, '哔哩哔哩');
  });

  testWidgets('未注入动作时不出现对应按钮', (tester) async {
    final List<ContextMenuButtonItem> items = ensureSelectionMenuButtons(
      <ContextMenuButtonItem>[
        ContextMenuButtonItem(type: ContextMenuButtonType.copy, onPressed: () {}),
      ],
      selectedTextOf: () => 'hello',
      hideToolbar: () {},
      platform: TargetPlatform.ohos,
    );
    expect(items.length, 1);
  });
}
