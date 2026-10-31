import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart' show MethodChannel, rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class FastTextService {
  static const MethodChannel _channel = MethodChannel('ckp/fasttext');

  // Singleton
  FastTextService._();
  static final FastTextService instance = FastTextService._();

  Future<Directory> _appDir() async {
    return await getApplicationDocumentsDirectory();
  }

  Future<String> modelPath() async {
    final dir = await _appDir();
    return '${dir.path}/fasttext_model.bin';
  }

  // If the model isn't present in application documents dir, try copying a bundled asset
  // placed at `assets/fasttext/rules.model` or `assets/fasttext/fasttext_model.bin`.
  Future<void> _ensureModelFromAssets() async {
    final p = await modelPath();
    final f = File(p);
    if (await f.exists()) return;

    try {
      // prefer rules.model asset
      final List<String> assetCandidates = [
        'assets/fasttext/rules.model',
        'assets/fasttext/fasttext_model.bin',
      ];

      for (final asset in assetCandidates) {
        try {
          final data = await rootBundle.load(asset);
          final bytes = data.buffer.asUint8List();
          await f.writeAsBytes(bytes, flush: true);
          return;
        } catch (_) {
          // asset not found — try next
        }
      }
    } catch (_) {}
  }

  Future<bool> isModelPresent() async {
    final p = await modelPath();
    return File(p).exists();
  }

  Future<void> downloadModel(
    String url, {
    Function(int, int)? onProgress,
  }) async {
    final res = await http.Client().send(http.Request('GET', Uri.parse(url)));
    final total = res.contentLength ?? 0;
    final path = await modelPath();
    final file = File(path);
    final sink = file.openWrite();
    int received = 0;
    await for (final chunk in res.stream) {
      sink.add(chunk);
      received += chunk.length;
      if (onProgress != null) onProgress(received, total);
    }
    await sink.close();
  }

  // Ask native side to load the model and run predict
  Future<List<Map<String, dynamic>>> predict(String text, {int k = 1}) async {
    final res = await _channel.invokeMethod('predict', {'text': text, 'k': k});
    // expected res: List<Map<String, dynamic>> with keys label & score
    final List out = res as List;
    return out.map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> loadModel() async {
    await _ensureModelFromAssets();
    final path = await modelPath();
    await _channel.invokeMethod('loadModel', {'path': path});
  }
}
