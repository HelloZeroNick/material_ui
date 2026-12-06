// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('SpringCurve starts at 0 and ends exactly at 1', () {
    final SpringCurve curve = SpringCurve(
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 500),
        bounce: 0.3,
      ),
      seconds: 0.3,
    );

    expect(curve.transform(0.0), 0.0);
    expect(curve.transform(1.0), moreOrLessEquals(1.0, epsilon: 1e-9));
  });

  test('SpringCurve overshoots when the spring bounces', () {
    // The simulated window has to be at least one spring period long for the
    // bounce to show up: that is what scaling both the duration and the window
    // in the menu's own curves guarantees.
    final SpringCurve curve = SpringCurve(
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 500),
        bounce: 0.3,
      ),
      seconds: 0.5,
    );

    final double peak = <double>[
      for (var i = 0; i <= 100; i += 1) curve.transform(i / 100),
    ].reduce((double a, double b) => a > b ? a : b);

    expect(peak, greaterThan(1.0));
  });

  test('SpringCurve does not overshoot without bounce', () {
    final SpringCurve curve = SpringCurve(
      SpringDescription.withDurationAndBounce(duration: const Duration(milliseconds: 340)),
      seconds: 0.2,
    );

    for (var i = 0; i <= 100; i += 1) {
      expect(curve.transform(i / 100), lessThanOrEqualTo(1.0 + 1e-9));
    }
  });

  test('flipped SpringCurve still ends at 1', () {
    final Curve curve = SpringCurve(
      SpringDescription.withDurationAndBounce(duration: const Duration(milliseconds: 340)),
      seconds: 0.2,
    ).flipped;

    expect(curve.transform(0.0), 0.0);
    expect(curve.transform(1.0), moreOrLessEquals(1.0, epsilon: 1e-9));
  });
}
