import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/services/group_permissions.dart';

void main() {
  test('owners and admins may reset a group', () {
    expect(canResetGroup('owner'), isTrue);
    expect(canResetGroup('admin'), isTrue);
  });

  test('members, strangers and unknown roles may not', () {
    expect(canResetGroup('member'), isFalse);
    expect(canResetGroup(null), isFalse);
    expect(canResetGroup(''), isFalse);
  });

  test('the refusal message is plain Indonesian', () {
    expect(GroupResetForbidden().toString(), contains('pemilik atau admin'));
  });
}
