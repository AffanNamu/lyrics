// Keeps a long job (video render, compression) alive when the user leaves the app.
// iPhone (iOS 26+): a "continued processing" task — iOS shows the progress and keeps the render running.
// Older iOS: about 30 s of background time; after that the render pauses and resumes when the app is opened.
// Android: a foreground service with a progress notification and a CPU wake lock.
import 'package:flutter/services.dart';

class BackgroundRender {
  static const _ch = MethodChannel('lyrics_studio/background_render');

  /// Call when the user starts the job (the app must be on screen).
  static Future<void> start(String title, {String subtitle = 'Starting…'}) => _call('start', {'title': title, 'subtitle': subtitle});

  /// [fraction] 0..1.
  static Future<void> update(double fraction, {String? subtitle}) =>
      _call('update', {'fraction': fraction.clamp(0.0, 1.0), 'subtitle': subtitle ?? '${(fraction * 100).round()}%'});

  /// Call when the job ends (finished, failed or cancelled).
  static Future<void> stop({bool success = true, String? message}) => _call('stop', {'success': success, 'message': message});

  /// Phone model, OS version and how much memory this app may still use (MB), for the render diary.
  /// Null fields where the platform cannot tell.
  static Future<({String? model, int? availableMb})> deviceInfo() async {
    try {
      final m = await _ch.invokeMapMethod<String, Object?>('deviceInfo');
      return (model: m?['model'] as String?, availableMb: (m?['availableMb'] as num?)?.toInt());
    } catch (_) {
      return (model: null, availableMb: null);
    }
  }

  static Future<void> _call(String m, Map<String, Object?> a) async {
    try {
      await _ch.invokeMethod(m, a);
    } catch (_) {
      // Missing on this platform / in tests: rendering simply continues in the foreground.
    }
  }
}
