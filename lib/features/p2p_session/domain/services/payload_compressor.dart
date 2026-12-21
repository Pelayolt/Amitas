import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';

/// Compression metrics alongside the encoded URL-safe string.
final class CompressedPayload {
  /// Creates a [CompressedPayload].
  const CompressedPayload({
    required this.encoded,
    required this.rawBytes,
    required this.compressedBytes,
  });

  /// URL-safe Base64URL string (without padding) suitable for `#data=`.
  final String encoded;

  /// Size in bytes of the UTF-8 input string before compression.
  final int rawBytes;

  /// Size in bytes of the compressed binary buffer before Base64URL encoding.
  final int compressedBytes;
}

/// Domain service contract for compressing and decompressing UTF-8 JSON
/// strings into URL-safe fragments compatible with `/web_guest` JavaScript.
abstract interface class PayloadCompressor {
  /// Compresses a UTF-8 [jsonText] string into a Base64URL-encoded payload.
  Result<CompressedPayload, Failure> compress(String jsonText);

  /// Decompresses a Base64URL-encoded [encoded] payload back to UTF-8 JSON.
  Result<String, Failure> decompress(String encoded);
}
