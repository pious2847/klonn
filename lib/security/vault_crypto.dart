import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:encrypt/encrypt.dart' as enc;
import 'package:pointycastle/export.dart' as pc;

/// Local AES-256-GCM document crypto.
///
/// The passphrase is never persisted. A random salt is stored with the vault
/// configuration and PBKDF2-HMAC-SHA256 derives a 256-bit key for the current
/// session only. Losing the passphrase loses access to encrypted documents;
/// it never blocks clinical work or signs a user out.
class VaultCrypto {
  static const int keyBytes = 32;
  static const int saltBytes = 16;
  static const int ivBytes = 12;
  static const int kdfIterations = 210000;
  static const String algorithm = 'AES-256-GCM';

  static final Uint8List _aad = Uint8List.fromList(
    utf8.encode('klonn-document-vault-v1'),
  );
  static final Uint8List _verifierPlaintext = Uint8List.fromList(
    utf8.encode('klonn-vault-v1'),
  );

  static Uint8List newSalt() => Uint8List.fromList(
        enc.SecureRandom(saltBytes).bytes,
      );

  static Uint8List deriveKey(
    String passphrase,
    Uint8List salt, {
    int iterations = kdfIterations,
  }) {
    if (passphrase.isEmpty) throw StateError('A vault passphrase is required');
    final derivator = pc.PBKDF2KeyDerivator(
      pc.HMac(pc.SHA256Digest(), 64),
    )..init(pc.Pbkdf2Parameters(salt, iterations, keyBytes));
    return Uint8List.fromList(derivator.process(utf8.encode(passphrase)));
  }

  static EncryptedPayload encrypt(Uint8List plaintext, Uint8List key) {
    if (key.length != keyBytes) {
      throw StateError('A 256-bit vault key is required');
    }
    final iv = enc.IV.fromSecureRandom(ivBytes);
    final cipher = enc.AES(enc.Key(key), mode: enc.AESMode.gcm);
    final encrypted = cipher.encrypt(
      plaintext,
      iv: iv,
      associatedData: _aad,
    );
    return EncryptedPayload(
      iv: Uint8List.fromList(iv.bytes),
      ciphertext: Uint8List.fromList(encrypted.bytes),
      digest: crypto.sha256.convert(plaintext).toString(),
    );
  }

  static Uint8List decrypt(
    Uint8List ciphertext,
    Uint8List key,
    Uint8List iv,
  ) {
    if (key.length != keyBytes) {
      throw StateError('A 256-bit vault key is required');
    }
    if (iv.length != ivBytes) {
      throw StateError('A 12-byte GCM nonce is required');
    }
    final cipher = enc.AES(enc.Key(key), mode: enc.AESMode.gcm);
    return cipher.decrypt(
      enc.Encrypted(ciphertext),
      iv: enc.IV(iv),
      associatedData: _aad,
    );
  }

  static String makeVerifier(Uint8List key) {
    final payload = encrypt(_verifierPlaintext, key);
    return '${base64.encode(payload.iv)}.${base64.encode(payload.ciphertext)}';
  }

  static bool verifyKey(Uint8List key, String encodedVerifier) {
    try {
      final parts = encodedVerifier.split('.');
      if (parts.length != 2) return false;
      final iv = base64.decode(parts.first);
      final ciphertext = base64.decode(parts.last);
      final plain = decrypt(ciphertext, key, iv);
      if (plain.length != _verifierPlaintext.length) return false;
      for (var i = 0; i < _verifierPlaintext.length; i++) {
        if (plain[i] != _verifierPlaintext[i]) return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}

class EncryptedPayload {
  final Uint8List iv;
  final Uint8List ciphertext;
  final String digest;

  const EncryptedPayload({
    required this.iv,
    required this.ciphertext,
    required this.digest,
  });
}
