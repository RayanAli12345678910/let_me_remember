
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../models/confirmed_reminder.dart';
import 'reminder_database.dart';

class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _notifications =
  FlutterLocalNotificationsPlugin();

  static const AndroidNotificationDetails _androidDetails =
  AndroidNotificationDetails(
    'expiry_reminders',
    'Expiry Reminders',
    channelDescription: 'Important upcoming date reminders',
    importance: Importance.max,
    priority: Priority.high,
    playSound: true,
  );

  static const NotificationDetails _details = NotificationDetails(
    android: _androidDetails,
    iOS: DarwinNotificationDetails(),
  );

  Future<void> initialize() async {
    const androidSettings =
    AndroidInitializationSettings('@mipmap/ic_launcher');

    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const settings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _notifications.initialize(settings);
  }

  /// Requests notification and exact-alarm permissions when needed.
  /// Returns true only when both permissions are available on Android.
  Future<bool> requestPermissions() async {
    final android = _notifications.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();

    if (android == null) {
      return true;
    }

    bool notificationsEnabled =
        await android.areNotificationsEnabled() ?? true;

    if (!notificationsEnabled) {
      await android.requestNotificationsPermission();

      notificationsEnabled =
          await android.areNotificationsEnabled() ?? false;
    }

    if (!notificationsEnabled) {
      return false;
    }

    bool exactAlarmAllowed =
        await android.canScheduleExactNotifications() ?? true;

    if (!exactAlarmAllowed) {
      await android.requestExactAlarmsPermission();

      exactAlarmAllowed =
          await android.canScheduleExactNotifications() ?? false;
    }

    return notificationsEnabled && exactAlarmAllowed;
  }

  /// Schedules reminders 72, 48, 24 and 12 hours before
  /// 11:59:59 PM on the selected expiry calendar date.
  Future<void> scheduleReminder(
      ConfirmedReminder reminder,
      int id,
      ) async {
    final android = _notifications.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();

    if (android != null) {
      final notificationsEnabled =
          await android.areNotificationsEnabled() ?? false;

      if (!notificationsEnabled) {
        throw StateError('Notification permission is not enabled.');
      }

      final exactAlarmAllowed =
          await android.canScheduleExactNotifications() ?? false;

      if (!exactAlarmAllowed) {
        throw StateError('Exact alarm permission is not enabled.');
      }
    }

    // Cancel old schedules before creating new ones.
    await cancelReminder(id);

    final now = tz.TZDateTime.now(tz.local);

    // Preserve the expiry calendar date independently of timezone.
    final expiryDeadline = tz.TZDateTime(
      tz.local,
      reminder.expiryDate.year,
      reminder.expiryDate.month,
      reminder.expiryDate.day,
      23,
      59,
      59,
    );

    if (!expiryDeadline.isAfter(now)) {
      return;
    }

    const reminderHours = [72, 48, 24, 12];

    for (int i = 0; i < reminderHours.length; i++) {
      final hours = reminderHours[i];

      final notificationTime = expiryDeadline.subtract(
        Duration(hours: hours),
      );

      if (!notificationTime.isAfter(now)) {
        continue;
      }

      await _notifications.zonedSchedule(
        id * 10 + i,
        reminder.title,
        '${reminder.title} is coming up in $hours hours.',
        notificationTime,
        _details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    }
  }

  /// Reschedules all unpaid reminders using the current device timezone.
  /// Paid and deleted reminders are excluded.
  Future<void> reschedulePendingReminders() async {
    final reminders =
    await ReminderDatabase.instance.getAllReminders();

    for (final record in reminders) {
      final id = record['id'] as int;

      final expiryDate =
      ReminderDatabase.expiryDateFromStorage(
        record['expiryDate'] as int,
      );

      final reminder = ConfirmedReminder(
        imagePath: record['imagePath'] as String,
        expiryDate: expiryDate,
        matchedSnippet: record['snippet'] as String?,
        customTitle: record['title'] as String?,
        amount: (record['amount'] as num?)?.toDouble(),
        currency: record['currency'] as String?,
      );

      await scheduleReminder(reminder, id);
    }
  }

  /// Cancels all four scheduled notifications for a reminder.
  Future<void> cancelReminder(int id) async {
    for (int i = 0; i < 4; i++) {
      await _notifications.cancel(id * 10 + i);
    }
  }

  Future<void> cancelAll() async {
    await _notifications.cancelAll();
  }

  Future<List<PendingNotificationRequest>> getPendingNotifications() async {
    return _notifications.pendingNotificationRequests();
  }
}
