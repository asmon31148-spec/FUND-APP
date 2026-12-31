/// Formats whole paise as Indian Rupee strings (e.g. 10000000 -> ₹1,00,000).
String formatRupeesFromPaise(int paise) {
  final isNegative = paise < 0;
  final rupees = (paise.abs() / 100).round();
  final digits = rupees.toString();

  if (digits.length <= 3) {
    return '${isNegative ? '-' : ''}₹$digits';
  }

  final lastThree = digits.substring(digits.length - 3);
  var remaining = digits.substring(0, digits.length - 3);
  final parts = <String>[];

  while (remaining.length > 2) {
    parts.insert(0, remaining.substring(remaining.length - 2));
    remaining = remaining.substring(0, remaining.length - 2);
  }
  if (remaining.isNotEmpty) {
    parts.insert(0, remaining);
  }

  final formatted = '${parts.join(',')},$lastThree';
  return '${isNegative ? '-' : ''}₹$formatted';
}
