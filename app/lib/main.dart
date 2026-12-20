import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:yandex_maps_mapkit_lite/init.dart' as ymk_init;
import 'package:yandex_maps_mapkit_lite/mapkit_factory.dart' as ymk_factory;

import 'api_service.dart';
import 'app_theme.dart';
import 'main_scaffold.dart';
import 'recording_settings.dart';
import 'screens/auth_screen.dart';
import 'theme_store.dart';
import 'widgets/map_icons.dart';

const String kYandexMapKitApiKey = String.fromEnvironment('MAPKIT_API_KEY');

final ValueNotifier<ThemeMode> themeModeNotifier = ValueNotifier(
  ThemeMode.system,
);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.initCommunicationPort();

  themeModeNotifier.value = await ThemeStore.load();
  themeModeNotifier.addListener(() => ThemeStore.save(themeModeNotifier.value));
  minRecordSpeedNotifier.value = await RecordingSettings.loadMinSpeedKmh();

  final supportsMapkit = !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  if (supportsMapkit && kYandexMapKitApiKey.isNotEmpty) {
    await ymk_init.initMapkit(apiKey: kYandexMapKitApiKey, locale: 'ru_RU');
    isMapkitReady = true;
  } else if (supportsMapkit) {
    debugPrint(
      'MAPKIT_API_KEY не задан: запустите с --dart-define=MAPKIT_API_KEY=<ключ>',
    );
  }

  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (isMapkitReady) {
      ymk_factory.mapkit.onStart();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (isMapkitReady) {
      ymk_factory.mapkit.onStop();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!isMapkitReady) return;
    if (state == AppLifecycleState.resumed) {
      ymk_factory.mapkit.onStart();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      ymk_factory.mapkit.onStop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeModeNotifier,
      builder: (context, themeMode, _) {
        return MaterialApp(
          title: 'Дорожный пульс',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeMode,
          home: const AuthGate(),
        );
      },
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> with WidgetsBindingObserver {
  bool? _authenticated;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkSession();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _checkSession() async {
    final ok = await ApiService.isAuthenticated();
    if (mounted && ok != _authenticated) setState(() => _authenticated = ok);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _checkSession();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final child = switch (_authenticated) {
      null => Scaffold(
        key: const ValueKey('auth-loading'),
        backgroundColor: colors.voidBg,
        body: Center(
          child: CircularProgressIndicator(strokeWidth: 2.5, color: colors.mark),
        ),
      ),
      true => const MainScaffold(key: ValueKey('auth-main')),
      false => const AuthScreen(key: ValueKey('auth-login')),
    };
    return ClipRect(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 340),
        reverseDuration: const Duration(milliseconds: 340),
        switchInCurve: kPolotnoEase,
        switchOutCurve: kPolotnoEase.flipped,
        transitionBuilder: (w, animation) {
          final isIncoming = w.key == child.key;
          return SlideTransition(
            position: Tween<Offset>(
              begin: Offset(isIncoming ? 1.0 : -1.0, 0),
              end: Offset.zero,
            ).animate(animation),
            child: w,
          );
        },
        child: child,
      ),
    );
  }
}
