
import 'package:flutter/material.dart';

import '../models/confirmed_reminder.dart';
import '../services/google_drive_backup_service.dart';
import '../services/notification_service.dart';
import '../services/reminder_database.dart';
import '../theme.dart';

class BackupSettingsSheet extends StatefulWidget {
  const BackupSettingsSheet({super.key});

  @override
  State<BackupSettingsSheet> createState() =>
      _BackupSettingsSheetState();
}

class _BackupSettingsSheetState extends State<BackupSettingsSheet> {
  bool _working = false;
  bool _accountReady = false;
  String? _connectedEmail;

  bool get _isConnected => _accountReady;

  @override
  void initState() {
    super.initState();
    _loadSavedAccount();
  }

  Future<void> _loadSavedAccount() async {
    try {
      await GoogleDriveBackupService.instance.restorePreviousAccount();

      final savedEmail =
      await GoogleDriveBackupService.instance.savedEmail;

      if (!mounted) return;

      setState(() {
        _connectedEmail =
            GoogleDriveBackupService.instance.connectedEmail ??
                savedEmail;

        _accountReady =
            GoogleDriveBackupService.instance.isConnected;
      });
    } catch (e) {
      debugPrint('Could not recover Google account: $e');
    }
  }

  Future<void> _connectGoogleDrive() async {
    setState(() => _working = true);

    try {
      final email =
      await GoogleDriveBackupService.instance.connect();

      if (!mounted) return;

      setState(() {
        _connectedEmail = email;
        _accountReady = true;
      });

      _showMessage('Google account connected successfully.');
    } catch (e) {
      if (!mounted) return;

      _showMessage(
        'Could not connect Google account: $e',
        error: true,
      );
    } finally {
      if (mounted) {
        setState(() => _working = false);
      }
    }
  }

  Future<void> _disconnectGoogleDrive() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Disconnect Google Drive?'),
        content: const Text(
          'Your existing backups in Google Drive will not be deleted. '
              'You can reconnect this account later.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Disconnect'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _working = true);

    try {
      await GoogleDriveBackupService.instance.disconnect();

      if (!mounted) return;

      setState(() {
        _connectedEmail = null;
        _accountReady = false;
      });

      _showMessage('Google account disconnected.');
    } catch (e) {
      if (!mounted) return;

      _showMessage(
        'Could not disconnect account: $e',
        error: true,
      );
    } finally {
      if (mounted) {
        setState(() => _working = false);
      }
    }
  }

  Future<void> _backupNow() async {
    setState(() => _working = true);

    try {
      await GoogleDriveBackupService.instance.backupNow();

      if (!mounted) return;

      _showMessage(
        'Your reminders and scanned images are backed up.',
      );
    } catch (e) {
      if (!mounted) return;

      _showMessage('Backup failed: $e', error: true);
    } finally {
      if (mounted) {
        setState(() => _working = false);
      }
    }
  }

  Future<void> _restoreBackup() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore your backup?'),
        content: const Text(
          'Restoring will replace all reminder records currently '
              'saved on this device with the records in Google Drive.\n\n'
              'Your existing local reminders will be replaced. '
              'Make sure you have a recent backup before continuing.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _working = true);

    try {
      final restoredCount =
      await GoogleDriveBackupService.instance.restoreLatestBackup();

      await NotificationService.instance.cancelAll();

      final notificationPermission =
      await NotificationService.instance.requestPermissions();

      if (notificationPermission) {
        final pendingRecords =
        await ReminderDatabase.instance.getAllReminders();

        for (final record in pendingRecords) {
          try {
            final reminder = ConfirmedReminder(
              imagePath: record['imagePath'] as String,
              expiryDate: DateTime.fromMillisecondsSinceEpoch(
                record['expiryDate'] as int,
              ),
              matchedSnippet: record['snippet'] as String?,
              customTitle: record['title'] as String,
              amount: (record['amount'] as num?)?.toDouble(),
              currency: record['currency'] as String?,
            );

            await NotificationService.instance.scheduleReminder(
              reminder,
              record['id'] as int,
            );
          } catch (e) {
            debugPrint(
              'Could not schedule restored reminder '
                  '${record['id']}: $e',
            );
          }
        }
      }

      if (!mounted) return;

      _showMessage(
        '$restoredCount reminders restored successfully.'
            '${notificationPermission ? '' : ' Notifications were not scheduled because permission is unavailable.'}',
      );
    } catch (e) {
      if (!mounted) return;

      _showMessage('Restore failed: $e', error: true);
    } finally {
      if (mounted) {
        setState(() => _working = false);
      }
    }
  }

  void _showMessage(String message, {bool error = false}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor:
        error ? AppTheme.danger : AppTheme.primary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        foregroundColor: AppTheme.textPrimary,
        elevation: 0,
        title: const Text(
          'Backup & Restore',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: Stack(
          children: [
            ListView(
              padding: const EdgeInsets.all(22),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppTheme.primary,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.cloud_done_outlined,
                        color: Colors.white,
                        size: 34,
                      ),
                      SizedBox(height: 18),
                      Text(
                        'Keep your memories safe.',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Save your reminders and scanned documents '
                            'to your own Google Drive account.',
                        style: TextStyle(
                          color: Colors.white70,
                          height: 1.5,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 25),

                const Text(
                  'GOOGLE ACCOUNT',
                  style: TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),

                const SizedBox(height: 12),

                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.account_circle_outlined,
                        size: 35,
                        color: AppTheme.primary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _isConnected
                                  ? 'Connected account'
                                  : 'Not connected',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _connectedEmail ??
                                  'Connect Google Drive to get started.',
                              style: const TextStyle(
                                color: AppTheme.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_isConnected)
                        const Icon(
                          Icons.check_circle,
                          color: AppTheme.success,
                        ),
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: OutlinedButton.icon(
                    onPressed: _working
                        ? null
                        : _isConnected
                        ? _disconnectGoogleDrive
                        : _connectGoogleDrive,
                    icon: Icon(
                      _isConnected ? Icons.link_off : Icons.login,
                    ),
                    label: Text(
                      _isConnected
                          ? 'Disconnect Google Account'
                          : 'Connect Google Account',
                    ),
                  ),
                ),

                const SizedBox(height: 30),

                const Text(
                  'YOUR BACKUP',
                  style: TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),

                const SizedBox(height: 12),

                _buildActionCard(
                  icon: Icons.cloud_upload_outlined,
                  title: 'Back Up Now',
                  description:
                  'Upload all pending and paid reminders '
                      'with their original scanned images.',
                  buttonText: 'Back Up Now',
                  onPressed:
                  _isConnected && !_working ? _backupNow : null,
                ),

                const SizedBox(height: 14),

                _buildActionCard(
                  icon: Icons.cloud_download_outlined,
                  title: 'Restore Backup',
                  description:
                  'Restore your reminders and scanned images '
                      'from your Google Drive backup.',
                  buttonText: 'Restore Backup',
                  onPressed:
                  _isConnected && !_working ? _restoreBackup : null,
                ),

                const SizedBox(height: 24),

                Container(
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline,
                        color: AppTheme.accent,
                        size: 20,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Your backup uses your own Google Drive '
                              'storage. Disconnecting your account does '
                              'not delete backups already stored there.',
                          style: TextStyle(
                            color: AppTheme.textSecondary,
                            fontSize: 12,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            if (_working)
              Positioned.fill(
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: 0.12),
                  child: const Center(
                    child: CircularProgressIndicator(
                      color: AppTheme.accent,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionCard({
    required IconData icon,
    required String title,
    required String description,
    required String buttonText,
    required VoidCallback? onPressed,
  }) {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 27, color: AppTheme.primary),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            description,
            style: const TextStyle(
              fontSize: 12,
              height: 1.5,
              color: AppTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 15),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: FilledButton(
              onPressed: onPressed,
              child: Text(buttonText),
            ),
          ),
        ],
      ),
    );
  }
}
