import 'dart:async';

import 'package:amitas/core/di/service_locator.dart';
import 'package:amitas/core/theme/amitas_widgets.dart';
import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/p2p_session/presentation/cubit/invite_link_cubit.dart';
import 'package:amitas/features/p2p_session/presentation/cubit/invite_link_state.dart';
import 'package:amitas/features/p2p_session/presentation/cubit/p2p_host_cubit.dart';
import 'package:amitas/features/p2p_session/presentation/cubit/p2p_host_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Opens the Apple Wallet–style QR Pass & live P2P management modal sheet.
///
/// The QR card is ALWAYS rendered on crisp warm ivory (`#FFFDF9`) even in Dark
/// mode for infallible scanning in dimly lit restaurants, and houses all live
/// session controls (connected count, reconnect, stop) cleanly inside the sheet
/// so `BillTablePage` stays completely uncluttered.
Future<void> showInviteTableQrSheet(
  BuildContext context, {
  required Bill bill,
  P2pHostCubit? p2pHostCubit,
}) {
  final hostLink = p2pHostCubit?.currentInviteLink;
  final cachedCreds = p2pHostCubit?.credentialsForBill(bill.id);
  final roomId = hostLink?.roomId ?? cachedCreds?.roomId ?? bill.p2pRoomId;
  final secretKey =
      hostLink?.secretKey ?? cachedCreds?.secretKey ?? bill.p2pSecretKey;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => BlocProvider<InviteLinkCubit>(
      create: (_) => sl<InviteLinkCubit>()
        ..generateForBill(
          bill,
          baseUrl: p2pHostCubit?.baseUrl,
          roomId: roomId,
          secretKey: secretKey,
        ),
      child: _InviteTableQrSheetBody(
        bill: bill,
        p2pHostCubit: p2pHostCubit,
      ),
    ),
  );
}

class _InviteTableQrSheetBody extends StatelessWidget {
  const _InviteTableQrSheetBody({
    required this.bill,
    this.p2pHostCubit,
  });

  final Bill bill;
  final P2pHostCubit? p2pHostCubit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.amitasColors;

    return BlocConsumer<InviteLinkCubit, InviteLinkState>(
      listenWhen: (previous, current) =>
          current is InviteLinkReady &&
          (current.transientNotice != null || current.transientError != null),
      listener: (context, state) {
        if (state is! InviteLinkReady) return;
        final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
        if (state.transientError != null) {
          messenger.showSnackBar(
            SnackBar(
              content: Text(state.transientError!.message),
              backgroundColor: theme.colorScheme.error,
            ),
          );
        } else if (state.transientNotice != null) {
          messenger.showSnackBar(
            SnackBar(content: Text(state.transientNotice!)),
          );
        }
        context.read<InviteLinkCubit>().clearTransientFeedback();
      },
      builder: (context, state) {
        final cubit = context.read<InviteLinkCubit>();

        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const AmitasMark(size: 36),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Invitar a la mesa',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                            ),
                          ),
                          Text(
                            'Sin apps, sin registro y 100 % directo',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Configurar URL de GitHub Pages',
                      style: IconButton.styleFrom(
                        backgroundColor: colors.inset,
                        foregroundColor: colors.ink,
                      ),
                      onPressed: () => _promptBaseUrl(
                        context,
                        cubit,
                        currentUrl: switch (state) {
                          InviteLinkReady(:final baseUrl) => baseUrl,
                          InviteLinkError(:final baseUrl) => baseUrl,
                          InviteLinkInitial() => '',
                        },
                      ),
                      icon: const Icon(Icons.link_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                switch (state) {
                  InviteLinkInitial() => const Padding(
                      padding: EdgeInsets.symmetric(vertical: 40),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  InviteLinkError(:final failure) => Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            color: theme.colorScheme.error,
                            size: 36,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            failure.message,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                  InviteLinkReady(:final link) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Apple Wallet–style QR Pass: always crisp warm ivory
                        // so dark-restaurant scanning works on the first try.
                        Center(
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFCF9F5),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: const Color(0xFFD9CBC0),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withAlpha(24),
                                  blurRadius: 24,
                                  offset: const Offset(0, 10),
                                ),
                              ],
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                QrImageView(
                                  data: link.urlString,
                                  size: 188,
                                  backgroundColor: const Color(0xFFFCF9F5),
                                  eyeStyle: const QrEyeStyle(
                                    eyeShape: QrEyeShape.circle,
                                    color: AppTheme.atlanticInk,
                                  ),
                                  dataModuleStyle: const QrDataModuleStyle(
                                    dataModuleShape: QrDataModuleShape.circle,
                                    color: AppTheme.atlanticInk,
                                  ),
                                  errorCorrectionLevel: link.isQrCompact
                                      ? QrErrorCorrectLevel.M
                                      : QrErrorCorrectLevel.L,
                                ),
                                const SizedBox(height: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEFE5DB),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    'SALA ${link.roomId.toUpperCase()}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.9,
                                      color: AppTheme.atlanticInk,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: () {
                            unawaited(HapticFeedback.lightImpact());
                            unawaited(cubit.shareInviteLink(bill));
                          },
                          icon: const Icon(Icons.ios_share_rounded, size: 20),
                          label: const Text('Compartir enlace (WhatsApp)'),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () async {
                            unawaited(HapticFeedback.selectionClick());
                            await Clipboard.setData(
                              ClipboardData(text: link.urlString),
                            );
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Enlace copiado al portapapeles.',
                                  ),
                                ),
                              );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 18),
                          label: const Text('Copiar enlace completo'),
                        ),
                      ],
                    ),
                },
                if (p2pHostCubit != null) ...[
                  const SizedBox(height: 16),
                  BlocBuilder<P2pHostCubit, P2pHostState>(
                    bloc: p2pHostCubit,
                    builder: (context, hostState) {
                      return _EmbeddedP2pStatusCard(
                        hostState: hostState,
                        onReconnect: () {
                          unawaited(HapticFeedback.lightImpact());
                          unawaited(p2pHostCubit!.handleAppResumed(bill));
                        },
                        onStop: () {
                          unawaited(HapticFeedback.mediumImpact());
                          unawaited(p2pHostCubit!.stopSession());
                          final messenger = ScaffoldMessenger.maybeOf(context);
                          Navigator.of(context).pop();
                          messenger
                            ?..hideCurrentSnackBar()
                            ..showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Mesa colaborativa cerrada · '
                                  'Sigues en modo offline.',
                                ),
                                duration: Duration(seconds: 2),
                              ),
                            );
                        },
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _promptBaseUrl(
    BuildContext context,
    InviteLinkCubit cubit, {
    required String currentUrl,
  }) async {
    final updated = await showDialog<String>(
      context: context,
      builder: (_) => _BaseUrlDialog(initialUrl: currentUrl),
    );
    if (updated != null && updated.trim().isNotEmpty) {
      final hostLink = p2pHostCubit?.currentInviteLink;
      cubit.generateForBill(
        bill,
        baseUrl: updated,
        roomId: hostLink?.roomId,
        secretKey: hostLink?.secretKey,
      );
      await p2pHostCubit?.startSession(bill: bill, baseUrl: updated);
    }
  }
}

class _EmbeddedP2pStatusCard extends StatelessWidget {
  const _EmbeddedP2pStatusCard({
    required this.hostState,
    required this.onReconnect,
    required this.onStop,
  });

  final P2pHostState hostState;
  final VoidCallback onReconnect;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;

    return switch (hostState) {
      P2pHostInactive() => const SizedBox.shrink(),
      P2pHostStarting() => Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          decoration: BoxDecoration(
            color: colors.pendingSoft,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colors.pending.withAlpha(80)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: colors.pending,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Iniciando conexión P2P...',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: colors.pending,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Cerrar mesa colaborativa',
                onPressed: onStop,
                icon: Icon(
                  Icons.power_settings_new_rounded,
                  size: 20,
                  color: colors.vermut,
                ),
              ),
            ],
          ),
        ),
      P2pHostError(:final failure) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.errorContainer,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              Icon(
                Icons.wifi_off_rounded,
                size: 18,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  failure.message,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Cerrar mesa',
                onPressed: onStop,
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ],
          ),
        ),
      P2pHostActive(:final snapshot) => () {
          final health = hostState.healthStatus;
          final errorColor = Theme.of(context).colorScheme.error;
          final dotColor = switch (health) {
            P2pHealthStatus.live => colors.success,
            P2pHealthStatus.connecting => colors.pending,
            P2pHealthStatus.offline || P2pHealthStatus.inactive => errorColor,
          };
          final titleText = switch (health) {
            P2pHealthStatus.connecting => 'Reconectando mesa P2P...',
            P2pHealthStatus.offline =>
              'Sin conexión P2P · Sin señal de relays',
            P2pHealthStatus.live || P2pHealthStatus.inactive =>
              'Mesa en directo · ${snapshot.connectedGuestCount} '
                  '${snapshot.connectedGuestCount == 1
                      ? 'invitado'
                      : 'invitados'}',
          };
          final subtitleText = switch (health) {
            P2pHealthStatus.offline =>
              'Comprueba tu red y pulsa el botón de reconectar',
            P2pHealthStatus.connecting =>
              'Abriendo canales cifrados sin servidor...',
            P2pHealthStatus.live || P2pHealthStatus.inactive =>
              'Conexión directa cifrada sin servidor',
          };
          return Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            decoration: BoxDecoration(
              color: colors.inset,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: dotColor,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titleText,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: colors.ink,
                        ),
                      ),
                      Text(
                        subtitleText,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Reconectar invitados',
                  onPressed: onReconnect,
                  icon: Icon(
                    Icons.refresh_rounded,
                    size: 20,
                    color: colors.ink,
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar mesa colaborativa',
                  onPressed: onStop,
                  icon: Icon(
                    Icons.power_settings_new_rounded,
                    size: 20,
                    color: colors.vermut,
                  ),
                ),
              ],
            ),
          );
        }(),
    };
  }
}

class _BaseUrlDialog extends StatefulWidget {
  const _BaseUrlDialog({required this.initialUrl});

  final String initialUrl;

  @override
  State<_BaseUrlDialog> createState() => _BaseUrlDialogState();
}

class _BaseUrlDialogState extends State<_BaseUrlDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialUrl);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('URL de GitHub Pages'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.url,
        decoration: const InputDecoration(
          labelText: 'URL base de /web_guest',
          hintText: 'https://usuario.github.io/amitas/',
        ),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Actualizar QR'),
        ),
      ],
    );
  }
}
