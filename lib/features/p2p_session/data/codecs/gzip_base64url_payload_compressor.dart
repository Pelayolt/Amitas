import 'dart:convert';
import 'dart:io';

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/p2p_session/domain/services/payload_compressor.dart';

/// Concrete [PayloadCompressor] using RFC 1952 GZip (level 9) + unpadded
/// Base64URL, 100 % interoperable with the browser native
/// `DecompressionStream('gzip')` API used in `/web_guest`.
final class GzipBase64UrlPayloadCompressor implements PayloadCompressor {
  /// Creates a [GzipBase64UrlPayloadCompressor].
  GzipBase64UrlPayloadCompressor({int level = ZLibOption.maxLevel})
      : _codec = GZipCodec(level: level);

  final GZipCodec _codec;

  @override
  Result<CompressedPayload, Failure> compress(String jsonText) {
    try {
      final rawBytes = utf8.encode(jsonText);
      final compressedBytes = _codec.encode(rawBytes);
      final encoded = base64UrlEncode(compressedBytes).replaceAll('=', '');
      return Success(
        CompressedPayload(
          encoded: encoded,
          rawBytes: rawBytes.length,
          compressedBytes: compressedBytes.length,
        ),
      );
    } on Object catch (error) {
      return Err(
        P2pFailure(
          message: 'Error al comprimir los datos del ticket para el enlace.',
          code: 'payload_compress_failed',
          cause: error,
        ),
      );
    }
  }

  @override
  Result<String, Failure> decompress(String encoded) {
    try {
      final normalized = base64Url.normalize(encoded.trim());
      final compressedBytes = base64Url.decode(normalized);
      final rawBytes = _codec.decode(compressedBytes);
      return Success(utf8.decode(rawBytes));
    } on Object catch (error) {
      return Err(
        P2pFailure(
          message: 'El enlace del ticket está incompleto o dañado.',
          code: 'payload_decompress_failed',
          cause: error,
        ),
      );
    }
  }
}
