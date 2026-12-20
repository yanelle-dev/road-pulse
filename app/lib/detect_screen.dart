import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'api_service.dart';
import 'app_theme.dart';
import 'constants.dart';
import 'detection.dart';
import 'fresh_prefs.dart';
import 'gps.dart';
import 'recording_settings.dart';
import 'sensor_service.dart';
import 'widgets/onboarding_panel.dart';

class DetectScreen extends StatefulWidget {
  const DetectScreen({super.key});

  @override
  State<DetectScreen> createState() => _DetectScreenState();
}

class _DetectScreenState extends State<DetectScreen> {
  static bool _batteryPromptShown = false;

  bool _isActive = false;

  StreamSubscription<Position>? _positionStream;



  final ValueNotifier<double> _speedKmh = ValueNotifier(0.0);
  final ValueNotifier<double> _tripMeters = ValueNotifier(0.0);

  @override
  void initState() {
    super.initState();

    FlutterForegroundTask.addTaskDataCallback(_onReceiveTaskData);

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await freshPrefs();
      _checkPermissionsAndStart();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    _setGpsListening(TickerMode.valuesOf(context).enabled);
  }

  @override
  void dispose() {
    FlutterForegroundTask.removeTaskDataCallback(_onReceiveTaskData);
    _positionStream?.cancel();
    _speedKmh.dispose();
    _tripMeters.dispose();
    super.dispose();
  }

  void _onReceiveTaskData(Object data) {
    if (data is String) {
      if (data.startsWith("TRIP:")) {
        final meters = double.tryParse(data.substring(5));
        if (meters != null && mounted) _tripMeters.value = meters;
      } else {
        ApiService.addLog(data);
      }
    }
  }

  void _setGpsListening(bool enabled) {
    if (enabled == (_positionStream != null)) return;
    if (!enabled) {
      _positionStream?.cancel();
      _positionStream = null;
      return;
    }
    _positionStream = Geolocator.getPositionStream(
      locationSettings: gpsStreamSettings(distanceFilter: 1),
    ).listen((Position position) {
      _speedKmh.value = (position.speed * 3.6).clamp(0.0, 999.0);
    }, onError: (_) {});
  }

  Future<void> _checkPermissionsAndStart() async {


    if (await FlutterForegroundTask.isRunningService) {
      await _initForegroundTask();
      _tripMeters.value = (await freshPrefs()).getDouble(kKeyTripMeters) ?? 0.0;
      if (mounted) setState(() => _isActive = true);
      return;
    }

    LocationPermission permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.always ||
        permission == LocationPermission.whileInUse) {
      await _initForegroundTask();
      if (!_isActive) {
        _toggleTracking();
      }
    } else {
      if (!mounted) return;
      Navigator.push(
        context,
        polotnoRoute(
          OnboardingPanel(
            onAllow: () async {
              await _initForegroundTask();
              if (!_isActive) {
                _toggleTracking();
              }
              if (mounted) {
                Navigator.pop(context);
              }
            },
          ),
        ),
      );
    }
  }

  Future<void> _initForegroundTask() async {
    await Geolocator.requestPermission();
    await FlutterForegroundTask.requestNotificationPermission();
    if (!_batteryPromptShown &&
        !await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
      _batteryPromptShown = true;
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    }

    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'road_pulse_tracking',
        channelName: 'Road Pulse Tracking',
        channelDescription: 'Сканирование дорожного полотна работает в фоне',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: true,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(5000),
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
  }

  void _toggleTracking() async {
    try {
      if (_isActive) {
        ApiService.addLog("Остановка службы мониторинга");
        await FlutterForegroundTask.stopService();
        setState(() => _isActive = false);
      } else {
        ApiService.addLog("🟢 Мониторинг запущен. Одометр активен");
        if (await FlutterForegroundTask.isRunningService) {
          await FlutterForegroundTask.stopService();
        }
        await FlutterForegroundTask.startService(
          notificationTitle: 'Road Pulse',
          notificationText: 'Служба записи дорожного покрытия активна',
          callback: startCallback,
        );
        _tripMeters.value = 0.0;
        setState(() => _isActive = true);
      }
    } catch (e) {
      ApiService.addLog("Ошибка службы: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return WithForegroundTask(
      child: Scaffold(
        backgroundColor: colors.voidBg,
        body: SafeArea(
          bottom: false,
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(colors),
                ValueListenableBuilder<double>(
                  valueListenable: _speedKmh,
                  builder: (context, speed, child) => _buildSpeedometer(colors, speed),
                ),
                ValueListenableBuilder<double>(
                  valueListenable: _tripMeters,
                  builder: (context, meters, child) => _buildOdometerCard(colors, meters),
                ),
                ValueListenableBuilder<double>(
                  valueListenable: minRecordSpeedNotifier,
                  builder: (context, minSpeed, _) => ValueListenableBuilder<double>(
                    valueListenable: _speedKmh,
                    builder: (context, speed, _) => _buildGateBanner(colors, speed, minSpeed),
                  ),
                ),
                _VibrationScope(speedKmh: _speedKmh),
                _buildTerminal(colors),
                _buildActionButton(colors),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(PolotnoColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            "Запись",
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 28,
              fontWeight: FontWeight.w700,
              color: colors.ink,
              letterSpacing: -0.8,
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: _isActive ? colors.s1Soft : colors.surf2,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: _isActive ? colors.s1 : colors.ink3,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
                Text(
                  _isActive ? "ПИШУ ДОРОГУ" : "НА ПАУЗЕ",
                  style: TextStyle(
                    fontFamily: AppTheme.fontUi,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: _isActive ? colors.s1 : colors.ink3,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSpeedometer(PolotnoColors colors, double speedKmh) {
    final int speedInt = speedKmh.round();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Center(
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                "$speedInt",
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 110,
                  fontWeight: FontWeight.w800,
                  color: colors.ink,
                  height: 0.85,
                  letterSpacing: -6.0,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              "КМ/Ч · ТЕКУЩАЯ СКОРОСТЬ",
              style: TextStyle(
                fontFamily: AppTheme.fontMono,
                fontSize: 10,
                fontWeight: FontWeight.w500,
                letterSpacing: 1.5,
                color: colors.ink3,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOdometerCard(PolotnoColors colors, double tripMeters) {
    final kmStr = (tripMeters / 1000.0).toStringAsFixed(2);
    final mStr = tripMeters.toStringAsFixed(0);

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surf,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.edge2),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(Icons.route_rounded, color: colors.mark, size: 20),
              const SizedBox(width: 10),
              Text(
                "ПРОБЕГ ЗА ПОЕЗДКУ",
                style: TextStyle(
                  fontFamily: AppTheme.fontMono,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.0,
                  color: colors.ink2,
                ),
              ),
            ],
          ),
          Text(
            "$kmStr км ($mStr м)",
            style: TextStyle(
              fontFamily: AppTheme.fontMono,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: _isActive ? colors.s1 : colors.ink,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGateBanner(PolotnoColors colors, double speedKmh, double minSpeedKmh) {
    final bool isAboveThreshold = speedKmh >= minSpeedKmh;
    final thresholdLabel = minSpeedKmh.round();

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
      decoration: BoxDecoration(
        color: isAboveThreshold ? colors.s1Soft : colors.surf,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isAboveThreshold ? colors.s1Soft : colors.edge2,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isAboveThreshold
                ? Icons.check_circle_outline_rounded
                : Icons.info_outline_rounded,
            color: isAboveThreshold ? colors.s1 : colors.ink3,
            size: 18,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Text.rich(
              TextSpan(
                style: TextStyle(
                  fontFamily: AppTheme.fontUi,
                  fontSize: 12.0,
                  color: colors.ink2,
                  height: 1.4,
                ),
                children: isAboveThreshold
                    ? [
                        TextSpan(text: "Скорость выше $thresholdLabel км/ч — "),
                        TextSpan(
                          text: "удары ям записываются",
                          style: TextStyle(
                            color: colors.ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const TextSpan(text: "."),
                      ]
                    : [
                        TextSpan(
                          text:
                              "Пробег пишется на любой скорости (пешком и авто). Запись ударов полотна включится от $thresholdLabel км/ч.",
                        ),
                      ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTerminal(PolotnoColors colors) {
    return Container(
      height: 170,
      margin: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.term,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.edge2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.terminal_rounded, size: 14, color: colors.ink3),
              const SizedBox(width: 8),
              Text(
                "ЖУРНАЛ",
                style: TextStyle(
                  fontFamily: AppTheme.fontMono,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 1.5,
                  color: colors.ink3,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ValueListenableBuilder(
              valueListenable: ApiService.logs,
              builder: (context, logs, _) {
                if (logs.isEmpty) {
                  return Center(
                    child: Text(
                      "Ожидание первого движения...",
                      style: TextStyle(
                        fontFamily: AppTheme.fontMono,
                        fontSize: 11,
                        color: colors.ink3,
                      ),
                    ),
                  );
                }

                final displayLogs = logs.reversed.take(6).toList();

                return ListView.builder(
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: displayLogs.length,
                  itemBuilder: (context, index) {
                    final dynamic entry = displayLogs[index];
                    String time = '';
                    String message = '';
                    String kind = '';

                    if (entry is String) {
                      message = entry;
                    } else {
                      final dynamic d = entry;
                      try {
                        final t = d.time;
                        if (t != null) time = t.toString();
                      } catch (_) {}
                      try {
                        final m = d.message;
                        if (m != null) message = m.toString();
                      } catch (_) {}
                      if (message.isEmpty) message = entry.toString();
                      try {
                        final k = d.kind ?? d.level;
                        if (k != null) kind = k.toString().toLowerCase();
                      } catch (_) {}
                    }

                    Color textColor = const Color(0xFF98A1A8);
                    final lowerMsg = message.toLowerCase();
                    if (kind == 'hit' || lowerMsg.contains('удар')) {
                      textColor = colors.s3;
                    } else if (kind == 'ok' || lowerMsg.contains('зафиксирован') || lowerMsg.contains('пройдено') || lowerMsg.contains('актив')) {
                      textColor = colors.s1;
                    } else if (kind == 'warn' || lowerMsg.contains('пауз')) {
                      textColor = colors.mark;
                    }

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 5.0),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (time.isNotEmpty) ...[
                            SizedBox(
                              width: 58,
                              child: Text(
                                time,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.clip,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontMono,
                                  fontSize: 10.5,
                                  color: colors.ink3,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              message,
                              style: TextStyle(
                                fontFamily: AppTheme.fontMono,
                                fontSize: 10.5,
                                color: textColor,
                                height: 1.3,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton(PolotnoColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          backgroundColor: _isActive ? colors.s3 : colors.mark,
          foregroundColor: _isActive ? Colors.white : colors.onMark,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        onPressed: _toggleTracking,
        child: Text(
          _isActive ? "Остановить запись" : "Запустить запись",
          style: TextStyle(
            fontFamily: AppTheme.fontUi,
            fontSize: 16.0,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
        ),
      ),
    );
  }
}

class _VibrationScope extends StatefulWidget {
  const _VibrationScope({required this.speedKmh});

  final ValueListenable<double> speedKmh;

  @override
  State<_VibrationScope> createState() => _VibrationScopeState();
}



class _VibrationScopeState extends State<_VibrationScope>
    with SingleTickerProviderStateMixin {
  static const int _maxDataPoints = 60;
  static const Duration _frameInterval = Duration(milliseconds: 66);

  final List<double> _data = List<double>.filled(_maxDataPoints, 0.0, growable: true);
  final GravityFilter _gravity = GravityFilter();
  StreamSubscription<AccelerometerEvent>? _accelStream;
  late final Ticker _ticker;
  Duration _lastFrame = Duration.zero;
  double _latestVertical = 0.0;
  int _revision = 0;

  @override
  void initState() {
    super.initState();


    _accelStream = accelerometerEventStream(
      samplingPeriod: const Duration(milliseconds: 10),
    ).listen((AccelerometerEvent e) {
      final s = _gravity.update(e.x, e.y, e.z, DateTime.now().microsecondsSinceEpoch);
      if (s == null) return;

      if (s.vertical.abs() > _latestVertical.abs()) _latestVertical = s.vertical;
    }, onError: (_) {});
    _ticker = createTicker(_onTick)..start();
  }

  void _onTick(Duration elapsed) {
    if (elapsed - _lastFrame < _frameInterval) return;
    _lastFrame = elapsed;
    setState(() {
      _data.removeAt(0);
      _data.add(_latestVertical);
      _latestVertical = 0.0;
      _revision++;
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _accelStream?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final double currentZ = _data.last;
    final double threshold = bumpThresholdFor(widget.speedKmh.value);

    return Container(
      height: 140,
      margin: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surf,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.edge2),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                "ВИБРАЦИЯ · ВЕРТИКАЛЬ",
                style: TextStyle(
                  fontFamily: AppTheme.fontMono,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 1.4,
                  color: colors.ink3,
                ),
              ),
              Text(
                "${currentZ.abs().toStringAsFixed(1)} м/с²",
                style: TextStyle(
                  fontFamily: AppTheme.fontMono,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: currentZ.abs() >= threshold ? colors.s3 : colors.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size.infinite,
                painter: PolotnoScopePainter(
                  data: _data,
                  revision: _revision,
                  threshold: threshold,
                  lineColor: colors.s1,
                  gridColor: colors.edge,
                  alertColor: colors.s3,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

}

class PolotnoScopePainter extends CustomPainter {
  final List<double> data;
  final int revision;
  final double threshold;
  final Color lineColor;
  final Color gridColor;
  final Color alertColor;

  PolotnoScopePainter({
    required this.data,
    required this.revision,
    required this.threshold,
    required this.lineColor,
    required this.gridColor,
    required this.alertColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double midY = size.height / 2;
    const double maxG = 15.0;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;

    final double yThresholdTop = midY - (threshold / maxG) * (midY - 4);
    final double yThresholdBottom = midY + (threshold / maxG) * (midY - 4);

    _drawDashedLine(canvas, Offset(0, yThresholdTop), Offset(size.width, yThresholdTop), gridPaint);
    _drawDashedLine(canvas, Offset(0, yThresholdBottom), Offset(size.width, yThresholdBottom), gridPaint);

    if (data.length < 2) return;

    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final path = Path();
    final double stepX = size.width / (data.length - 1);

    for (int i = 0; i < data.length; i++) {
      final double clamped = data[i].clamp(-maxG, maxG);
      final double y = midY - (clamped / maxG) * (midY - 6);

      if (i == 0) {
        path.moveTo(0, y);
      } else {
        path.lineTo(i * stepX, y);
      }
    }

    canvas.drawPath(path, linePaint);

    final double lastVal = data.last;
    if (lastVal.abs() >= threshold) {
      final dotPaint = Paint()..color = alertColor;
      final double dotY = midY - (lastVal.clamp(-maxG, maxG) / maxG) * (midY - 6);
      canvas.drawCircle(Offset(size.width - 2, dotY), 4, dotPaint);
    }
  }

  void _drawDashedLine(Canvas canvas, Offset p1, Offset p2, Paint paint) {
    const double dashWidth = 4;
    const double dashSpace = 4;
    double startX = p1.dx;

    while (startX < p2.dx) {
      canvas.drawLine(
        Offset(startX, p1.dy),
        Offset((startX + dashWidth).clamp(p1.dx, p2.dx), p1.dy),
        paint,
      );
      startX += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant PolotnoScopePainter oldDelegate) =>
      revision != oldDelegate.revision ||
      threshold != oldDelegate.threshold ||
      lineColor != oldDelegate.lineColor ||
      gridColor != oldDelegate.gridColor ||
      alertColor != oldDelegate.alertColor;
}