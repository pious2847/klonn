/// Domain models for the physical hospital. Rooms belong to floors and can be
/// assigned to an organisational unit; beds and equipment live in rooms.
library;

class Building {
  final String id;
  final String code;
  final String name;
  final String? address;
  final String status;

  const Building({
    required this.id,
    required this.code,
    required this.name,
    this.address,
    this.status = 'active',
  });

  factory Building.fromRow(Map<String, Object?> row) => Building(
        id: row['id']! as String,
        code: row['code'] as String,
        name: row['name'] as String,
        address: row['address'] as String?,
        status: row['status'] as String? ?? 'active',
      );
}

class Floor {
  final String id;
  final String buildingId;
  final String code;
  final String name;
  final int level;

  const Floor({
    required this.id,
    required this.buildingId,
    required this.code,
    required this.name,
    required this.level,
  });

  factory Floor.fromRow(Map<String, Object?> row) => Floor(
        id: row['id']! as String,
        buildingId: row['building_id']! as String,
        code: row['code'] as String,
        name: row['name'] as String,
        level: (row['level'] as int?) ?? 0,
      );
}

class Room {
  final String id;
  final String floorId;
  final String? unitId;
  final String code;
  final String name;
  final String roomType;
  final String status;

  const Room({
    required this.id,
    required this.floorId,
    this.unitId,
    required this.code,
    required this.name,
    required this.roomType,
    required this.status,
  });

  factory Room.fromRow(Map<String, Object?> row) => Room(
        id: row['id']! as String,
        floorId: row['floor_id']! as String,
        unitId: row['unit_id'] as String?,
        code: row['code'] as String,
        name: row['name'] as String,
        roomType: row['room_type'] as String? ?? 'ward',
        status: row['status'] as String? ?? 'ready',
      );
}

class MedicalEquipment {
  final String id;
  final String? roomId;
  final String? unitId;
  final String assetId;
  final String name;
  final String category;
  final String status;
  final String? nextMaintenance;

  const MedicalEquipment({
    required this.id,
    this.roomId,
    this.unitId,
    required this.assetId,
    required this.name,
    required this.category,
    required this.status,
    this.nextMaintenance,
  });

  factory MedicalEquipment.fromRow(Map<String, Object?> row) => MedicalEquipment(
        id: row['id']! as String,
        roomId: row['room_id'] as String?,
        unitId: row['unit_id'] as String?,
        assetId: row['asset_id'] as String,
        name: row['name'] as String,
        category: row['category'] as String? ?? 'medical',
        status: row['status'] as String? ?? 'operational',
        nextMaintenance: row['next_maintenance'] as String?,
      );
}

class MaintenanceRequest {
  final String id;
  final String? equipmentId;
  final String? roomId;
  final String title;
  final String priority;
  final String status;
  final String? assignedTo;

  const MaintenanceRequest({
    required this.id,
    this.equipmentId,
    this.roomId,
    required this.title,
    required this.priority,
    required this.status,
    this.assignedTo,
  });

  factory MaintenanceRequest.fromRow(Map<String, Object?> row) => MaintenanceRequest(
        id: row['id']! as String,
        equipmentId: row['equipment_id'] as String?,
        roomId: row['room_id'] as String?,
        title: row['title'] as String,
        priority: row['priority'] as String? ?? 'routine',
        status: row['status'] as String? ?? 'open',
        assignedTo: row['assigned_to'] as String?,
      );
}

/// The bed readiness states. Discharge does not make a bed immediately
/// available — it must pass through cleaning and inspection.
class BedReadiness {
  static const available = 'free';
  static const occupied = 'occupied';
  static const awaitingCleaning = 'awaiting_cleaning';
  static const cleaning = 'cleaning';
  static const inspected = 'inspected';
  static const ready = 'free';
  static const outOfService = 'out_of_service';

  static const List<String> flow = [
    occupied,
    awaitingCleaning,
    cleaning,
    inspected,
    ready,
  ];

  static String label(String status) => switch (status) {
        available => 'Available',
        occupied => 'Occupied',
        awaitingCleaning => 'Awaiting cleaning',
        cleaning => 'Cleaning in progress',
        inspected => 'Inspected',
        outOfService => 'Out of service',
        _ => status,
      };

  static bool canAdvance(String status) =>
      status != occupied &&
      flow.contains(status) &&
      flow.indexOf(status) < flow.length - 1;

  static String next(String status) => flow[flow.indexOf(status) + 1];
}
