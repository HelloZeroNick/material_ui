// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';

/// A [Curve] that plays a [SpringDescription] simulation over the first
/// [seconds] of an animation.
///
/// The spring is simulated from 0 to 1 with zero initial velocity, so the curve
/// overshoots when the spring bounces. Whatever the simulation has not reached
/// after [seconds] is eased out linearly, which guarantees that the curve still
/// ends exactly at 1.0.
///
/// This makes it possible to use a spring as a plain [Curve], for example in a
/// [CurveTween], an [Interval], or as the [CurvedAnimation.curve] of a route
/// transition, instead of driving an [AnimationController] with an
/// [AnimationController.animateWith] call.
class SpringCurve extends Curve {
  /// Creates a spring curve for [spring] that plays over [seconds] of the
  /// animation.
  SpringCurve(SpringDescription spring, {required this.seconds})
    : _simulation = SpringSimulation(spring, 0, 1, 0);

  /// The portion of the animation, in seconds, that the spring plays over.
  ///
  /// A value of 0.3 means the spring is fully simulated over the first 30% of
  /// the animation, when the animation lasts one second.
  final double seconds;

  final SpringSimulation _simulation;

  late final double _residual = 1 - _simulation.x(seconds);

  @override
  double transformInternal(double t) {
    return _simulation.x(t * seconds) + _residual * t;
  }
}
