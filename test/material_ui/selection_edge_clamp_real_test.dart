
import 'package:flutter/material.dart' as flutter;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_ui/material_ui.dart' as shim;

// Ahem: every glyph is 14 wide, the SizedBox is 160 wide, so a line holds
// about 11 characters.
const String _text = 'AAAAA BBBBB CCCCC DDDDD EEEEE FFFFF GGGGG';

/// Pumps the package's [SelectionArea] inside the package's own MaterialApp.
Future<void> _pump(WidgetTester tester, Widget area) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(child: SizedBox(width: 160, child: area)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Replays a rightward drag out of the text box and reports what got selected.
Future<String?> _dragRight(WidgetTester tester, {required double dy}) async {
  String? selected;
  await _pump(
    tester,
    shim.SelectionArea(
      onSelectionChanged: (c) => selected = c?.plainText,
      child: const Text(_text),
    ),
  );
  final Rect r = tester.getRect(find.byType(RichText));
  final TestGesture g = await tester.startGesture(Offset(r.left + 5, r.top + dy));
  await tester.pump(const Duration(milliseconds: 700));
  await g.moveTo(Offset(r.right + 400, r.top + dy));
  await tester.pump();
  await g.up();
  await tester.pumpAndSettle();
  return selected;
}

void main() {
  testWidgets('真实路径：第 1 行右侧越界，只选到第 1 行末', (tester) async {
    final String? s = await _dragRight(tester, dy: 10);
    expect(s, isNotNull);
    // A line holds ~11 characters; this must never be the whole paragraph.
    expect(s!.length, lessThan(_text.length));
    expect(s, startsWith('AAAAA'));
  });

  testWidgets('真实路径：第 2 行右侧越界，止点落在第 2 行末', (tester) async {
    final String? s = await _dragRight(tester, dy: 30);
    expect(s, isNotNull);
    expect(s!.length, lessThan(_text.length));
    expect(s, contains('CCCCC'));
  });

  testWidgets('对照：SDK 原生 SelectionArea 会整段选中', (tester) async {
    // The framework baseline has to be mounted in the framework's own
    // MaterialApp: its MaterialLocalizations type is distinct from this
    // package's, and SelectionArea asserts on having one.
    String? selected;
    await tester.pumpWidget(
      flutter.MaterialApp(
        home: flutter.Scaffold(
          body: flutter.Center(
            child: flutter.SizedBox(
              width: 160,
              child: flutter.SelectionArea(
                onSelectionChanged: (c) => selected = c?.plainText,
                child: const flutter.Text(_text),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final Rect r = tester.getRect(find.byType(flutter.RichText));
    final TestGesture g = await tester.startGesture(Offset(r.left + 5, r.top + 10));
    await tester.pump(const Duration(milliseconds: 700));
    await g.moveTo(Offset(r.right + 400, r.top + 10));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(selected, _text);
  });
}