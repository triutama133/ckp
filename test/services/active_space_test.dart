import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ActiveSpace.instance.groupId.value = null;
  });

  test('starts on Pribadi when nothing was saved', () async {
    await ActiveSpace.instance.load();
    expect(ActiveSpace.instance.groupId.value, isNull);
  });

  test('load restores the saved group', () async {
    SharedPreferences.setMockInitialValues({'selectedGroupId': 'g1'});
    await ActiveSpace.instance.load();
    expect(ActiveSpace.instance.groupId.value, 'g1');
  });

  test('select tells listeners at once and remembers the choice', () async {
    final seen = <String?>[];
    void listener() => seen.add(ActiveSpace.instance.groupId.value);
    ActiveSpace.instance.groupId.addListener(listener);

    await ActiveSpace.instance.select('g2');
    expect(seen, ['g2']);
    expect(
      (await SharedPreferences.getInstance()).getString('selectedGroupId'),
      'g2',
    );

    await ActiveSpace.instance.select(null);
    expect(seen, ['g2', null]);
    expect(
      (await SharedPreferences.getInstance()).getString('selectedGroupId'),
      isNull,
    );

    ActiveSpace.instance.groupId.removeListener(listener);
  });

  test('an empty id means Pribadi', () async {
    await ActiveSpace.instance.select('g3');
    await ActiveSpace.instance.select('');
    expect(ActiveSpace.instance.groupId.value, isNull);
  });
}
