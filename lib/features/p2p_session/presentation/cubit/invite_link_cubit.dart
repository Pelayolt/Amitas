import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/p2p_session/domain/usecases/generate_guest_invite_link_use_case.dart';
import 'package:amitas/features/p2p_session/presentation/cubit/invite_link_state.dart';
import 'package:amitas/features/summary_export/domain/repositories/share_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// BLoC Cubit managing stateless QR invite link generation and sharing.
final class InviteLinkCubit extends Cubit<InviteLinkState> {
  /// Creates an [InviteLinkCubit].
  InviteLinkCubit({
    required GenerateGuestInviteLinkUseCase generateInviteLink,
    required ShareRepository shareRepository,
    String initialBaseUrl = GenerateGuestInviteLinkUseCase.defaultBaseUrl,
  })  : _generateInviteLink = generateInviteLink,
        _shareRepository = shareRepository,
        _baseUrl = initialBaseUrl,
        super(const InviteLinkInitial());

  final GenerateGuestInviteLinkUseCase _generateInviteLink;
  final ShareRepository _shareRepository;
  String _baseUrl;

  /// Generates a stateless invite link and QR payload for [bill].
  void generateForBill(
    Bill bill, {
    String? baseUrl,
    String? roomId,
    String? secretKey,
  }) {
    final targetBase = baseUrl?.trim().isNotEmpty ?? false
        ? baseUrl!.trim()
        : _baseUrl;
    final previousLink =
        state is InviteLinkReady ? (state as InviteLinkReady).link : null;

    final result = _generateInviteLink(
      bill: bill,
      baseUrl: targetBase,
      roomId: roomId ?? previousLink?.roomId,
      secretKey: secretKey ?? previousLink?.secretKey,
    );

    switch (result) {
      case Success(:final value):
        _baseUrl = targetBase;
        emit(
          InviteLinkReady(
            link: value,
            baseUrl: targetBase,
          ),
        );
      case Err(:final failure):
        emit(
          InviteLinkError(
            failure: failure,
            baseUrl: targetBase,
          ),
        );
    }
  }

  /// Shares the active table invite URL via the platform share sheet.
  Future<void> shareInviteLink(Bill bill) async {
    final current = state;
    if (current is! InviteLinkReady) return;

    final message = '🍽️ Únete a dividir *${bill.title}* en A Mitas '
        '(sin instalar nada):\n${current.link.urlString}';
    final result = await _shareRepository.shareText(
      text: message,
      subject: 'Invitación a la mesa — ${bill.title}',
    );

    switch (result) {
      case Success():
        emit(
          current.copyWith(
            transientNotice: 'Enlace de mesa listo para enviar.',
            clearTransientError: true,
          ),
        );
      case Err(:final failure):
        emit(
          current.copyWith(
            transientError: failure,
            clearTransientNotice: true,
          ),
        );
    }
  }

  /// Clears transient feedback messages after display.
  void clearTransientFeedback() {
    final current = state;
    if (current is! InviteLinkReady) return;
    emit(
      current.copyWith(
        clearTransientNotice: true,
        clearTransientError: true,
      ),
    );
  }
}
