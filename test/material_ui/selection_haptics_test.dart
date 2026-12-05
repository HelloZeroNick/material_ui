import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/src/selection_haptics.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<MethodCall> hapticCalls;

  setUp(() {
    hapticCalls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (MethodCall call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        hapticCalls.add(call);
      }
      return null;
    });
    OhosSelectionHaptics.resetThrottle();
    SelectionPointerTracker.instance.stopTracking();
    // 与运行时一致：跟踪在按下之前就已开始。
    SelectionPointerTracker.instance.startTracking();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    SelectionPointerTracker.instance.stopTracking();
  });

  testWidgets('手指未按下时不震动', (WidgetTester tester) async {
    notifySelectionChanged('a');
    await tester.pump();
    expect(hapticCalls, isEmpty);
  });

  testWidgets('手指按下且选区变化时震动', (WidgetTester tester) async {
    final TestGesture gesture = await tester.startGesture(const Offset(10, 10));
    notifySelectionChanged('a:1');
    await tester.pump();
    expect(hapticCalls, hasLength(1));
    await gesture.up();
  });

  testWidgets('选区内容不变时重复回调不重复震动', (WidgetTester tester) async {
    final TestGesture gesture = await tester.startGesture(const Offset(10, 10));
    notifySelectionChanged('a:1');
    await tester.pump(const Duration(milliseconds: 100));
    notifySelectionChanged('a:1');
    notifySelectionChanged('a:1');
    await tester.pump();
    expect(hapticCalls, hasLength(1));
    await gesture.up();
  });

  testWidgets('越界拖选（指针远离文字）仍然震动', (WidgetTester tester) async {
    // 起点在文字上，之后移到完全无关的位置，模拟手指滑出文字区域。
    final TestGesture gesture = await tester.startGesture(const Offset(50, 50));
    await gesture.moveTo(const Offset(400, 400));
    notifySelectionChanged('a:5');
    await tester.pump();
    expect(hapticCalls, hasLength(1));
    await gesture.up();
  });

  testWidgets('节流生效：60ms 内的多次变化只震一次', (WidgetTester tester) async {
    final TestGesture gesture = await tester.startGesture(const Offset(10, 10));
    OhosSelectionHaptics.resetThrottle();
    for (int i = 0; i < 5; i++) {
      notifySelectionChanged('a:$i');
    }
    await tester.pump();
    expect(hapticCalls, hasLength(1));
    await gesture.up();
  });

  testWidgets('松手后不再震动', (WidgetTester tester) async {
    final TestGesture gesture = await tester.startGesture(const Offset(10, 10));
    notifySelectionChanged('a:1');
    await gesture.up();
    await tester.pump();
    OhosSelectionHaptics.resetThrottle();
    notifySelectionChanged('a:2');
    await tester.pump();
    expect(hapticCalls, hasLength(1));
  });
}
