import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/p2p_session/domain/entities/guest_invite_link.dart';
import 'package:amitas/features/p2p_session/domain/repositories/p2p_host_session_repository.dart';
import 'package:amitas/features/p2p_session/presentation/cubit/p2p_host_state.dart';
import 'package:test/test.dart';

void main() {
  final sampleBill = Bill(
    id: 'b_health',
    title: 'Bar Prueba',
    createdAt: DateTime.utc(2026, 12, 22),
    items: const [
      BillItem(id: 'i_1', name: 'Caña', totalPrice: Money.fromCents(250)),
    ],
  );
  final sampleLink = GuestInviteLink(
    uri: Uri.parse('https://pelayolt.github.io/Amitas/#room=r1&key=k1&data=d'),
    roomId: 'r1',
    secretKey: 'k1',
    compressedData: 'd',
    rawJsonBytes: 50,
    compressedBytes: 30,
  );

  group('P2pHostState.healthStatus (real traffic-light truthfulness)', () {
    test('reports inactive (red) before starting and offline (red) on error',
        () {
      expect(const P2pHostInactive().healthStatus, P2pHealthStatus.inactive);
      expect(
        const P2pHostError(
          P2pFailure(message: 'Error', code: 'err'),
        ).healthStatus,
        P2pHealthStatus.offline,
      );
    });

    test('reports connecting (yellow) while starting or reconnecting', () {
      expect(
        P2pHostStarting(inviteLink: sampleLink, baseUrl: 'https://example.com')
            .healthStatus,
        P2pHealthStatus.connecting,
      );
      expect(
        P2pHostActive(
          snapshot: P2pHostSessionSnapshot(
            inviteLink: sampleLink,
            bill: sampleBill,
            connectedPublicIds: const {},
            connectedRelayCount: 2,
            isReconnecting: true,
          ),
          baseUrl: 'https://example.com',
        ).healthStatus,
        P2pHealthStatus.connecting,
      );
    });

    test(
        'reports offline (red) when active with 0 relays AND 0 connected '
        'guests, and live (green) ONLY when relays > 0 or guests > 0', () {
      final zeroRelaysZeroGuests = P2pHostActive(
        snapshot: P2pHostSessionSnapshot(
          inviteLink: sampleLink,
          bill: sampleBill,
          connectedPublicIds: const {},
          connectedRelayCount: 0,
        ),
        baseUrl: 'https://example.com',
      );
      expect(zeroRelaysZeroGuests.healthStatus, P2pHealthStatus.offline);

      final relaysReady = P2pHostActive(
        snapshot: P2pHostSessionSnapshot(
          inviteLink: sampleLink,
          bill: sampleBill,
          connectedPublicIds: const {},
          connectedRelayCount: 3,
        ),
        baseUrl: 'https://example.com',
      );
      expect(relaysReady.healthStatus, P2pHealthStatus.live);

      final directGuestEvenIfRelaysClosed = P2pHostActive(
        snapshot: P2pHostSessionSnapshot(
          inviteLink: sampleLink,
          bill: sampleBill,
          connectedPublicIds: const {'p_2'},
          connectedRelayCount: 0,
        ),
        baseUrl: 'https://example.com',
      );
      expect(directGuestEvenIfRelaysClosed.healthStatus, P2pHealthStatus.live);
    });
  });
}
