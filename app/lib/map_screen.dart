import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:yandex_maps_mapkit_lite/mapkit.dart' as ymk;
import 'package:yandex_maps_mapkit_lite/yandex_map.dart';

import 'address_service.dart';
import 'api_service.dart';
import 'app_theme.dart';
import 'calculations.dart';
import 'gps.dart';
import 'pothole_details_screen.dart';
import 'widgets/map_icons.dart';
import 'widgets/road_ribbon.dart';

final class _CameraListener implements ymk.MapCameraListener {
  _CameraListener(this.onChanged);

  final void Function(ymk.CameraPosition position) onChanged;

  @override
  void onCameraPositionChanged(
    ymk.Map map,
    ymk.CameraPosition cameraPosition,
    ymk.CameraUpdateReason cameraUpdateReason,
    bool finished,
  ) {
    onChanged(cameraPosition);
  }
}

final class _ClusterTapListener implements ymk.MapObjectTapListener {
  _ClusterTapListener(this.onTap);

  final void Function(ymk.MapObject mapObject) onTap;

  @override
  bool onMapObjectTap(ymk.MapObject mapObject, ymk.Point point) {
    onTap(mapObject);
    return true;
  }
}

class MapScreen extends StatefulWidget {
  final void Function(int tabIndex)? onNavigateToTab;

  const MapScreen({super.key, this.onNavigateToTab});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  static const double _minHeadingSpeedMs = 1.5;
  static const double _minZoom = 3.0;
  static const double _maxZoom = 19.0;
  static const double _clusterMaxZoom = 13.0;
  static const double _clusterCellPx = 64.0;
  static const Duration _nearestRefresh = Duration(seconds: 5);
  static const ymk.Point _defaultCenter = ymk.Point(
    latitude: 55.751244,
    longitude: 37.618423,
  );

  ymk.MapWindow? _mapWindow;
  ymk.MapObjectCollection? _defectObjects;
  ymk.MapObjectCollection? _userObjects;
  ymk.PlacemarkMapObject? _userPlacemark;
  late final _CameraListener _cameraListener;
  late final _ClusterTapListener _clusterTapListener;

  List<dynamic> _bumps = [];
  ymk.Point? _myLocation;
  double? _headingDeg;
  double _currentSpeedKmh = 0.0;
  bool _isServiceRunning = false;
  StreamSubscription<Position>? _positionStream;
  late Future<UserStats> _statsFuture;

  int? _clusterZoom;
  bool _layersDirty = true;
  PolotnoColors? _layersColors;
  bool? _appliedNightMode;
  double _devicePixelRatio = 2.0;

  List<Map<String, dynamic>> _nearest = const [];
  DateTime _nearestAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _cameraListener = _CameraListener(_onCameraChanged);
    _clusterTapListener = _ClusterTapListener(_onClusterTap);
    _statsFuture = ApiService.getUserStats();
    _loadBumps();
    _locateUser();
    _checkServiceStatus();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _devicePixelRatio = MediaQuery.devicePixelRatioOf(context).clamp(1.5, 3.0);
    _setGpsListening(TickerMode.valuesOf(context).enabled);
  }

  @override
  void dispose() {
    _positionStream?.cancel();
    final map = _mapWindow?.map;
    if (map != null && map.isValid()) {
      map.removeCameraListener(_cameraListener);
    }
    super.dispose();
  }

  Future<void> _checkServiceStatus() async {
    final running = await FlutterForegroundTask.isRunningService;
    if (mounted) {
      setState(() => _isServiceRunning = running);
    }
  }

  void _applyPosition(Position pos) {
    _myLocation = ymk.Point(latitude: pos.latitude, longitude: pos.longitude);
    _currentSpeedKmh = (pos.speed * 3.6).clamp(0.0, 999.0);

    if (pos.speed < _minHeadingSpeedMs || pos.heading < 0) return;
    final prev = _headingDeg;
    if (prev == null) {
      _headingDeg = pos.heading;
      return;
    }
    var delta = (pos.heading - prev) % 360;
    if (delta > 180) delta -= 360;
    _headingDeg = prev + delta;
  }

  void _setGpsListening(bool enabled) {
    if (enabled == (_positionStream != null)) return;
    if (!enabled) {
      _positionStream?.cancel();
      _positionStream = null;
      return;
    }
    _positionStream = Geolocator.getPositionStream(
      locationSettings: gpsStreamSettings(distanceFilter: 2),
    ).listen((pos) {
      if (!mounted) return;
      setState(() {
        _applyPosition(pos);
        if (DateTime.now().difference(_nearestAt) > _nearestRefresh) {
          _refreshNearest();
        }
      });
      _syncUserLocation(context.colors);
    }, onError: (_) {});
  }

  void _refreshNearest() {
    _nearestAt = DateTime.now();
    final me = _myLocation;
    if (me == null) {
      _nearest = const [];
      return;
    }
    final scored = <(double, dynamic)>[
      for (final b in _bumps)
        if (_pointOf(b) case final p?)
          (
            Geolocator.distanceBetween(
              me.latitude,
              me.longitude,
              p.latitude,
              p.longitude,
            ),
            b,
          ),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    _nearest = [
      for (final (dist, b) in scored.take(3)) {...b, 'calc_distance_m': dist},
    ];
  }

  void _onMapCreated(ymk.MapWindow mapWindow) {
    _mapWindow = mapWindow;
    final map = mapWindow.map;
    map.cameraBounds.setMinZoomPreference(_minZoom);
    map.cameraBounds.setMaxZoomPreference(_maxZoom);
    map.addCameraListener(_cameraListener);

    _defectObjects = map.mapObjects.addCollection();
    _userObjects = map.mapObjects.addCollection();
    _userPlacemark = null;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    map.nightModeEnabled = isDark;
    _appliedNightMode = isDark;

    final target = _myLocation ?? _defaultCenter;
    final zoom = _myLocation != null ? 15.0 : 14.0;
    map.move(ymk.CameraPosition(target, zoom: zoom, azimuth: 0, tilt: 0));

    _layersDirty = true;
    _syncDefectLayers(context.colors);
    _syncUserLocation(context.colors);
  }

  void _onCameraChanged(ymk.CameraPosition camera) {
    final zoom = camera.zoom < _clusterMaxZoom ? camera.zoom.floor() : null;
    if (zoom == _clusterZoom) return;
    _clusterZoom = zoom;
    _layersDirty = true;
    if (mounted) {
      _syncDefectLayers(context.colors);
    }
  }

  void _onClusterTap(ymk.MapObject mapObject) {
    final data = mapObject.userData;
    if (data is! (ymk.Point, double)) return;
    final map = _mapWindow?.map;
    if (map == null || !map.isValid()) return;
    map.move(
      ymk.CameraPosition(data.$1, zoom: data.$2, azimuth: 0, tilt: 0),
      animation: const ymk.Animation(
        type: ymk.AnimationType.Smooth,
        duration: 0.3,
      ),
    );
  }

  Future<void> _locateUser() async {
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      if (!mounted) return;
      setState(() {
        _applyPosition(pos);
        _refreshNearest();
      });
      _syncUserLocation(context.colors);
      final map = _mapWindow?.map;
      if (map != null && map.isValid() && _myLocation != null) {
        map.move(
          ymk.CameraPosition(_myLocation!, zoom: 15.0, azimuth: 0, tilt: 0),
          animation: const ymk.Animation(
            type: ymk.AnimationType.Smooth,
            duration: 0.35,
          ),
        );
      }
    } catch (e) {
      debugPrint("Не удалось получить GPS: $e");
    }
  }

  Future<void> _loadBumps() async {
    try {
      final bumps = await ApiService.getBumps();
      if (!mounted) return;
      setState(() {
        _bumps = bumps;
        _layersDirty = true;
        _refreshNearest();
      });
      _syncDefectLayers(context.colors);
    } catch (e) {
      debugPrint("Не удалось загрузить ямы: $e");
    }
  }

  Color _severityColor(PolotnoColors colors, int severity) =>
      severity == 3 ? colors.s3 : (severity == 2 ? colors.s2 : colors.s1);

  List<List<ymk.Point>> _linesOf(dynamic bump) {
    if (bump['defect_type'] != 'rough_road') return const [];

    final rawLines = bump['lines'];
    final List<dynamic> sources = (rawLines is List && rawLines.isNotEmpty)
        ? rawLines
        : [bump['coordinates']];

    final result = <List<ymk.Point>>[];
    for (final source in sources) {
      if (source is! List) continue;
      final points = <ymk.Point>[
        for (final pt in source)
          if (pt is List && pt.length >= 2)
            ymk.Point(
              latitude: (pt[0] as num).toDouble(),
              longitude: (pt[1] as num).toDouble(),
            ),
      ];
      if (points.length >= 2) result.add(points);
    }
    return result;
  }

  ymk.Point? _pointOf(dynamic bump) {
    final lat = bump['lat'] ?? bump['latitude'];
    final lon = bump['lon'] ?? bump['longitude'];
    if (lat is num && lon is num && (lat != 0 || lon != 0)) {
      return ymk.Point(latitude: lat.toDouble(), longitude: lon.toDouble());
    }
    final lines = _linesOf(bump);
    return lines.isEmpty ? null : lines.first.first;
  }

  void _syncTheme(bool isDark) {
    final map = _mapWindow?.map;
    if (map == null || !map.isValid() || _appliedNightMode == isDark) return;
    map.nightModeEnabled = isDark;
    _appliedNightMode = isDark;
  }

  void _syncDefectLayers(PolotnoColors colors) {
    final collection = _defectObjects;
    if (collection == null || !collection.isValid()) return;
    if (!_layersDirty && identical(colors, _layersColors)) return;
    _layersDirty = false;
    _layersColors = colors;

    collection.clear();

    final zoom = _clusterZoom;
    if (zoom != null) {
      final clusters = clusterByGrid(
        [
          for (final b in _bumps)
            if (_pointOf(b) case final p?)
              (lat: p.latitude, lon: p.longitude, severity: defectSeverity(b)),
        ],
        zoom: zoom,
        cellPx: _clusterCellPx,
      );
      for (final c in clusters) {
        final point = ymk.Point(latitude: c.lat, longitude: c.lon);
        final double size = switch (c.count) {
          1 => 14.0,
          < 10 => 30.0,
          < 100 => 36.0,
          _ => 44.0,
        };
        final placemark = collection.addPlacemarkWithImageStyle(
          point,
          MapIcons.cluster(
            count: c.count,
            fill: _severityColor(colors, c.maxSeverity),
            stroke: colors.asphalt,
            textColor: colors.asphalt,
            size: size,
            dpr: _devicePixelRatio,
          ),
          const ymk.IconStyle(zIndex: 3.0),
        );
        placemark.userData = (point, (zoom + 2.0).clamp(_minZoom, _clusterMaxZoom));
        placemark.addTapListener(_clusterTapListener);
      }
      return;
    }

    final hollowIcon = MapIcons.hollowDot(
      stroke: colors.ink3,
      dpr: _devicePixelRatio,
    );

    for (final b in _bumps) {
      final lines = _linesOf(b);
      final bool isConfirmed = b['is_confirmed'] ?? false;
      final severity = defectSeverity(b);
      final color = _severityColor(colors, severity);

      if (lines.isNotEmpty) {
        for (final points in lines) {
          final polyline = collection.addPolylineWithGeometry(
            ymk.Polyline(points),
          );
          polyline.style = ymk.LineStyle(
            strokeWidth: isConfirmed ? 5.0 : 3.5,
            outlineColor: colors.asphalt,
            outlineWidth: isConfirmed ? 1.5 : 0.0,
          );
          polyline.setStrokeColor(
            isConfirmed ? color : color.withValues(alpha: 0.65),
          );
        }
        continue;
      }

      final lat = (b['lat'] ?? b['latitude'] ?? 0.0).toDouble();
      final lon = (b['lon'] ?? b['longitude'] ?? 0.0).toDouble();
      final point = ymk.Point(latitude: lat, longitude: lon);

      if (isConfirmed) {
        final double radius = severity == 3 ? 16.0 : (severity == 2 ? 12.0 : 10.0);
        final circle = collection.addCircle(ymk.Circle(point, radius: radius));
        circle.fillColor = color;
        circle.strokeColor = colors.asphalt;
        circle.strokeWidth = 2.0;
      } else {
        collection.addPlacemarkWithImageStyle(
          point,
          hollowIcon,
          const ymk.IconStyle(zIndex: 1.0),
        );
      }
    }
  }

  void _syncUserLocation(PolotnoColors colors) {
    final collection = _userObjects;
    final me = _myLocation;
    if (collection == null || !collection.isValid() || me == null) return;

    final placemark = _userPlacemark ??= collection.addPlacemark();
    placemark.geometry = me;
    final heading = _headingDeg;
    if (heading == null) {
      placemark.direction = 0;
      placemark.setIconWithStyle(
        MapIcons.userDot(
          fill: colors.mark,
          outline: colors.asphalt,
          dpr: _devicePixelRatio,
        ),
        const ymk.IconStyle(
          flat: true,
          rotationType: ymk.RotationType.NoRotation,
          zIndex: 10.0,
        ),
      );
    } else {
      placemark.direction = heading;
      placemark.setIconWithStyle(
        MapIcons.userArrow(
          fill: colors.mark,
          outline: colors.asphalt,
          dpr: _devicePixelRatio,
        ),
        const ymk.IconStyle(
          flat: true,
          rotationType: ymk.RotationType.Rotate,
          zIndex: 10.0,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_mapWindow != null) {
      _syncTheme(isDark);
      _syncDefectLayers(colors);
      _syncUserLocation(colors);
    }

    return Scaffold(
      backgroundColor: colors.voidBg,
      body: Stack(
        children: [
          if (isMapkitReady)
            YandexMap(onMapCreated: _onMapCreated)
          else
            buildMapkitPlaceholder(colors),
          Positioned(top: 54, left: 16, child: _buildRecordCapsule(colors)),
          Positioned(
            top: 106,
            left: 16,
            right: 16,
            child: _buildSearchBar(colors),
          ),
          Positioned(
            top: 174,
            right: 16,
            child: _buildFloatingActionBtn(
              colors: colors,
              icon: Icons.my_location,
              iconColor: colors.markInk,
              onTap: () {
                setState(() => _statsFuture = ApiService.getUserStats());
                _loadBumps();
                _locateUser();
                _checkServiceStatus();
              },
            ),
          ),
          Positioned(
            top: 228,
            right: 16,
            child: _buildFloatingActionBtn(
              colors: colors,
              icon: Icons.layers_outlined,
              iconColor: colors.ink2,
              onTap: () {},
            ),
          ),
          _buildDraggableSheet(colors),
        ],
      ),
    );
  }

  Widget _buildRecordCapsule(PolotnoColors colors) {
    final speed = _currentSpeedKmh.round();
    final isActive = _isServiceRunning;

    return GestureDetector(
      onTap: () => widget.onNavigateToTab?.call(2),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: colors.glass,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: colors.edge),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: isActive ? colors.s1 : colors.ink3,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  isActive ? "ЗАПИСЬ" : "ПАУЗА",
                  style: TextStyle(
                    fontFamily: AppTheme.fontUi,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    color: colors.ink,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  "$speed км/ч",
                  style: TextStyle(
                    fontFamily: AppTheme.fontMono,
                    fontSize: 11.5,
                    color: colors.ink2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSearchBar(PolotnoColors colors) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: BoxDecoration(
            color: colors.glass,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.edge),
          ),
          child: Row(
            children: [
              Icon(Icons.search_rounded, color: colors.ink3, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  "Куда едем?",
                  style: TextStyle(
                    fontFamily: AppTheme.fontUi,
                    color: colors.ink3,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Icon(Icons.mic_none_rounded, color: colors.ink3, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFloatingActionBtn({
    required PolotnoColors colors,
    required IconData icon,
    required Color iconColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: colors.glass,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.edge),
            ),
            child: Icon(icon, color: iconColor, size: 21),
          ),
        ),
      ),
    );
  }

  Widget _buildDraggableSheet(PolotnoColors colors) {
    final severities = [for (final b in _bumps) defectSeverity(b)];
    final int hardCount = severities.where((s) => s == 3).length;
    final int mediumCount = severities.where((s) => s == 2).length;
    final int smoothCount = severities.length - hardCount - mediumCount;

    final displayDefects = _nearest;

    return DraggableScrollableSheet(
      initialChildSize: 0.38,
      minChildSize: 0.22,
      maxChildSize: 0.85,
      snap: true,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: colors.surf,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(top: BorderSide(color: colors.edge, width: 1)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.3),
                blurRadius: 40,
                offset: const Offset(0, -10),
              ),
            ],
          ),
          child: ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 100),
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 5,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: colors.edge,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    "Карта дефектов",
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: colors.ink,
                      letterSpacing: -0.8,
                    ),
                  ),
                  Text(
                    "ОБЗОР",
                    style: TextStyle(
                      fontFamily: AppTheme.fontMono,
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 1.2,
                      color: colors.ink3,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              RoadRibbon(
                height: 14,
                segments: severities.isEmpty
                    ? [RibbonSegment(flex: 1, color: colors.s1)]
                    : [
                        RibbonSegment(
                          flex: smoothCount / severities.length,
                          color: colors.s1,
                        ),
                        RibbonSegment(
                          flex: mediumCount / severities.length,
                          color: colors.s2,
                        ),
                        RibbonSegment(
                          flex: hardCount / severities.length,
                          color: colors.s3,
                        ),
                      ],
              ),
              const SizedBox(height: 16),
              FutureBuilder<UserStats>(
                future: _statsFuture,
                builder: (context, snap) {
                  final stats = snap.data ?? UserStats.empty();
                  return Row(
                    children: [
                      _buildStatPill(colors, "$hardCount", "ЖЁСТКИХ НА КАРТЕ", colors.s3),
                      const SizedBox(width: 8),
                      _buildStatPill(colors, stats.totalKm.toStringAsFixed(1), "КМ ЗАПИСАНО", colors.ink),
                      const SizedBox(width: 8),
                      _buildStatPill(colors, "${stats.rating}", "ОЧКОВ", colors.markInk),
                    ],
                  );
                },
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    "Ближайшие дефекты",
                    style: TextStyle(
                      fontFamily: AppTheme.fontUi,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.ink,
                      letterSpacing: -0.3,
                    ),
                  ),
                  GestureDetector(
                    onTap: () => widget.onNavigateToTab?.call(1),
                    child: Text(
                      "Все ${_bumps.length}",
                      style: TextStyle(
                        fontFamily: AppTheme.fontUi,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.markInk,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (displayDefects.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text(
                      _bumps.isEmpty
                          ? "Данные загружаются..."
                          : "Поблизости дефектов не обнаружено",
                      style: TextStyle(
                        fontFamily: AppTheme.fontUi,
                        fontSize: 13,
                        color: colors.ink3,
                      ),
                    ),
                  ),
                )
              else
                ...displayDefects.map((bump) {
                  final lat = (bump['lat'] ?? bump['latitude'] ?? 0.0).toDouble();
                  final lon = (bump['lon'] ?? bump['longitude'] ?? 0.0).toDouble();
                  final distM = (bump['calc_distance_m'] as double?) ?? 0.0;
                  final distStr = distM >= 1000
                      ? "${(distM / 1000).toStringAsFixed(1)} км"
                      : "${distM.round()} м";
                  final confirms = bump['total_hits'] ?? bump['unique_users'] ?? 1;
                  final severity = defectSeverity(bump);

                  return _buildDefectRow(
                    colors: colors,
                    title: bump['defect_type'] == 'rough_road'
                        ? "Неровная дорога"
                        : "Дефект полотна",
                    coord: AddressService.fromDefect(bump) ??
                        "${lat.toStringAsFixed(4)}, ${lon.toStringAsFixed(4)}",
                    time: distStr,
                    levelText: severity == 3
                        ? "ЖЁСТКО"
                        : (severity == 2 ? "ЗАМЕТНО" : "РОВНО"),
                    levelColor: _severityColor(colors, severity),
                    levelBg: severity == 3
                        ? colors.s3Soft
                        : (severity == 2 ? colors.s2Soft : colors.s1Soft),
                    confirms: confirms,
                    rawDefect: bump,
                  );
                }),
              const SizedBox(height: 16),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  side: BorderSide(color: colors.edge),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  backgroundColor: colors.surf,
                ),
                onPressed: () => widget.onNavigateToTab?.call(1),
                child: Text(
                  "Открыть ленту дефектов",
                  style: TextStyle(
                    fontFamily: AppTheme.fontUi,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.ink,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStatPill(
    PolotnoColors colors,
    String val,
    String label,
    Color valColor,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        decoration: BoxDecoration(
          color: colors.surf,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: colors.edge2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              val,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: valColor,
                letterSpacing: -0.8,
                height: 1.0,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTheme.fontMono,
                fontSize: 8.5,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.8,
                color: colors.ink3,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDefectRow({
    required PolotnoColors colors,
    required String title,
    required String coord,
    required String time,
    required String levelText,
    required Color levelColor,
    required Color levelBg,
    required int confirms,
    Map<String, dynamic>? rawDefect,
  }) {
    return InkWell(
      onTap: () {
        Navigator.push(
          context,
          polotnoRoute(PotholeDetailsScreen(defect: rawDefect)),
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.edge2)),
        ),
        child: Row(
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: colors.surf2,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                Icons.broken_image_outlined,
                color: colors.ink3,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontFamily: AppTheme.fontUi,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: colors.ink,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    coord,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontMono,
                      fontSize: 10.5,
                      color: colors.ink3,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: levelBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          levelText,
                          style: TextStyle(
                            fontFamily: AppTheme.fontUi,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: levelColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(Icons.check_rounded, size: 13, color: colors.ink2),
                      const SizedBox(width: 2),
                      Text(
                        "$confirms",
                        style: TextStyle(
                          fontFamily: AppTheme.fontUi,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: colors.ink2,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        time,
                        style: TextStyle(
                          fontFamily: AppTheme.fontMono,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: colors.ink3,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
