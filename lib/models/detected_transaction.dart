/// A candidate financial transaction parsed on-device from an incoming
/// bank or e-wallet notification, awaiting explicit user confirmation.
class DetectedTransaction {
  final String id;
  final String sourcePackage;
  final String sourceApp;
  final String? rawTitle;
  final String? rawBody;
  final double amount;
  final String currency;
  final bool isIncome;
  final String type; // 'expense' | 'income' | 'transfer'
  final String? suggestedCategory;
  final String? suggestedAccountId;
  final String? pairAccountId;
  final String? pairSourceApp;
  final String? merchant;
  final String status; // 'pending' | 'saved' | 'dismissed'
  final DateTime detectedAt;
  final DateTime? resolvedAt;
  final String? savedTxId;

  const DetectedTransaction({
    required this.id,
    required this.sourcePackage,
    required this.sourceApp,
    this.rawTitle,
    this.rawBody,
    required this.amount,
    this.currency = 'IDR',
    this.isIncome = false,
    this.type = 'expense',
    this.suggestedCategory,
    this.suggestedAccountId,
    this.pairAccountId,
    this.pairSourceApp,
    this.merchant,
    this.status = 'pending',
    required this.detectedAt,
    this.resolvedAt,
    this.savedTxId,
  });

  Map<String, Object?> toMap() => {
    'id': id,
    'sourcePackage': sourcePackage,
    'sourceApp': sourceApp,
    'rawTitle': rawTitle,
    'rawBody': rawBody,
    'amount': amount,
    'currency': currency,
    'isIncome': isIncome ? 1 : 0,
    'type': type,
    'suggestedCategory': suggestedCategory,
    'suggestedAccountId': suggestedAccountId,
    'pairAccountId': pairAccountId,
    'pairSourceApp': pairSourceApp,
    'merchant': merchant,
    'status': status,
    'detectedAt': detectedAt.millisecondsSinceEpoch,
    'resolvedAt': resolvedAt?.millisecondsSinceEpoch,
    'savedTxId': savedTxId,
  };

  static DetectedTransaction fromMap(Map<String, Object?> m) {
    return DetectedTransaction(
      id: m['id'] as String,
      sourcePackage: (m['sourcePackage'] as String?) ?? '',
      sourceApp: (m['sourceApp'] as String?) ?? '',
      rawTitle: m['rawTitle'] as String?,
      rawBody: m['rawBody'] as String?,
      amount: (m['amount'] as num).toDouble(),
      currency: (m['currency'] as String?) ?? 'IDR',
      isIncome: (m['isIncome'] as int?) == 1,
      type: (m['type'] as String?) ?? 'expense',
      suggestedCategory: m['suggestedCategory'] as String?,
      suggestedAccountId: m['suggestedAccountId'] as String?,
      pairAccountId: m['pairAccountId'] as String?,
      pairSourceApp: m['pairSourceApp'] as String?,
      merchant: m['merchant'] as String?,
      status: (m['status'] as String?) ?? 'pending',
      detectedAt: DateTime.fromMillisecondsSinceEpoch(m['detectedAt'] as int),
      resolvedAt: m['resolvedAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(m['resolvedAt'] as int)
          : null,
      savedTxId: m['savedTxId'] as String?,
    );
  }

  DetectedTransaction copyWith({
    String? sourceApp,
    double? amount,
    bool? isIncome,
    String? type,
    String? suggestedCategory,
    String? suggestedAccountId,
    String? pairAccountId,
    String? pairSourceApp,
    String? merchant,
    String? status,
    DateTime? resolvedAt,
    String? savedTxId,
  }) {
    return DetectedTransaction(
      id: id,
      sourcePackage: sourcePackage,
      sourceApp: sourceApp ?? this.sourceApp,
      rawTitle: rawTitle,
      rawBody: rawBody,
      amount: amount ?? this.amount,
      currency: currency,
      isIncome: isIncome ?? this.isIncome,
      type: type ?? this.type,
      suggestedCategory: suggestedCategory ?? this.suggestedCategory,
      suggestedAccountId: suggestedAccountId ?? this.suggestedAccountId,
      pairAccountId: pairAccountId ?? this.pairAccountId,
      pairSourceApp: pairSourceApp ?? this.pairSourceApp,
      merchant: merchant ?? this.merchant,
      status: status ?? this.status,
      detectedAt: detectedAt,
      resolvedAt: resolvedAt ?? this.resolvedAt,
      savedTxId: savedTxId ?? this.savedTxId,
    );
  }
}
