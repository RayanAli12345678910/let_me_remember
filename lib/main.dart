
import 'dart:async';

import 'package:alarm/alarm.dart';
import 'package:flutter/material.dart';
import 'package:flutter_timezone_observer/flutter_timezone_observer.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import 'screens/home_screen.dart';
import 'services/notification_service.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize the timezone database.
  tz.initializeTimeZones();

  // Detect the device's timezone automatically.
  try {
    final deviceTimezone =
    await FlutterTimezoneObserver.currentTimezone;

    tz.setLocalLocation(tz.getLocation(deviceTimezone));

    debugPrint('Detected timezone: $deviceTimezone');
  } catch (e) {
    tz.setLocalLocation(tz.getLocation('UTC'));
    debugPrint('Timezone detection failed: $e');
  }

  // Initialize the alarm service.
  await Alarm.init();
  debugPrint('Alarm service initialized.');

  // Initialize existing notifications.
  await NotificationService.instance.initialize();

  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp>
    with WidgetsBindingObserver {
  StreamSubscription<String>? _timezoneSubscription;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    // Listen for timezone changes while the app is running.
    _timezoneSubscription =
        FlutterTimezoneObserver.onTimezoneChanged.listen(
              (newTimezone) {
            _updateTimezone(newTimezone);
          },
          onError: (error) {
            debugPrint('Timezone change listener error: $error');
          },
        );
  }

  // Updates the timezone and recalculates pending notifications.
  Future<void> _updateTimezone(String newTimezone) async {
    try {
      if (newTimezone == tz.local.name) {
        return;
      }

      final newLocation = tz.getLocation(newTimezone);

      // Update the application's local timezone.
      tz.setLocalLocation(newLocation);

      debugPrint('Timezone changed to: $newTimezone');

      // Recalculate notifications for unpaid reminders.
      await NotificationService.instance
          .reschedulePendingReminders();

      debugPrint('Pending notifications rescheduled.');
    } catch (e) {
      debugPrint('Timezone update failed: $e');
    }
  }

  // Rechecks the device timezone whenever the app resumes.
  Future<void> _checkDeviceTimezone() async {
    try {
      final currentTimezone =
      await FlutterTimezoneObserver.currentTimezone;

      await _updateTimezone(currentTimezone);
    } catch (e) {
      debugPrint('Could not refresh device timezone: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkDeviceTimezone();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timezoneSubscription?.cancel();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Let Me Remember',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const HomeScreen(),
    );
  }
}
