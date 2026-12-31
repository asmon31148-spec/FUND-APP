import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Generates random 8-character invite codes and computes SHA-256 hashes.
abstract final class InviteCodeService {
  static const String _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static final Random _random = Random.secure();

  static String generateCode({int length = 8}) {
    final buffer = StringBuffer();
    for (var i = 0; i < length; i++) {
      buffer.write(_alphabet[_random.nextInt(_alphabet.length)]);
    }
    return buffer.toString();
  }

  static String normalize(String code) =>
      code.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  static String hashCodeValue(String code) {
    final normalized = normalize(code);
    return sha256.convert(utf8.encode(normalized)).toString();
  }
}
