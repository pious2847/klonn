import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/data/app_repository.dart';
import 'package:klonn/domain/models.dart';

import 'test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppRepository repo;

  setUp(() async {
    repo = await resetAndSeed();
  });

  test('seeds named accounts with role templates and MFA', () async {
    final users = await repo.users();
    expect(users.length, 8);
    expect(users.every((u) => u.active), isTrue);
    expect(users.every((u) => u.mfaEnabled), isTrue);
    expect(users.every((u) => u.username.isNotEmpty), isTrue);
    final stats = await repo.userStats();
    expect(stats['total'], 8);
    expect(stats['active'], 8);
    expect(stats['mfa'], 8);
  });

  test('creates a user with normalised username and rejects duplicates',
      () async {
    final created = await repo.createUser(
      username: '  N.Keeper  ',
      fullName: 'N. Keeper',
      roleId: 'nurse',
      authzUserId: 'u-nurse-a',
      email: 'n.keeper@fac-a.klonn.local',
    );
    expect(created.username, 'n.keeper');
    expect(created.active, isTrue);
    expect(created.permissions, isEmpty);

    try {
      await repo.createUser(
        username: 'n.keeper',
        fullName: 'Duplicate',
        roleId: 'nurse',
        authzUserId: 'u-nurse-a',
      );
      fail('Duplicate usernames must be rejected');
    } on StateError catch (e) {
      expect(e.message, contains('already exists'));
    }
    expect((await repo.users()).length, 9);
  });

  test('updates role, MFA and permission overrides with a version bump',
      () async {
    final original = (await repo.users())
        .firstWhere((u) => u.username == 'a.kofi');
    expect(original.version, 1);

    await repo.updateUser(UserAccount(
      id: original.id,
      username: original.username,
      fullName: original.fullName,
      roleId: 'director',
      authzUserId: 'u-director',
      mfaEnabled: false,
      permissions: {'viewSensitive': true, 'manageBilling': false},
      version: original.version,
    ));

    final updated = (await repo.users()).firstWhere((u) => u.id == original.id);
    expect(updated.roleId, 'director');
    expect(updated.authzUserId, 'u-director');
    expect(updated.mfaEnabled, isFalse);
    expect(updated.permissions['viewSensitive'], isTrue);
    expect(updated.permissions['manageBilling'], isFalse);
    expect(updated.version, 2);
  });

  test('deactivation is an administrative act, reversible and versioned',
      () async {
    final u = (await repo.users()).firstWhere((u) => u.username == 'k.owusu');
    await repo.setUserActive(u.id, false);
    var after = (await repo.user(u.id))!;
    expect(after.active, isFalse);
    expect(after.version, 2);
    expect((await repo.users(activeOnly: true)).length, 7);

    await repo.setUserActive(u.id, true);
    after = (await repo.user(u.id))!;
    expect(after.active, isTrue);
    expect(after.version, 3);
  });

  test('users can be filtered by role and searched', () async {
    final physicians = await repo.users(roleId: 'physician');
    expect(physicians.length, 2);
    final searched = await repo.users(search: 'mensah');
    expect(searched.length, 1);
    expect(searched.first.fullName, 'J. Mensah');
  });
}
