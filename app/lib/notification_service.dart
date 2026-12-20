import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

class NotificationService {
  static const MethodChannel _channel = MethodChannel(
    'com.roadpulse.app/notifications',
  );

  static Future<void> showOtpCode(String code) async {
    if (kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }

    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        try {
          await FlutterForegroundTask.requestNotificationPermission();
        } catch (_) {}
      }
      await _channel.invokeMethod<void>('showOtp', <String, String>{
        'title': 'Дорожный пульс',
        'body': 'Код подтверждения: $code',
        'code': code,
      });
    } catch (e) {
      debugPrint('Не удалось показать уведомление с кодом: $e');
    }
  }
}
