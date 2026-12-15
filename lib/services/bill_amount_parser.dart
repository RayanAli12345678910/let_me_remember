import 'dart:math' as math;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// A suggested amount found in an invoice or bill.
/// The user must verify it before it is saved.
class BillAmountSuggestion {
  final double amount;
  final String? currency;
  final String rawAmount;
  final String label;
  final String amountType;
  final double confidence;

  const BillAmountSuggestion({
    required this.amount,
    required this.rawAmount,
    required this.label,
    required this.amountType,
    required this.confidence,
    this.currency,
  });
}

class BillAmountParser {
  static final RegExp _moneyToken = RegExp(
    r'''(?<![A-Za-z0-9])(?:[A-Z]{3}\s*)?(?:Rs\.?\s*)?(?:[$€£¥₹₩₽₺₦₱₫]\s*)?\d(?:[\d\s,.'’]*\d)?(?:\s*[A-Z]{3})?(?![A-Za-z0-9])''',
    caseSensitive: false,
  );

  static final List<_LabelRule> _labelRules = [
    _LabelRule('current amount due', 'payable', 1.00),
    _LabelRule('total amount due', 'payable', 1.00),
    _LabelRule('amount due', 'payable', 1.00),
    _LabelRule('balance due', 'payable', 1.00),
    _LabelRule('total due', 'payable', 0.99),
    _LabelRule('outstanding balance', 'payable', 0.99),
    _LabelRule('amount payable', 'payable', 0.99),
    _LabelRule('total payable', 'payable', 0.99),
    _LabelRule('total to pay', 'payable', 0.98),
    _LabelRule('amount to pay', 'payable', 0.98),
    _LabelRule('pay this amount', 'payable', 0.97),
    _LabelRule('balance outstanding', 'payable', 0.97),
    _LabelRule('amount outstanding', 'payable', 0.98),
    _LabelRule('net payable', 'payable', 0.97),
    _LabelRule('payment required', 'payable', 0.96),
    _LabelRule('due now', 'payable', 0.96),
    _LabelRule('minimum payment due', 'minimum_payable', 0.90),
    _LabelRule('minimum amount due', 'minimum_payable', 0.90),
    _LabelRule('minimum due', 'minimum_payable', 0.89),
    _LabelRule('payment due', 'payable', 0.98),
    _LabelRule('statement balance', 'payable', 0.86),
    _LabelRule('new balance', 'payable', 0.86),
    _LabelRule('current balance', 'payable', 0.84),
    _LabelRule('grand total', 'total', 0.94),
    _LabelRule('invoice total', 'total', 0.93),
    _LabelRule('net amount', 'total', 0.88),
    // Exclusion labels must be checked before the generic word "total".
    _LabelRule('amount paid', 'paid', 0.96),
    _LabelRule('total paid', 'paid', 0.94),
    _LabelRule('paid', 'paid', 0.78),
    _LabelRule('subtotal', 'subtotal', 0.95),
    _LabelRule('sub total', 'subtotal', 0.94),
    _LabelRule('sales tax', 'tax', 0.93),
    _LabelRule('vat', 'tax', 0.90),
    _LabelRule('gst', 'tax', 0.90),
    _LabelRule('tax', 'tax', 0.82),
    _LabelRule('previous balance', 'previous_balance', 0.93),
    _LabelRule('opening balance', 'previous_balance', 0.90),
    _LabelRule('balance brought forward', 'previous_balance', 0.90),
    _LabelRule('credit', 'credit', 0.72),
    _LabelRule('total', 'total', 0.82),
  ];

  /// Reads individual OCR lines and uses their text and positions to associate
  /// money values with nearby financial labels.
  BillAmountSuggestion? parse(RecognizedText recognizedText) {
    final lines = <_OcrLine>[];
    var order = 0;

    for (final block in recognizedText.blocks) {
      for (final line in block.lines) {
        if (line.text.trim().isEmpty) continue;
        lines.add(_OcrLine(
          text: line.text.trim(),
          top: line.boundingBox.top.toDouble(),
          left: line.boundingBox.left.toDouble(),
          height: math.max(1, line.boundingBox.height).toDouble(),
          order: order++,
        ));
      }
    }

    if (lines.isEmpty) return null;

    final candidates = <_AmountCandidate>[];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final label = _findLabel(line.text);
      if (label == null) continue;

      // Prefer an amount on the same OCR line. If OCR split the label and
      // value into separate lines/blocks, use only the closest nearby line
      // that actually contains a money-like value.
      final targetLines = <_OcrLine>[];
      if (_moneyToken.hasMatch(line.text)) {
        targetLines.add(line);
      } else {
        final nearbyAmountLines = lines.where((other) {
          if (other.order == line.order || !_moneyToken.hasMatch(other.text)) {
            return false;
          }
          final distance = (other.top - line.top).abs();
          return distance <= math.max(line.height * 2.2, 34);
        }).toList()
          ..sort((a, b) {
            final vertical = (a.top - line.top).abs().compareTo(
              (b.top - line.top).abs(),
            );
            if (vertical != 0) return vertical;
            return (a.left - line.left).abs().compareTo(
              (b.left - line.left).abs(),
            );
          });
        if (nearbyAmountLines.isNotEmpty) {
          targetLines.add(nearbyAmountLines.first);
        }
      }

      for (final target in targetLines) {
        for (final match in _moneyToken.allMatches(target.text)) {
          if (_overlapsDate(match.start, match.end, target.text)) continue;
          final raw = match.group(0)?.trim() ?? '';
          final parsed = _parseMoney(raw);
          if (parsed == null) continue;

          final sameLine = target.order == line.order;
          final verticalDistance = (target.top - line.top).abs();
          final proximity = sameLine
              ? 1.0
              : (1.0 - (verticalDistance / math.max(line.height * 2.2, 34)))
              .clamp(0.0, 1.0).toDouble();

          // Ignore a label accidentally matched inside a longer word.
          final confidence = (label.score * (sameLine ? 1.0 : 0.82) +
              proximity * 0.08)
              .clamp(0.0, 1.0).toDouble();

          candidates.add(_AmountCandidate(
            amount: parsed.amount,
            currency: parsed.currency,
            raw: raw,
            label: label.label,
            type: label.type,
            confidence: confidence,
            order: line.order,
          ));
        }
      }
    }

    // Keep only values that can reasonably represent an amount to pay.
    // Subtotal, tax, amount-paid and previous-balance labels are deliberately
    // excluded instead of being used as a last-resort suggestion.
    final payableCandidates = candidates
        .where((candidate) => _typePriority(candidate.type) >= 4)
        .toList();
    if (payableCandidates.isEmpty) return null;

    // Prefer an explicitly payable/outstanding amount. A generic Total is a
    // fallback when no stronger payable label exists.
    payableCandidates.sort((a, b) {
      final priority = _typePriority(b.type).compareTo(_typePriority(a.type));
      if (priority != 0) return priority;
      final confidence = b.confidence.compareTo(a.confidence);
      if (confidence != 0) return confidence;
      return a.order.compareTo(b.order);
    });

    final best = payableCandidates.first;
    return BillAmountSuggestion(
      amount: best.amount,
      currency: best.currency,
      rawAmount: best.raw,
      label: best.label,
      amountType: best.type,
      confidence: best.confidence,
    );
  }


  bool _overlapsDate(int start, int end, String line) {
    final datePattern = RegExp(
      r'\b\d{1,4}\s*[-/.]\s*\d{1,2}\s*[-/.]\s*\d{1,4}\b',
    );
    for (final date in datePattern.allMatches(line)) {
      if (start < date.end && end > date.start) return true;
    }
    return false;
  }

  int _typePriority(String type) {
    switch (type) {
      case 'payable':
        return 6;
      case 'minimum_payable':
        return 5;
      case 'total':
        return 4;
      case 'subtotal':
        return 2;
      case 'tax':
        return 1;
      case 'paid':
      case 'previous_balance':
      case 'credit':
        return 0;
      default:
        return -1;
    }
  }

  _LabelMatch? _findLabel(String text) {
    final normalized = text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ').trim();
    for (final rule in _labelRules) {
      final expression = RegExp(
        r'(^|\b)' + RegExp.escape(rule.phrase) + r'(\b|$)',
        caseSensitive: false,
      );
      if (expression.hasMatch(normalized)) {
        return _LabelMatch(rule.phrase, rule.type, rule.score);
      }
    }
    return null;
  }

  _ParsedMoney? _parseMoney(String raw) {
    final currency = _currencyFrom(raw);
    var value = raw
        .replaceAll(RegExp(r'^[A-Z]{3}\s*', caseSensitive: false), '')
        .replaceAll(RegExp(r'^Rs\.?\s*', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*[A-Z]{3}$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[$€£¥₹₩₽₺₦₱₫\s]'), '')
        .replaceAll('’', '')
        .replaceAll("'", '');

    if (value.isEmpty || !RegExp(r'^\d[\d.,]*$').hasMatch(value)) {
      return null;
    }

    final comma = value.lastIndexOf(',');
    final dot = value.lastIndexOf('.');
    final decimalIndex = math.max(comma, dot).toInt();
    var normalized = value;

    if (comma >= 0 && dot >= 0) {
      // The last separator is decimal when followed by one or two digits.
      final decimals = value.length - decimalIndex - 1;
      if (decimals == 1 || decimals == 2) {
        final integerPart = value.substring(0, decimalIndex)
            .replaceAll(',', '').replaceAll('.', '');
        final fraction = value.substring(decimalIndex + 1);
        normalized = '$integerPart.$fraction';
      } else {
        normalized = value.replaceAll(',', '').replaceAll('.', '');
      }
    } else if (decimalIndex >= 0) {
      final decimals = value.length - decimalIndex - 1;
      if (decimals == 1 || decimals == 2) {
        final integerPart = value.substring(0, decimalIndex)
            .replaceAll(',', '').replaceAll('.', '');
        normalized = '$integerPart.${value.substring(decimalIndex + 1)}';
      } else {
        normalized = value.replaceAll(',', '').replaceAll('.', '');
      }
    }

    final amount = double.tryParse(normalized);
    if (amount == null || !amount.isFinite || amount <= 0) return null;
    return _ParsedMoney(amount, currency);
  }

  String? _currencyFrom(String raw) {
    final upper = raw.toUpperCase();
    final code = RegExp(r'\b(USD|EUR|GBP|PKR|INR|AED|SAR|CAD|AUD|NZD|JPY|CNY|CHF|SGD|MYR|BDT|LKR|ZAR|NGN|KES|QAR|KWD|BHD|OMR)\b')
        .firstMatch(upper)?.group(1);
    if (code != null) return code;
    const symbols = {
      r'$': r'$',
      '€': 'EUR',
      '£': 'GBP',
      '₹': 'INR',
      '¥': '¥',
      '₩': 'KRW',
      '₽': 'RUB',
      '₺': 'TRY',
      '₦': 'NGN',
      '₱': 'PHP',
      '₫': 'VND',
    };
    for (final entry in symbols.entries) {
      if (raw.contains(entry.key)) return entry.value;
    }
    return null;
  }
}

class _LabelRule {
  final String phrase;
  final String type;
  final double score;
  const _LabelRule(this.phrase, this.type, this.score);
}

class _LabelMatch {
  final String label;
  final String type;
  final double score;
  const _LabelMatch(this.label, this.type, this.score);
}

class _OcrLine {
  final String text;
  final double top;
  final double left;
  final double height;
  final int order;
  const _OcrLine({
    required this.text,
    required this.top,
    required this.left,
    required this.height,
    required this.order,
  });
}

class _AmountCandidate {
  final double amount;
  final String? currency;
  final String raw;
  final String label;
  final String type;
  final double confidence;
  final int order;
  const _AmountCandidate({
    required this.amount,
    required this.currency,
    required this.raw,
    required this.label,
    required this.type,
    required this.confidence,
    required this.order,
  });
}

class _ParsedMoney {
  final double amount;
  final String? currency;
  const _ParsedMoney(this.amount, this.currency);
}
