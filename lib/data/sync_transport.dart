import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'app_database.dart';
import '../domain/models.dart';

/// Local policy baseline enforced by the import gate. Bundles produced by a
/// node running a different policy baseline are refused; policy changes are a
/// deliberate deployment step, never something replication decides on its own.
const String kSyncPolicyVersion = 'v1';

/// Wire protocol tag written into every bundle. It is metadata (not a gate):
/// the enforced gates are schema version and policy version.
const String kSyncProtocolVersion = '1';

/// Stable bundle format identifier.
const String kSyncBundleFormat = 'klonn-sync-bundle';

/// Outcome of exporting the durable outbox into a bundle file.
class SyncExportResult {
  final String filePath;
  final String nodeId;
  final int eventCount;
  final String exportedAt;

  const SyncExportResult({
    required this.filePath,
    required this.nodeId,
    required this.eventCount,
    required this.exportedAt,
  });
}

/// One decision made while importing a bundle. [status] is one of `applied`,
/// `skipped_duplicate`, `skipped_conflict` or `skipped_unknown_entity`.
class SyncEventOutcome {
  final String eventId;
  final String status;
  final String reason;

  const SyncEventOutcome(this.eventId, this.status, this.reason);
}

/// Result of importing a bundle. Expected validation failures are reported
/// through [accepted] / [reason] rather than thrown at the caller.
class SyncImportResult {
  final bool accepted;
  final String? reason;
  final String? sourceNode;
  final int applied;
  final int skipped;
  final List<SyncEventOutcome> outcomes;

  const SyncImportResult({
    required this.accepted,
    this.reason,
    this.sourceNode,
    this.applied = 0,
    this.skipped = 0,
    this.outcomes = const <SyncEventOutcome>[],
  });

  factory SyncImportResult.rejected(String reason) =>
      SyncImportResult(accepted: false, reason: reason);

  bool get isRejected => !accepted;
}

/// File-based, offline replication transport for the durable outbox.
///
/// No network is required: one workstation writes a JSON bundle into a shared
/// directory and another workstation reads it. The transport is deliberately
/// advisory — it never mutates clinical tables. Applying an event records a
/// durable receipt in `applied_sync_events`; a newer local row is reported as
/// a conflict for a human to review, never auto-resolved.
class SyncTransport {
  final AppDatabase _db;

  /// Overrides the source/local node id. When null it is read from the local
  /// node registry row (`is_local = 1`) and falls back to `node-ws04`.
  final String? localNodeId;

  /// Actor recorded as the exporter in bundle metadata.
  final String actor;

  SyncTransport({AppDatabase? db, this.localNodeId, this.actor = 'sync-agent'})
    : _db = db ?? AppDatabase();

  static String bundleFileName(String nodeId) => 'klonn-bundle-$nodeId.json';

  Future<Database> get _database => _db.database;

  /// Entity names to their real tables. Only whitelisted names are queried, so
  /// a hostile bundle can never steer SQL with an arbitrary `entity` value.
  static const Map<String, String> _entityTables = <String, String>{
    'patient': 'patients',
    'order': 'orders',
    'encounter': 'encounters',
    'lab_result': 'lab_results',
    'charge': 'charges',
    'claim': 'claims',
    'vitals': 'vitals',
    'clinical_note': 'clinical_notes',
    'problem': 'problem_list',
    'document': 'documents',
    'appointment': 'appointments',
    'queue_entry': 'queue_entries',
    'consent': 'consents',
    'allergy': 'allergies',
    'medication_order': 'medication_orders',
  };

  Future<String> _effectiveLocalNodeId(Database db) async {
    final override = localNodeId;
    if (override != null && override.isNotEmpty) return override;
    final rows = await db.query(
      'nodes',
      columns: const ['id'],
      where: 'is_local = 1',
      limit: 1,
    );
    if (rows.isNotEmpty) return rows.first['id'] as String;
    return 'node-ws04';
  }

  /// Created lazily so existing installs gain the ledger without a migration.
  Future<void> _ensureAppliedTable(Database db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS applied_sync_events (
      id TEXT PRIMARY KEY, source_node TEXT, applied_at TEXT
    )''');
  }

  // ---------------------------------------------------------------- reads

  /// Node registry rows for the transport screen.
  Future<List<SyncNode>> nodes() async {
    final db = await _database;
    final rows = await db.query('nodes', orderBy: 'name ASC');
    return rows.map(SyncNode.fromMap).toList();
  }

  /// Outbox rows. `pendingOnly` selects `synced_at IS NULL`.
  Future<List<OutboxEntry>> outbox({bool pendingOnly = false}) async {
    final db = await _database;
    final rows = await db.query(
      'outbox',
      where: pendingOnly ? 'synced_at IS NULL' : null,
      orderBy: 'created_at ASC, id ASC',
    );
    return rows.map(OutboxEntry.fromMap).toList();
  }

  /// Count of applied bundle receipts held on this node.
  Future<int> appliedEventCount() async {
    final db = await _database;
    await _ensureAppliedTable(db);
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM applied_sync_events',
    );
    return (rows.first['n'] as int?) ?? 0;
  }

  // --------------------------------------------------------------- export

  /// Writes all unsynced outbox rows to `klonn-bundle-<nodeId>.json` in
  /// [directoryPath]. Rows are marked synced only after the write succeeds.
  Future<SyncExportResult> exportBundle(String directoryPath) async {
    final db = await _database;
    final nodeId = await _effectiveLocalNodeId(db);
    final now = DateTime.now().toIso8601String();

    final rows = await db.query(
      'outbox',
      columns: const [
        'id',
        'entity',
        'entity_id',
        'operation',
        'payload',
        'attempts',
        'created_at',
      ],
      where: 'synced_at IS NULL',
      orderBy: 'created_at ASC, id ASC',
    );
    final events = rows
        .map(
          (r) => <String, dynamic>{
            'id': r['id'],
            'entity': r['entity'],
            'entity_id': r['entity_id'],
            'operation': r['operation'],
            'payload': r['payload'] ?? '',
            'attempts': (r['attempts'] as int?) ?? 0,
            // The outbox creation time is the effective change time used by
            // the import conflict gate.
            'created_at': r['created_at'] ?? '',
          },
        )
        .toList(growable: false);

    final nodeRows = await db.query(
      'nodes',
      where: 'id = ?',
      whereArgs: [nodeId],
      limit: 1,
    );
    final node = nodeRows.isEmpty ? null : nodeRows.first;
    final bundle = <String, dynamic>{
      'format': kSyncBundleFormat,
      'bundle_id': 'bundle-${DateTime.now().microsecondsSinceEpoch}',
      'source_node': nodeId,
      'source_name': node?['name'] ?? nodeId,
      'org_id': 'org-1',
      'facility_id': 'fac-a',
      'schema_version': AppDatabase.schemaVersion,
      'policy_version': kSyncPolicyVersion,
      'protocol_version': kSyncProtocolVersion,
      'exported_at': now,
      'exported_by': actor,
      'event_count': events.length,
      'events': events,
    };

    final dir = Directory(directoryPath);
    if (!dir.existsSync()) await dir.create(recursive: true);
    final file = File(p.join(dir.path, bundleFileName(nodeId)));
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(bundle),
    );

    // Only now that the bundle is safely on disk do we acknowledge rows.
    if (events.isNotEmpty) {
      final batch = db.batch();
      for (final event in events) {
        batch.update(
          'outbox',
          <String, dynamic>{'synced_at': now},
          where: 'id = ?',
          whereArgs: [event['id']],
        );
      }
      await batch.commit(noResult: true);
    }

    final remainingRows = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM outbox WHERE synced_at IS NULL',
    );
    final remaining = (remainingRows.first['n'] as int?) ?? 0;
    final replicated = (node?['replicated_count'] as int?) ?? 0;
    await db.update(
      'nodes',
      <String, dynamic>{
        'last_synced_at': now,
        'pending_count': remaining,
        'replicated_count': replicated + events.length,
        'updated_at': now,
      },
      where: 'id = ?',
      whereArgs: [nodeId],
    );

    return SyncExportResult(
      filePath: file.path,
      nodeId: nodeId,
      eventCount: events.length,
      exportedAt: now,
    );
  }

  // --------------------------------------------------------------- import

  /// Validates and imports a bundle. Shape errors, version-gate failures and
  /// self-imports are returned as a rejected [SyncImportResult].
  Future<SyncImportResult> importBundle(String filePath) async {
    final db = await _database;
    final file = File(filePath);
    if (!file.existsSync()) {
      return SyncImportResult.rejected('Bundle file not found: $filePath');
    }

    final Map<String, dynamic> bundle;
    try {
      bundle = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return SyncImportResult.rejected('Bundle is not valid JSON');
    }

    for (final key in const [
      'source_node',
      'schema_version',
      'policy_version',
      'events',
    ]) {
      if (!bundle.containsKey(key)) {
        return SyncImportResult.rejected('Bundle is missing "$key"');
      }
    }
    final rawEvents = bundle['events'];
    if (rawEvents is! List) {
      return SyncImportResult.rejected('Bundle "events" must be a list');
    }
    for (final raw in rawEvents) {
      if (raw is! Map) {
        return SyncImportResult.rejected('Each event must be an object');
      }
      for (final key in const ['id', 'entity', 'entity_id', 'operation']) {
        final value = raw[key];
        if (value is! String || value.isEmpty) {
          return SyncImportResult.rejected('Event is missing "$key"');
        }
      }
    }

    final expectedSchema = AppDatabase.schemaVersion;
    final rawSchema = bundle['schema_version'];
    final actualSchema = rawSchema is int
        ? rawSchema
        : int.tryParse('$rawSchema');
    if (actualSchema != expectedSchema) {
      return SyncImportResult.rejected(
        'Schema version mismatch: bundle $rawSchema, local $expectedSchema',
      );
    }
    final rawPolicy = '${bundle['policy_version']}';
    if (rawPolicy != kSyncPolicyVersion) {
      return SyncImportResult.rejected(
        'Policy version mismatch: bundle $rawPolicy, local $kSyncPolicyVersion',
      );
    }

    final sourceNode = '${bundle['source_node']}';
    final localId = await _effectiveLocalNodeId(db);
    if (sourceNode == localId) {
      return SyncImportResult.rejected(
        'Self-import refused: bundle originated from this node ($localId)',
      );
    }
    final localNodeRows = await db.query(
      'nodes',
      columns: const ['id'],
      where: 'is_local = 1',
    );
    if (localNodeRows.any((r) => r['id'] == sourceNode)) {
      return SyncImportResult.rejected(
        'Self-import refused: $sourceNode is a local node',
      );
    }

    await _ensureAppliedTable(db);

    final outcomes = <SyncEventOutcome>[];
    final now = DateTime.now().toIso8601String();
    var applied = 0;
    var skipped = 0;

    for (final raw in rawEvents) {
      final event = raw as Map;
      final eventId = event['id'] as String;

      final seen = await db.query(
        'applied_sync_events',
        columns: const ['id'],
        where: 'id = ?',
        whereArgs: [eventId],
        limit: 1,
      );
      if (seen.isNotEmpty) {
        outcomes.add(
          SyncEventOutcome(
            eventId,
            'skipped_duplicate',
            'Already applied on this node',
          ),
        );
        skipped++;
        continue;
      }

      final entity = event['entity'] as String;
      final table = _entityTables[entity];
      if (table == null) {
        outcomes.add(
          SyncEventOutcome(
            eventId,
            'skipped_unknown_entity',
            'No local table maps to entity "$entity"',
          ),
        );
        skipped++;
        continue;
      }

      final entityId = event['entity_id'] as String;
      final entityRows = await db.query(
        table,
        columns: const ['updated_at'],
        where: 'id = ?',
        whereArgs: [entityId],
        limit: 1,
      );
      if (entityRows.isNotEmpty) {
        final localUpdated = DateTime.tryParse(
          '${entityRows.first['updated_at'] ?? ''}',
        );
        final incoming = DateTime.tryParse('${event['created_at'] ?? ''}');
        if (localUpdated != null &&
            incoming != null &&
            localUpdated.isAfter(incoming)) {
          outcomes.add(
            SyncEventOutcome(
              eventId,
              'skipped_conflict',
              'Local row is newer ($localUpdated > $incoming); advisory only',
            ),
          );
          skipped++;
          continue;
        }
      }

      final inserted = await db.insert('applied_sync_events', <String, dynamic>{
        'id': eventId,
        'source_node': sourceNode,
        'applied_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      if (inserted == 0) {
        outcomes.add(
          SyncEventOutcome(
            eventId,
            'skipped_duplicate',
            'Receipt already exists for this event',
          ),
        );
        skipped++;
        continue;
      }
      outcomes.add(
        SyncEventOutcome(eventId, 'applied', 'Received from $sourceNode'),
      );
      applied++;
    }

    await db.update(
      'nodes',
      <String, dynamic>{'last_synced_at': now, 'updated_at': now},
      where: 'id = ?',
      whereArgs: [localId],
    );

    return SyncImportResult(
      accepted: true,
      sourceNode: sourceNode,
      applied: applied,
      skipped: skipped,
      outcomes: List<SyncEventOutcome>.unmodifiable(outcomes),
    );
  }
}
