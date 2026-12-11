import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:permission_handler/permission_handler.dart';
import 'package:catatan_keuangan_pintar/core/logging/app_logger.dart';

class VoiceService {
  VoiceService._();
  static final VoiceService instance = VoiceService._();

  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _isInitialized = false;
  bool _isListening = false;
  String? _preferredLocaleId;
  String? _lastInitError;
  bool _needsSettings = false;
  void Function()? _doneCallback;
  double _minLevel = 0;
  double _maxLevel = 1;

  // Listening ended by itself (silence, final result, error) or was stopped.
  void _notifyDone() {
    final cb = _doneCallback;
    _doneCallback = null;
    cb?.call();
  }

  bool get isListening => _isListening;
  bool get isInitialized => _isInitialized;
  String? get lastInitError => _lastInitError;

  /// True when iOS/Android will no longer prompt: the user must enable the
  /// permission in the app's settings.
  bool get needsSettings => _needsSettings;

  Future<bool> openSettings() => openAppSettings();

  /// Initialize speech recognition
  Future<bool> initialize() async {
    if (_isInitialized) return true;

    try {
      _lastInitError = null;
      _needsSettings = false;
      // Request microphone permission
      final micStatus = await Permission.microphone.request();
      final speechStatus = await Permission.speech.request();
      if (!micStatus.isGranted || !speechStatus.isGranted) {
        _needsSettings =
            micStatus.isPermanentlyDenied || speechStatus.isPermanentlyDenied;
        _lastInitError = _needsSettings
            ? tr(
                'Izin mikrofon atau pengenalan suara dimatikan. Aktifkan di Pengaturan.',
                'Microphone or speech recognition is turned off. Enable it in Settings.',
              )
            : 'Izin mikrofon dan pengenalan suara diperlukan untuk input suara.';
        AppLogger.info('Microphone/Speech permission denied');
        return false;
      }

      // Initialize speech to text
      _isInitialized = await _speech.initialize(
        onError: (error) {
          AppLogger.info('Speech recognition error: $error');
          _isListening = false;
          _notifyDone();
        },
        onStatus: (status) {
          AppLogger.info('Speech recognition status: $status');
          if (status == 'notListening' || status == 'done') {
            _isListening = false;
            _notifyDone();
          }
        },
      );
      if (_isInitialized) {
        _preferredLocaleId = await _resolvePreferredLocale();
      } else {
        _lastInitError = tr(
          'Pengenalan suara tidak tersedia di HP ini saat ini.',
          'Speech recognition is not available on this phone right now.',
        );
      }

      return _isInitialized;
    } catch (e) {
      AppLogger.info('Error initializing speech recognition: $e');
      _lastInitError = tr(
        'Gagal inisialisasi speech: $e',
        'Could not start speech recognition: $e',
      );
      return false;
    }
  }

  /// Start listening for voice input
  Future<void> startListening({
    required Function(String) onResult,
    Function(String)? onPartialResult,

    /// Microphone level, normalized to 0..1.
    void Function(double level)? onSoundLevel,

    /// Called once when listening ends, however it ends.
    void Function()? onDone,
  }) async {
    if (!_isInitialized) {
      final initialized = await initialize();
      if (!initialized) {
        throw Exception(
          _lastInitError ?? 'Failed to initialize speech recognition',
        );
      }
    }

    if (_isListening) {
      AppLogger.info('Already listening');
      return;
    }

    try {
      _doneCallback = onDone;
      _minLevel = 0;
      _maxLevel = 1;
      final localeId = _preferredLocaleId ?? await _resolvePreferredLocale();
      await _speech.listen(
        onResult: (result) {
          if (result.finalResult) {
            final text = result.recognizedWords.trim();
            if (text.isNotEmpty) {
              onResult(text);
            }
            _isListening = false;
            _notifyDone();
          } else if (onPartialResult != null) {
            onPartialResult(result.recognizedWords);
          }
        },
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 3),
        localeId: localeId,
        onSoundLevelChange: onSoundLevel == null
            ? null
            : (level) {
                // Platforms report different ranges; track what we have seen.
                if (level < _minLevel) _minLevel = level;
                if (level > _maxLevel) _maxLevel = level;
                final range = _maxLevel - _minLevel;
                onSoundLevel(
                  range <= 0
                      ? 0
                      : ((level - _minLevel) / range).clamp(0.0, 1.0),
                );
              },
        listenOptions: stt.SpeechListenOptions(
          partialResults: onPartialResult != null,
          cancelOnError: true,
          listenMode: stt.ListenMode.dictation,
        ),
      );

      _isListening = true;
    } catch (e) {
      AppLogger.info('Error starting speech recognition: $e');
      _isListening = false;
      _doneCallback = null;
      rethrow;
    }
  }

  /// Stop listening
  Future<void> stopListening() async {
    if (!_isListening) return;

    try {
      await _speech.stop();
      _isListening = false;
    } catch (e) {
      AppLogger.info('Error stopping speech recognition: $e');
    }
  }

  /// Cancel listening
  Future<void> cancelListening() async {
    if (!_isListening) return;

    try {
      _doneCallback = null; // cancelled on purpose: the caller already knows
      await _speech.cancel();
      _isListening = false;
    } catch (e) {
      AppLogger.info('Error canceling speech recognition: $e');
    }
  }

  /// Quick voice to text conversion
  Future<String?> listenOnce({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (!_isInitialized) {
      final initialized = await initialize();
      if (!initialized) return null;
    }

    String? result;
    final completer = Future<String?>(() async {
      await startListening(
        onResult: (text) {
          result = text;
        },
      );

      // Wait for result or timeout
      final startTime = DateTime.now();
      while (result == null && DateTime.now().difference(startTime) < timeout) {
        await Future.delayed(const Duration(milliseconds: 100));
        if (!_isListening) break;
      }

      if (result == null) {
        await stopListening();
      }

      return result;
    });

    return await completer;
  }

  /// Get available locales
  Future<List<stt.LocaleName>> getAvailableLocales() async {
    if (!_isInitialized) {
      await initialize();
    }

    return await _speech.locales();
  }

  /// Check if speech recognition is available
  Future<bool> isAvailable() async {
    return await _speech.initialize();
  }

  Future<String?> _resolvePreferredLocale() async {
    try {
      final locales = await _speech.locales();
      if (locales.isEmpty) return null;
      for (final l in locales) {
        if (l.localeId == 'id_ID') return l.localeId;
      }
      for (final l in locales) {
        if (l.localeId.toLowerCase().startsWith('id')) return l.localeId;
      }
      return locales.first.localeId;
    } catch (_) {
      return null;
    }
  }

  /// Dispose resources
  void dispose() {
    if (_isListening) {
      _speech.stop();
    }
  }

  Future<bool> openSystemSettings() async {
    return openAppSettings();
  }
}
