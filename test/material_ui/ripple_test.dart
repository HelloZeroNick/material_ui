import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('自适应波纹对所有平台生效', () {
    expect(isRippleTarget, isTrue);
  });

  test('通用默认工厂被替换，显式选型保持不变', () {
    expect(resolveSplashFactory(InkRipple.splashFactory), same(kAdaptiveSplashFactory));
    expect(resolveSplashFactory(InkSplash.splashFactory), same(kAdaptiveSplashFactory));
    // 业务显式选择不覆盖：NoSplash 必须仍然是 NoSplash。
    expect(
      identical(resolveSplashFactory(NoSplash.splashFactory), NoSplash.splashFactory),
      isTrue,
    );
    expect(
      identical(resolveSplashFactory(InkSparkle.splashFactory), InkSparkle.splashFactory),
      isTrue,
    );
  });

  test('Android M3 默认的 InkSparkle 不被覆盖', () {
    final ThemeData android = ThemeData(platform: TargetPlatform.android);
    expect(android.splashFactory, same(InkSparkle.splashFactory));
    expect(identical(withRippleSplash(android), android), isTrue);
  });

  test('withRippleSplash 只改 splashFactory，其余主题值不变，且幂等', () {
    // 测试环境默认平台是 android（M3 下本来就是 InkSparkle），
    // 这里显式用非 Android 平台，验证 InkRipple 会被替换。
    final ThemeData base = ThemeData(
      platform: TargetPlatform.iOS,
      colorSchemeSeed: Colors.teal,
    );
    final ThemeData injected = withRippleSplash(base);
    expect(injected.splashFactory, same(kAdaptiveSplashFactory));
    expect(injected.colorScheme, base.colorScheme);
    expect(injected.textTheme, base.textTheme);
    // 幂等：已注入过的 ThemeData 不再生成新实例。
    expect(identical(withRippleSplash(injected), injected), isTrue);
    // 相同输入命中缓存。
    expect(identical(withRippleSplash(base), injected), isTrue);
  });

  test('NoSplash 的主题不会被改写', () {
    final ThemeData base = ThemeData(
      platform: TargetPlatform.iOS,
      splashFactory: NoSplash.splashFactory,
    );
    expect(identical(withRippleSplash(base), base), isTrue);
  });

  testWidgets('点击 InkWell 不抛异常并自行收尾（shader 不可用时走纯 Canvas）',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(splashFactory: kAdaptiveSplashFactory),
        home: const Material(
          child: InkWell(onTap: _noop, child: SizedBox(width: 120, height: 120)),
        ),
      ),
    );
    await tester.tap(find.byType(InkWell));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('前景/背景双重波纹同时存在时不冲突', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(splashFactory: kAdaptiveSplashFactory),
        home: const Material(
          child: InkWell(
            onTap: _noop,
            splashColor: Color(0x33FFFFFF),
            highlightColor: Color(0x11FFFFFF),
            child: SizedBox(width: 80, height: 80),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(InkWell));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

void _noop() {}
