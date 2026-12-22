import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_adjustment.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/domain/entities/participant.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/by_item_split_strategy.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/split_strategy.dart';
import 'package:amitas/features/bill_splitter/domain/usecases/calculate_bill_split_use_case.dart';
import 'package:amitas/features/bill_splitter/domain/usecases/distribute_unassigned_items_use_case.dart';
import 'package:amitas/features/bill_splitter/domain/usecases/set_item_claim_use_case.dart';
import 'package:amitas/features/bill_splitter/presentation/cubit/bill_splitter_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// BLoC Cubit driving the tactile table screen with strict UDF state updates.
///
/// Delegates all financial calculations and business rules to pure Dart domain
/// use cases so Flutter widgets remain 100 % free of calculation logic.
final class BillSplitterCubit extends Cubit<BillSplitterState> {
  /// Creates a [BillSplitterCubit].
  BillSplitterCubit({
    CalculateBillSplitUseCase calculateBillSplit =
        const CalculateBillSplitUseCase(),
    SetItemClaimUseCase setItemClaim = const SetItemClaimUseCase(),
    DistributeUnassignedItemsUseCase distributeUnassigned =
        const DistributeUnassignedItemsUseCase(),
    SplitStrategy initialStrategy = const ByItemSplitStrategy(),
  })  : _calculateBillSplit = calculateBillSplit,
        _setItemClaim = setItemClaim,
        _distributeUnassigned = distributeUnassigned,
        _initialStrategy = initialStrategy,
        super(const BillSplitterEmpty());

  final CalculateBillSplitUseCase _calculateBillSplit;
  final SetItemClaimUseCase _setItemClaim;
  final DistributeUnassignedItemsUseCase _distributeUnassigned;
  final SplitStrategy _initialStrategy;

  /// Loads [bill] into the tactile table and computes its exact split summary.
  void loadBill(Bill bill, {SplitStrategy? strategy}) {
    final chosenStrategy = strategy ?? _initialStrategy;
    final result = _calculateBillSplit(bill, strategy: chosenStrategy);
    switch (result) {
      case Success(:final value):
        final activeId =
            bill.participants.isNotEmpty ? bill.participants.first.id : null;
        emit(
          BillSplitterActive(
            bill: bill,
            summary: value,
            strategy: chosenStrategy,
            activeParticipantId: activeId,
          ),
        );
      case Err(:final failure):
        final current = state;
        if (current is BillSplitterActive) {
          emit(
            current.copyWith(
              transientError: failure,
              clearTransientNotice: true,
            ),
          );
        }
    }
  }

  /// Merges an authoritative [remoteBill] emitted by the P2P Host engine
  /// (e.g. a guest joined or tapped a dish) while preserving the Host's active
  /// selection and split strategy.
  void applyRemoteBill(Bill remoteBill) {
    final current = _requireActive();
    if (current == null || current.bill == remoteBill) return;
    final keepActive = current.activeParticipantId != null &&
        remoteBill.findParticipantById(current.activeParticipantId!) != null;
    _recalculateAndEmit(
      current,
      remoteBill,
      activeParticipantId: keepActive ? current.activeParticipantId : null,
      clearActiveParticipant: !keepActive,
    );
  }

  /// Attaches stable P2P room credentials to the active bill so saving and
  /// reloading it from offline history always reuses the same invite link.
  void attachP2pCredentials({
    required String roomId,
    required String secretKey,
  }) {
    final current = _requireActive();
    if (current == null) return;
    if (current.bill.p2pRoomId == roomId &&
        current.bill.p2pSecretKey == secretKey) {
      return;
    }
    emit(
      current.copyWith(
        bill: current.bill.copyWith(
          p2pRoomId: roomId,
          p2pSecretKey: secretKey,
        ),
      ),
    );
  }

  /// Selects or deselects a diner for 1-thumb quick dish assignment.
  void selectParticipant(String? participantId) {
    final current = _requireActive();
    if (current == null) return;
    if (participantId == null ||
        current.activeParticipantId == participantId) {
      emit(
        current.copyWith(
          clearActiveParticipant: true,
          clearTransientError: true,
          clearTransientNotice: true,
        ),
      );
      return;
    }
    emit(
      current.copyWith(
        activeParticipantId: participantId,
        clearTransientError: true,
        clearTransientNotice: true,
      ),
    );
  }

  /// Adds a quick diner (name + next distinct palette color) without sign-up.
  void addParticipant(String rawName) {
    final current = _requireActive();
    if (current == null) return;
    if (current.bill.isLocked) {
      _emitError(current, const DomainFailure.billLocked());
      return;
    }

    final cleanName = rawName.trim();
    if (cleanName.isEmpty) return;

    final nextId = _nextParticipantId(current.bill.participants);
    final nextColor = _nextColorIndex(current.bill.participants);
    final participant = Participant(
      id: nextId,
      name: cleanName,
      colorIndex: nextColor,
      isHost: current.bill.participants.isEmpty,
    );

    final updatedBill = current.bill.copyWith(
      participants: [...current.bill.participants, participant],
    );
    _recalculateAndEmit(
      current,
      updatedBill,
      activeParticipantId: participant.id,
    );
  }

  /// Removes a diner and all of their claims from the table (Host superpower).
  void removeParticipant(String participantId) {
    final current = _requireActive();
    if (current == null) return;
    if (current.bill.isLocked) {
      _emitError(current, const DomainFailure.billLocked());
      return;
    }

    final participants = current.bill.participants
        .where((p) => p.id != participantId)
        .toList();
    final claims = current.bill.claims
        .where((c) => c.participantId != participantId)
        .toList();

    final updatedBill = current.bill.copyWith(
      participants: participants,
      claims: claims,
    );
    final nextActive = current.activeParticipantId == participantId
        ? (participants.isNotEmpty ? participants.first.id : null)
        : current.activeParticipantId;

    _recalculateAndEmit(
      current,
      updatedBill,
      activeParticipantId: nextActive,
      clearActiveParticipant: nextActive == null,
    );
  }

  /// Handles a 1-thumb tap on [itemId] for the currently active participant.
  ///
  /// - On `shared` items: assigns (`selected: true`) or removes (`false`).
  /// - On `perUnit` grouped items (`quantity > 1`): adds 1 unit while units
  ///   remain available; once full, tapping clears the active diner's units.
  void tapItemForActiveParticipant(String itemId) {
    final current = _requireActive();
    if (current == null) return;
    if (current.bill.isLocked) {
      _emitError(current, const DomainFailure.billLocked());
      return;
    }

    final activeId = current.activeParticipantId;
    if (activeId == null) return;

    final item = current.bill.findItemById(itemId);
    if (item == null) return;

    final existingShares = current.bill.sharesFor(
      itemId: itemId,
      participantId: activeId,
    );

    if (item.allocationMode == ItemAllocationMode.perUnit &&
        item.quantity > 1) {
      final totalClaimed = current.bill
          .claimsForItem(itemId)
          .fold<int>(0, (sum, c) => sum + c.shares);
      final remaining = item.quantity - totalClaimed;
      if (remaining > 0) {
        setItemClaim(
          itemId: itemId,
          participantId: activeId,
          selected: true,
          shares: existingShares + 1,
        );
      } else if (existingShares > 0) {
        setItemClaim(
          itemId: itemId,
          participantId: activeId,
          selected: false,
        );
      } else {
        _emitError(
          current,
          ValidationFailure(
            message: 'Todas las unidades de "${item.name}" ya están asignadas. '
                'Toca el icono de reparto para ajustarlas.',
            code: 'exceeds_item_quantity',
          ),
        );
      }
      return;
    }

    setItemClaim(
      itemId: itemId,
      participantId: activeId,
      selected: existingShares == 0,
    );
  }

  /// Declaratively sets a participant's exact claim on [itemId].
  void setItemClaim({
    required String itemId,
    required String participantId,
    required bool selected,
    int shares = 1,
  }) {
    final current = _requireActive();
    if (current == null) return;

    final claimResult = _setItemClaim(
      bill: current.bill,
      itemId: itemId,
      participantId: participantId,
      selected: selected,
      shares: shares,
    );

    switch (claimResult) {
      case Success(:final value):
        _recalculateAndEmit(current, value);
      case Err(:final failure):
        _emitError(current, failure);
    }
  }

  /// Host superpower: edits an item's name, price, quantity, or allocation mode
  /// live on the table.
  void updateItem(BillItem updatedItem) {
    final current = _requireActive();
    if (current == null) return;
    if (current.bill.isLocked) {
      _emitError(current, const DomainFailure.billLocked());
      return;
    }

    final updatedItems = [
      for (final item in current.bill.items)
        if (item.id == updatedItem.id) updatedItem else item,
    ];

    // If quantity shrank below existing perUnit claims, switch to shared so
    // existing claims stay valid rather than failing unexpectedly.
    var claims = current.bill.claims;
    if (updatedItem.allocationMode == ItemAllocationMode.perUnit &&
        updatedItem.quantity > 1) {
      final totalClaimed = current.bill
          .claimsForItem(updatedItem.id)
          .fold<int>(0, (sum, c) => sum + c.shares);
      if (totalClaimed > updatedItem.quantity) {
        claims = claims.where((c) => c.itemId != updatedItem.id).toList();
      }
    }

    _recalculateAndEmit(
      current,
      current.bill.copyWith(items: updatedItems, claims: claims),
    );
  }

  /// Adds a new line item directly on the table.
  void addItem({
    required String name,
    required Money totalPrice,
    int quantity = 1,
    ItemAllocationMode? allocationMode,
  }) {
    final current = _requireActive();
    if (current == null) return;
    if (current.bill.isLocked) {
      _emitError(current, const DomainFailure.billLocked());
      return;
    }

    final cleanName = name.trim();
    if (cleanName.isEmpty || totalPrice.isNegative || quantity < 1) return;

    final nextId = _nextItemId(current.bill.items);
    final newItem = BillItem(
      id: nextId,
      name: cleanName,
      totalPrice: totalPrice,
      quantity: quantity,
      allocationMode: allocationMode,
    );
    _recalculateAndEmit(
      current,
      current.bill.copyWith(items: [...current.bill.items, newItem]),
    );
  }

  /// Removes a line item and its claims directly from the table.
  void removeItem(String itemId) {
    final current = _requireActive();
    if (current == null) return;
    if (current.bill.isLocked) {
      _emitError(current, const DomainFailure.billLocked());
      return;
    }

    final items = current.bill.items.where((i) => i.id != itemId).toList();
    final claims =
        current.bill.claims.where((c) => c.itemId != itemId).toList();
    _recalculateAndEmit(
      current,
      current.bill.copyWith(items: items, claims: claims),
    );
  }

  /// Switches the active [SplitStrategy] (e.g. `ByItem` vs. `Equal`).
  void setStrategy(SplitStrategy strategy) {
    final current = _requireActive();
    if (current == null) return;
    _recalculateAndEmit(current, current.bill, strategy: strategy);
  }

  /// Sets a percentage tip (`0` clears the tip).
  void setTipPercent(int percent) {
    final current = _requireActive();
    if (current == null) return;
    if (current.bill.isLocked) {
      _emitError(current, const DomainFailure.billLocked());
      return;
    }

    final updatedBill = percent <= 0
        ? current.bill.copyWith(clearTip: true)
        : current.bill.copyWith(
            tip: PercentageAdjustment.tipPercent(percent),
          );
    _recalculateAndEmit(current, updatedBill);
  }

  /// Sets a fixed-amount tip (`null` or zero clears the tip).
  void setFixedTip(Money? amount) {
    final current = _requireActive();
    if (current == null) return;
    if (current.bill.isLocked) {
      _emitError(current, const DomainFailure.billLocked());
      return;
    }

    final updatedBill = (amount == null || amount.isZero)
        ? current.bill.copyWith(clearTip: true)
        : current.bill.copyWith(
            tip: FixedAmountAdjustment.tip(amount: amount),
          );
    _recalculateAndEmit(current, updatedBill);
  }

  /// Sets a percentage discount (`0` clears the discount).
  void setDiscountPercent(int percent) {
    final current = _requireActive();
    if (current == null) return;
    if (current.bill.isLocked) {
      _emitError(current, const DomainFailure.billLocked());
      return;
    }

    final updatedBill = percent <= 0
        ? current.bill.copyWith(clearDiscount: true)
        : current.bill.copyWith(
            discount: PercentageAdjustment.discountPercent(percent),
          );
    _recalculateAndEmit(current, updatedBill);
  }

  /// Sets a fixed-amount discount (`null` or zero clears the discount).
  void setFixedDiscount(Money? amount) {
    final current = _requireActive();
    if (current == null) return;
    if (current.bill.isLocked) {
      _emitError(current, const DomainFailure.billLocked());
      return;
    }

    final updatedBill = (amount == null || amount.isZero)
        ? current.bill.copyWith(clearDiscount: true)
        : current.bill.copyWith(
            discount: FixedAmountAdjustment.discount(amount: amount),
          );
    _recalculateAndEmit(current, updatedBill);
  }

  /// Host superpower: distributes all orphan items/units evenly across the
  /// entire table in one tap.
  void distributeUnassignedItems() {
    final current = _requireActive();
    if (current == null) return;

    final result = _distributeUnassigned(current.bill);
    switch (result) {
      case Success(:final value):
        _recalculateAndEmit(
          current,
          value,
          notice: 'Artículos pendientes repartidos entre toda la mesa.',
        );
      case Err(:final failure):
        _emitError(current, failure);
    }
  }

  /// Host superpower: locks or unlocks the bill to freeze final settlement
  /// amounts while diners pay.
  void toggleLock() {
    final current = _requireActive();
    if (current == null) return;
    final nextLocked = !current.bill.isLocked;
    final updatedBill = current.bill.copyWith(isLocked: nextLocked);
    _recalculateAndEmit(
      current,
      updatedBill,
      notice: nextLocked
          ? 'Cuenta bloqueada. Los importes finales quedan congelados.'
          : 'Cuenta desbloqueada para editar.',
    );
  }

  /// Updates the bill title directly from the table screen.
  void updateTitle(String rawTitle) {
    final current = _requireActive();
    if (current == null) return;
    if (current.bill.isLocked) {
      _emitError(current, const DomainFailure.billLocked());
      return;
    }
    final clean = rawTitle.trim();
    if (clean.isEmpty) return;
    _recalculateAndEmit(current, current.bill.copyWith(title: clean));
  }

  /// Clears transient snackbar messages after the UI displays them.
  void clearTransientFeedback() {
    final current = _requireActive();
    if (current == null) return;
    emit(
      current.copyWith(
        clearTransientError: true,
        clearTransientNotice: true,
      ),
    );
  }

  BillSplitterActive? _requireActive() {
    final current = state;
    return current is BillSplitterActive ? current : null;
  }

  void _recalculateAndEmit(
    BillSplitterActive current,
    Bill updatedBill, {
    SplitStrategy? strategy,
    String? activeParticipantId,
    bool clearActiveParticipant = false,
    String? notice,
  }) {
    final effectiveStrategy = strategy ?? current.strategy;
    final splitResult = _calculateBillSplit(
      updatedBill,
      strategy: effectiveStrategy,
    );

    switch (splitResult) {
      case Success(:final value):
        emit(
          current.copyWith(
            bill: updatedBill,
            summary: value,
            strategy: effectiveStrategy,
            activeParticipantId: activeParticipantId,
            clearActiveParticipant: clearActiveParticipant,
            clearTransientError: true,
            transientNotice: notice,
            clearTransientNotice: notice == null,
          ),
        );
      case Err(:final failure):
        _emitError(current, failure);
    }
  }

  void _emitError(BillSplitterActive current, Failure failure) {
    emit(
      current.copyWith(
        transientError: failure,
        clearTransientNotice: true,
      ),
    );
  }

  static String _nextParticipantId(List<Participant> existing) {
    var maxNum = 0;
    for (final p in existing) {
      final match = RegExp(r'^p_(\d+)$').firstMatch(p.id);
      if (match != null) {
        final num = int.tryParse(match.group(1)!) ?? 0;
        if (num > maxNum) maxNum = num;
      }
    }
    return 'p_${maxNum + 1}';
  }

  static int _nextColorIndex(List<Participant> existing) {
    final used = {for (final p in existing) p.colorIndex % 10};
    for (var i = 0; i < 10; i++) {
      if (!used.contains(i)) return i;
    }
    return existing.length % 10;
  }

  static String _nextItemId(List<BillItem> existing) {
    var maxNum = 0;
    for (final item in existing) {
      final match = RegExp(r'^i_(\d+)$').firstMatch(item.id);
      if (match != null) {
        final num = int.tryParse(match.group(1)!) ?? 0;
        if (num > maxNum) maxNum = num;
      }
    }
    return 'i_${maxNum + 1}';
  }
}
