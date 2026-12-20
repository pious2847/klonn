import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/domain/models.dart';
import 'package:klonn/features/vault/document_vault_screen.dart';

import 'test_db_helper.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(
      () async => await Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump();
  }
}

TextField _fieldWithLabel(WidgetTester tester, String label) {
  return tester.widget<TextField>(
    find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == label,
    ),
  );
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  testWidgets('configures the vault and seals a local document', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final repo = (await tester.runAsync(resetAndSeed))!;
    final tempDir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('klonn-vault-test'),
    ))!;
    addTearDown(() async {
      await tester.runAsync(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
    });
    final file = File('${tempDir.path}${Platform.pathSeparator}note.txt');
    await tester.runAsync(() => file.writeAsString('Clinical note for the vault'));

    final toasts = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DocumentVaultScreen(
              repo: repo,
              onToast: toasts.add,
              onOpenChart: (_) {},
              actorId: 'u-doc-a',
              canWrite: (_) => true,
            ),
          ),
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('Document vault'), findsOneWidget);
    expect(find.text('locked'), findsOneWidget);

    await tester.tap(find.text('Unlock').first);
    await _settle(tester);
    _fieldWithLabel(tester, 'Passphrase').controller!.text = 'test-passphrase';
    _fieldWithLabel(tester, 'Confirm passphrase').controller!.text =
        'test-passphrase';
    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Configure'),
    ));
    await _settle(tester);

    expect(toasts, contains('Vault configured and unlocked for this session'));
    expect(repo.vaultUnlocked, isTrue);

    await tester.tap(find.text('Add document'));
    await _settle(tester);
    final dropdown = tester.widget<DropdownButton<Patient?>>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('vault-patient-new')),
        matching: find.byType(DropdownButton<Patient?>),
      ),
    );
    final patient = dropdown.items!
        .firstWhere((item) => item.value?.id == 'p-102')
        .value!;
    tester.widget<DropdownButtonFormField<Patient?>>(
      find.byKey(const ValueKey<String>('vault-patient-new')),
    ).onChanged!(patient);
    await _settle(tester);

    _fieldWithLabel(tester, 'Title').controller!.text = 'Sealed note';
    _fieldWithLabel(tester, 'Local file path').controller!.text = file.path;
    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Seal document'),
    ));
    await _settle(tester);

    expect(toasts, contains('Document sealed in the vault'));
    final docs = (await tester.runAsync(
      () => repo.vaultDocuments(patientId: 'p-102'),
    ))!;
    final sealed = docs.where((d) => d.title == 'Sealed note').toList();
    expect(sealed, hasLength(1));
    expect(sealed.first.isEncrypted, isTrue);
    expect(sealed.first.vaultStatus, 'sealed');
  });
}
