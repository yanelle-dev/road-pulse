import 'package:flutter_test/flutter_test.dart';

import 'package:road_pulse/calculations.dart';
import 'package:road_pulse/constants.dart';
import 'package:road_pulse/recording_settings.dart';

void main() {
  group('shouldCountOdometerStep — защита от дрейфа GPS на месте', () {
    test('отбрасывает дребезг на месте при низкой скорости', () {
      expect(
        shouldCountOdometerStep(
          distanceM: 2.0,
          accuracyM: 8.0,
          lastAccuracyM: 8.0,
          speedMs: 0.0,
          dtSec: 2.0,
        ),
        isFalse,
      );
      expect(
        shouldCountOdometerStep(
          distanceM: 6.5,
          accuracyM: 12.0,
          lastAccuracyM: 10.0,
          speedMs: 0.3,
          dtSec: 3.0,
        ),
        isFalse,
      );
    });

    test('отбрасывает нулевую, отрицательную и низкую точность GPS', () {
      expect(
        shouldCountOdometerStep(
          distanceM: 20.0,
          accuracyM: 0.0,
          lastAccuracyM: 5.0,
          speedMs: 5.0,
          dtSec: 2.0,
        ),
        isFalse,
      );
      expect(
        shouldCountOdometerStep(
          distanceM: 20.0,
          accuracyM: kOdometerDriftAccuracyM + 1.0,
          lastAccuracyM: 5.0,
          speedMs: 5.0,
          dtSec: 2.0,
        ),
        isFalse,
      );
    });

    test('засчитывает реальную ходьбу и поездку на автомобиле', () {
      expect(
        shouldCountOdometerStep(
          distanceM: 5.0,
          accuracyM: 8.0,
          lastAccuracyM: 8.0,
          speedMs: 1.3,
          dtSec: 4.0,
        ),
        isTrue,
      );
      expect(
        shouldCountOdometerStep(
          distanceM: 15.0,
          accuracyM: 10.0,
          lastAccuracyM: 10.0,
          speedMs: 15.0,
          dtSec: 1.0,
        ),
        isTrue,
      );
    });

    test('отбрасывает скачки с нереалистичной скоростью и выше максимума шага', () {
      expect(
        shouldCountOdometerStep(
          distanceM: 250.0,
          accuracyM: 12.0,
          lastAccuracyM: 12.0,
          speedMs: 2.0,
          dtSec: 1.0,
        ),
        isFalse,
      );
      expect(
        shouldCountOdometerStep(
          distanceM: kOdometerMaxStepM,
          accuracyM: 5.0,
          lastAccuracyM: 5.0,
          speedMs: 20.0,
          dtSec: 20.0,
        ),
        isFalse,
      );
    });

    test('при неизвестной скорости (< 0) требует заметное смещение относительно точности', () {
      expect(
        shouldCountOdometerStep(
          distanceM: 2.5,
          accuracyM: 10.0,
          lastAccuracyM: 10.0,
          speedMs: -1.0,
          dtSec: 2.0,
        ),
        isFalse,
      );
      expect(
        shouldCountOdometerStep(
          distanceM: 5.0,
          accuracyM: 10.0,
          lastAccuracyM: 10.0,
          speedMs: -1.0,
          dtSec: 4.0,
        ),
        isTrue,
      );
    });
  });

  group('RecordingSettings — ограничения порога записи', () {
    test('ограничивает скорость диапазоном 20..80 км/ч', () {
      expect(RecordingSettings.clampSpeed(10.0), kMinDefectSpeedKmh);
      expect(RecordingSettings.clampSpeed(35.0), 35.0);
      expect(RecordingSettings.clampSpeed(120.0), kMaxRecordSpeedKmh);
    });
  });
}
