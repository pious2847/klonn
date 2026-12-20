import '../../data/app_repository.dart';
import '../../domain/models.dart';

/// Aggregated, role-specific data for the Command Center.
/// Every field is read from durable local rows or a live engine state;
/// nothing here is a prototype placeholder.
class DashboardData {
  final int totalPatients;
  final int activeEncounters;
  final int pendingOrders;
  final int criticalResults;
  final int openConflicts;
  final int totalClaims;
  final double claimsValue;
  final Map<String, int> claimsByStatus;
  final Map<String, int> resultsByFlag;
  final Map<String, int> ordersByType;
  final List<Encounter> encounters;
  final List<LabResult> criticalList;
  final List<Order> pendingList;
  final List<Claim> claims;

  final Map<String, int> clinical;
  final List<QueueEntry> activeQueue;
  final List<Appointment> upcomingAppointments;
  final List<Patient> staleVitals;
  final List<Patient> documentationGaps;
  final List<Patient> duplicateCandidates;
  final List<EncounterView> encounterViews;
  final Map<String, int> syncSummary;
  final Map<String, int> userStats;
  final int unbilledCharges;

  const DashboardData({
    required this.totalPatients,
    required this.activeEncounters,
    required this.pendingOrders,
    required this.criticalResults,
    required this.openConflicts,
    required this.totalClaims,
    required this.claimsValue,
    required this.claimsByStatus,
    required this.resultsByFlag,
    required this.ordersByType,
    required this.encounters,
    required this.criticalList,
    required this.pendingList,
    required this.claims,
    required this.clinical,
    required this.activeQueue,
    required this.upcomingAppointments,
    required this.staleVitals,
    required this.documentationGaps,
    required this.duplicateCandidates,
    required this.encounterViews,
    required this.syncSummary,
    required this.userStats,
    required this.unbilledCharges,
  });

  static Future<DashboardData> load(AppRepository repo) async {
    final values = await Future.wait<dynamic>([
      repo.count('patients'),
      repo.count('encounters', where: "status = 'active'"),
      repo.count('orders', where: "status = 'pending'"),
      repo.count('lab_results', where: "flag = 'critical'"),
      repo.count('conflict_cases', where: "status = 'open'"),
      repo.count('claims'),
      repo.totalClaimsAmount(),
      repo.claimsByStatus(),
      repo.resultsByFlag(),
      repo.ordersByType(),
      repo.activeEncounters(),
      repo.criticalResults(),
      repo.pendingOrders(),
      repo.claims(),
      repo.clinicalSummary(),
      repo.queueFor(activeOnly: true),
      repo.upcomingAppointments(limit: 8),
      repo.patientsWithStaleVitals(),
      repo.patientsWithoutRecentNote(),
      repo.duplicateCandidates(),
      repo.activeEncounterViews(),
      repo.syncSummary(),
      repo.userStats(),
      repo.count('charges', where: 'claim_id IS NULL'),
    ]);

    return DashboardData(
      totalPatients: values[0] as int,
      activeEncounters: values[1] as int,
      pendingOrders: values[2] as int,
      criticalResults: values[3] as int,
      openConflicts: values[4] as int,
      totalClaims: values[5] as int,
      claimsValue: values[6] as double,
      claimsByStatus: values[7] as Map<String, int>,
      resultsByFlag: values[8] as Map<String, int>,
      ordersByType: values[9] as Map<String, int>,
      encounters: values[10] as List<Encounter>,
      criticalList: values[11] as List<LabResult>,
      pendingList: values[12] as List<Order>,
      claims: values[13] as List<Claim>,
      clinical: values[14] as Map<String, int>,
      activeQueue: values[15] as List<QueueEntry>,
      upcomingAppointments: values[16] as List<Appointment>,
      staleVitals: values[17] as List<Patient>,
      documentationGaps: values[18] as List<Patient>,
      duplicateCandidates: values[19] as List<Patient>,
      encounterViews: values[20] as List<EncounterView>,
      syncSummary: values[21] as Map<String, int>,
      userStats: values[22] as Map<String, int>,
      unbilledCharges: values[23] as int,
    );
  }
}
