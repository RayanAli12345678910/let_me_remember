
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reminder_database.dart';

class GoogleDriveBackupService {
  GoogleDriveBackupService._();

  static final GoogleDriveBackupService instance =
  GoogleDriveBackupService._();

  static const String _webClientId =
      '908910741891-5p9jakr530a832seh305ep6penvkk4tf.apps.googleusercontent.com';

  static const List<String> _scopes = [
    'https://www.googleapis.com/auth/drive.file',
  ];

  static const String _folderName = 'Let Me Remember Backups';
  static const String _backupFileName = 'remember_backup.zip';

  static const String _backupVersion = '2';
  static const String _expiryDateFormat = 'utc_calendar_date_v1';

  static const String _savedEmailKey = 'google_drive_backup_email';

  final GoogleSignIn _googleSignIn = GoogleSignIn.instance;

  GoogleSignInAccount? _account;
  Future<void>? _initialization;

  String? get connectedEmail => _account?.email;

  bool get isConnected => _account != null;

  Future<String?> get savedEmail async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_savedEmailKey);
  }

  Future<void> _initialize() {
    return _initialization ??= _initializeGoogleSignIn();
  }

  Future<void> _initializeGoogleSignIn() async {
    await _googleSignIn.initialize(
      serverClientId: _webClientId,
    );

    try {
      final account =
      await _googleSignIn.attemptLightweightAuthentication();

      if (account != null) {
        _account = account;

        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_savedEmailKey, account.email);
      }
    } catch (e) {
      debugPrint('Google account recovery failed: $e');
    }
  }

  Future<String> connect() async {
    await _initialize();

    final account = await _googleSignIn.authenticate();

    await account.authorizationClient.authorizeScopes(_scopes);

    _account = account;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_savedEmailKey, account.email);

    return account.email;
  }

  Future<void> restorePreviousAccount() async {
    await _initialize();
  }

  Future<void> disconnect() async {
    await _initialize();

    await _googleSignIn.signOut();

    _account = null;

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_savedEmailKey);
  }

  Future<dynamic> _authorizedClient() async {
    await _initialize();

    if (_account == null) {
      throw StateError(
        'Connect your Google account before using Drive backup.',
      );
    }

    final authorization = await _account!.authorizationClient
        .authorizationForScopes(_scopes);

    final currentAuthorization = authorization ??
        await _account!.authorizationClient.authorizeScopes(_scopes);

    return currentAuthorization.authClient(scopes: _scopes);
  }

  Future<drive.DriveApi> _driveApi(dynamic client) async {
    return drive.DriveApi(client);
  }

  Future<String> _getOrCreateBackupFolder(
      drive.DriveApi api,
      ) async {
    final escapedName = _folderName.replaceAll("'", "\\'");

    final result = await api.files.list(
      q: "name = '$escapedName' "
          "and mimeType = 'application/vnd.google-apps.folder' "
          "and trashed = false",
      spaces: 'drive',
      pageSize: 10,
      $fields: 'files(id,name)',
    );

    final folders = result.files ?? [];

    if (folders.isNotEmpty && folders.first.id != null) {
      return folders.first.id!;
    }

    final folder = await api.files.create(
      drive.File()
        ..name = _folderName
        ..mimeType = 'application/vnd.google-apps.folder',
      $fields: 'id',
    );

    final folderId = folder.id;

    if (folderId == null) {
      throw Exception(
        'Google Drive could not create the backup folder.',
      );
    }

    return folderId;
  }

  Future<String?> _findBackupFile(
      drive.DriveApi api,
      String folderId,
      ) async {
    final result = await api.files.list(
      q: "'$folderId' in parents "
          "and name = '$_backupFileName' "
          "and trashed = false",
      spaces: 'drive',
      pageSize: 10,
      $fields: 'files(id,name,modifiedTime)',
      orderBy: 'modifiedTime desc',
    );

    final files = result.files ?? [];

    if (files.isEmpty) return null;

    return files.first.id;
  }

  Future<List<int>> _createBackupArchive() async {
    final records =
    await ReminderDatabase.instance.getAllRecordsForBackup();

    final archive = Archive();
    final backupRecords = <Map<String, dynamic>>[];

    for (final originalRecord in records) {
      final record = Map<String, dynamic>.from(originalRecord);

      final id = record['id'] as int;
      final originalPath = record['imagePath'] as String;
      final imageFile = File(originalPath);

      if (!await imageFile.exists()) {
        throw Exception(
          'The scanned image for reminder $id could not be found. '
              'Backup was cancelled to avoid losing reminder data.',
        );
      }

      final extension = p.extension(originalPath).toLowerCase();

      final safeExtension =
      RegExp(r'^\.[a-z0-9]{1,10}$').hasMatch(extension)
          ? extension
          : '.jpg';

      final archiveImagePath = 'images/$id$safeExtension';

      final imageBytes = await imageFile.readAsBytes();

      archive.addFile(
        ArchiveFile(
          archiveImagePath,
          imageBytes.length,
          imageBytes,
        ),
      );

      record['imagePath'] = archiveImagePath;
      backupRecords.add(record);
    }

    final manifest = {
      'backupVersion': _backupVersion,
      'expiryDateFormat': _expiryDateFormat,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'records': backupRecords,
    };

    final manifestBytes = utf8.encode(jsonEncode(manifest));

    archive.addFile(
      ArchiveFile(
        'backup.json',
        manifestBytes.length,
        manifestBytes,
      ),
    );

    return ZipEncoder().encode(archive);
  }

  Future<void> backupNow() async {
    final client = await _authorizedClient();

    try {
      final api = await _driveApi(client);
      final folderId = await _getOrCreateBackupFolder(api);

      final archiveBytes = await _createBackupArchive();

      final media = drive.Media(
        Stream<List<int>>.value(archiveBytes),
        archiveBytes.length,
        contentType: 'application/zip',
      );

      final existingFileId = await _findBackupFile(api, folderId);

      if (existingFileId != null) {
        await api.files.update(
          drive.File()
            ..name = _backupFileName
            ..mimeType = 'application/zip',
          existingFileId,
          uploadMedia: media,
        );
      } else {
        await api.files.create(
          drive.File()
            ..name = _backupFileName
            ..mimeType = 'application/zip'
            ..parents = [folderId],
          uploadMedia: media,
        );
      }
    } finally {
      client.close();
    }
  }

  Future<int> restoreLatestBackup() async {
    final client = await _authorizedClient();

    try {
      final api = await _driveApi(client);
      final folderId = await _getOrCreateBackupFolder(api);

      final backupFileId = await _findBackupFile(api, folderId);

      if (backupFileId == null) {
        throw Exception(
          'No backup was found in your Google Drive folder.',
        );
      }

      final response = await client.get(
        Uri.https(
          'www.googleapis.com',
          '/drive/v3/files/$backupFileId',
          {'alt': 'media'},
        ),
      );

      if (response.statusCode != 200) {
        throw Exception(
          'Could not download your backup. '
              'Google Drive returned ${response.statusCode}.',
        );
      }

      final archive = ZipDecoder().decodeBytes(
        response.bodyBytes,
        verify: true,
      );

      final files = <String, ArchiveFile>{};

      for (final file in archive) {
        if (file.isFile) {
          files[file.name] = file;
        }
      }

      final manifestFile = files['backup.json'];

      if (manifestFile == null) {
        throw const FormatException(
          'This backup does not contain reminder information.',
        );
      }

      final manifestBytes = manifestFile.readBytes();

      if (manifestBytes == null) {
        throw const FormatException(
          'The backup information is unreadable.',
        );
      }

      final decodedManifest =
      jsonDecode(utf8.decode(manifestBytes));

      if (decodedManifest is! Map<String, dynamic> ||
          decodedManifest['records'] is! List) {
        throw const FormatException(
          'This backup version is not supported.',
        );
      }

      final backupVersion = decodedManifest['backupVersion'];

      final bool legacyExpiryDatesAreKarachiLocal;

      if (backupVersion == '1') {
        // Old backups stored expiry dates as Pakistan-local timestamps.
        legacyExpiryDatesAreKarachiLocal = true;
      } else if (backupVersion == _backupVersion &&
          decodedManifest['expiryDateFormat'] == _expiryDateFormat) {
        // New backups store expiry dates as UTC calendar-date keys.
        legacyExpiryDatesAreKarachiLocal = false;
      } else {
        throw const FormatException(
          'This backup version or expiry date format is not supported.',
        );
      }

      final records = <Map<String, dynamic>>[];

      final documentsDirectory =
      await getApplicationDocumentsDirectory();

      final imageDirectory = Directory(
        p.join(documentsDirectory.path, 'reminder_images'),
      );

      await imageDirectory.create(recursive: true);

      final restoredImagePaths = <String>[];

      try {
        for (final item in decodedManifest['records'] as List) {
          if (item is! Map<String, dynamic>) {
            throw const FormatException(
              'Invalid reminder in backup.',
            );
          }

          final record = Map<String, dynamic>.from(item);
          final id = record['id'];

          if (id is! int || id <= 0) {
            throw const FormatException(
              'Invalid reminder ID in backup.',
            );
          }

          final imageKey = record['imagePath'];

          if (imageKey is! String ||
              !RegExp(r'^images/[0-9]+\.[a-zA-Z0-9]{1,10}$')
                  .hasMatch(imageKey)) {
            throw const FormatException(
              'Invalid image reference in backup.',
            );
          }

          final imageEntry = files[imageKey];

          if (imageEntry == null) {
            throw FormatException(
              'The scanned image for reminder $id is missing '
                  'from the backup.',
            );
          }

          final imageBytes = imageEntry.readBytes();

          if (imageBytes == null || imageBytes.isEmpty) {
            throw FormatException(
              'The scanned image for reminder $id is empty.',
            );
          }

          final extension = p.extension(imageKey);

          final restoredPath = p.join(
            imageDirectory.path,
            'restored_${id}_${DateTime.now().microsecondsSinceEpoch}'
                '$extension',
          );

          final restoredFile = File(restoredPath);

          await restoredFile.writeAsBytes(
            imageBytes,
            flush: true,
          );

          restoredImagePaths.add(restoredPath);
          record['imagePath'] = restoredPath;
          records.add(record);
        }

        await ReminderDatabase.instance.replaceAllRecordsFromBackup(
          records,
          legacyExpiryDatesAreKarachiLocal:
          legacyExpiryDatesAreKarachiLocal,
        );

        return records.length;
      } catch (_) {
        for (final imagePath in restoredImagePaths) {
          try {
            final file = File(imagePath);

            if (await file.exists()) {
              await file.delete();
            }
          } catch (cleanupError) {
            debugPrint(
              'Could not clean up restored image: $cleanupError',
            );
          }
        }

        rethrow;
      }
    } finally {
      client.close();
    }
  }
}
