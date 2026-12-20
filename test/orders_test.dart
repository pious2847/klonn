import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/data/app_database.dart';
import 'test_db_helper.dart';

void main() {
  test('orders: create, status workflow, and allergy decision support', () async {
    final repo = await resetAndSeed();

    final initial = await repo.orderViews();
    expect(initial.length, 7);
    expect(initial.firstWhere((o) => o.id == 'o-1').patientName, 'Kwame Mensah');

    // Create a new order.
    await repo.createOrder(
      patientId: 'p-231',
      name: 'Metformin 500mg PO',
      type: 'medication',
      priority: 'routine',
    );
    var orders = await repo.orderViews();
    expect(orders.length, 8);
    final created = orders.firstWhere((o) => o.name == 'Metformin 500mg PO');
    expect(created.status, 'pending');
    expect(created.patientName, 'Akosua Darko');

    // Status workflow: pending -> in_progress -> completed.
    await repo.setOrderStatus(created.id, 'in_progress');
    orders = await repo.orderViews();
    expect(orders.firstWhere((o) => o.id == created.id).status, 'in_progress');

    await repo.setOrderStatus(created.id, 'completed');
    orders = await repo.orderViews();
    final completed = orders.firstWhere((o) => o.id == created.id);
    expect(completed.status, 'completed');

    // Decision support data: p-102 has a Penicillin allergy recorded.
    final allergies = await repo.allergiesFor('p-102');
    expect(allergies.any((a) => a.substance == 'Penicillin' && a.severity == 'severe'), isTrue);

    // Cancel path.
    await repo.setOrderStatus('o-2', 'cancelled');
    orders = await repo.orderViews();
    expect(orders.firstWhere((o) => o.id == 'o-2').status, 'cancelled');

    await AppDatabase().close();
  });
}
