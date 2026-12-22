import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/authz/authz_engine.dart';
import 'package:klonn/authz/authz_models.dart';
import 'package:klonn/data/app_database.dart';
import 'package:klonn/data/app_repository.dart';
import 'package:klonn/data/organisation_repository.dart';
import 'package:klonn/data/ward_shift_repository.dart';

import 'test_db_helper.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('ward shift follows open -> handover -> acknowledgement', () async {
    await resetAndSeed();
    await OrganisationRepository().ensureSeed();
    final app = AppRepository();
    final repo = WardShiftRepository(auditRepo: app);

    final opened = await repo.openShift(
      unitId: 'unit-fmw',
      shift: 'Morning',
      openedBy: 'EMP-00045',
      openingCensus: 12,
    );
    expect(opened.state, 'open');
    expect(opened.openingCensus, 12);
    expect(opened.isActive, isTrue);
    expect((await repo.activeSession('unit-fmw'))?.id, opened.id);

    // A ward cannot run two overlapping shifts.
    await expectLater(
      repo.openShift(
        unitId: 'unit-fmw',
        shift: 'Afternoon',
        openedBy: 'EMP-00088',
      ),
      throwsStateError,
    );

    // Handover requires a different, named colleague and a summary.
    await expectLater(
      repo.recordHandover(
        sessionId: opened.id,
        closingBy: 'EMP-00045',
        handoverTo: 'EMP-00045',
        summary: 'All stable',
      ),
      throwsStateError,
    );
    await expectLater(
      repo.recordHandover(
        sessionId: opened.id,
        closingBy: 'EMP-00045',
        handoverTo: 'EMP-00088',
        summary: '   ',
      ),
      throwsStateError,
    );

    final handed = await repo.recordHandover(
      sessionId: opened.id,
      closingBy: 'EMP-00045',
      handoverTo: 'EMP-00088',
      summary: 'Two post-op patients need review at 16:00',
    );
    expect(handed.state, 'closing');
    expect(handed.awaitsAcknowledgement, isTrue);
    expect(handed.handoverTo, 'EMP-00088');
    expect(handed.version, 2);

    // Only the named recipient can acknowledge.
    await expectLater(
      repo.acknowledgeHandover(
        sessionId: opened.id,
        acknowledgedBy: 'EMP-00102',
      ),
      throwsStateError,
    );

    final closed = await repo.acknowledgeHandover(
      sessionId: opened.id,
      acknowledgedBy: 'EMP-00088',
    );
    expect(closed.state, 'closed');
    expect(closed.acknowledgedBy, 'EMP-00088');
    expect(closed.acknowledgedAt, isNotNull);
    expect(closed.isActive, isFalse);
    expect(await repo.activeSession('unit-fmw'), isNull);
    expect((await repo.sessionsForUnit('unit-fmw')).first.state, 'closed');

    // The transition is recorded in the hash-chained audit log.
    final actions = (await app.auditEntries()).map((a) => a.action).toList();
    expect(actions, contains('ward_shift_opened'));
    expect(actions, contains('ward_shift_handover_recorded'));
    expect(actions, contains('ward_shift_acknowledged'));
    final verification = await app.verifyAuditChain();
    expect(verification.valid, isTrue, reason: verification.detail);

    await AppDatabase().close();
  });

  test('shift sessions are scoped per ward', () async {
    await resetAndSeed();
    await OrganisationRepository().ensureSeed();
    final repo = WardShiftRepository();

    await repo.openShift(
      unitId: 'unit-fmw',
      shift: 'Night',
      openedBy: 'EMP-00045',
      openingCensus: 8,
    );
    await repo.openShift(
      unitId: 'unit-mmw',
      shift: 'Night',
      openedBy: 'EMP-00088',
      openingCensus: 5,
    );

    expect((await repo.activeSession('unit-fmw'))?.openingCensus, 8);
    expect((await repo.activeSession('unit-mmw'))?.openingCensus, 5);
    expect(await repo.sessionsForUnit('unit-icu'), isEmpty);

    await AppDatabase().close();
  });

  test('live assignments decide ward authority, not role names', () async {
    await resetAndSeed();
    await OrganisationRepository().ensureSeed();
    final live = await OrganisationRepository().authzUsers();
    final engine = AuthzEngine.sample()..hydrateUsers(live);
    final ctx = AuthzContext(
      scope: const ScopeContext(
        orgId: 'org-1',
        facilityId: 'fac-a',
        departmentId: 'dep-nursing',
        unitId: 'unit-fmw',
      ),
    );

    // EMP-00045 holds the active Ward In-Charge assignment for this unit.
    expect(
      engine.evaluate(userId: 'EMP-00045', action: 'writeShiftRoster', ctx: ctx)
          .allowed,
      isTrue,
    );
    // A staff nurse in the same ward cannot open or close the ward shift.
    expect(
      engine.evaluate(userId: 'EMP-00131', action: 'writeShiftRoster', ctx: ctx)
          .allowed,
      isFalse,
    );
    // The in-charge's authority is unit-scoped, not facility-wide.
    expect(
      engine
          .evaluate(
            userId: 'EMP-00045',
            action: 'writeShiftRoster',
            ctx: ctx.copyWith(
              scope: ctx.scope!.copyWith(unitId: 'unit-mmw'),
            ),
          )
          .allowed,
      isFalse,
    );
    // A delegated unit grants the authority to the delegate.
    final delegated = Map<String, AuthzUser>.from(live);
    delegated['EMP-00131'] = AuthzUser(
      id: 'EMP-00131',
      roleTemplate: 'nurse',
      facility: 'fac-a',
      org: 'org-1',
      units: ['unit-fmw'],
      delegatedUnits: ['unit-fmw'],
    );
    final delegatedEngine = AuthzEngine.sample()..hydrateUsers(delegated);
    expect(
      delegatedEngine
          .evaluate(userId: 'EMP-00131', action: 'writeShiftRoster', ctx: ctx)
          .allowed,
      isTrue,
    );

    await AppDatabase().close();
  });
}
