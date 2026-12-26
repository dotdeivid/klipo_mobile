/// JSON key of a clip's color filter, written into the clip's map; absent
/// means no filter.
abstract final class ClipFilterCodec {
  static Map<String, Object?> encode(String? filter) => {'filter': ?filter};

  static String? decode(Map<String, Object?> json) => json['filter'] as String?;
}
