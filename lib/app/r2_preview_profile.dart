import 'dart:io';

import 'package:flutter/foundation.dart';

/// Android debug is always a distinct applicationId. The R2 opt-in additionally
/// requires a Dart define, and is ignored in both profile and release builds.
bool get isAndroidR2Preview =>
    Platform.isAndroid &&
    kDebugMode &&
    const bool.fromEnvironment('FOCUSFLOW_ANDROID_R2_PREVIEW');

bool get isWindowsR2Preview =>
    Platform.isWindows &&
    Platform.environment['FOCUSFLOW_TEST_MODE'] == '1' &&
    Platform.environment['FOCUSFLOW_R2_PREVIEW'] == '1';

bool get isWindowsR2Release =>
    Platform.isWindows && const bool.fromEnvironment('FOCUSFLOW_WINDOWS_RELEASE');

bool get hasWindowsR2 => isWindowsR2Preview || isWindowsR2Release;

// Internal feature gate, shared by the approved preview and production runner.
bool get isR2Preview => hasWindowsR2 || isAndroidR2Preview;
