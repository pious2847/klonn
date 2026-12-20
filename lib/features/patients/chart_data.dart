import '../../data/app_repository.dart';
import '../../domain/models.dart';

/// Everything the full patient chart needs, loaded from durable local rows.
/// The chart never fabricates a value: if a section has no rows, it is empty.
class ChartData {
  final Patient patient;
  final List<Allergy> allergies;
  final List<Problem> problems;
  final List<Vital> vitals;
  final List<ClinicalNote> notes;
  final List<PatientDocument> documents;
  final List<Appointment> appointments;
  final List<QueueEntry> queue;
  final List<Consent> consents;
  final List<LabResult> results;
  final List<Order> orders;
  final List<Encounter> encounters;
  final List<CarePlan> carePlans;
  final List<ProgrammeEnrolment> enrolments;
  final List<ClinicalEvent> timeline;

  const ChartData({
    required this.patient,
    required this.allergies,
    required this.problems,
    required this.vitals,
    required this.notes,
    required this.documents,
    required this.appointments,
    required this.queue,
    required this.consents,
    required this.results,
    required this.orders,
    required this.encounters,
    required this.carePlans,
    required this.enrolments,
    required this.timeline,
  });

  List<CarePlan> get activeCarePlans =>
      carePlans.where((p) => p.isActive).toList();

  List<ProgrammeEnrolment> get activeEnrolments =>
      enrolments.where((e) => e.isActive).toList();

  Vital? get latestVital => vitals.isEmpty ? null : vitals.first;

  List<Problem> get activeProblems =>
      problems.where((p) => p.status == 'active').toList();

  List<ClinicalNote> get unsignedNotes =>
      notes.where((n) => n.status == 'draft').toList();

  List<Consent> get inForceConsents =>
      consents.where((c) => c.inForce).toList();

  List<ClinicalEvent> get sensitiveTimeline =>
      timeline.where((e) => e.sensitive).toList();

  static Future<ChartData> load(AppRepository repo, String patientId) async {
    final patient = await repo.patient(patientId);
    if (patient == null) throw StateError('Patient $patientId was not found');

    final results = await Future.wait([
      repo.allergiesFor(patientId),
      repo.problemsFor(patientId),
      repo.vitalsFor(patientId),
      repo.notesFor(patientId),
      repo.documentsFor(patientId),
      repo.appointmentsFor(patientId),
      repo.queueFor(patientId: patientId),
      repo.consentsFor(patientId),
      repo.resultsFor(patientId),
      repo.ordersFor(patientId),
      repo.carePlansFor(patientId),
      repo.programmeEnrolments().then(
        (rows) => rows.where((e) => e.patientId == patientId).toList(),
      ),
      repo.clinicalTimeline(patientId),
    ]);

    return ChartData(
      patient: patient,
      allergies: results[0] as List<Allergy>,
      problems: results[1] as List<Problem>,
      vitals: results[2] as List<Vital>,
      notes: results[3] as List<ClinicalNote>,
      documents: results[4] as List<PatientDocument>,
      appointments: results[5] as List<Appointment>,
      queue: results[6] as List<QueueEntry>,
      consents: results[7] as List<Consent>,
      results: results[8] as List<LabResult>,
      orders: results[9] as List<Order>,
      encounters: (await repo.allEncounters())
          .where((e) => e.patientId == patientId)
          .toList(),
      carePlans: results[10] as List<CarePlan>,
      enrolments: results[11] as List<ProgrammeEnrolment>,
      timeline: results[12] as List<ClinicalEvent>,
    );
  }
}
