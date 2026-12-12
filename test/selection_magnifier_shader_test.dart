import 'dart:ui' show FragmentProgram, ImageFilter;

import 'package:flutter_test/flutter_test.dart';

/// 镜片的折射/色散 shader。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('magnifier_lens.frag 能编译，uniform 布局与 Dart 侧一致', () async {
    final FragmentProgram program = await FragmentProgram.fromAsset(
      'packages/material_ui/shaders/magnifier_lens.frag',
    );
    final shader = program.fragmentShader();
    // 共 10 个 float：uSize(2) + uOrigin(2) + uSpan(2)
    //              + uBevel + uRefraction + uDispersion + uBrightness。
    // 前两个（uSize）由引擎写，Dart 侧从下标 2 写到 9。
    for (int i = 0; i < 10; i++) {
      shader.setFloat(i, i.toDouble());
    }
    expect(() => shader.setFloat(10, 0), throwsA(isA<RangeError>()));
  });

  test('测试环境无 Impeller：滤镜不可用，镜片走回退路径', () {
    // 记录事实：CI 一旦换成 Impeller 这里会变 true，提醒重新审视视觉验证方式。
    expect(ImageFilter.isShaderFilterSupported, isFalse);
  });
}
