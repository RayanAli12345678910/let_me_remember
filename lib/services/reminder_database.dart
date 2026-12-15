
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../models/confirmed_reminder.dart';

class ReminderDatabase {
  static final ReminderDatabase instance = ReminderDatabase._init();

  static Database? _database;

  ReminderDatabase._init();

  Future<Database> get database async {
    if (_database != null) return _database!;

    _database = await _initDB('reminders.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return openDatabase(
      path,
      version: 4,
      onCreate: _createDB,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE reminders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        imagePath TEXT NOT NULL,
        expiryDate INTEGER NOT NULL,
        title TEXT NOT NULL,
        snippet TEXT,
        createdAt INTEGER NOT NULL,
        amount REAL,
        currency TEXT,
        status TEXT NOT NULL DEFAULT 'pending',
        paidAt INTEGER,
        paymentTiming TEXT
      )
    ''');
  }

  // Converts a calendar date into a timezone-independent UTC date key.
  // Only the year, month and day are stored.
  static int expiryDateToStorage(DateTime date) {
    return DateTime.utc(
      date.year,
      date.month,
      date.day,
    ).millisecondsSinceEpoch;
  }

  // Reads a stored expiry date as a UTC calendar date.
  // Do not convert this value to local time.
  static DateTime expiryDateFromStorage(int milliseconds) {
    return DateTime.fromMillisecondsSinceEpoch(
      milliseconds,
      isUtc: true,
    );
  }

  // Converts an old local timestamp into its original Pakistan
  // calendar date, then stores that date as UTC midnight.
  //
  // Existing reminders were created in Asia/Karachi (UTC+5).
  static int _convertLegacyExpiryTimestamp(int milliseconds) {
    final originalPakistanDate =
    DateTime.fromMillisecondsSinceEpoch(
      milliseconds,
      isUtc: true,
    ).add(const Duration(hours: 5));

    return expiryDateToStorage(originalPakistanDate);
  }

  Future<void> _onUpgrade(
      Database db,
      int oldVersion,
      int newVersion,
      ) async {
    if (oldVersion < 2) {
      await db.execute(
        'ALTER TABLE reminders ADD COLUMN amount REAL',
      );
      await db.execute(
        'ALTER TABLE reminders ADD COLUMN currency TEXT',
      );
    }

    if (oldVersion < 3) {
      await db.execute(
        "ALTER TABLE reminders ADD COLUMN status TEXT NOT NULL DEFAULT 'pending'",
      );
      await db.execute(
        'ALTER TABLE reminders ADD COLUMN paidAt INTEGER',
      );
      await db.execute(
        'ALTER TABLE reminders ADD COLUMN paymentTiming TEXT',
      );
    }

    if (oldVersion < 4) {
      // Migrate existing expiry timestamps without changing
      // reminder IDs, images, payment data or other fields.
      final existingRecords = await db.query(
        'reminders',
        columns: ['id', 'expiryDate'],
      );

      for (final record in existingRecords) {
        final id = record['id'] as int;
        final oldExpiryDate = record['expiryDate'] as int;

        final newExpiryDate =
        _convertLegacyExpiryTimestamp(oldExpiryDate);

        await db.update(
          'reminders',
          {'expiryDate': newExpiryDate},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
    }
  }

  // Save a newly confirmed reminder.
  Future<int> insertReminder(ConfirmedReminder reminder) async {
    final db = await database;

    return db.insert('reminders', {
      'imagePath': reminder.imagePath,
      'expiryDate': expiryDateToStorage(reminder.expiryDate),
      'title': reminder.title,
      'snippet': reminder.matchedSnippet,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
      'amount': reminder.amount,
      'currency': reminder.currency,
      'status': 'pending',
      'paidAt': null,
      'paymentTiming': null,
    });
  }

  // Active reminders only.
  Future<List<Map<String, dynamic>>> getAllReminders() async {
    final db = await database;

    return db.query(
      'reminders',
      where: 'status = ?',
      whereArgs: ['pending'],
      orderBy: 'expiryDate ASC',
    );
  }

  // Paid reminders only.
  Future<List<Map<String, dynamic>>> getPaidReminders() async {
    final db = await database;

    return db.query(
      'reminders',
      where: 'status = ?',
      whereArgs: ['paid'],
      orderBy: 'paidAt DESC',
    );
  }

  // All reminders, including pending and paid.
  // Used by the backup service.
  Future<List<Map<String, dynamic>>> getAllRecordsForBackup() async {
    final db = await database;

    return db.query(
      'reminders',
      orderBy: 'id ASC',
    );
  }

  // Restore a complete backup.
  //
  // Legacy version 1 backups contain old Asia/Karachi timestamps.
  // Newer backups contain timezone-independent date keys.
  Future<void> replaceAllRecordsFromBackup(
      List<Map<String, dynamic>> records, {
        bool legacyExpiryDatesAreKarachiLocal = false,
      }) async {
    final db = await database;

    // Validate every record before changing the database.
    for (final record in records) {
      final id = record['id'];
      final imagePath = record['imagePath'];
      final expiryDate = record['expiryDate'];
      final title = record['title'];
      final createdAt = record['createdAt'];
      final status = record['status'];

      if (id is! int || id <= 0) {
        throw FormatException('Invalid reminder ID in backup.');
      }

      if (imagePath is! String || imagePath.trim().isEmpty) {
        throw FormatException('Invalid reminder image path in backup.');
      }

      if (expiryDate is! int ||
          title is! String ||
          createdAt is! int) {
        throw FormatException('Invalid reminder data in backup.');
      }

      if (status != 'pending' && status != 'paid') {
        throw FormatException('Invalid reminder status in backup.');
      }

      final paidAt = record['paidAt'];
      if (paidAt != null && paidAt is! int) {
        throw FormatException('Invalid payment date in backup.');
      }

      final amount = record['amount'];
      if (amount != null && amount is! num) {
        throw FormatException('Invalid reminder amount in backup.');
      }

      final currency = record['currency'];
      if (currency != null && currency is! String) {
        throw FormatException('Invalid reminder currency in backup.');
      }

      final snippet = record['snippet'];
      if (snippet != null && snippet is! String) {
        throw FormatException('Invalid reminder snippet in backup.');
      }

      final paymentTiming = record['paymentTiming'];
      if (paymentTiming != null &&
          paymentTiming != 'on_time' &&
          paymentTiming != 'late') {
        throw FormatException('Invalid payment timing in backup.');
      }

      if (status == 'paid' && paidAt == null) {
        throw FormatException(
          'Paid reminder is missing its payment date.',
        );
      }
    }

    await db.transaction((txn) async {
      await txn.delete('reminders');

      final batch = txn.batch();

      for (final record in records) {
        final originalExpiryDate = record['expiryDate'] as int;

        final expiryDate = legacyExpiryDatesAreKarachiLocal
            ? _convertLegacyExpiryTimestamp(originalExpiryDate)
            : originalExpiryDate;

        batch.insert(
          'reminders',
          {
            'id': record['id'],
            'imagePath': record['imagePath'],
            'expiryDate': expiryDate,
            'title': record['title'],
            'snippet': record['snippet'],
            'createdAt': record['createdAt'],
            'amount': record['amount'] == null
                ? null
                : (record['amount'] as num).toDouble(),
            'currency': record['currency'],
            'status': record['status'],
            'paidAt': record['paidAt'],
            'paymentTiming': record['paymentTiming'],
          },
          conflictAlgorithm: ConflictAlgorithm.abort,
        );
      }

      await batch.commit(noResult: true);
    });
  }

  // Mark a bill as paid and retain it in the database.
  Future<int> markReminderPaid(int id) async {
    final db = await database;
    final paidAt = DateTime.now();

    // The current local calendar date determines when payment occurred.
    final paidDateKey = expiryDateToStorage(paidAt);

    return db.transaction((txn) async {
      final results = await txn.query(
        'reminders',
        columns: ['expiryDate', 'status'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );

      if (results.isEmpty || results.first['status'] == 'paid') {
        return 0;
      }

      final expiryDateKey = results.first['expiryDate'] as int;

      // Payment on the expiry calendar date is on time,
      // regardless of the hour at which payment is made.
      final paymentTiming =
      paidDateKey <= expiryDateKey ? 'on_time' : 'late';

      return txn.update(
        'reminders',
        {
          'status': 'paid',
          'paidAt': paidAt.millisecondsSinceEpoch,
          'paymentTiming': paymentTiming,
        },
        where: 'id = ? AND status = ?',
        whereArgs: [id, 'pending'],
      );
    });
  }

  // Statistics: counts only. No amount totals.
  Future<Map<String, int>> getPaymentStatistics() async {
    final db = await database;

    final total = Sqflite.firstIntValue(
      await db.rawQuery(
        "SELECT COUNT(*) FROM reminders WHERE status = 'paid'",
      ),
    ) ?? 0;

    final onTime = Sqflite.firstIntValue(
      await db.rawQuery(
        "SELECT COUNT(*) FROM reminders WHERE status = 'paid' AND paymentTiming = 'on_time'",
      ),
    ) ?? 0;

    final late = Sqflite.firstIntValue(
      await db.rawQuery(
        "SELECT COUNT(*) FROM reminders WHERE status = 'paid' AND paymentTiming = 'late'",
      ),
    ) ?? 0;

    return {
      'totalPaid': total,
      'paidOnTime': onTime,
      'paidLate': late,
    };
  }

  // Permanently delete only when the user chooses Delete.
  Future<int> deleteReminder(int id) async {
    final db = await database;

    return db.delete(
      'reminders',
      where: 'id = ?',
      whereArgs: [id],
    );
  }
}
