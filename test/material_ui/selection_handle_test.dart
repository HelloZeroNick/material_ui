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
