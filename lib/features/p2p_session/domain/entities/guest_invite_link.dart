import 'package:amitas/features/p2p_session/domain/entities/stateless_bill_payload.dart';
import 'package:meta/meta.dart';

/// Represents a generated stateless guest invite link & QR payload.
///
/// All sensitive room credentials (`key`) and receipt data (`data`) live
/// exclusively in the URL fragment (`#...`), which browsers never transmit to
/// any HTTP server.
@immutable
final class GuestInviteLink {
  /// Creates a [GuestInviteLink].
  const GuestInviteLink({
    required this.roomId,
    required this.secretKey,
    required this.compressedData,
    required this.uri,
    required this.rawJsonBytes,
    required this.compressedBytes,
  });

  /// Short URL-safe identifier of the collaborative table room.
  final String roomId;

  /// Base64URL-encoded 256-bit symmetric room key for Phase 5 Nostr signaling.
  final String secretKey;

  /// GZip + Base64URL compressed receipt JSON embedded in `#data=`.
  final String compressedData;

  /// Complete shareable URL (`https://.../#room=...&key=...&data=...`).
  final Uri uri;

  /// Uncompressed UTF-8 JSON payload size in bytes.
  final int rawJsonBytes;

  /// Compressed binary payload size in bytes before Base64URL encoding.
  final int compressedBytes;

  /// Full URL string ready for QR rendering or WhatsApp sharing.
  String get urlString => uri.toString();

  /// Whether the full URL stays comfortably compact for fast QR scanning in
  /// dim restaurant lighting (recommended threshold <= 1,800 characters).
  bool get isQrCompact => urlString.length <= 1800;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GuestInviteLink &&
        other.roomId == roomId &&
        other.secretKey == secretKey &&
        other.compressedData == compressedData &&
        other.uri == uri &&
        other.rawJsonBytes == rawJsonBytes &&
        other.compressedBytes == compressedBytes;
  }

  @override
  int get hashCode => Object.hash(
        roomId,
        secretKey,
        compressedData,
        uri,
        rawJsonBytes,
        compressedBytes,
      );

  @override
  String toString() =>
      'GuestInviteLink(room: $roomId, chars: ${urlString.length})';
}

/// Decoded components extracted from a `#room=...&key=...&data=...` guest URL.
@immutable
final class DecodedGuestInvite {
  /// Creates a [DecodedGuestInvite].
  const DecodedGuestInvite({
    required this.roomId,
    required this.secretKey,
    required this.payload,
  });

  /// Room identifier from `#room=`.
  final String roomId;

  /// Base64URL room secret key from `#key=`.
  final String secretKey;

  /// Decoded stateless bill payload from `#data=`.
  final StatelessBillPayload payload;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DecodedGuestInvite &&
        other.roomId == roomId &&
        other.secretKey == secretKey &&
        other.payload == payload;
  }

  @override
  int get hashCode => Object.hash(roomId, secretKey, payload);
}
