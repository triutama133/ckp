import 'package:image_picker/image_picker.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:catatan_keuangan_pintar/core/logging/app_logger.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

class OCRService {
  OCRService._();
  static final OCRService instance = OCRService._();

  final _picker = ImagePicker();
  final _textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);

  /// Scan receipt from camera
  Future<ReceiptData?> scanFromCamera() async {
    try {
      final XFile? image = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
      );

      if (image == null) return null;

      return await _processImage(image.path);
    } catch (e) {
      AppLogger.info('Error scanning from camera: $e');
      return null;
    }
  }

  /// Scan receipt from gallery
  Future<ReceiptData?> scanFromGallery() async {
    try {
      final XFile? image = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
      );

      if (image == null) return null;

      return await _processImage(image.path);
    } catch (e) {
      AppLogger.info('Error scanning from gallery: $e');
      return null;
    }
  }

  /// Scans an already saved image file (e.g., from OS Share-Sheet).
  Future<ReceiptData> scanFilePath(String imagePath) =>
      _processImage(imagePath);

  /// Process image and extract receipt data
  Future<ReceiptData> _processImage(String imagePath) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final RecognizedText recognizedText = await _textRecognizer.processImage(
      inputImage,
    );

    // Extract text lines
    final List<String> lines = [];
    for (TextBlock block in recognizedText.blocks) {
      for (TextLine line in block.lines) {
        lines.add(line.text.trim());
      }
    }

    // Parse receipt data
    return parseReceiptLines(lines, imagePath);
  }

  /// Parses OCR text lines (supports retail receipts and QRIS / transfer screenshots).
  Future<ReceiptData> parseReceiptLines(
    List<String> lines,
    String imagePath,
  ) async {
    String? merchantName;
    String? date;
    double? totalAmount;
    final List<ReceiptItem> items = [];

    // Common patterns
    final amountPattern = RegExp(
      r'(?:Rp\.?\s*|IDR\s*)?(\d{1,3}(?:[.,]\d{3})*(?:[.,]\d{2})?)',
      caseSensitive: false,
    );
    final explicitRpPattern = RegExp(
      r'(?:Rp\.?\s*|IDR\s*)(\d{1,3}(?:[.,]\d{3})*(?:[.,]\d{2})?|\d+)',
      caseSensitive: false,
    );
    final datePattern = RegExp(r'(\d{1,2}[/-]\d{1,2}[/-]\d{2,4})');

    // Keywords for identifying total (retail + QRIS / transfer screens)
    const totalKeywords = [
      'grand total',
      'total bayar',
      'total pembayaran',
      'total transaksi',
      'sub total',
      'total',
      'nominal',
      'jumlah',
      'dibayar',
      'amount',
    ];

    const ignoreHeaderPhrases = [
      'pembayaran berhasil',
      'transaksi berhasil',
      'transfer berhasil',
      'payment successful',
      'qris',
      'detail transaksi',
      'bukti transaksi',
      'struk transaksi',
    ];

    const recipientLabelPatterns = [
      'penerima',
      'kepada',
      'merchant',
      'diterima oleh',
      'bayar ke',
      'tujuan',
    ];

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].toLowerCase().trim();
      final originalLine = lines[i].trim();
      if (originalLine.isEmpty) continue;

      // Explicit QRIS/transfer recipient label: inline ("Penerima: Kopi Kenangan") or next line
      for (final label in recipientLabelPatterns) {
        if (line.startsWith(label)) {
          final inline = originalLine
              .replaceFirst(
                RegExp('^$label[:\\s\\-]*', caseSensitive: false),
                '',
              )
              .trim();
          if (inline.length >= 2 && !_isNumericLine(inline)) {
            merchantName = inline;
            break;
          }
          if (i + 1 < lines.length) {
            final nextLine = lines[i + 1].trim();
            if (nextLine.length >= 2 &&
                !_isNumericLine(nextLine) &&
                !explicitRpPattern.hasMatch(nextLine)) {
              merchantName = nextLine;
              break;
            }
          }
        }
      }

      // Generic first non-numeric, non-status line fallback for retail receipts
      if (merchantName == null &&
          originalLine.length > 3 &&
          !_isNumericLine(originalLine) &&
          !ignoreHeaderPhrases.any((p) => line.contains(p)) &&
          !RegExp(r'^\d{1,2}[:.]\d{2}$').hasMatch(originalLine)) {
        merchantName = originalLine;
      }

      // Extract date
      if (date == null) {
        final dateMatch = datePattern.firstMatch(originalLine);
        if (dateMatch != null) {
          date = dateMatch.group(1);
        }
      }

      // Extract total amount (same line OR immediately following line in QRIS UIs)
      if (totalAmount == null) {
        for (final keyword in totalKeywords) {
          if (line.contains(keyword)) {
            final amountMatch = amountPattern.firstMatch(originalLine);
            if (amountMatch != null) {
              totalAmount = _parseAmountText(amountMatch.group(1)!);
            } else if (i + 1 < lines.length) {
              final nextMatch = amountPattern.firstMatch(lines[i + 1].trim());
              if (nextMatch != null) {
                totalAmount = _parseAmountText(nextMatch.group(1)!);
              }
            }
            if (totalAmount != null) break;
          }
        }
      }

      // Explicit "Rp 35.000" standalone hero line in QRIS/e-wallet confirmations
      if (totalAmount == null && explicitRpPattern.hasMatch(originalLine)) {
        final m = explicitRpPattern.firstMatch(originalLine);
        if (m != null) {
          final parsedRp = _parseAmountText(m.group(1)!);
          if (parsedRp != null && parsedRp >= 500) {
            totalAmount = parsedRp;
          }
        }
      }

      // Extract items (lines with both text and numbers)
      if (_looksLikeItem(originalLine)) {
        final amountMatch = amountPattern.firstMatch(originalLine);
        if (amountMatch != null) {
          final itemName = originalLine.substring(0, amountMatch.start).trim();
          final amount = _parseAmountText(amountMatch.group(1)!);
          if (amount != null && itemName.isNotEmpty) {
            items.add(ReceiptItem(name: itemName, price: amount));
          }
        }
      }
    }

    // If total not found but items exist, calculate from items
    if (totalAmount == null && items.isNotEmpty) {
      totalAmount = items.fold<double>(0, (sum, item) => sum + item.price);
    }

    // If total still not found, try to extract any large number
    if (totalAmount == null) {
      for (final line in lines.reversed) {
        final match = amountPattern.firstMatch(line);
        if (match != null) {
          final amount = _parseAmountText(match.group(1)!);
          if (amount != null && amount > 1000) {
            totalAmount = amount;
            break;
          }
        }
      }
    }

    return ReceiptData(
      merchantName: merchantName ?? 'Toko',
      date: date,
      totalAmount: totalAmount ?? 0,
      items: items,
      rawText: lines.join('\n'),
      imagePath: imagePath,
    );
  }

  bool _isNumericLine(String line) {
    return RegExp(r'^\d+[.,\d]*$').hasMatch(line.trim());
  }

  bool _looksLikeItem(String line) {
    // Item line usually has both text and numbers
    final hasText = RegExp(r'[a-zA-Z]{2,}').hasMatch(line);
    final hasNumber = RegExp(r'\d{3,}').hasMatch(line);
    return hasText && hasNumber;
  }

  double? _parseAmountText(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return null;
    final hasComma = cleaned.contains(',');
    final hasDot = cleaned.contains('.');
    if (hasComma || hasDot) {
      final lastSep = cleaned.lastIndexOf(hasComma ? ',' : '.');
      final frac = cleaned.substring(lastSep + 1);
      if (frac.length == 2) {
        final withoutThousands = cleaned
            .substring(0, lastSep)
            .replaceAll(RegExp(r'[.,]'), '');
        return double.tryParse('$withoutThousands.$frac');
      }
    }
    final digits = cleaned.replaceAll(RegExp(r'[.,]'), '');
    return double.tryParse(digits);
  }

  void dispose() {
    _textRecognizer.close();
  }
}

class ReceiptData {
  final String merchantName;
  final String? date;
  final double totalAmount;
  final List<ReceiptItem> items;
  final String rawText;
  final String imagePath;

  ReceiptData({
    required this.merchantName,
    this.date,
    required this.totalAmount,
    this.items = const [],
    required this.rawText,
    required this.imagePath,
  });

  @override
  String toString() {
    return 'Receipt from $merchantName: Rp ${totalAmount.toStringAsFixed(0)} (${enCount(items.length, 'item')})';
  }
}

class ReceiptItem {
  final String name;
  final double price;

  ReceiptItem({required this.name, required this.price});

  @override
  String toString() => '$name - Rp ${price.toStringAsFixed(0)}';
}
