import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/authz/authz_engine.dart';
import 'package:klonn/authz/authz_models.dart';
import 'package:klonn/data/app_repository.dart';
import 'package:klonn/domain/disease_programmes.dart';

import 'test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppRepository repo;

  setUp(() async {
    repo = await resetAndSeed();
  });

  group('care plans', () {
    test('validates its inputs and refuses to attach to a missing patient', () async {
      expect(
        () => repo.createCarePlan(patientId: 'p-does-not-exist', title: 'Plan'),
        throwsStateError,
      );
      expect(
        () => repo.createCarePlan(patientId: 'p-102', title: '   '),
        throwsStateError,
      );
      expect(
        () => repo.createCarePlan(
          patientId: 'p-102',
          title: 'Plan',
          startedOn: 'not-a-date',
        ),
        throwsStateError,
      );
      expect(await repo.allCarePlans(), isEmpty);
    });

    test('goals and interventions are attributed, actionable and immutable once terminal', () async {
      final plan = await repo.createCarePlan(
        patientId: 'p-102',
        title: 'Diabetes control',
        programmeId: 'ncd-diabetes',
        createdBy: 'u-doc-a',
        ownerId: 'u-doc-a',
      );
      expect(plan.isActive, isTrue);
      expect(plan.programmeId, 'ncd-diabetes');

      final goal = await repo.addCarePlanGoal(
        planId: plan.id,
        description: 'HbA1c below 7%',
        measure: 'HbA1c',
        baseline: '8.6',
        targetValue: '7.0',
        unit: '%',
        actor: 'u-doc-a',
      );
      final action = await repo.addCarePlanIntervention(
        planId: plan.id,
        goalId: goal.id,
        description: 'Review glucose diary',
        type: 'education',
        assignedTo: 'u-nurse-a',
        actor: 'u-doc-a',
      );
      expect((await repo.carePlanGoals(plan.id)).single.id, goal.id);
      expect((await repo.carePlanInterventions(plan.id)).single.id, action.id);
      expect(
        () => repo.addCarePlanIntervention(
          planId: plan.id,
          description: 'Wrong-plan goal',
          goalId: 'cg-other',
        ),
        throwsStateError,
      );

      await repo.setCarePlanInterventionStatus(
        action.id, 'in_progress', actor: 'u-nurse-a');
      await repo.setCarePlanInterventionStatus(
        action.id, 'done', completedBy: 'u-nurse-a', actor: 'u-nurse-a');
      final done = (await repo.carePlanInterventions(plan.id))
          .firstWhere((i) => i.id == action.id);
      expect(done.isTerminal, isTrue);
      expect(done.completedBy, 'u-nurse-a');
      expect(
        () => repo.setCarePlanInterventionStatus(action.id, 'planned'),
        throwsStateError,
      );

      await repo.setCarePlanGoalStatus(goal.id, 'achieved', actor: 'u-doc-a');
      expect(
        () => repo.setCarePlanGoalStatus(goal.id, 'active'),
        throwsStateError,
      );
      // The plan itself is still active: closed goals and actions do not
      // close the plan, and new work can still be added to it.
      expect(
        (await repo.addCarePlanGoal(planId: plan.id, description: 'Second goal'))
            .description,
        'Second goal',
      );
    });

    test('status changes append history and cannot be replayed', () async {
      final plan = await repo.createCarePlan(
        patientId: 'p-102', title: 'Hypertension follow-up',
        programmeId: 'ncd-hypertension');
      final goal = await repo.addCarePlanGoal(
        planId: plan.id, description: 'BP below 130/80');

      await repo.recordCarePlanReview(
        plan.id,
        reviewer: 'u-doc-a',
        outcome: 'Improving; continue current treatment',
        nextReviewAt: '2027-01-15',
      );
      var history = await repo.carePlanHistory(plan.id);
      expect(history.length, 1);
      expect(history.first.toStatus, 'reviewed');
      expect((await repo.carePlan(plan.id))!.nextReviewDate, '2027-01-15');

      await repo.updateCarePlanStatus(
        plan.id, status: 'completed', reason: 'Targets met', actor: 'u-doc-a');
      history = await repo.carePlanHistory(plan.id);
      expect(history.length, 2);
      expect(history.map((e) => e.toStatus), containsAll(['reviewed', 'completed']));
      expect((await repo.carePlan(plan.id))!.isClosed, isTrue);

      expect(
        () => repo.updateCarePlanStatus(
          plan.id, status: 'cancelled', reason: 'Retry', actor: 'u-doc-a'),
        throwsStateError,
      );
      expect(
        () => repo.updateCarePlanStatus(
          plan.id, status: 'completed', reason: '', actor: 'u-doc-a'),
        throwsStateError,
      );
      expect(
        () => repo.addCarePlanGoal(planId: plan.id, description: 'Late goal'),
        throwsStateError,
      );
      expect(
        () => repo.addCarePlanIntervention(
            planId: plan.id, description: 'Late action'),
        throwsStateError,
      );
      expect(
        () => repo.recordCarePlanReview(
          plan.id, reviewer: 'u-doc-a', outcome: 'Too late'),
        throwsStateError,
      );
      expect(goal.isActive, isTrue);
    });

    test('care-plan writes are audited and appear in the chart timeline', () async {
      final plan = await repo.createCarePlan(
        patientId: 'p-102', title: 'General after-care', createdBy: 'u-doc-a');
      await repo.addCarePlanGoal(
          planId: plan.id, description: 'Daily walking', actor: 'u-doc-a');
      await repo.addCarePlanIntervention(
          planId: plan.id, description: 'Review at clinic', actor: 'u-doc-a');
      await repo.updateCarePlanStatus(
        plan.id, status: 'cancelled', reason: 'Patient declined', actor: 'u-doc-a');

      final entries = await repo.auditEntries(patientId: 'p-102', limit: 200);
      for (final action in const [
        'care_plan_created',
        'care_plan_goal_added',
        'care_plan_intervention_added',
        'care_plan_status',
      ]) {
        expect(entries.any((e) => e.action == action), isTrue,
            reason: 'Missing audit event $action');
      }
      final timeline = await repo.clinicalTimeline('p-102');
      expect(timeline.any((e) => e.kind == 'care_plan'), isTrue);
      expect(timeline.any((e) => e.title == 'General after-care'), isTrue);
    });
  });

  group('disease programmes', () {
    test('catalogue supplies offline stages and review defaults', () {
      expect(DiseaseProgrammeCatalog.all.map((p) => p.id), contains('hiv'));
      expect(DiseaseProgrammeCatalog.label('ncd-diabetes'), 'Diabetes (NCD)');
      expect(
        DiseaseProgrammeCatalog.nextReviewFrom(
          DateTime(2026, 1, 1), 'tb').difference(DateTime(2026, 1, 1)).inDays,
        30,
      );
      expect(DiseaseProgrammeCatalog.byId('unknown').id, 'general');
    });

    test('enrolment is unique, stageable and exits only with a reason', () async {
      final enrolment = await repo.enrolInProgramme(
        patientId: 'p-102',
        programmeId: 'hiv',
        stage: 'initiation',
        riskTier: 'moderate',
        enrolledBy: 'u-doc-a',
      );
      expect(enrolment.isActive, isTrue);
      expect(enrolment.nextDueAt, isNotNull);
      expect(
        () => repo.enrolInProgramme(
            patientId: 'p-102', programmeId: 'hiv'),
        throwsStateError,
      );

      await repo.updateProgrammeEnrolment(
        enrolment.id,
        stage: 'stable',
        nextDueAt: '2027-03-01',
        note: 'Viral load suppressed',
        actor: 'u-doc-a',
      );
      var current = await repo.programmeEnrolments(programmeId: 'hiv');
      expect(current.single.stage, 'stable');
      expect(current.single.nextDueAt, '2027-03-01');

      expect(
        () => repo.updateProgrammeEnrolment(
          enrolment.id, status: 'exited', actor: 'u-doc-a'),
        throwsStateError,
      );
      await repo.updateProgrammeEnrolment(
        enrolment.id,
        status: 'exited',
        note: 'Transferred to another facility',
        actor: 'u-doc-a',
      );
      current = await repo.programmeEnrolments(activeOnly: true);
      expect(current, isEmpty);
      final all = await repo.programmeEnrolments();
      expect(all.single.exitReason, 'Transferred to another facility');
      expect(
        () => repo.updateProgrammeEnrolment(
          enrolment.id, status: 'active', actor: 'u-doc-a'),
        throwsStateError,
      );
      expect(
        (await repo.auditEntries(patientId: 'p-102', limit: 200))
            .any((e) => e.action == 'programme_enrolment_updated'),
        isTrue,
      );
    });
  });

  group('plan write authorization', () {
    test('is patient-scoped and clinical-role scoped', () {
      final engine = AuthzEngine.sample();
      final treatment = AuthzContext(purposeOfUse: 'treatment');
      expect(
        engine.evaluate(
          userId: 'u-doc-a', action: 'writePlan',
          patientId: 'p-102', ctx: treatment).allowed,
        isTrue,
      );
      expect(
        engine.evaluate(
          userId: 'u-nurse-a', action: 'writePlan',
          patientId: 'p-102', ctx: treatment).allowed,
        isTrue,
      );
      expect(
        engine.evaluate(
          userId: 'u-billing', action: 'writePlan',
          patientId: 'p-102', ctx: treatment).allowed,
        isFalse,
      );
      expect(
        engine.evaluate(
          userId: 'u-doc-a', action: 'writePlan',
          patientId: 'p-204', ctx: treatment).allowed,
        isFalse,
      );
    });
  });
}
