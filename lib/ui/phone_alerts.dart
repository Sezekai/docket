import 'dart:async';
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../core/log.dart';
import '../core/settings.dart';
import '../core/store.dart';
import 'reminders.dart';

/// Reminders on the phone: Android shows them at the right time even when
/// Docket is closed. They're set for the next two weeks and set again after
/// every change and sync (and every 15 minutes in the background).
class PhoneAlerts {
  PhoneAlerts._();
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static Timer? _soon;

  /// What to do when a notification is tapped (open the task).
  static void Function(String taskId)? onOpen;

  static Future<void> init({bool askPermission = false}) async {
    if (!Platform.isAndroid) return;
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_docket')),
        onDidReceiveNotificationResponse: (r) {
          final p = r.payload;
          if (p != null && p.startsWith('task:')) onOpen?.call(p.substring(5));
        },
      );
      if (askPermission) {
        final a = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        await a?.requestNotificationsPermission();
      }
      _ready = true;
      // Opened by tapping a notification while Docket was closed.
      final launch = await _plugin.getNotificationAppLaunchDetails();
      final p = launch?.notificationResponse?.payload;
      if (launch?.didNotificationLaunchApp == true && p != null && p.startsWith('task:')) {
        Timer(const Duration(milliseconds: 600), () => onOpen?.call(p.substring(5)));
      }
    } catch (e) {
      AppLog.I.warn('Phone notifications couldn\'t be set up: $e');
    }
  }

  /// Re-sets every reminder a few seconds after things stop changing.
  static void changed() {
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 4), reschedule);
  }

  static Future<void> reschedule() async {
    if (!_ready) return;
    try {
      await _plugin.cancelAllPendingNotifications();
      if (!Settings.I.notifications) return;
      final now = DateTime.now();
      final due = Reminders.I.dueBetween(now, now.add(const Duration(days: 14))).where((d) => d.at.isAfter(now)).toList()
        ..sort((a, b) => a.at.compareTo(b.at));
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final exact = await android?.canScheduleExactNotifications() ?? false;
      const details = NotificationDetails(
        android: AndroidNotificationDetails('reminders', 'Reminders',
            channelDescription: 'Task reminders and payment alerts', importance: Importance.high, priority: Priority.high),
      );
      var n = 0;
      // Android keeps up to 500 alarms per app; 200 is plenty for two weeks.
      for (final d in due.take(200)) {
        await _plugin.zonedSchedule(
          id: n++,
          scheduledDate: tz.TZDateTime.from(d.at, tz.UTC),
          title: d.title,
          body: d.body,
          payload: d.task != null ? 'task:${d.task}' : 'payments',
          notificationDetails: details,
          androidScheduleMode: exact ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    } catch (e) {
      AppLog.I.warn('Reminders couldn\'t be set on the phone: $e');
    }
  }

  static void watch(Store s) => s.addListener(changed);
}
