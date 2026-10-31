import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/models/group_member.dart';

void main() {
  test('GroupMember.fromMap supports snake_case payload', () {
    final member = GroupMember.fromMap({
      'id': 'm1',
      'group_id': 'g1',
      'user_id': 'u1',
      'full_name': 'Tester',
      'email': 'tester@example.com',
      'role': 'owner',
      'status': 'accepted',
      'joined_at': '2026-01-01T00:00:00.000Z',
    });

    expect(member.groupId, 'g1');
    expect(member.userId, 'u1');
    expect(member.fullName, 'Tester');
    expect(member.isOwner, isTrue);
    expect(member.isAccepted, isTrue);
  });
}
