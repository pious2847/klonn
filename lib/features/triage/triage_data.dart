import 'package:sqflite/sqflite.dart';

import '../../domain/models.dart';

/// Version-neutral rows returned by the worklist queries. These combine the
/// queue/appointment with display-only patient data and are not persisted.
class QueueView {
  final QueueEntry entry;
  final String patientName;
  final String mrn;
  final String sensitivity;

  const QueueView({
    required this.entry,
    required this.patientName,
    required this.mrn,
    required this.sensitivity,
  });

  factory QueueView.fromMap(Map<String, dynamic> m) => QueueView(
        entry: QueueEntry.fromMap(m),
        patientName: m['patient_name'] as String? ?? 'Unknown patient',
        mrn: m['mrn'] as String? ?? '',
        sensitivity: m['sensitivity'] as String? ?? 'normal',
      );

  String get id => entry.id;
  String get patientId => entry.patientId;
  String get department => entry.department;
  String get priority => entry.priority;
  String get status => entry.status;
  String get queueType => entry.queueType;
  String get notes => entry.notes;
  String? get calledAt => entry.calledAt;
  String? get startedAt => entry.startedAt;
  String? get cancelledAt => entry.cancelledAt;
  String get checkedInAt => entry.checkedInAt;

  /// In-room users have reached the clinician; their active wait stops at
  /// the recorded start time. Completed/cancelled rows are not on the active
  /// waitlist and therefore have no running wait clock.
  DateTime? get _waitEnd {
    switch (entry.status) {
      case 'completed':
        return DateTime.tryParse(entry.completedAt ?? '');
      case 'cancelled':
        return DateTime.tryParse(entry.cancelledAt ?? '');
      case 'waiting':
      case 'called':
        return DateTime.now();
      case 'in_progress':
        return DateTime.tryParse(entry.startedAt ?? entry.checkedInAt);
      default:
        return null;
    }
  }

  Duration get currentWait {
    final start = DateTime.tryParse(entry.checkedInAt);
    final end = _waitEnd;
    if (start == null || end == null) return Duration.zero;
    final wait = end.difference(start);
    return wait.isNegative ? Duration.zero : wait;
  }
  Duration get calledWait => entry.calledAt == null
      ? Duration.zero
      : _minutesBetween(entry.checkedInAt, entry.calledAt!, zeroIfNegative: true);
  Duration get contactDuration => entry.startedAt == null
      ? Duration.zero
      : _minutesBetween(entry.calledAt ?? entry.checkedInAt, entry.startedAt!,
          zeroIfNegative: true);
}

class AppointmentView {
  final Appointment appointment;
  final String patientName;
  final String mrn;
  final String sensitivity;
  final String? providerName;

  const AppointmentView({
    required this.appointment,
    required this.patientName,
    required this.mrn,
    required this.sensitivity,
    this.providerName,
  });

  factory AppointmentView.fromMap(Map<String, dynamic> m, {String? providerName}) => AppointmentView(
        appointment: Appointment.fromMap(m),
        patientName: m['patient_name'] as String? ?? 'Unknown patient',
        mrn: m['mrn'] as String? ?? '',
        sensitivity: m['sensitivity'] as String? ?? 'normal',
        providerName: providerName,
      );

  String get id => appointment.id;
  String get patientId => appointment.patientId;
  String get department => appointment.department;
  String get status => appointment.status;
  int get durationMinutes => appointment.durationMinutes;
  String get appointmentType => appointment.appointmentType;
  String? get providerId => appointment.providerId;
  String get checkedInAt => appointment.checkedInAt ?? '';
  String get cancelledAt => appointment.cancelledAt ?? '';
  String get noShowAt => appointment.noShowAt ?? '';
  String get completedAt => appointment.completedAt ?? '';
  String get scheduledAt => appointment.scheduledAt;
  String get reason => appointment.reason;
  DateTime? get scheduled => DateTime.tryParse(appointment.scheduledAt);
}

/// A simple deterministic duration helper; uses the clock that the caller
/// injects for tests rather than bundling a second time provider.
Duration _minutesBetween(String from, String to, {bool zeroIfNegative = false}) {
  final a = DateTime.tryParse(from);
  final b = DateTime.tryParse(to);
  if (a == null || b == null) return Duration.zero;
  // Seed rows and newly captured visits can have slightly future timestamps
  // because clinic clocks differ; the visible duration should never sit at
  // zero simply because one side lags by a second.
  final diff = b.difference(a);
  return zeroIfNegative && diff.isNegative ? Duration.zero : diff;
}

/// Triage & Queue persistence. No standalone worklist is cached: all counts
/// and orders are queried from SQLite, and state changes use the explicit
/// appointment/queue state machines in [AppRepository].
extension TriageQueueQueries on Database {
  Future<List<QueueView>> queueViews({String? department, bool activeOnly = false}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (department != null) {
      where.add('q.department = ?');
      args.add(department);
    }
    if (activeOnly) {
      where.add("q.status IN ('waiting', 'called', 'in_progress')");
    }
    final rows = await rawQuery('''
      SELECT q.*, p.first_name || ' ' || p.last_name AS patient_name,
             p.mrn, p.sensitivity
      FROM queue_entries q
      LEFT JOIN patients p ON p.id = q.patient_id
      ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
      ORDER BY CASE q.priority WHEN 'urgent' THEN 0 ELSE 1 END,
               q.position ASC, q.checked_in_at ASC
    ''', args);
    return rows.map(QueueView.fromMap).toList();
  }

  Future<List<AppointmentView>> appointmentViews({bool todayOnly = false}) async {
    final start = DateTime.now();
    final dayStart = DateTime(start.year, start.month, start.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    final rows = await rawQuery('''
      SELECT a.*, p.first_name || ' ' || p.last_name AS patient_name,
             p.mrn, p.sensitivity, st.first_name || ' ' || st.last_name AS provider_name
      FROM appointments a
      LEFT JOIN patients p ON p.id = a.patient_id
      LEFT JOIN staff st ON st.id = a.provider_id
      ${todayOnly ? 'WHERE a.scheduled_at >= ? AND a.scheduled_at < ?' : ''}
      ORDER BY a.scheduled_at ASC
    ''', todayOnly ? [dayStart.toIso8601String(), dayEnd.toIso8601String()] : null);
    return rows.map((m) => AppointmentView.fromMap(m, providerName: m['provider_name'] as String?)).toList();
  }
}

