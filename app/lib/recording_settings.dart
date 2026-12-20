library;

import 'package:flutter/foundation.dart';

import 'constants.dart';
import 'fresh_prefs.dart';

final ValueNotifier<double> minRecordSpeedNotifier = ValueNotifier<double>(
  kMinDefectSpeedKmh,
);

class RecordingSettings {
  static double clampSpeed(double speedKmh) {
    return speedKmh.clamp(kMinDefectSpeedKmh, kMaxRecordSpeedKmh).toDouble();
  }

  static Future<double> loadMinSpeedKmh() async {
    final prefs = await freshPrefs();
    final raw = prefs.getDouble(kKeyMinRecordSpeedKmh);
    if (raw == null || raw.isNaN) return kMinDefectSpeedKmh;
    return clampSpeed(raw);
  }

  static Future<double> saveMinSpeedKmh(double speedKmh) async {
    final clamped = clampSpeed(speedKmh);
    final prefs = await freshPrefs();
    await prefs.setDouble(kKeyMinRecordSpeedKmh, clamped);
    minRecordSpeedNotifier.value = clamped;
    return clamped;
  }
}
