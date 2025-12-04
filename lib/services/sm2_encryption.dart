import 'dart:convert';
import 'dart:typed_data';
import 'dart:math';
import 'package:pointycastle/export.dart';
import 'package:pointycastle/ecc/api.dart' as ecc_api;
import 'package:pointycastle/digests/sm3.dart';
import 'package:sm2cipher/src/sm2Curve.dart';

/// SM2 Encryption utility
/// SM2 is a Chinese elliptic curve cryptographic algorithm
/// 
/// Uses sm2p256v1 curve (not secp256r1)
/// Encryption mode: C1C3C2
/// Output format: hex string with 04 prefix
class SM2Encryption {
  /// SM2 Key Derivation Function (KDF)
  /// Used to derive encryption keys from shared secret
  /// Uses SM3 hash function (Chinese standard, not SHA-256)
  static Uint8List _kdf(Uint8List z, int klen) {
    final digest = SM3Digest();
    int ct = 0x00000001;
    const hashLen = 32; // SM3 output length (same as SHA-256)
    
    final k = Uint8List(klen);
    int offset = 0;
    
    while (offset < klen) {
      final counterBytes = Uint8List(4);
      counterBytes[0] = (ct >> 24) & 0xFF;
      counterBytes[1] = (ct >> 16) & 0xFF;
      counterBytes[2] = (ct >> 8) & 0xFF;
      counterBytes[3] = ct & 0xFF;
      
      final input = Uint8List(z.length + 4);
      input.setRange(0, z.length, z);
      for (int i = 0; i < 4; i++) {
        input[z.length + i] = counterBytes[i];
      }
      
      final hash = digest.process(input);
      final copyLen = (offset + hashLen < klen) ? hashLen : klen - offset;
      for (int i = 0; i < copyLen; i++) {
        k[offset + i] = hash[i];
      }
      
      offset += copyLen;
      ct++;
      
      if (ct > 10000) break; // Safety limit
    }
    
    return k;
  }

  /// Convert BigInt to bytes (big-endian, fixed length)
  static Uint8List _bigIntToBytes(BigInt value, int length) {
    final bytes = Uint8List(length);
    final hex = value.toRadixString(16).padLeft(length * 2, '0');
    for (int i = 0; i < length && i * 2 + 2 <= hex.length; i++) {
      bytes[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return bytes;
  }

  /// Convert ECPoint to bytes (uncompressed format: 04 || X || Y)
  static Uint8List _pointToBytes(ecc_api.ECPoint point) {
    final x = point.x?.toBigInteger();
    final y = point.y?.toBigInteger();
    if (x == null || y == null) {
      throw Exception('Invalid point: x or y is null');
    }
    final xBytes = _bigIntToBytes(x, 32);
    final yBytes = _bigIntToBytes(y, 32);
    final result = Uint8List(1 + 32 + 32);
    result[0] = 0x04; // Uncompressed point indicator
    result.setRange(1, 33, xBytes);
    result.setRange(33, 65, yBytes);
    return result;
  }

  /// Encrypt plaintext using SM2 public key
  /// 
  /// [publicKeyHex] - Public key in uncompressed format (starts with 04)
  ///                   Format: 04 + X coordinate (64 hex chars) + Y coordinate (64 hex chars)
  /// [plaintext] - Text to encrypt (will be UTF-8 encoded)
  /// 
  /// Returns: Encrypted data as hex string (C1C3C2 format with 04 prefix)
  static String encrypt(String publicKeyHex, String plaintext) {
    try {
      // Validate and clean public key
      String cleanKey = publicKeyHex.replaceAll(RegExp(r'\s+'), '');
      if (!cleanKey.startsWith('04')) {
        throw Exception('Public key must be in uncompressed format (starts with 04)');
      }

      // Remove 04 prefix
      String keyData = cleanKey.substring(2);
      
      if (keyData.length < 128) {
        throw Exception('Invalid public key length. Expected 128 hex characters after 04 prefix, got ${keyData.length}');
      }

      // Extract X and Y coordinates
      String xHex = keyData.substring(0, 64);
      String yHex = keyData.substring(64, 128);

      // Convert hex to BigInt
      BigInt x = BigInt.parse(xHex, radix: 16);
      BigInt y = BigInt.parse(yHex, radix: 16);

      // Get SM2 curve (sm2p256v1) - NOT secp256r1!
      final domainParams = ECCurve_sm2();
      final curve = domainParams.curve;
      final G = domainParams.G;
      final n = domainParams.n;

      // Create public key point
      final publicKeyPoint = curve.createPoint(x, y);
      if (publicKeyPoint == null || publicKeyPoint.isInfinity) {
        throw Exception('Invalid public key point');
      }

      // Encode plaintext to UTF-8 bytes
      final plainBytes = utf8.encode(plaintext);
      final klen = plainBytes.length;

      // Generate random k in [1, n-1]
      final random = Random.secure();
      BigInt k;
      do {
        final kBytes = List<int>.generate(32, (_) => random.nextInt(256));
        final kHex = kBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join('');
        k = BigInt.parse(kHex, radix: 16) % (n! - BigInt.one) + BigInt.one;
      } while (k <= BigInt.zero || k >= n!);

      // Calculate C1 = k * G (point on curve)
      final c1Point = G! * k;
      if (c1Point == null || c1Point.isInfinity) {
        throw Exception('Failed to calculate C1 point');
      }
      final c1 = _pointToBytes(c1Point);

      // Calculate shared point = k * publicKey
      final sharedPoint = publicKeyPoint * k;
      if (sharedPoint == null || sharedPoint.isInfinity) {
        throw Exception('Failed to calculate shared point');
      }
      
      // Extract x2 and y2 coordinates for KDF input
      // KDF input must be x2 || y2 (64 bytes), NOT 0x04 || x2 || y2
      final x2 = sharedPoint.x?.toBigInteger();
      final y2 = sharedPoint.y?.toBigInteger();
      if (x2 == null || y2 == null) {
        throw Exception('Invalid shared point coordinates');
      }
      final x2Bytes = _bigIntToBytes(x2, 32);
      final y2Bytes = _bigIntToBytes(y2, 32);
      
      // KDF input: z = x2 || y2 (64 bytes, no 0x04 prefix)
      final z = Uint8List(64);
      z.setRange(0, 32, x2Bytes);
      z.setRange(32, 64, y2Bytes);

      // Derive encryption key using KDF (with SM3)
      final t = _kdf(z, klen);
      
      // Encrypt: C2 = M XOR T
      final c2 = Uint8List(klen);
      for (int i = 0; i < klen; i++) {
        c2[i] = plainBytes[i] ^ t[i];
      }

      // Calculate C3 = SM3(x2 || M || y2)
      // Must use SM3, not SHA-256!
      final digest = SM3Digest();
      // x2Bytes and y2Bytes already computed above
      final c3Input = Uint8List(32 + klen + 32);
      c3Input.setRange(0, 32, x2Bytes);
      c3Input.setRange(32, 32 + klen, plainBytes);
      c3Input.setRange(32 + klen, 32 + klen + 32, y2Bytes);
      final c3 = digest.process(c3Input);

      // SM2 ciphertext format: C1C3C2 (C1 || C3 || C2)
      final ciphertext = Uint8List(c1.length + c3.length + c2.length);
      ciphertext.setRange(0, c1.length, c1);
      ciphertext.setRange(c1.length, c1.length + c3.length, c3);
      ciphertext.setRange(c1.length + c3.length, c1.length + c3.length + c2.length, c2);

      // Convert to hex string (already has 04 prefix from C1)
      return ciphertext.map((b) => b.toRadixString(16).padLeft(2, '0')).join('');
    } catch (e) {
      print("SM2 encryption error: $e");
      throw Exception('SM2 encryption failed: $e');
    }
  }
}
