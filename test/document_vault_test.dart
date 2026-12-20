import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/data/app_database.dart';
import 'package:klonn/data/app_repository.dart';
import 'package:klonn/security/vault_crypto.dart';

import 'test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppRepository repo;

  setUp(() async {
    repo = await resetAndSeed();
  });

  test('AES-256-GCM round trip rejects tampering and wrong keys', () {
    final salt = VaultCrypto.newSalt();
    final key = VaultCrypto.deriveKey('correct horse battery staple', salt);
    final plaintext = Uint8List.fromList(utf8.encode('Patient discharge summary'));
    final payload = VaultCrypto.encrypt(plaintext, key);

    expect(payload.iv.length, 12);
    expect(payload.ciphertext, isNot(plaintext));
    expect(VaultCrypto.decrypt(payload.ciphertext, key, payload.iv), plaintext);

    final tampered = Uint8List.fromList(payload.ciphertext);
    tampered[0] = tampered[0] ^ 0xFF;
    expect(
      () => VaultCrypto.decrypt(tampered, key, payload.iv),
      throwsA(anything),
    );
    final wrongKey = VaultCrypto.deriveKey('wrong passphrase', salt);
    expect(
      () => VaultCrypto.decrypt(payload.ciphertext, wrongKey, payload.iv),
      throwsA(anything),
    );
  });

  test('key verifier accepts only the derived passphrase', () {
    final salt = VaultCrypto.newSalt();
    final key = VaultCrypto.deriveKey('session-passphrase', salt);
    final verifier = VaultCrypto.makeVerifier(key);

    expect(VaultCrypto.verifyKey(key, verifier), isTrue);
    expect(
      VaultCrypto.verifyKey(
        VaultCrypto.deriveKey('other-passphrase', salt),
        verifier,
      ),
      isFalse,
    );
    expect(VaultCrypto.verifyKey(key, 'not-a-verifier'), isFalse);
  });

  test('configuration and unlock are attributed; failures are audited', () async {
    expect(repo.vaultConfig(), completion(isNull));
    expect(repo.vaultUnlocked, isFalse);

    await repo.configureVault(passphrase: 'facility-vault-1', actor: 'u-doc-a');
    final config = await repo.vaultConfig();
    expect(config, isNotNull);
    expect(config!.algorithm, 'AES-256-GCM');
    expect(config.kdfIterations, VaultCrypto.kdfIterations);
    expect(repo.vaultUnlocked, isTrue);

    repo.lockVault();
    expect(repo.vaultUnlocked, isFalse);
    expect(
      await repo.unlockVault(passphrase: 'wrong', actor: 'u-doc-a'),
      isFalse,
    );
    expect(repo.vaultUnlocked, isFalse);
    expect(
      await repo.unlockVault(
          passphrase: 'facility-vault-1', actor: 'u-doc-a'),
      isTrue,
    );
    expect(repo.vaultUnlocked, isTrue);

    final events = await repo.vaultEvents();
    expect(events.map((e) => e.action), containsAll([
      'vault_configured', 'vault_unlock_failed', 'vault_unlocked',
    ]));
    final audit = await repo.auditEntries(limit: 300);
    expect(audit.any((e) => e.action == 'vault_unlock' && !e.allowed), isTrue);
  });

  test('documents are sealed, readable and quarantined on integrity failure',
      () async {
    await repo.configureVault(passphrase: 'facility-vault-1', actor: 'u-doc-a');
    final bytes = Uint8List.fromList(utf8.encode('Lab report content'));
    final doc = await repo.addVaultDocument(
      patientId: 'p-102',
      title: 'Laboratory report',
      documentType: 'lab_report',
      fileName: 'lab-report.txt',
      mimeType: 'text/plain',
      bytes: bytes,
      actor: 'u-doc-a',
    );

    expect(doc.isEncrypted, isTrue);
    expect(doc.integrityHash, isNotNull);
    expect(doc.algorithm, 'AES-256-GCM');
    expect(await repo.verifyVaultDocument(doc.id, 'u-doc-a'), isTrue);
    expect(await repo.readVaultDocument(doc.id, 'u-doc-a'), bytes);

    // A locked vault blocks decryption only, not clinical work.
    repo.lockVault();
    expect(
      () => repo.readVaultDocument(doc.id, 'u-doc-a'),
      throwsStateError,
    );
    expect((await repo.patients()).isNotEmpty, isTrue);

    expect(
      await repo.unlockVault(passphrase: 'facility-vault-1', actor: 'u-doc-a'),
      isTrue,
    );
    final db = await AppDatabase().database;
    final row = (await db.query(
      'documents', where: 'id = ?', whereArgs: [doc.id], limit: 1,
    )).first;
    final tampered = Uint8List.fromList(row['ciphertext'] as List<int>);
    tampered[0] = tampered[0] ^ 0xFF;
    await db.update(
      'documents',
      {'ciphertext': tampered},
      where: 'id = ?',
      whereArgs: [doc.id],
    );

    expect(await repo.verifyVaultDocument(doc.id, 'u-doc-a'), isFalse);
    final after = (await repo.vaultDocuments(patientId: 'p-102'))
        .firstWhere((d) => d.id == doc.id);
    expect(after.isQuarantined, isTrue);
    expect(
      () => repo.readVaultDocument(doc.id, 'u-doc-a'),
      throwsStateError,
    );
    final events = await repo.vaultEvents(documentId: doc.id);
    expect(events.map((e) => e.action), containsAll([
      'document_sealed', 'document_verified', 'document_opened',
      'document_quarantined',
    ]));
  });
}
