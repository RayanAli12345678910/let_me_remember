
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/reminder_database.dart';
import '../theme.dart';
import '../widgets/logo.dart';
import 'camera_screen.dart';
import 'paid_history_screen.dart';
import '../services/notification_service.dart';
import 'backup_settings_sheet.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, dynamic>> _reminders = [];
  bool _loading = true;

  Map<String, int> _paidStats = {
    'totalPaid': 0,
    'paidOnTime': 0,
    'paidLate': 0,
  };

  @override
  void initState() {
    super.initState();
    _loadReminders();
  }

  Future<void> _loadReminders() async {
    if (mounted) {
      setState(() => _loading = true);
    }

    try {
      final data = await ReminderDatabase.instance.getAllReminders();
      final stats = await ReminderDatabase.instance.getPaymentStatistics();

      if (mounted) {
        setState(() {
          _reminders = data;
          _paidStats = {
            'totalPaid': stats['totalPaid'] ?? 0,
            'paidOnTime': stats['paidOnTime'] ?? 0,
            'paidLate': stats['paidLate'] ?? 0,
          };
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Unable to load your reminders. Please try again.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _openCamera() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const CameraScreen(),
      ),
    );

    if (mounted) {
      _loadReminders();
    }
  }

  Future<void> _deleteReminder(int id) async {
    try {
      await NotificationService.instance.cancelReminder(id);

      await ReminderDatabase.instance.deleteReminder(id);

      if (!mounted) return;

      await _loadReminders();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Reminder deleted successfully.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not delete reminder: $e'),
        ),
      );

      await _loadReminders();
    }
  }

  Future<void> _markReminderPaid(int id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Mark as paid?'),
        content: const Text(
          'This reminder will move to Paid History and its notifications will be cancelled.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Mark Paid'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await ReminderDatabase.instance.markReminderPaid(id);
      await NotificationService.instance.cancelReminder(id);

      if (!mounted) return;

      await _loadReminders();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Reminder marked as paid.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not mark as paid: $e'),
        ),
      );

      await _loadReminders();
    }
  }

  Future<void> _openPaidHistory() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const PaidHistoryScreen(),
      ),
    );

    if (mounted) {
      await _loadReminders();
    }
  }

  // Expiry dates are stored as UTC calendar-date keys.
  // Decode them without converting them into the device's local timezone.
  DateTime _decodeExpiryDate(int storedDate) {
    return ReminderDatabase.expiryDateFromStorage(storedDate);
  }

  Color _getUrgencyColor(DateTime expiryDate) {
    final now = DateTime.now();

    final today = DateTime(
      now.year,
      now.month,
      now.day,
    );

    final expiry = DateTime(
      expiryDate.year,
      expiryDate.month,
      expiryDate.day,
    );

    final daysLeft = expiry.difference(today).inDays;

    if (daysLeft < 0) return Colors.grey;
    if (daysLeft <= 3) return AppTheme.danger;
    if (daysLeft <= 14) return AppTheme.warning;

    return AppTheme.success;
  }

  String _getTimeText(DateTime expiryDate) {
    final now = DateTime.now();

    // Current date in the device's local timezone.
    final today = DateTime(
      now.year,
      now.month,
      now.day,
    );

    // Expiry is a fixed calendar date, not a timezone-based timestamp.
    final expiry = DateTime(
      expiryDate.year,
      expiryDate.month,
      expiryDate.day,
    );

    // Calculate difference between calendar dates.
    final daysLeft = DateTime(
      expiry.year,
      expiry.month,
      expiry.day,
    ).difference(today).inDays;

    if (daysLeft < 0) {
      return 'Expired';
    } else if (daysLeft == 0) {
      return 'Due today';
    } else if (daysLeft == 1) {
      return 'Due tomorrow';
    }

    return 'In $daysLeft days';
  }

  int get _overdueCount {
    // Compare calendar-date keys, not UTC timestamps converted to local time.
    final today = ReminderDatabase.expiryDateToStorage(DateTime.now());

    return _reminders.where((reminder) {
      final expiryKey = reminder['expiryDate'] as int;
      return expiryKey < today;
    }).length;
  }

  int get _upcomingCount => _reminders.length - _overdueCount;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: _loading
            ? const Center(
          child: CircularProgressIndicator(
            color: AppTheme.accent,
          ),
        )
            : RefreshIndicator(
          color: AppTheme.accent,
          onRefresh: _loadReminders,
          child: _reminders.isEmpty
              ? _buildEmptyState()
              : _buildDashboard(),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCamera,
        backgroundColor: AppTheme.primary,
        foregroundColor: Colors.white,
        elevation: 4,
        icon: const Icon(Icons.add_a_photo_outlined),
        label: const Text(
          'Capture a date',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
      ),
    );
  }

  Widget _buildDashboard() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 110),
      children: [
        _buildHeader(),
        const SizedBox(height: 30),
        _buildGreeting(),
        const SizedBox(height: 24),
        _buildOverview(),
        const SizedBox(height: 14),
        _buildPaidSummary(),
        const SizedBox(height: 32),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Your reminders',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: AppTheme.textPrimary,
                letterSpacing: -0.6,
              ),
            ),
            Text(
              '${_reminders.length} saved',
              style: const TextStyle(
                fontSize: 13,
                color: AppTheme.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        const SizedBox(height: 15),
        ...List.generate(
          _reminders.length,
              (index) => _buildReminderCard(
            _reminders[index],
            index,
          ),
        ),
      ],
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        const AppLogo(size: 42),
        const SizedBox(width: 11),
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'remember.',
              style: TextStyle(
                color: AppTheme.primary,
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
              ),
            ),
            Text(
              'YOUR PERSONAL DATE ASSISTANT',
              style: TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 9,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1,
              ),
            ),
          ],
        ),
        const Spacer(),
        Material(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const BackupSettingsSheet(),
                ),
              );
            },
            borderRadius: BorderRadius.circular(14),
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Icon(
                Icons.cloud_outlined,
                color: AppTheme.primary,
                size: 21,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Material(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: _openCamera,
            borderRadius: BorderRadius.circular(14),
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Icon(
                Icons.add_a_photo_outlined,
                color: AppTheme.primary,
                size: 21,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGreeting() {
    final now = DateTime.now();

    String greeting;

    if (now.hour < 12) {
      greeting = 'Good morning.';
    } else if (now.hour < 17) {
      greeting = 'Good afternoon.';
    } else {
      greeting = 'Good evening.';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          greeting,
          style: const TextStyle(
            fontSize: 29,
            fontWeight: FontWeight.w800,
            color: AppTheme.textPrimary,
            letterSpacing: -1.1,
          ),
        ),
        const SizedBox(height: 7),
        Text(
          'Your important dates, all in one place.',
          style: TextStyle(
            fontSize: 14,
            color: AppTheme.textSecondary,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 13),
        Row(
          children: [
            const Icon(
              Icons.calendar_today_outlined,
              size: 14,
              color: AppTheme.accent,
            ),
            const SizedBox(width: 7),
            Text(
              DateFormat('EEEE, MMMM d').format(now),
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildOverview() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.primary,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primary.withValues(alpha: 0.13),
            blurRadius: 20,
            offset: const Offset(0, 9),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'YOUR MEMORY OVERVIEW',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.3,
                  ),
                ),
              ),
              Icon(
                Icons.auto_awesome_outlined,
                color: Colors.white.withValues(alpha: 0.8),
                size: 19,
              ),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: _buildOverviewItem(
                  value: '${_reminders.length}',
                  label: 'Total saved',
                  icon: Icons.bookmark_outline,
                ),
              ),
              Container(
                height: 48,
                width: 1,
                color: Colors.white24,
              ),
              Expanded(
                child: _buildOverviewItem(
                  value: '$_upcomingCount',
                  label: 'Not expired',
                  icon: Icons.event_available_outlined,
                ),
              ),
              Container(
                height: 48,
                width: 1,
                color: Colors.white24,
              ),
              Expanded(
                child: _buildOverviewItem(
                  value: '$_overdueCount',
                  label: 'Expired',
                  icon: Icons.history,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPaidSummary() {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 14,
      ),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.check_circle_outline,
            color: AppTheme.success,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Paid reminders',
                  style: TextStyle(
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${_paidStats['totalPaid']} total  ·  ${_paidStats['paidOnTime']} on time  ·  ${_paidStats['paidLate']} late',
                  style: TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _openPaidHistory,
            child: const Text('History'),
          ),
        ],
      ),
    );
  }

  Widget _buildOverviewItem({
    required String value,
    required String label,
    required IconData icon,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          color: Colors.white70,
          size: 19,
        ),
        const SizedBox(height: 12),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 27,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.8,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 10,
            fontWeight: FontWeight.w500,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Widget _buildReminderCard(
      Map<String, dynamic> reminder,
      int index,
      ) {
    final id = reminder['id'] as int;
    final imagePath = reminder['imagePath'] as String;

    // Decode the saved calendar date without timezone conversion.
    final expiryDate = _decodeExpiryDate(
      reminder['expiryDate'] as int,
    );

    final title = reminder['title'] as String;

    final amountValue = reminder['amount'] as num?;
    final currency = reminder['currency'] as String?;

    final formattedAmount = amountValue == null
        ? null
        : NumberFormat('#,##0.##').format(amountValue);

    final amountDisplay = formattedAmount == null
        ? null
        : (currency == null || currency.trim().isEmpty)
        ? formattedAmount
        : '${currency.trim()} $formattedAmount';

    final urgencyColor = _getUrgencyColor(expiryDate);
    final timeText = _getTimeText(expiryDate);

    // Format the stored calendar date as a calendar date,
    // not as a local timestamp.
    final formattedExpiryDate = DateFormat('MMM d, yyyy').format(
      DateTime.utc(
        expiryDate.year,
        expiryDate.month,
        expiryDate.day,
      ),
    );

    return TweenAnimationBuilder<double>(
      key: ValueKey(id),
      tween: Tween(begin: 0, end: 1),
      duration: Duration(
        milliseconds: 350 + (index * 70).clamp(0, 350),
      ),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 18 * (1 - value)),
            child: child,
          ),
        );
      },
      child: Dismissible(
        key: ValueKey('reminder_$id'),
        direction: DismissDirection.endToStart,
        background: Container(
          margin: const EdgeInsets.only(bottom: 13),
          padding: const EdgeInsets.only(right: 22),
          decoration: BoxDecoration(
            color: AppTheme.danger,
            borderRadius: BorderRadius.circular(20),
          ),
          alignment: Alignment.centerRight,
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.delete_outline,
                color: Colors.white,
                size: 25,
              ),
              SizedBox(height: 5),
              Text(
                'Delete',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        onDismissed: (_) => _deleteReminder(id),
        child: Container(
          margin: const EdgeInsets.only(bottom: 13),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: AppTheme.border,
              width: 1,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(13),
            child: Row(
              children: [
                _buildReminderImage(imagePath),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            Icons.calendar_month_outlined,
                            size: 14,
                            color: AppTheme.textSecondary,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              formattedExpiryDate,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppTheme.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (amountValue != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            const Icon(
                              Icons.payments_outlined,
                              size: 14,
                              color: AppTheme.success,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                amountDisplay!,
                                style: const TextStyle(
                                  color: AppTheme.success,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 9),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: urgencyColor.withValues(alpha: 0.11),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          timeText,
                          style: TextStyle(
                            color: urgencyColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => _markReminderPaid(id),
                          style: TextButton.styleFrom(
                            foregroundColor: AppTheme.success,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 2,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize:
                            MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(
                            Icons.check_circle_outline,
                            size: 16,
                          ),
                          label: const Text(
                            'Mark Paid',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 5),
                Icon(
                  Icons.chevron_left,
                  color: AppTheme.textSecondary.withValues(alpha: 0.5),
                  size: 19,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReminderImage(String imagePath) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Image.file(
        File(imagePath),
        width: 76,
        height: 82,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) {
          return Container(
            width: 76,
            height: 82,
            color: AppTheme.background,
            alignment: Alignment.center,
            child: const Icon(
              Icons.description_outlined,
              color: AppTheme.textSecondary,
              size: 27,
            ),
          );
        },
      ),
    );
  }

  Widget _buildEmptyState() {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: constraints.maxHeight,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 25, 28, 110),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _buildHeader(),
                  const SizedBox(height: 55),
                  Container(
                    width: 150,
                    height: 150,
                    decoration: BoxDecoration(
                      color: AppTheme.accent.withValues(alpha: 0.08),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Container(
                        width: 105,
                        height: 105,
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(30),
                          boxShadow: [
                            BoxShadow(
                              color: AppTheme.primary.withValues(alpha: 0.06),
                              blurRadius: 22,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: const Center(
                          child: AppLogo(size: 66),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 30),
                  const Text(
                    'Nothing to remember yet.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 24,
                      color: AppTheme.textPrimary,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Your important dates deserve a place here.\n'
                        'Capture a receipt, email, warranty, or trial\n'
                        'and let remember. keep track of it.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 14,
                      height: 1.7,
                    ),
                  ),
                  const SizedBox(height: 30),
                  SizedBox(
                    width: double.infinity,
                    height: 55,
                    child: FilledButton.icon(
                      onPressed: _openCamera,
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: const Text('Capture your first date'),
                    ),
                  ),
                  const SizedBox(height: 17),
                  const Text(
                    'Your reminders will appear here.',
                    style: TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 22),
                  _buildPaidSummary(),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
