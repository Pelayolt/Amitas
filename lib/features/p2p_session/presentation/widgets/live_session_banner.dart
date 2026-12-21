import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/p2p_session/presentation/cubit/p2p_host_state.dart';
import 'package:flutter/material.dart';

/// Compact live status bar shown on `BillTablePage` while a Mode 2 WebRTC P2P
/// collaborative host session is active.
class LiveSessionBanner extends StatelessWidget {
  /// Creates a [LiveSessionBanner].
  const LiveSessionBanner({
    required this.state,
    required this.onShowQr,
    required this.onStopSession,
    this.onReconnect,
    super.key,
  });

  /// Active P2P host state.
  final P2pHostState state;

  /// Opens the QR / link sheet.
  final VoidCallback onShowQr;

  /// Triggers manual Nostr + ICE renegotiation beacon.
  final VoidCallback? onReconnect;

  /// Stops the collaborative host session.
  final VoidCallback onStopSession;

  @override
  Widget build(BuildContext context) {
    if (state is P2pHostInactive) return const SizedBox.shrink();

    final theme = Theme.of(context);
    return switch (state) {
      P2pHostInactive() => const SizedBox.shrink(),
      P2pHostStarting() => Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: theme.colorScheme.primaryContainer.withAlpha(110),
          child: const Row(
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 10),
              Text('Abriendo mesa colaborativa P2P...'),
            ],
          ),
        ),
      P2pHostError(:final failure) => Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: theme.colorScheme.errorContainer.withAlpha(140),
          child: Row(
            children: [
              Icon(
                Icons.wifi_off_rounded,
                size: 18,
                color: theme.colorScheme.error,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  failure.message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
              TextButton(
                onPressed: onStopSession,
                child: const Text('Cerrar'),
              ),
            ],
          ),
        ),
      P2pHostActive(:final snapshot) => Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
          decoration: BoxDecoration(
            color: AppTheme.balancedGreen.withAlpha(20),
            border: Border(
              bottom: BorderSide(color: AppTheme.balancedGreen.withAlpha(60)),
            ),
          ),
          child: Row(
            children: [
              Icon(
                snapshot.isReconnecting
                    ? Icons.sync_rounded
                    : Icons.podcasts_rounded,
                size: 18,
                color: AppTheme.balancedGreen,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  snapshot.isReconnecting
                      ? 'Reconectando mesa P2P...'
                      : 'Mesa P2P · ${snapshot.connectedGuestCount} '
                          '${snapshot.connectedGuestCount == 1
                              ? 'invitado'
                              : 'invitados'}'
                          ' · ${snapshot.connectedRelayCount} relays',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: AppTheme.balancedGreen,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (onReconnect != null)
                IconButton(
                  tooltip: 'Reconectar invitados',
                  visualDensity: VisualDensity.compact,
                  onPressed: onReconnect,
                  icon: const Icon(
                    Icons.refresh_rounded,
                    size: 18,
                    color: AppTheme.balancedGreen,
                  ),
                ),
              TextButton(
                onPressed: onShowQr,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: AppTheme.balancedGreen,
                ),
                child: const Text('Ver QR'),
              ),
              IconButton(
                tooltip: 'Cerrar mesa P2P',
                visualDensity: VisualDensity.compact,
                onPressed: onStopSession,
                icon: const Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: AppTheme.balancedGreen,
                ),
              ),
            ],
          ),
        ),
    };
  }
}
