
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/confirmed_reminder.dart';
import '../models/parsed_expiry.dart';
import '../services/bill_amount_parser.dart';
import '../services/notification_service.dart';
import '../services/reminder_database.dart';
import '../services/purchase_service.dart';
import '../theme.dart';
import 'paywall_screen.dart';

class ConfirmationScreen extends StatefulWidget {
  final String imagePath;
  final List<ParsedExpiry> candidates;
  final BillAmountSuggestion? amountSuggestion;

  const ConfirmationScreen({
    super.key,
    required this.imagePath,
    required this.candidates,
    this.amountSuggestion,
  });

  @override
  State<ConfirmationScreen> createState() =>
      _ConfirmationScreenState();
}

class _ConfirmationScreenState
    extends State<ConfirmationScreen> {
  late DateTime _selectedDate;

  ParsedExpiry? _selectedCandidate;

  final TextEditingController _titleController =
  TextEditingController();
  final TextEditingController _amountController =
  TextEditingController();
  final TextEditingController _currencyController =
  TextEditingController();

  bool _saving = false;
  bool _ambiguityConfirmed = true;

  @override
  void initState() {
    super.initState();

    final suggestion = widget.amountSuggestion;
    if (suggestion != null) {
      _amountController.text = suggestion.amount.toStringAsFixed(2);
      _currencyController.text = suggestion.currency ?? '';
    }

    if (widget.candidates.isNotEmpty) {
      _selectedCandidate = widget.candidates.first;
      _selectedDate = _selectedCandidate!.date;

      _titleController.text =
          _defaultTitle(_selectedCandidate!);

      _ambiguityConfirmed =
      !_selectedCandidate!.isAmbiguous;
    } else {
      _selectedDate =
          DateTime.now().add(const Duration(days: 30));

      _titleController.text = 'My Reminder';
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _currencyController.dispose();
    super.dispose();
  }

  String _defaultTitle(ParsedExpiry candidate) {
    switch (candidate.dateType) {
      case 'due':
        return 'Payment Due';
      case 'expiry':
        return 'Expiry Reminder';
      case 'renewal':
        return 'Renewal Reminder';
      case 'cancellation':
        return 'Cancellation Deadline';
      case 'trial':
        return 'Trial Ends';
      case 'issue':
        return 'Document Date';
      default:
        return 'My Reminder';
    }
  }

  bool get _isPast {
    final now = DateTime.now();

    final today = DateTime(
      now.year,
      now.month,
      now.day,
    );

    final selectedDay = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
    );

    return selectedDay.isBefore(today);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();

    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isBefore(
        DateTime(1900),
      )
          ? now
          : _selectedDate,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
      helpText: 'Select the correct date',
    );

    if (picked != null && mounted) {
      setState(() {
        _selectedDate = picked;
        _selectedCandidate = null;
        _ambiguityConfirmed = true;
      });
    }
  }

  void _selectCandidate(ParsedExpiry candidate) {
    setState(() {
      _selectedCandidate = candidate;
      _selectedDate = candidate.date;

      _ambiguityConfirmed =
      !candidate.isAmbiguous;

      _titleController.text =
          _defaultTitle(candidate);
    });
  }

  void _selectAlternativeDate() {
    final alternative =
        _selectedCandidate?.alternativeDate;

    if (alternative == null) return;

    setState(() {
      _selectedDate = alternative;
      _ambiguityConfirmed = true;
    });
  }

  // Copies the scanned image into permanent app storage.
  // The returned path is the path saved in the database.
  Future<String> _saveImagePermanently(String sourcePath) async {
    final sourceFile = File(sourcePath);

    if (!await sourceFile.exists()) {
      throw FileSystemException(
        'The scanned document image could not be found.',
        sourcePath,
      );
    }

    final appDirectory =
    await getApplicationDocumentsDirectory();

    final imagesDirectory = Directory(
      p.join(appDirectory.path, 'reminder_images'),
    );

    if (!await imagesDirectory.exists()) {
      await imagesDirectory.create(recursive: true);
    }

    var extension = p.extension(sourcePath).toLowerCase();

    if (extension.isEmpty) {
      extension = '.jpg';
    }

    final fileName =
        'reminder_${DateTime.now().microsecondsSinceEpoch}$extension';

    final destinationPath =
    p.join(imagesDirectory.path, fileName);

    await sourceFile.copy(destinationPath);

    return destinationPath;
  }

  Future<void> _confirm() async {
    if (_saving) return;

    final title = _titleController.text.trim();

    final amountText = _amountController.text.trim();
    final currencyText = _currencyController.text.trim();

    final amount = amountText.isEmpty
        ? null
        : double.tryParse(amountText.replaceAll(',', ''));

    // Currency is optional and is only saved when an amount is entered.
    final currency = amount == null || currencyText.isEmpty
        ? null
        : currencyText;

    if (amountText.isNotEmpty &&
        (amount == null || !amount.isFinite || amount <= 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please enter a valid bill amount greater than zero.',
          ),
        ),
      );
      return;
    }

    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a reminder title.'),
        ),
      );
      return;
    }

    if (_isPast) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This date has already passed. '
                'Please select a future date.',
          ),
        ),
      );
      return;
    }

    // The app currently treats the selected due date as midnight.
    // Prevent saving when that due-time is less than 12 hours away.
    final remainingUntilDue = _selectedDate.difference(DateTime.now());

    if (remainingUntilDue < const Duration(hours: 12)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This deadline is less than 12 hours away. '
                'Please choose a later date to save a reminder.',
          ),
        ),
      );
      return;
    }

    if (_selectedCandidate?.isAmbiguous == true &&
        !_ambiguityConfirmed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please confirm which date interpretation is correct.',
          ),
        ),
      );
      return;
    }

    setState(() => _saving = true);

    String? permanentImagePath;
    bool reminderInserted = false;

    try {
      // Check the existing free reminder limit.
      final limitReached =
      await PurchaseService.instance.checkLimitReached();

      if (!mounted) return;

      if (limitReached) {
        final purchased = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => const PaywallScreen(),
          ),
        );

        if (!mounted) return;

        if (purchased != true) {
          setState(() => _saving = false);
          return;
        }
      }

      // Request notification and exact-alarm permissions.
      bool notificationsAllowed = false;

      try {
        notificationsAllowed =
        await NotificationService.instance.requestPermissions();
      } catch (e) {
        debugPrint('Permission request error: $e');
      }

      if (!mounted) return;

      // If permission is denied, let the user decide whether
      // to save the reminder without notifications.
      if (!notificationsAllowed) {
        final saveWithoutNotifications = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) {
            return AlertDialog(
              title: const Text('Notifications are not enabled'),
              content: const Text(
                'Let Me Remember needs notification and exact-alarm '
                    'permissions to send your scheduled reminders.\n\n'
                    'You can still save this reminder, but you may not '
                    'receive its notifications.',
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.of(dialogContext).pop(false);
                  },
                  child: const Text('Go Back'),
                ),
                FilledButton(
                  onPressed: () {
                    Navigator.of(dialogContext).pop(true);
                  },
                  child: const Text('Save Anyway'),
                ),
              ],
            );
          },
        );

        if (!mounted) return;

        if (saveWithoutNotifications != true) {
          setState(() => _saving = false);
          return;
        }
      }

      // Copy the scanned image into permanent app storage.
      permanentImagePath =
      await _saveImagePermanently(widget.imagePath);

      // Create the reminder using the permanent image path.
      final reminder = ConfirmedReminder(
        imagePath: permanentImagePath,
        expiryDate: _selectedDate,
        matchedSnippet: _selectedCandidate?.snippet,
        keyword: _selectedCandidate?.keyword,
        customTitle: title,
        amount: amount,
        currency: currency,
      );

      // Save to the existing database.
      final id = await ReminderDatabase.instance
          .insertReminder(reminder);

      reminderInserted = true;

      // Schedule notifications only when permissions are available.
      bool notificationAttempted = false;

      if (notificationsAllowed) {
        try {
          await NotificationService.instance
              .scheduleReminder(reminder, id);

          notificationAttempted = true;
        } catch (e) {
          debugPrint('Notification scheduling error: $e');
        }
      }

      // Preserve the existing free reminder counter.
      final prefs = await SharedPreferences.getInstance();

      final isPro = prefs.getBool('isPro') ?? false;

      if (!isPro) {
        await PurchaseService.instance.incrementReminderCount();
      }

      if (!mounted) return;

      final messenger = ScaffoldMessenger.of(context);

      Navigator.of(context).popUntil(
            (route) => route.isFirst,
      );

      messenger.showSnackBar(
        SnackBar(
          content: Text(
            notificationAttempted
                ? 'Reminder saved successfully. '
                'Available notifications have been scheduled.'
                : 'Reminder saved, but notifications could not '
                'be scheduled. Please check your permissions.',
          ),
          behavior: SnackBarBehavior.floating,
          backgroundColor: notificationAttempted
              ? AppTheme.success
              : AppTheme.warning,
        ),
      );
    } catch (e) {
      // Delete the copied image only if the database insert failed.
      // Once a reminder is inserted, its image must be preserved.
      if (!reminderInserted && permanentImagePath != null) {
        try {
          final imageFile = File(permanentImagePath);

          if (await imageFile.exists()) {
            await imageFile.delete();
          }
        } catch (cleanupError) {
          debugPrint('Image cleanup error: $cleanupError');
        }
      }

      if (!mounted) return;

      setState(() => _saving = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save reminder: $e'),
          backgroundColor: AppTheme.danger,
        ),
      );
    }
  }

  Widget _buildCandidateList() {
    if (widget.candidates.length <= 1) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 24),

        const Text(
          'Other detected dates',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),

        const SizedBox(height: 10),

        ...widget.candidates.map((candidate) {
          final selected =
              candidate == _selectedCandidate;

          final date =
          DateFormat('dd MMM yyyy').format(candidate.date);

          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: selected
                  ? AppTheme.success.withValues(alpha: 0.10)
                  : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected
                    ? AppTheme.success
                    : Colors.black12,
              ),
            ),
            child: ListTile(
              onTap: _saving
                  ? null
                  : () => _selectCandidate(candidate),
              leading: Icon(
                selected
                    ? Icons.check_circle
                    : Icons.calendar_today_outlined,
                color: selected
                    ? AppTheme.success
                    : Colors.black54,
              ),
              title: Text(
                date,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${candidate.dateType.toUpperCase()}'
                    '${candidate.isAmbiguous ? ' • AMBIGUOUS' : ''}'
                    '${candidate.isPast ? ' • PAST DATE' : ''}',
              ),
              trailing: Text(
                '${(candidate.confidence * 100).round()}%',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildDateWarnings() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_isPast) ...[
          const SizedBox(height: 16),
          _warningBox(
            Icons.history,
            'Past date detected',
            'This date has already passed. '
                'No upcoming notifications will be scheduled.',
            Colors.red,
          ),
        ],

        if (_selectedCandidate?.dateType == 'issue') ...[
          const SizedBox(height: 12),
          _warningBox(
            Icons.info_outline,
            'Possible document issue date',
            'This looks like an issue or invoice date, '
                'not necessarily the payment or expiry date. '
                'Please verify the original document.',
            Colors.orange,
          ),
        ],

        if (_selectedCandidate?.isAmbiguous == true) ...[
          const SizedBox(height: 12),
          _warningBox(
            Icons.help_outline,
            'Date needs confirmation',
            'More than one interpretation is possible. '
                'Check the original document before saving.',
            Colors.orange,
          ),

          const SizedBox(height: 12),

          if (_selectedCandidate!.alternativeDate != null)
            OutlinedButton.icon(
              onPressed: _saving || _ambiguityConfirmed
                  ? null
                  : _selectAlternativeDate,
              icon: const Icon(Icons.swap_horiz),
              label: Text(
                'Use alternative: '
                    '${DateFormat('dd MMM yyyy').format(
                  _selectedCandidate!.alternativeDate!,
                )}',
              ),
            ),

          if (_ambiguityConfirmed)
            const Text(
              'Date interpretation selected. Please verify it '
                  'against the original document.',
              style: TextStyle(
                color: Colors.green,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ],
    );
  }

  Widget _warningBox(
      IconData icon,
      String heading,
      String message,
      Color color,
      ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: color.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  heading,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: const TextStyle(height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dateText =
    DateFormat('EEE, MMM d, yyyy').format(_selectedDate);

    return Scaffold(
      backgroundColor: AppTheme.background,

      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            size: 20,
          ),
          onPressed: _saving
              ? null
              : () => Navigator.of(context).pop(),
        ),
        title: const Text('Confirm Reminder'),
      ),

      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Document image.
              Padding(
                padding: const EdgeInsets.all(20),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: Image.file(
                    File(widget.imagePath),
                    height: 190,
                    width: double.infinity,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) {
                      return Container(
                        height: 190,
                        color: Colors.black12,
                        alignment: Alignment.center,
                        child: const Text(
                          'Document preview unavailable',
                        ),
                      );
                    },
                  ),
                ),
              ),

              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Detected date',
                      style: TextStyle(
                        fontSize: 15,
                        color: Colors.black54,
                        fontWeight: FontWeight.w500,
                      ),
                    ),

                    const SizedBox(height: 8),

                    Text(
                      dateText,
                      style: const TextStyle(
                        fontSize: 29,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.8,
                        color: Colors.black87,
                      ),
                    ),

                    const SizedBox(height: 8),

                    TextButton.icon(
                      onPressed: _saving ? null : _pickDate,
                      icon: const Icon(Icons.edit_calendar),
                      label: const Text('Change date'),
                    ),

                    _buildDateWarnings(),

                    // OCR evidence.
                    if (_selectedCandidate?.snippet != null) ...[
                      const SizedBox(height: 20),

                      const Text(
                        'Text found in document',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                        ),
                      ),

                      const SizedBox(height: 8),

                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(15),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(
                            color: Colors.black12,
                          ),
                        ),
                        child: Text(
                          '"${_selectedCandidate!.snippet}"',
                          style: const TextStyle(
                            fontSize: 14,
                            height: 1.5,
                            fontStyle: FontStyle.italic,
                            color: Colors.black54,
                          ),
                        ),
                      ),
                    ],

                    _buildCandidateList(),

                    const SizedBox(height: 26),

                    // Custom title.
                    const Text(
                      'Give your reminder a title',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),

                    const SizedBox(height: 10),

                    TextField(
                      controller: _titleController,
                      enabled: !_saving,
                      textCapitalization:
                      TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText:
                        'e.g. Electricity Bill Payment',
                        prefixIcon: const Icon(
                          Icons.edit_outlined,
                        ),
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                          borderRadius:
                          BorderRadius.circular(15),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),

                    const SizedBox(height: 18),

                    const Text(
                      'Bill amount (optional)',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),

                    const SizedBox(height: 10),

                    if (widget.amountSuggestion != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.success.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppTheme.success.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Possible bill amount detected',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${widget.amountSuggestion!.label} • ${widget.amountSuggestion!.confidence >= 0.9 ? 'Strong label match' : 'Possible label match'}',
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Please compare this suggestion with the original document before saving.',
                              style: TextStyle(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ],

                    TextField(
                      controller: _amountController,
                      enabled: !_saving,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Enter amount (e.g. 1250.50)',
                        prefixIcon: const Icon(Icons.payments_outlined),
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(15),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),

                    TextField(
                      controller: _currencyController,
                      enabled: !_saving,
                      textCapitalization: TextCapitalization.characters,
                      maxLength: 12,
                      decoration: InputDecoration(
                        hintText: 'e.g. USD, EUR, GBP, PKR, €',
                        labelText: 'Currency (optional)',
                        prefixIcon: const Icon(Icons.currency_exchange),
                        counterText: '',
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(15),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),

                    const SizedBox(height: 8),

                    const Text(
                      'Both fields are optional. Enter your currency if you want it shown with the amount.',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),

                    const SizedBox(height: 24),

                    // Notification information.
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppTheme.success.withValues(
                          alpha: 0.08,
                        ),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Column(
                        crossAxisAlignment:
                        CrossAxisAlignment.start,
                        children: [
                          Text(
                            'You will be reminded:',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: 10),
                          Text('• 72 hours before'),
                          Text('• 48 hours before'),
                          Text('• 24 hours before'),
                          Text('• 12 hours before'),
                          SizedBox(height: 8),
                          Text(
                            'Only notifications whose scheduled '
                                'time has not passed will be created. '
                                'Reminders cannot be saved when the deadline '
                                'is less than 12 hours away.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 28),

                    SizedBox(
                      width: double.infinity,
                      height: 58,
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _confirm,
                        icon: _saving
                            ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2.5,
                          ),
                        )
                            : const Icon(
                          Icons.check_circle_outline,
                        ),
                        label: Text(
                          _saving
                              ? 'Saving...'
                              : 'Yes, remember this',
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppTheme.success,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
