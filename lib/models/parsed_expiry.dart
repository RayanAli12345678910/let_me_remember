class ParsedExpiry {
  final DateTime date;
  final double confidence;
  final String snippet;
  final String? keyword;
  final bool isAmbiguous;
  final DateTime? alternativeDate;
  final String? extractedAmount;
  final String? currencySymbol;
  final String dateType;

  const ParsedExpiry({
    required this.date,
    required this.confidence,
    required this.snippet,
    this.keyword,
    this.isAmbiguous = false,
    this.alternativeDate,
    this.extractedAmount,
    this.currencySymbol,
    this.dateType = 'unknown',
  });

  bool get isPast {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final candidateDay = DateTime(date.year, date.month, date.day);
    return candidateDay.isBefore(today);
  }
}
