import '../models/parsed_expiry.dart';

/// Extracts every recognizable date from OCR text.
///
/// Important:
/// - Past dates are deliberately retained and marked by ParsedExpiry.isPast.
/// - Dates are classified by nearby document wording.
/// - Numeric dates such as 04/05/2026 are marked ambiguous because both
///   day/month and month/day interpretations may be valid.
/// - This parser does not decide which date the user must save.
class DateParser {
  static const Map<String, int> _months = {
    'jan': 1, 'january': 1,
    'feb': 2, 'february': 2,
    'mar': 3, 'march': 3,
    'apr': 4, 'april': 4,
    'may': 5,
    'jun': 6, 'june': 6,
    'jul': 7, 'july': 7,
    'aug': 8, 'august': 8,
    'sep': 9, 'sept': 9, 'september': 9,
    'oct': 10, 'october': 10,
    'nov': 11, 'november': 11,
    'dec': 12, 'december': 12,
  };

  static const List<_DateMeaning> _meanings = [
    _DateMeaning(
      'cancellation',
      ['cancel by', 'cancel before', 'cancellation deadline',
        'last day to cancel', 'cancellation date'],
      1.00,
    ),
    _DateMeaning(
      'trial',
      ['trial ends', 'trial end', 'free trial ends', 'trial expires'],
      0.99,
    ),
    _DateMeaning(
      'expiry',
      ['expiry date', 'expiration date', 'expires on', 'expires',
        'expiry', 'expiration', 'valid until', 'valid thru',
        'valid through', 'valid till'],
      0.98,
    ),
    _DateMeaning(
      'due',
      ['amount due', 'payment due', 'due date', 'pay by',
        'pay before', 'due on', 'due'],
      0.97,
    ),
    _DateMeaning(
      'renewal',
      ['renewal date', 'renews on', 'renews', 'renew by',
        'renewal', 'next billing date', 'next payment date'],
      0.94,
    ),
    _DateMeaning(
      'issue',
      ['invoice date', 'bill date', 'statement date', 'issue date',
        'issued on', 'date of issue', 'billing date', 'created on'],
      0.55,
    ),
  ];

  static final RegExp _monthNameDate = RegExp(
    r'\b(?:(?<dayFirst>\d{1,2})(?:st|nd|rd|th)?\s*[- ]\s*'
    r'(?<monthFirst>[A-Za-z]{3,9})\.?,?\s*(?<yearFirst>\d{2,4})?'
    r'|(?<monthSecond>[A-Za-z]{3,9})\.?\s*[- ]\s*'
    r'(?<daySecond>\d{1,2})(?:st|nd|rd|th)?[,]?\s*'
    r'(?<yearSecond>\d{2,4})?)\b',
    caseSensitive: false,
  );

  static final RegExp _numericDate = RegExp(
    r'\b(\d{4})\s*[-/.]\s*(\d{1,2})\s*[-/.]\s*(\d{1,2})\b'
    r'|\b(\d{1,2})\s*[-/.]\s*(\d{1,2})\s*[-/.]\s*(\d{2,4})\b',
  );

  List<ParsedExpiry> parse(String rawText) {
    if (rawText.trim().isEmpty) return [];

    final lines = rawText
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n');

    final candidates = <ParsedExpiry>[];

    for (var lineIndex = 0; lineIndex < lines.length; lineIndex++) {
      final line = lines[lineIndex].trim();
      if (line.isEmpty) continue;

      final context = _contextFor(lines, lineIndex);
      for (final match in _monthNameDate.allMatches(line)) {
        final meaning = _findMeaning(context, line, match.start, match.end);
        final keyword = meaning?.keyword;
        final dateType = meaning?.type ?? 'unknown';
        final baseScore = meaning?.weight ?? 0.66;
        final monthText =
            match.namedGroup('monthFirst') ??
                match.namedGroup('monthSecond') ??
                '';
        final dayText =
            match.namedGroup('dayFirst') ??
                match.namedGroup('daySecond') ??
                '';
        final yearText =
            match.namedGroup('yearFirst') ??
                match.namedGroup('yearSecond');

        final month = _months[monthText.toLowerCase()];
        final day = int.tryParse(dayText);
        if (month == null || day == null) continue;

        final year = _resolveYear(yearText);
        final date = _safeDate(year, month, day);
        if (date == null) continue;

        _addCandidate(
          candidates,
          ParsedExpiry(
            date: date,
            confidence: baseScore,
            snippet: _makeSnippet(line),
            keyword: keyword,
            dateType: dateType,
          ),
        );
      }

      for (final match in _numericDate.allMatches(line)) {
        final meaning = _findMeaning(context, line, match.start, match.end);
        final keyword = meaning?.keyword;
        final dateType = meaning?.type ?? 'unknown';
        final baseScore = meaning?.weight ?? 0.66;
        final isYearFirst = match.group(1) != null;

        int year;
        int first;
        int second;

        if (isYearFirst) {
          year = int.parse(match.group(1)!);
          first = int.parse(match.group(2)!);
          second = int.parse(match.group(3)!);

          final date = _safeDate(year, first, second);
          if (date == null) continue;

          _addCandidate(
            candidates,
            ParsedExpiry(
              date: date,
              confidence: baseScore,
              snippet: _makeSnippet(line),
              keyword: keyword,
              dateType: dateType,
            ),
          );
          continue;
        }

        first = int.parse(match.group(4)!);
        second = int.parse(match.group(5)!);
        year = _resolveYear(match.group(6));

        // Pakistan-friendly default: DD/MM/YYYY.
        // If both values can be months, preserve the US interpretation too.
        final dayMonthDate = _safeDate(year, second, first);
        final monthDayDate = _safeDate(year, first, second);

        if (first <= 12 && second <= 12 &&
            first != second &&
            dayMonthDate != null &&
            monthDayDate != null) {
          _addCandidate(
            candidates,
            ParsedExpiry(
              date: dayMonthDate,
              confidence: baseScore * 0.82,
              snippet: _makeSnippet(line),
              keyword: keyword,
              isAmbiguous: true,
              alternativeDate: monthDayDate,
              dateType: dateType,
            ),
          );
        } else if (dayMonthDate != null) {
          _addCandidate(
            candidates,
            ParsedExpiry(
              date: dayMonthDate,
              confidence: baseScore,
              snippet: _makeSnippet(line),
              keyword: keyword,
              dateType: dateType,
            ),
          );
        } else if (monthDayDate != null) {
          _addCandidate(
            candidates,
            ParsedExpiry(
              date: monthDayDate,
              confidence: baseScore,
              snippet: _makeSnippet(line),
              keyword: keyword,
              dateType: dateType,
            ),
          );
        }
      }
    }

    // Rank meaningful reminder dates first, but never remove past dates.
    candidates.sort((a, b) {
      final score = b.confidence.compareTo(a.confidence);
      if (score != 0) return score;
      return a.date.compareTo(b.date);
    });

    return candidates;
  }

  String _contextFor(List<String> lines, int index) {
    final parts = <String>[];
    if (index > 0) parts.add(lines[index - 1]);
    if (index + 1 < lines.length) parts.add(lines[index + 1]);
    return parts.join(' ').toLowerCase();
  }

  _DateMeaning? _findMeaning(
      String adjacentLines,
      String currentLine,
      int matchStart,
      int matchEnd,
      ) {
    final lowerLine = currentLine.toLowerCase();
    _DateMeaning? closestMeaning;
    String? closestPhrase;
    var closestDistance = 999999;

    // Find the nearest label on this same line. This helps distinguish
    // "Invoice date: 01/11/2026 | Due date: 15/11/2026".
    for (final meaning in _meanings) {
      for (final phrase in meaning.phrases) {
        var from = 0;
        while (true) {
          final position = lowerLine.indexOf(phrase, from);
          if (position < 0) break;
          final phraseEnd = position + phrase.length;
          final distance = phraseEnd < matchStart
              ? matchStart - phraseEnd
              : position > matchEnd
              ? position - matchEnd
              : 0;
          if (distance < closestDistance) {
            closestDistance = distance;
            closestMeaning = meaning;
            closestPhrase = phrase;
          }
          from = position + phrase.length;
        }
      }
    }

    if (closestMeaning != null && closestDistance <= 55) {
      return _DateMeaning(
        closestMeaning.type,
        [closestPhrase ?? closestMeaning.phrases.first],
        closestMeaning.weight,
      );
    }

    // If OCR placed the label on the line immediately before/after the date,
    // retain the classification but lower its confidence.
    final adjacent = adjacentLines.toLowerCase();
    for (final meaning in _meanings) {
      for (final phrase in meaning.phrases) {
        if (adjacent.contains(phrase)) {
          return _DateMeaning(meaning.type, [phrase], meaning.weight * 0.88);
        }
      }
    }
    return null;
  }

  int _resolveYear(String? value) {
    if (value == null || value.isEmpty) return DateTime.now().year;
    var year = int.tryParse(value) ?? DateTime.now().year;
    if (value.length == 2) {
      year += year >= 70 ? 1900 : 2000;
    }
    return year;
  }

  DateTime? _safeDate(int year, int month, int day) {
    if (year < 1900 || year > 2200) return null;
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }
    return DateTime(date.year, date.month, date.day);
  }

  String _makeSnippet(String line) {
    final clean = line.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length <= 180 ? clean : '${clean.substring(0, 177)}...';
  }

  void _addCandidate(
      List<ParsedExpiry> candidates,
      ParsedExpiry candidate,
      ) {
    final duplicate = candidates.any((existing) =>
    existing.date == candidate.date &&
        existing.dateType == candidate.dateType &&
        existing.alternativeDate == candidate.alternativeDate);
    if (!duplicate) candidates.add(candidate);
  }
}

class _DateMeaning {
  final String type;
  final List<String> phrases;
  final double weight;

  const _DateMeaning(this.type, this.phrases, this.weight);

  String get keyword => phrases.first;
}
