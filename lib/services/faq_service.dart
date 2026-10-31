import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;

class FaqItem {
  final String id;
  final List<String> keywords;
  final String question;
  final String answer;

  FaqItem({
    required this.id,
    required this.keywords,
    required this.question,
    required this.answer,
  });

  factory FaqItem.fromMap(Map<String, dynamic> m) => FaqItem(
    id: m['id'] as String,
    keywords: (m['keywords'] as List)
        .cast<String>()
        .map((s) => s.toLowerCase())
        .toList(),
    question: m['question'] as String,
    answer: m['answer'] as String,
  );
}

class FaqService {
  FaqService._();
  static final FaqService instance = FaqService._();

  List<FaqItem> _faqs = [];
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    try {
      final raw = await rootBundle.loadString('assets/data/faq.json');
      final map = json.decode(raw) as Map<String, dynamic>;
      final list = (map['faqs'] as List).cast<Map<String, dynamic>>();
      _faqs = list.map((m) => FaqItem.fromMap(m)).toList();
    } catch (e) {
      _faqs = [];
    }
    _loaded = true;
  }

  // Simple matching: exact keyword containment or question substring
  Future<String?> answer(String q) async {
    await load();
    final lower = q.toLowerCase();
    // 1) exact question match
    for (final f in _faqs) {
      if (lower.contains(f.question.toLowerCase())) return f.answer;
    }

    // 2) keyword match
    for (final f in _faqs) {
      for (final k in f.keywords) {
        if (lower.contains(k)) return f.answer;
      }
    }

    return null;
  }
}
