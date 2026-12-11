import 'dart:convert';
import 'dart:typed_data';

import 'package:catatan_keuangan_pintar/services/e2ee/group_cipher.dart';

/// Turns a cloud row (snake_case column map, as sent to Supabase) into an
/// encrypted one and back.
///
/// Sensitive columns are moved into one sealed blob in `enc`; the readable
/// column is replaced by a neutral placeholder (or null) so database
/// constraints still hold. Structure that the server needs (ids, group, owner,
/// timestamps, links between rows) stays readable.
class RowSealer {
  RowSealer._();

  static const _epoch = '1970-01-01T00:00:00.000Z';

  /// Column → what the server sees instead. `null` means "leave empty".
  static const Map<String, Map<String, Object?>> sensitive = {
    'transactions': {
      'amount': 0,
      'currency': null,
      'category': null,
      'description': null,
      'date': _epoch,
      'is_income': null,
      'type': null,
      'image_url': null,
      'voice_url': null,
    },
    'accounts': {
      'name': '🔒',
      'type': null,
      'icon': null,
      'balance': null,
      'opening_balance': null,
      'color': null,
    },
    'categories': {'name': '🔒', 'type': 'expense', 'keywords': null},
    'goals': {
      'name': '🔒',
      'description': null,
      'target_amount': null,
      'current_amount': null,
      'target_date': null,
      'icon': null,
      'color': null,
      'completed_at': null,
    },
    'budgets': {
      'category': '🔒',
      'limit_amount': 0,
      'period': null,
      'alert_threshold': null,
    },
    'recurring_rules': {
      'title': '🔒',
      'amount': 0,
      'type': null,
      'category': null,
      'frequency': null,
      'next_due_date': _epoch,
    },
    'messages': {'text': '🔒', 'card': null},
    'gold_types': {'name': '🔒', 'price_per_gram': null, 'currency': null},
    'gold_holdings': {'grams': null, 'purchase_price': null},
    'gold_transactions': {
      'tx_type': null,
      'mode': null,
      'grams': null,
      'price_per_gram': null,
      'total_value': null,
      'date': null,
      'note': null,
    },
  };

  /// Tables that carry Group content and can be encrypted.
  static bool handles(String table) => sensitive.containsKey(table);

  /// True when [row] holds an encrypted blob.
  static bool isSealed(Map<String, dynamic> row) =>
      GroupCipher.looksSealed(row['enc']);

  static String _aad(String table, Map<String, dynamic> row, int version) =>
      '$table|${row['id']}|${row['group_id']}|$version';

  /// Returns a copy of [row] that is safe to upload for an encrypted Group.
  static Future<Map<String, dynamic>> seal({
    required String table,
    required Map<String, dynamic> row,
    required Uint8List groupKey,
    required int keyVersion,
  }) async {
    final columns = sensitive[table];
    if (columns == null) return row;
    final secret = <String, dynamic>{};
    final out = Map<String, dynamic>.from(row);
    columns.forEach((col, placeholder) {
      if (row.containsKey(col)) {
        secret[col] = row[col];
        out[col] = placeholder;
      }
    });
    out['enc'] = await GroupCipher.seal(
      groupKey: groupKey,
      plain: utf8.encode(jsonEncode(secret)),
      aad: _aad(table, row, keyVersion),
    );
    out['key_version'] = keyVersion;
    return out;
  }

  /// Returns [row] with the sealed columns restored and the encryption fields
  /// removed. Rows that are not sealed come back unchanged (older, readable
  /// rows from before the Group was encrypted).
  static Future<Map<String, dynamic>> open({
    required String table,
    required Map<String, dynamic> row,
    required Uint8List groupKey,
  }) async {
    if (!isSealed(row)) return row;
    final version = (row['key_version'] as num?)?.toInt() ?? 1;
    final plain = await GroupCipher.open(
      groupKey: groupKey,
      sealed: row['enc'] as String,
      aad: _aad(table, row, version),
    );
    final secret = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
    final out = Map<String, dynamic>.from(row)
      ..remove('enc')
      ..remove('key_version');
    out.addAll(secret);
    return out;
  }
}
