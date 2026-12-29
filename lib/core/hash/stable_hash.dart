import 'dart:convert';

/// A 64-bit FNV-1a hash of [text] as 16 hex digits. Unlike `Object.hash` it
/// is the same on every run, so a cached file is found again, and far less
/// likely to collide for two different inputs.
String stableHash(String text) {
  var hash = 0xcbf29ce484222325;
  for (final unit in utf8.encode(text)) {
    hash = (hash ^ unit) * 0x100000001b3;
  }
  String half(int value) => value.toRadixString(16).padLeft(8, '0');
  return half((hash >>> 32) & 0xffffffff) + half(hash & 0xffffffff);
}
