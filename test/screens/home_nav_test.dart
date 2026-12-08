import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/manual_transaction_screen.dart';

void main() {
  test('asking for a type notifies even when repeated', () {
    final seen = <String?>[];
    void l() => seen.add(ManualEntryPreset.type.value);
    ManualEntryPreset.type.addListener(l);

    ManualEntryPreset.request('income');
    ManualEntryPreset.request('income');

    expect(seen.where((t) => t == 'income').length, 2);
    expect(ManualEntryPreset.type.value, 'income');
    ManualEntryPreset.type.removeListener(l);
    ManualEntryPreset.type.value = null;
  });
}
