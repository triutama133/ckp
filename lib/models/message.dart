import 'package:catatan_keuangan_pintar/models/transaction.dart';

/// Message model for chat-based transaction input
class Message {
  final String id;
  final String text;
  final DateTime createdAt;
  final TransactionModel? parsedTransaction;
  final bool isSystem;
  final String? groupId;
  final String? userId; // Who sent this message
  final String? senderName; // Display name of sender (for non-own messages)

  /// Card shown instead of the text, as JSON (see chat_card_codec.dart).
  final String? card;

  Message({
    required this.id,
    required this.text,
    required this.createdAt,
    this.parsedTransaction,
    this.isSystem = false,
    this.groupId,
    this.userId,
    this.senderName,
    this.card,
  });

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'text': text,
      'createdAt': createdAt.millisecondsSinceEpoch,
      'isSystem': isSystem ? 1 : 0,
      'groupId': groupId,
      'userId': userId,
      'card': card,
    };
  }

  static Message fromMap(
    Map<String, Object?> map, {
    TransactionModel? tx,
    String? senderName,
    String? card,
  }) {
    return Message(
      id: map['id'] as String,
      text: map['text'] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['createdAt'] as int),
      parsedTransaction: tx,
      isSystem: (map['isSystem'] as int?) == 1,
      groupId: map['groupId'] as String?,
      userId: map['userId'] as String?,
      senderName: senderName,
      card: map['card'] as String?,
    );
  }

  Message copyWith({
    String? id,
    String? text,
    DateTime? createdAt,
    TransactionModel? parsedTransaction,
    bool? isSystem,
    String? groupId,
    String? userId,
    String? senderName,
    String? card,
  }) {
    return Message(
      id: id ?? this.id,
      text: text ?? this.text,
      createdAt: createdAt ?? this.createdAt,
      parsedTransaction: parsedTransaction ?? this.parsedTransaction,
      isSystem: isSystem ?? this.isSystem,
      groupId: groupId ?? this.groupId,
      userId: userId ?? this.userId,
      senderName: senderName ?? this.senderName,
      card: card ?? this.card,
    );
  }
}
