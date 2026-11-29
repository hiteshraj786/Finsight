class PaymentNotificationEvent {
  static const int _maxTitleLength = 512;
  static const int _maxTextLength = 2048;

  final String packageName;
  final String appName;
  final String title;
  final String text;
  final DateTime timestamp;

  const PaymentNotificationEvent({
    required this.packageName,
    required this.appName,
    required this.title,
    required this.text,
    required this.timestamp,
  });

  factory PaymentNotificationEvent.fromMap(Map<dynamic, dynamic> map) {
    final pkg = (map['package']?.toString() ?? '').trim();
    final app = (map['appName']?.toString() ?? '').trim();
    var rawTitle = (map['title']?.toString() ?? '').trim();
    var rawText = (map['text']?.toString() ?? '').trim();
    if (rawTitle.length > _maxTitleLength) {
      rawTitle = rawTitle.substring(0, _maxTitleLength);
    }
    if (rawText.length > _maxTextLength) {
      rawText = rawText.substring(0, _maxTextLength);
    }

    final rawTs = map['timestamp'];
    final ms = rawTs is int
        ? rawTs
        : (rawTs is num ? rawTs.toInt() : int.tryParse('$rawTs') ?? 0);
    final time = ms > 0
        ? DateTime.fromMillisecondsSinceEpoch(ms)
        : DateTime.now();

    return PaymentNotificationEvent(
      packageName: pkg,
      appName: app.isEmpty ? 'UPI' : app,
      title: rawTitle,
      text: rawText,
      timestamp: time,
    );
  }

  String get combinedBody {
    if (title.isEmpty) return text;
    if (text.isEmpty) return title;
    if (text.toLowerCase().startsWith(title.toLowerCase())) {
      return text;
    }
    return '$title. $text';
  }
}
