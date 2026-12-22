import 'dart:convert';
import 'dart:math';

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/p2p_session/domain/entities/guest_invite_link.dart';
import 'package:amitas/features/p2p_session/domain/entities/stateless_bill_payload.dart';
import 'package:amitas/features/p2p_session/domain/services/payload_compressor.dart';

/// Generates a zero-server shareable invite URL and QR payload embedding the
/// compressed bill state exclusively inside the URL `#` fragment.
///
/// Format:
/// `https://<host>/<path>/#room=<ROOM_ID>&key=<SECRET_KEY>&data=<COMPRESSED>`
final class GenerateGuestInviteLinkUseCase {
  /// Creates a [GenerateGuestInviteLinkUseCase].
  GenerateGuestInviteLinkUseCase({
    required PayloadCompressor compressor,
    Random? secureRandom,
  })  : _compressor = compressor,
        _random = secureRandom ?? Random.secure();

  /// Default static GitHub Pages URL for `/web_guest` (configurable by user).
  static const String defaultBaseUrl = 'https://pelayolt.github.io/Amitas/';

  /// Maximum safe URL length for Version 40-L QR codes (~2,953 bytes).
  static const int maxSafeQrUrlLength = 2800;

  final PayloadCompressor _compressor;
  final Random _random;

  /// Encodes [bill] into a [GuestInviteLink] pointing to [baseUrl].
  ///
  /// Optional [roomId] and [secretKey] allow reusing an active collaborative
  /// room when regenerating the QR after editing a dish price.
  Result<GuestInviteLink, Failure> call({
    required Bill bill,
    String baseUrl = defaultBaseUrl,
    String? roomId,
    String? secretKey,
  }) {
    if (bill.items.isEmpty) {
      return const Err(
        ValidationFailure(
          message: 'Añade al menos un artículo antes de generar el QR de mesa.',
          code: 'empty_bill_items',
        ),
      );
    }

    final parsedBase = Uri.tryParse(baseUrl.trim());
    if (parsedBase == null ||
        !parsedBase.hasScheme ||
        (parsedBase.scheme != 'https' && parsedBase.scheme != 'http') ||
        parsedBase.host.isEmpty) {
      return Err(
        ValidationFailure(
          message: 'URL base de GitHub Pages inválida: $baseUrl',
          code: 'invalid_base_url',
        ),
      );
    }

    final payload = StatelessBillPayload.fromBill(bill);
    final jsonText = jsonEncode(payload.toCompactJson());
    final compressedResult = _compressor.compress(jsonText);

    return compressedResult.flatMap((compressed) {
      final candidateRoom = roomId ?? bill.p2pRoomId;
      final candidateKey = secretKey ?? bill.p2pSecretKey;
      final resolvedRoom =
          (candidateRoom != null && candidateRoom.trim().isNotEmpty)
              ? candidateRoom.trim()
              : _generateToken(9); // 12 Base64URL chars (~72 bits entropy)
      final resolvedKey =
          (candidateKey != null && candidateKey.trim().isNotEmpty)
              ? candidateKey.trim()
              : _generateToken(32); // 43 Base64URL chars (256-bit key)

      final fragment = 'room=${Uri.encodeQueryComponent(resolvedRoom)}'
          '&key=${Uri.encodeQueryComponent(resolvedKey)}'
          '&data=${compressed.encoded}';

      final fullUri = parsedBase.replace(fragment: fragment);
      final urlLen = fullUri.toString().length;
      if (urlLen > maxSafeQrUrlLength) {
        return Err(
          P2pFailure(
            message: 'El ticket es demasiado largo para caber en un código QR '
                '($urlLen caracteres). Comparte el enlace o agrupa líneas.',
            code: 'qr_payload_too_large',
          ),
        );
      }

      return Success(
        GuestInviteLink(
          roomId: resolvedRoom,
          secretKey: resolvedKey,
          compressedData: compressed.encoded,
          uri: fullUri,
          rawJsonBytes: compressed.rawBytes,
          compressedBytes: compressed.compressedBytes,
        ),
      );
    });
  }

  String _generateToken(int byteCount) {
    final bytes = List<int>.generate(byteCount, (_) => _random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }
}
