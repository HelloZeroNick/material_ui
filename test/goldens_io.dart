// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// Upstream wires this file to package:flutter_goldens so that golden tests are
// compared against Skia Gold on the Flutter CI. flutter_goldens is not
// published to pub — it lives only inside the Flutter SDK's own monorepo — and
// this repository does not run that CI, so goldens are compared locally here.
//
// To re-enable Skia Gold, add flutter_goldens as a dev_dependency (pointing at
// the SDK's packages/flutter_goldens) and restore the delegation below.
import 'dart:async';

Future<void> testExecutable(FutureOr<void> Function() testMain, {String? namePrefix}) async =>
    testMain();