import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/app_lock_service.dart';
import '../services/locale_service.dart';
import '../widgets/pin_pad.dart';

/// Puts the lock screen over the whole app while the app lock says "locked",
/// and tells the lock when the app leaves and comes back.
class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key, required this.child, this.service});

  final Widget child;

  /// Tests pass their own; the app uses the shared one.
  final AppLockService? service;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  late final AppLockService _lock = widget.service ?? AppLockService.instance;
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _lock.appBack();
        if (_covered) setState(() => _covered = false);
      case AppLifecycleState.inactive:
        // The app switcher takes its picture now: hide the balances.
        if (_lock.enabled && !_covered) setState(() => _covered = true);
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _lock.appLeft();
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        widget.child,
        ValueListenableBuilder<bool>(
          valueListenable: _lock.locked,
          builder: (context, isLocked, _) {
            if (isLocked) {
              // Its own Navigator, so dialogs and text fields work this high up.
              return Positioned.fill(
                child: Navigator(
                  onGenerateRoute: (_) => MaterialPageRoute<void>(
                    builder: (_) => AppLockScreen(service: _lock),
                  ),
                ),
              );
            }
            if (_covered) {
              return Positioned.fill(
                child: ColoredBox(color: Theme.of(context).colorScheme.surface),
              );
            }
            return const SizedBox.shrink();
          },
        ),
      ],
    );
  }
}

/// The screen people see while the app is locked.
class AppLockScreen extends StatefulWidget {
  const AppLockScreen({super.key, required this.service});

  final AppLockService service;

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen> {
  String? _error;
  Timer? _ticker;

  AppLockService get _lock => widget.service;

  @override
  void initState() {
    super.initState();
    _startWaitTimer();
    if (_lock.useBiometrics && _lock.waitLeft == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _biometric());
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _startWaitTimer() {
    _ticker?.cancel();
    if (_lock.waitLeft == null) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_lock.waitLeft == null) {
          _error = null;
          _ticker?.cancel();
        } else {
          _error = _waitText(_lock.waitLeft!);
        }
      });
    });
  }

  String _waitText(Duration d) {
    final s = d.inSeconds + 1;
    final text = s >= 60 ? '${(s / 60).ceil()} menit' : '$s detik';
    final en = s >= 60 ? '${(s / 60).ceil()} min' : '$s s';
    return tr(
      'Terlalu banyak percobaan. Coba lagi dalam $text.',
      'Too many tries. Try again in $en.',
    );
  }

  Future<void> _biometric() async {
    await _lock.unlockWithBiometrics(tr('Buka CoinVlo', 'Unlock CoinVlo'));
  }

  Future<void> _check(String pin) async {
    final r = await _lock.verifyPin(pin);
    if (!mounted) return;
    switch (r) {
      case PinResult.ok:
        break;
      case PinResult.wrong:
        setState(() => _error = tr('PIN salah', 'Wrong PIN'));
      case PinResult.lockedOut:
        setState(() => _error = _waitText(_lock.waitLeft ?? Duration.zero));
        _startWaitTimer();
    }
  }

  Future<void> _forgot() async {
    final user = Supabase.instance.client.auth.currentUser;
    final byPassword = user?.appMetadata['provider'] == 'email';
    final email = user?.email;
    if (!byPassword || email == null) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Lupa PIN?', 'Forgot your PIN?')),
          content: Text(
            tr(
              'Akun ini masuk tanpa password, jadi PIN tidak bisa direset dari sini. Hapus lalu pasang ulang aplikasi, lalu masuk lagi. Data yang sudah tersinkron akan kembali.',
              'This account signs in without a password, so the PIN cannot be reset here. Delete and reinstall the app, then sign in again. Data that was synced will come back.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => _PasswordResetDialog(email: email),
    );
    if (ok == true) await _lock.disable(verified: true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final waiting = _lock.waitLeft != null;
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_rounded, size: 40, color: scheme.primary),
                  const SizedBox(height: 12),
                  Text(
                    tr('Masukkan PIN', 'Enter your PIN'),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 24),
                  PinPad(
                    onCompleted: _check,
                    error: _error,
                    enabled: !waiting,
                    extraKey: _lock.useBiometrics
                        ? IconButton(
                            key: const ValueKey('pin-biometric'),
                            tooltip: tr(
                              'Buka dengan sidik jari / wajah',
                              'Unlock with fingerprint / face',
                            ),
                            icon: const Icon(Icons.fingerprint_rounded),
                            iconSize: 34,
                            onPressed: _biometric,
                          )
                        : null,
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _forgot,
                    child: Text(tr('Lupa PIN?', 'Forgot PIN?')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PasswordResetDialog extends StatefulWidget {
  const _PasswordResetDialog({required this.email});
  final String email;

  @override
  State<_PasswordResetDialog> createState() => _PasswordResetDialogState();
}

class _PasswordResetDialogState extends State<_PasswordResetDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Supabase.instance.client.auth.signInWithPassword(
        email: widget.email,
        password: _password.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = tr(
            'Password salah atau tidak ada koneksi.',
            'Wrong password, or no connection.',
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('Lupa PIN?', 'Forgot your PIN?')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(
              'Masukkan password akunmu. Kunci aplikasi akan dimatikan, lalu kamu bisa membuat PIN baru di Pengaturan.',
              'Enter your account password. The app lock is turned off, then you can set a new PIN in Settings.',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            obscureText: true,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Password',
              errorText: _error,
            ),
            onSubmitted: (_) => _busy ? null : _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(tr('Batal', 'Cancel')),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(tr('Matikan kunci', 'Turn off lock')),
        ),
      ],
    );
  }
}

/// A full-screen PIN prompt for Settings: choose a new PIN, repeat it, or
/// confirm the current one. [onPin] returns an error to show, or null when the
/// PIN is accepted; the screen then closes and gives back the PIN.
class PinEntryScreen extends StatefulWidget {
  const PinEntryScreen({
    super.key,
    required this.title,
    this.subtitle,
    required this.onPin,
  });

  final String title;
  final String? subtitle;
  final Future<String?> Function(String pin) onPin;

  @override
  State<PinEntryScreen> createState() => _PinEntryScreenState();
}

class _PinEntryScreenState extends State<PinEntryScreen> {
  String? _error;

  Future<void> _done(String pin) async {
    final err = await widget.onPin(pin);
    if (!mounted) return;
    if (err == null) {
      Navigator.of(context).pop(pin);
    } else {
      setState(() => _error = err);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (widget.subtitle != null) ...[
                  const SizedBox(height: 8),
                  Text(widget.subtitle!, textAlign: TextAlign.center),
                ],
                const SizedBox(height: 24),
                PinPad(onCompleted: _done, error: _error),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks for a new PIN twice. Returns it, or null when the person backs out.
Future<String?> chooseNewPin(BuildContext context) async {
  final first = await Navigator.of(context).push<String>(
    MaterialPageRoute(
      builder: (_) => PinEntryScreen(
        title: tr('Buat PIN 6 angka', 'Choose a 6-digit PIN'),
        subtitle: tr(
          'Jika lupa PIN, kamu perlu password akun untuk mematikan kunci.',
          'If you forget it, you need your account password to turn the lock off.',
        ),
        onPin: (_) async => null,
      ),
    ),
  );
  if (first == null || !context.mounted) return null;
  return Navigator.of(context).push<String>(
    MaterialPageRoute(
      builder: (_) => PinEntryScreen(
        title: tr('Ulangi PIN', 'Repeat the PIN'),
        onPin: (pin) async =>
            pin == first ? null : tr('PIN tidak sama', 'The PINs differ'),
      ),
    ),
  );
}

/// Asks for the current PIN. Returns it once right, or null.
Future<String?> confirmCurrentPin(
  BuildContext context,
  AppLockService service, {
  String? title,
}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(
      builder: (_) => PinEntryScreen(
        title: title ?? tr('Masukkan PIN saat ini', 'Enter your current PIN'),
        onPin: (pin) async {
          switch (await service.verifyPin(pin)) {
            case PinResult.ok:
              return null;
            case PinResult.wrong:
              return tr('PIN salah', 'Wrong PIN');
            case PinResult.lockedOut:
              final s = service.waitLeft?.inSeconds ?? 30;
              return tr(
                'Terlalu banyak percobaan. Coba lagi dalam $s detik.',
                'Too many tries. Try again in $s s.',
              );
          }
        },
      ),
    ),
  );
}
