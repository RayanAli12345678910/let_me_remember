
class ConfirmedReminder {
  final String imagePath;
  final DateTime expiryDate;
  final String? matchedSnippet;
  final String? keyword;
  final String? customTitle;
  final double? amount;
  final String? currency;

  const ConfirmedReminder({
    required this.imagePath,
    required this.expiryDate,
    this.matchedSnippet,
    this.keyword,
    this.customTitle,
    this.amount,
    this.currency,
  });

  String get title {
    final enteredTitle = customTitle?.trim();

    if (enteredTitle != null && enteredTitle.isNotEmpty) {
      return enteredTitle;
    }

    if (keyword == null) return 'Reminder';

    final k = keyword!.toLowerCase();

    if (k.contains('trial')) return 'Trial ends';
    if (k.contains('renew')) return 'Renewal';
    if (k.contains('cancel')) return 'Cancellation deadline';
    if (k.contains('valid')) return 'Validity ends';
    if (k.contains('due') || k.contains('pay')) return 'Payment due';
    if (k.contains('expire')) return 'Expiry';
    if (k.contains('statement')) return 'Statement date';

    return 'Reminder';
  }
}
