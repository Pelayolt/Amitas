import 'dart:convert';

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/p2p_session/domain/entities/guest_invite_link.dart';
import 'package:amitas/features/p2p_session/domain/entities/stateless_bill_payload.dart';
import 'package:amitas/features/p2p_session/domain/services/payload_compressor.dart';

/// Parses and decompresses a guest invite URL (`#room=...&key=...&data=...`)
/// back into a typed [DecodedGuestInvite] without throwing exceptions.
final class DecodeGuestInviteLinkUseCase {
  /// Creates a [DecodeGuestInviteLinkUseCase].
  const DecodeGuestInviteLinkUseCase(this._compressor);

  final PayloadCompressor _compressor;

  /// Decodes [url] (or a raw fragment string starting with `room=` / `#room=`).
  Result<DecodedGuestInvite, Failure> call(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      return const Err(
        ValidationFailure(
          message: 'El enlace de la mesa está vacío.',
          code: 'empty_invite_url',
        ),
      );
    }

    String fragment;
    if (trimmed.startsWith('#')) {
      fragment = trimmed.substring(1);
    } else if (trimmed.contains('#')) {
      final parsed = Uri.tryParse(trimmed);
      if (parsed == null) {
        return const Err(
          ValidationFailure(
            message: 'Formato de enlace de mesa inválido.',
            code: 'invalid_invite_url',
          ),
        );
      }
      fragment = parsed.fragment;
    } else {
      fragment = trimmed;
    }

    final params = Uri.splitQueryString(fragment);
    final roomId = params['room']?.trim() ?? '';
    final secretKey = params['key']?.trim() ?? '';
    final encodedData = params['data']?.trim() ?? '';

    if (roomId.isEmpty || secretKey.isEmpty || encodedData.isEmpty) {
      return const Err(
        P2pFailure(
          message: 'Faltan parámetros obligatorios (room, key o data) en el '
              'enlace de la mesa.',
          code: 'missing_invite_params',
        ),
      );
    }

    final decompressed = _compressor.decompress(encodedData);
    return decompressed.flatMap((jsonText) {
      try {
        final decoded = jsonDecode(jsonText);
        if (decoded is! Map<String, Object?>) {
          return const Err(
            P2pFailure(
              message: 'El contenido del enlace no es un ticket válido.',
              code: 'invalid_payload_json',
            ),
          );
        }
        final payload = StatelessBillPayload.fromCompactJson(decoded);
        return Success(
          DecodedGuestInvite(
            roomId: roomId,
            secretKey: secretKey,
            payload: payload,
          ),
        );
      } on Object catch (error) {
        return Err(
          P2pFailure(
            message: 'No se pudo interpretar el ticket del enlace.',
            code: 'payload_decode_failed',
            cause: error,
          ),
        );
      }
    });
  }
}
