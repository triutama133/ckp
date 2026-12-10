import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

/// Widget untuk menampilkan hint/tips di berbagai fitur
class FeatureHint extends StatefulWidget {
  final String hintKey;
  final String message;
  final Widget child;
  final bool showOnce;

  const FeatureHint({
    super.key,
    required this.hintKey,
    required this.message,
    required this.child,
    this.showOnce = true,
  });

  @override
  State<FeatureHint> createState() => _FeatureHintState();
}

class _FeatureHintState extends State<FeatureHint> {
  bool _showHint = false;
  bool _hintDismissed = false;

  @override
  void initState() {
    super.initState();
    _checkShouldShowHint();
  }

  Future<void> _checkShouldShowHint() async {
    if (!widget.showOnce) {
      setState(() => _showHint = true);
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final key = 'hint_shown_${widget.hintKey}';
    final shown = prefs.getBool(key) ?? false;

    if (!shown) {
      setState(() => _showHint = true);
      // Mark as shown after delay
      Future.delayed(const Duration(seconds: 1), () async {
        await prefs.setBool(key, true);
      });
    }
  }

  void _dismissHint() {
    setState(() => _hintDismissed = true);
  }

  @override
  Widget build(BuildContext context) {
    if (!_showHint || _hintDismissed) {
      return widget.child;
    }

    return Stack(
      children: [
        widget.child,
        Positioned(
          top: 8,
          right: 8,
          left: 8,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(8),
            color: Colors.blue.shade700,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Icon(Icons.lightbulb, color: Colors.white, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.message,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.close,
                      color: Colors.white,
                      size: 18,
                    ),
                    onPressed: _dismissHint,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Helper untuk show hint tooltip di icon button
class HintIconButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final String? hintMessage;
  final String? hintKey;

  const HintIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.hintMessage,
    this.hintKey,
  });

  @override
  State<HintIconButton> createState() => _HintIconButtonState();
}

class _HintIconButtonState extends State<HintIconButton> {
  bool _showBadge = false;

  @override
  void initState() {
    super.initState();
    if (widget.hintMessage != null && widget.hintKey != null) {
      _checkShouldShowBadge();
    }
  }

  Future<void> _checkShouldShowBadge() async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'hint_badge_${widget.hintKey}';
    final shown = prefs.getBool(key) ?? false;
    setState(() => _showBadge = !shown);
  }

  Future<void> _markBadgeShown() async {
    if (widget.hintKey == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('hint_badge_${widget.hintKey}', true);
    setState(() => _showBadge = false);
  }

  @override
  Widget build(BuildContext context) {
    final button = IconButton(
      icon: Icon(widget.icon),
      tooltip: widget.tooltip,
      onPressed: widget.onPressed == null
          ? null
          : () {
              _markBadgeShown();
              widget.onPressed!();
            },
    );

    if (!_showBadge || widget.hintMessage == null) {
      return button;
    }

    return Badge(label: const Text('💡'), child: button);
  }
}

/// Dialog untuk show welcome hints saat pertama kali
class WelcomeHintsDialog extends StatelessWidget {
  const WelcomeHintsDialog({super.key});

  static Future<void> showIfNeeded(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    final shown = prefs.getBool('welcome_hints_shown') ?? false;

    if (!shown && context.mounted) {
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => const WelcomeHintsDialog(),
      );
      await prefs.setBool('welcome_hints_shown', true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.tips_and_updates, color: Colors.orange),
          const SizedBox(width: 8),
          Text(tr('Selamat datang', 'Welcome')),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHintItem(
              Icons.chat,
              tr('Catat lewat Chat', 'Record by chatting'),
              tr(
                'Ketik atau ucapkan "makan siang 25rb" untuk mencatat. Tanya "pengeluaran terbesar bulan ini" untuk melihat ringkasan.',
                'Type or say "lunch 15" to record. Ask "biggest expense this month" to see a summary.',
              ),
            ),
            const SizedBox(height: 12),
            _buildHintItem(
              Icons.lock_outline,
              tr('Data pribadi tetap di HP', 'Your data stays on this phone'),
              tr(
                'Catatan pribadi disimpan di HP ini dan tidak diunggah. Simpan cadangan dari Pengaturan.',
                'Personal records are stored on this phone and not uploaded. Back up from Settings.',
              ),
            ),
            const SizedBox(height: 12),
            _buildHintItem(
              Icons.group,
              tr('Grup untuk berbagi', 'Groups for sharing'),
              tr(
                'Hanya catatan di Grup yang disinkronkan, agar keluarga atau teman melihat hal yang sama.',
                'Only Group records sync, so family or friends see the same entries.',
              ),
            ),
          ],
        ),
      ),
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Mengerti', 'Got it')),
        ),
      ],
    );
  }

  Widget _buildHintItem(IconData icon, String title, String description) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: Colors.blue),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(description, style: const TextStyle(fontSize: 12)),
            ],
          ),
        ),
      ],
    );
  }
}
