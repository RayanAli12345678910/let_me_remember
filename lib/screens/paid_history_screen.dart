
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/reminder_database.dart';

class PaidHistoryScreen extends StatefulWidget {
  const PaidHistoryScreen({super.key});

  @override
  State<PaidHistoryScreen> createState() => _PaidHistoryScreenState();
}

class _PaidHistoryScreenState extends State<PaidHistoryScreen> {
  bool _loading = true;

  List<Map<String, dynamic>> _paidReminders = [];

  Map<String, int> _statistics = {
    'totalPaid': 0,
    'paidOnTime': 0,
    'paidLate': 0,
  };

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    try {
      final reminders =
      await ReminderDatabase.instance.getPaidReminders();

      final stats =
      await ReminderDatabase.instance.getPaymentStatistics();

      if (!mounted) return;

      setState(() {
        _paidReminders = reminders;

        _statistics = {
          'totalPaid': stats['totalPaid'] ?? 0,
          'paidOnTime': stats['paidOnTime'] ?? 0,
          'paidLate': stats['paidLate'] ?? 0,
        };

        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() => _loading = false);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not load paid history.'),
        ),
      );
    }
  }

  // Expiry dates use UTC calendar-date storage.
  // They must not be converted into the device's local timezone.
  DateTime? _expiryDateFromValue(dynamic value) {
    if (value == null) return null;

    if (value is int) {
      return ReminderDatabase.expiryDateFromStorage(value);
    }

    if (value is DateTime) {
      return DateTime.utc(
        value.year,
        value.month,
        value.day,
      );
    }

    final parsed = DateTime.tryParse(value.toString());

    if (parsed == null) return null;

    return DateTime.utc(
      parsed.year,
      parsed.month,
      parsed.day,
    );
  }

  // Paid timestamps are real moments in time.
  // Display them in the device's current local timezone.
  DateTime? _paidDateFromValue(dynamic value) {
    if (value == null) return null;

    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value);
    }

    if (value is DateTime) {
      return value.toLocal();
    }

    final parsed = DateTime.tryParse(value.toString());

    return parsed?.toLocal();
  }

  String _formatExpiryDate(dynamic value) {
    final date = _expiryDateFromValue(value);

    if (date == null) return 'Unknown date';

    return DateFormat('MMM d, yyyy').format(
      DateTime.utc(
        date.year,
        date.month,
        date.day,
      ),
    );
  }

  String _formatPaidDate(dynamic value) {
    final date = _paidDateFromValue(value);

    if (date == null) return 'Unknown date';

    return DateFormat('MMM d, yyyy').format(date);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Paid History'),
        centerTitle: true,
      ),
      body: _loading
          ? const Center(
        child: CircularProgressIndicator(),
      )
          : RefreshIndicator(
        onRefresh: _loadHistory,
        child: ListView(
          padding: const EdgeInsets.all(20),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            _buildStats(theme),
            const SizedBox(height: 26),
            Text(
              'Payment Records',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 14),
            if (_paidReminders.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Column(
                  children: [
                    Icon(
                      Icons.history,
                      size: 56,
                      color: Colors.grey,
                    ),
                    SizedBox(height: 12),
                    Text(
                      'No paid reminders yet',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Reminders marked as paid will appear here.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              )
            else
              ..._paidReminders.map(_buildReminderCard),
          ],
        ),
      ),
    );
  }

  Widget _buildStats(ThemeData theme) {
    return Column(
      children: [
        _statCard(
          theme,
          'Total Paid',
          _statistics['totalPaid'] ?? 0,
          Icons.receipt_long,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _statCard(
                theme,
                'Paid On Time',
                _statistics['paidOnTime'] ?? 0,
                Icons.check_circle_outline,
                Colors.green,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _statCard(
                theme,
                'Paid Late',
                _statistics['paidLate'] ?? 0,
                Icons.warning_amber_rounded,
                Colors.orange,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _statCard(
      ThemeData theme,
      String title,
      int value,
      IconData icon, [
        Color? color,
      ]) {
    final accent = color ?? theme.colorScheme.primary;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: theme.dividerColor.withOpacity(0.15),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon,
            color: accent,
            size: 24,
          ),
          const SizedBox(height: 12),
          Text(
            '$value',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _buildReminderCard(Map<String, dynamic> reminder) {
    final theme = Theme.of(context);

    final title = (reminder['title'] ?? 'Reminder').toString();

    final timing =
    (reminder['paymentTiming'] ?? '').toString().toLowerCase();

    final paidLate = timing.contains('late');

    final paidAt = reminder['paidAt'];
    final expiryDate = reminder['expiryDate'];

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: theme.dividerColor.withOpacity(0.15),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.green.withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.check_circle,
              color: Colors.green,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  'Due: ${_formatExpiryDate(expiryDate)}',
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  'Paid: ${_formatPaidDate(paidAt)}',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: (paidLate ? Colors.orange : Colors.green)
                        .withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    paidLate ? 'Paid Late' : 'Paid On Time',
                    style: TextStyle(
                      color: paidLate ? Colors.orange : Colors.green,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
