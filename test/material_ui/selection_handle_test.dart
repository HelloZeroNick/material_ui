import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide SelectionArea;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/src/ohos_selection_theme.dart';
import 'package:material_ui/src/selection_handle.dart';

/// 把「球 + 杆」画到离屏画布，返回取色函数。
Future<Color Function(double, double)> _rasterize({
  required Color foreground,
  required Color background,
  required double lineHeight,
  bool drawBar = true,
  bool ballAbove = true,
}) async {
  final OhosHandleMetrics metrics = OhosHandleMetrics.forLineHeight(lineHeight);
  final Size size = metrics.size;
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final Canvas canvas = Canvas(recorder);
  OhosSelectionHandlePainter(
    foreground: foreground,
    background: background,
    textLineHeight: lineHeight,
    drawBar: drawBar,
    ballAbove: ballAbove,
  ).paint(canvas, size);
  final ui.Image image = await recorder.endRecording().toImage(
    size.width.ceil(),
    size.height.ceil(),
  );
  final ByteData? data = await image.toByteData(
    format: ui.ImageByteFormat.rawRgba,
  );
  final Uint8List bytes = data!.buffer.asUint8List();
  return (double x, double y) {
    final int i = (y.round() * image.width + x.round()) * 4;
    return Color.fromARGB(bytes[i + 3], bytes[i], bytes[i + 1], bytes[i + 2]);
  };
}

void main() {
  const double lineHeight = 20;
  final OhosHandleMetrics metrics = OhosHandleMetrics.forLineHeight(lineHeight);

  test('尺寸：球径固定 14vp、杆长 = 行高、盒子高 = 行高 + 外侧热区', () {
    final Size size = ohosTextSelectionHandleControls.getHandleSize(lineHeight);
    expect(metrics.ballDiameter, OhosSelectionTheme.handleOuterDiameter);
    expect(metrics.innerDiameter, OhosSelectionTheme.handleInnerDiameter);
    expect(metrics.strokeWidth, OhosSelectionTheme.handleStrokeWidth);
    expect(metrics.barLength, lineHeight);
    expect(size.height, lineHeight + metrics.hotZoneOutward);
    expect(size.width, metrics.width);
  });

  testWidgets('三种类型都能构建出非空手柄', (tester) async {
    for (final TextSelectionHandleType type in TextSelectionHandleType.values) {
      late Widget handle;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) {
                handle = ohosTextSelectionHandleControls.buildHandle(
                  context,
                  type,
                  lineHeight,
                );
                return Center(child: handle);
              },
            ),
          ),
        ),
      );
      expect(handle, isNotNull);
      expect(find.byType(CustomPaint), findsWidgets);
    }
  });

  testWidgets('点击手柄会触发 onTap', (tester) async {
    int taps = 0;
    late Widget handle;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) {
              handle = ohosTextSelectionHandleControls.buildHandle(
                context,
                TextSelectionHandleType.collapsed,
                lineHeight,
                () => taps++,
              );
              return Center(child: handle);
            },
          ),
        ),
      ),
    );
    final Offset topLeft = tester.getTopLeft(find.byType(CustomPaint).last);
    await tester.tapAt(
      topLeft + Offset(metrics.ballCenterX, metrics.endBallCenterY),
    );
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('热区里图形之外不参与命中，事件穿透到下层文本', (tester) async {
    // 手柄盒子是 28×(行高+28) 的热区，SDK 还会按 48 的最小可交互尺寸补齐。
    // 若整盒都算命中，手柄会把落点附近的指针事件全吃掉。所以 painter 只认
    // 画出来的球/杆，热区空白处让命中链返回 false、事件落到下层文本。
    //
    // （球/杆本身的命中仍归手柄，由 `_HandleTapRelay` 把「双击第二击」转发成
    // 文本的选词 —— 端到端验证见 text_field_double_tap_handle_test.dart。）
    int textTaps = 0;
    late Widget handle;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) {
              handle = ohosTextSelectionHandleControls.buildHandle(
                context,
                TextSelectionHandleType.collapsed,
                lineHeight,
              );
              // 手柄叠在「文本」上层：命中穿透时底层 GestureDetector 收到 tap。
              // behavior 必须显式给（deferToChild + 空 SizedBox 不会有命中自身）。
              return Center(
                child: SizedBox(
                  width: metrics.size.width,
                  height: metrics.size.height,
                  child: Stack(
                    children: <Widget>[
                      Positioned.fill(
                        child: GestureDetector(
                          onTap: () => textTaps++,
                          behavior: HitTestBehavior.opaque,
                          child: const SizedBox.expand(),
                        ),
                      ),
                      handle,
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    final Offset topLeft = tester.getTopLeft(find.byType(CustomPaint).last);
    final Size size = metrics.size;

    // 图形之外的热区点：盒子左边缘（x=2，远离居中的球/杆）。
    await tester.tapAt(topLeft + Offset(2, size.height / 2));
    await tester.pump();
    expect(textTaps, 1, reason: '热区空白处应穿透到下层文本');

    // 图形之外的热区点：盒子顶部一角（球在下方、离杆很远）。
    await tester.tapAt(
      topLeft + Offset(size.width - 2, 2),

    );
    await tester.pump();
    expect(textTaps, 2, reason: '热区空白处应穿透到下层文本');

    // 球上仍然命中手柄（下层收不到）：球是手柄图形，不能穿透，否则拖手柄
    // 会变成拖文本。
    await tester.tapAt(
      topLeft + Offset(metrics.ballCenterX, metrics.endBallCenterY),
    );
    await tester.pump();
    expect(textTaps, 2, reason: '球上的点击应归手柄，不穿透');
  });

  test('painter.hitTest 只认画出来的球和杆', () {
    // 止手柄（球在下、杆占 [0, 行高]）。
    final OhosSelectionHandlePainter end = OhosSelectionHandlePainter(
      foreground: const Color(0xFFFF0000),
      background: const Color(0xFF0000FF),
      textLineHeight: lineHeight,
      ballAbove: false,
    );
    expect(end.hitTest(Offset(metrics.ballCenterX, metrics.endBallCenterY)), isTrue);
    expect(end.hitTest(Offset(metrics.ballCenterX, metrics.barLength / 2)), isTrue);
    // 热区角落：不命中。
    expect(end.hitTest(const Offset(2, 2)), isFalse);
    expect(end.hitTest(Offset(2, metrics.barLength / 2)), isFalse);
    expect(end.hitTest(Offset(metrics.width - 2, 2)), isFalse);

    // 折叠光标不画杆：杆的位置不再命中。
    final OhosSelectionHandlePainter collapsed = OhosSelectionHandlePainter(
      foreground: const Color(0xFFFF0000),
      background: const Color(0xFF0000FF),
      textLineHeight: lineHeight,
      ballAbove: false,
      drawBar: false,
    );
    expect(
      collapsed.hitTest(Offset(metrics.ballCenterX, metrics.endBallCenterY)),
      isTrue,
    );
    expect(collapsed.hitTest(Offset(metrics.ballCenterX, metrics.barLength / 2)), isFalse);
  });

  test('球是背景色填充 + 前景色描边，杆是实心前景色', () async {
    const Color foreground = Color(0xFFFF0000);
    const Color background = Color(0xFF0000FF);
    final Color Function(double, double) pixel = await _rasterize(
      foreground: foreground,
      background: background,
      lineHeight: lineHeight,
    );

    // 起手柄：球在上（行上沿之外），杆在下。
    final Offset ballCenter = Offset(
      metrics.ballCenterX,
      metrics.startBallCenterY,
    );
    expect(pixel(ballCenter.dx, ballCenter.dy), background);
    expect(
      pixel(
        ballCenter.dx + metrics.ballDiameter / 2 - metrics.strokeWidth / 2,
        ballCenter.dy,
      ),
      foreground,
    );
    // 杆：前景色实心。
    final double barY = metrics.startBarTop + metrics.barLength / 2;
    expect(pixel(metrics.ballCenterX, barY), foreground);
    expect(pixel(metrics.ballCenterX + metrics.strokeWidth, barY).a, 0);
  });

  test('折叠光标不画杆', () async {
    final Color Function(double, double) pixel = await _rasterize(
      foreground: const Color(0xFFFF0000),
      background: const Color(0xFF0000FF),
      lineHeight: lineHeight,
      drawBar: false,
      ballAbove: false,
    );
    expect(
      pixel(metrics.ballCenterX, metrics.endBarTop + metrics.barLength / 2).a,
      0,
    );
  });

  test('锚点：杆与文字行齐平', () {
    expect(
      ohosTextSelectionHandleControls.getHandleAnchor(
        TextSelectionHandleType.left,
        lineHeight,
      ),
      Offset(metrics.ballCenterX, metrics.startBarBottom),
    );
    expect(
      ohosTextSelectionHandleControls.getHandleAnchor(
        TextSelectionHandleType.right,
        lineHeight,
      ),
      Offset(metrics.ballCenterX, metrics.endBarBottom),
    );
    expect(
      ohosTextSelectionHandleControls.getHandleAnchor(
        TextSelectionHandleType.collapsed,
        lineHeight,
      ),
      Offset(metrics.ballCenterX, metrics.endBarBottom),
    );
  });
}
