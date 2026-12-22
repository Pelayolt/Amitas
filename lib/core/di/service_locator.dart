import 'package:amitas/features/bill_splitter/domain/strategies/by_item_split_strategy.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/split_strategy.dart';
import 'package:amitas/features/bill_splitter/domain/usecases/calculate_bill_split_use_case.dart';
import 'package:amitas/features/bill_splitter/domain/usecases/distribute_unassigned_items_use_case.dart';
import 'package:amitas/features/bill_splitter/domain/usecases/set_item_claim_use_case.dart';
import 'package:amitas/features/bill_splitter/presentation/cubit/bill_splitter_cubit.dart';
import 'package:amitas/features/history/data/datasources/amitas_database.dart';
import 'package:amitas/features/history/data/repositories/drift_bill_history_repository.dart';
import 'package:amitas/features/history/domain/repositories/bill_history_repository.dart';
import 'package:amitas/features/history/domain/usecases/delete_bill_use_case.dart';
import 'package:amitas/features/history/domain/usecases/get_bill_history_use_case.dart';
import 'package:amitas/features/history/domain/usecases/load_bill_use_case.dart';
import 'package:amitas/features/history/domain/usecases/save_bill_use_case.dart';
import 'package:amitas/features/history/presentation/cubit/history_cubit.dart';
import 'package:amitas/features/p2p_session/data/adapters/in_memory_p2p_host_session_adapter.dart';
import 'package:amitas/features/p2p_session/data/adapters/webrtc_host_session_adapter.dart';
import 'package:amitas/features/p2p_session/data/codecs/gzip_base64url_payload_compressor.dart';
import 'package:amitas/features/p2p_session/data/crypto/aes_gcm_signaling_crypto.dart';
import 'package:amitas/features/p2p_session/data/signaling/nostr_relay_signaling_client.dart';
import 'package:amitas/features/p2p_session/domain/repositories/p2p_host_session_repository.dart';
import 'package:amitas/features/p2p_session/domain/services/payload_compressor.dart';
import 'package:amitas/features/p2p_session/domain/services/signaling_crypto.dart';
import 'package:amitas/features/p2p_session/domain/usecases/decode_guest_invite_link_use_case.dart';
import 'package:amitas/features/p2p_session/domain/usecases/generate_guest_invite_link_use_case.dart';
import 'package:amitas/features/p2p_session/presentation/cubit/invite_link_cubit.dart';
import 'package:amitas/features/p2p_session/presentation/cubit/p2p_host_cubit.dart';
import 'package:amitas/features/receipt_scanner/data/datasources/mlkit_ocr_data_source.dart';
import 'package:amitas/features/receipt_scanner/data/datasources/receipt_image_picker.dart';
import 'package:amitas/features/receipt_scanner/data/repositories/fake_ocr_repository.dart';
import 'package:amitas/features/receipt_scanner/data/repositories/mlkit_ocr_repository.dart';
import 'package:amitas/features/receipt_scanner/domain/repositories/ocr_repository.dart';
import 'package:amitas/features/receipt_scanner/domain/strategies/receipt_parser_strategy.dart';
import 'package:amitas/features/receipt_scanner/domain/strategies/spanish_receipt_parser_strategy.dart';
import 'package:amitas/features/receipt_scanner/domain/usecases/scan_receipt_use_case.dart';
import 'package:amitas/features/receipt_scanner/presentation/cubit/receipt_scanner_cubit.dart';
import 'package:amitas/features/summary_export/data/repositories/share_plus_repository.dart';
import 'package:amitas/features/summary_export/domain/repositories/share_repository.dart';
import 'package:amitas/features/summary_export/domain/usecases/build_whatsapp_summary_text_use_case.dart';
import 'package:amitas/features/summary_export/domain/usecases/export_summary_use_case.dart';
import 'package:amitas/features/summary_export/presentation/cubit/summary_export_cubit.dart';
import 'package:amitas/features/user_profile/data/repositories/in_memory_user_profile_repository.dart';
import 'package:amitas/features/user_profile/data/repositories/local_file_user_profile_repository.dart';
import 'package:amitas/features/user_profile/domain/repositories/user_profile_repository.dart';
import 'package:amitas/features/user_profile/presentation/cubit/user_profile_cubit.dart';
import 'package:get_it/get_it.dart';

/// Global GetIt service locator for A Mitas dependency injection.
final GetIt sl = GetIt.instance;

/// Registers all repositories, strategies, use cases, and BLoC Cubits.
///
/// Pass [useFakeOcr] = `true` to inject [FakeOcrRepository] and
/// [FakeReceiptImagePicker] for emulator development or widget tests without a
/// physical camera.
Future<void> configureDependencies({
  bool useFakeOcr = false,
  bool useInMemoryP2p = false,
  AmitasDatabase? databaseOverride,
  BillHistoryRepository? historyRepositoryOverride,
  OcrRepository? ocrRepositoryOverride,
  ReceiptImagePicker? imagePickerOverride,
  ShareRepository? shareRepositoryOverride,
  P2pHostSessionRepository? p2pHostSessionRepositoryOverride,
  UserProfileRepository? userProfileRepositoryOverride,
}) async {
  await sl.reset();

  // Strategies
  sl
    ..registerLazySingleton<SplitStrategy>(
      () => const ByItemSplitStrategy(),
    )
    ..registerLazySingleton<ReceiptParserStrategy>(
      () => const SpanishReceiptParserStrategy(),
    );

  // Local SQLite / Drift database
  if (historyRepositoryOverride != null) {
    sl.registerSingleton<BillHistoryRepository>(historyRepositoryOverride);
  } else {
    final db = databaseOverride ?? AmitasDatabase();
    sl
      ..registerSingleton<AmitasDatabase>(
        db,
        dispose: (database) => database.close(),
      )
      ..registerLazySingleton<BillHistoryRepository>(
        () => DriftBillHistoryRepository(database: sl<AmitasDatabase>()),
      );
  }

  // OCR & Image Picking adapters
  if (ocrRepositoryOverride != null) {
    sl.registerSingleton<OcrRepository>(ocrRepositoryOverride);
  } else if (useFakeOcr) {
    sl.registerLazySingleton<OcrRepository>(FakeOcrRepository.new);
  } else {
    sl
      ..registerLazySingleton<MlKitOcrDataSource>(MlKitOcrDataSource.new)
      ..registerLazySingleton<OcrRepository>(
        () => MlKitOcrRepository(sl<MlKitOcrDataSource>()),
        dispose: (repo) => repo.dispose(),
      );
  }

  if (imagePickerOverride != null) {
    sl.registerSingleton<ReceiptImagePicker>(imagePickerOverride);
  } else if (useFakeOcr) {
    sl.registerLazySingleton<ReceiptImagePicker>(FakeReceiptImagePicker.new);
  } else {
    sl.registerLazySingleton<ReceiptImagePicker>(DeviceReceiptImagePicker.new);
  }

  // Local host user profile (100% offline, zero accounts)
  if (userProfileRepositoryOverride != null) {
    sl.registerSingleton<UserProfileRepository>(userProfileRepositoryOverride);
  } else if (useFakeOcr) {
    sl.registerLazySingleton<UserProfileRepository>(
      InMemoryUserProfileRepository.new,
    );
  } else {
    sl.registerLazySingleton<UserProfileRepository>(
      LocalFileUserProfileRepository.new,
    );
  }

  // Share & P2P stateless codec adapters
  if (shareRepositoryOverride != null) {
    sl.registerSingleton<ShareRepository>(shareRepositoryOverride);
  } else {
    sl.registerLazySingleton<ShareRepository>(SharePlusRepository.new);
  }
  sl
    ..registerLazySingleton<PayloadCompressor>(
      GzipBase64UrlPayloadCompressor.new,
    )
    ..registerLazySingleton<SignalingCrypto>(
      AesGcmSignalingCrypto.new,
    );

  if (p2pHostSessionRepositoryOverride != null) {
    sl.registerSingleton<P2pHostSessionRepository>(
      p2pHostSessionRepositoryOverride,
    );
  } else if (useInMemoryP2p || useFakeOcr) {
    sl.registerFactory<P2pHostSessionRepository>(
      InMemoryP2pHostSessionAdapter.new,
    );
  } else {
    sl.registerFactory<P2pHostSessionRepository>(
      () => WebRtcHostSessionAdapter(
        signalingClient: NostrRelaySignalingClient(
          crypto: sl<SignalingCrypto>(),
        ),
      ),
    );
  }

  // Domain Use Cases
  sl
    ..registerLazySingleton<CalculateBillSplitUseCase>(
      () => CalculateBillSplitUseCase(defaultStrategy: sl<SplitStrategy>()),
    )
    ..registerLazySingleton<SetItemClaimUseCase>(SetItemClaimUseCase.new)
    ..registerLazySingleton<DistributeUnassignedItemsUseCase>(
      DistributeUnassignedItemsUseCase.new,
    )
    ..registerLazySingleton<ScanReceiptUseCase>(
      () => ScanReceiptUseCase(
        ocrRepository: sl<OcrRepository>(),
        parserStrategy: sl<ReceiptParserStrategy>(),
      ),
    )
    ..registerLazySingleton<SaveBillUseCase>(
      () => SaveBillUseCase(
        repository: sl<BillHistoryRepository>(),
        calculateBillSplit: sl<CalculateBillSplitUseCase>(),
      ),
    )
    ..registerLazySingleton<GetBillHistoryUseCase>(
      () => GetBillHistoryUseCase(sl<BillHistoryRepository>()),
    )
    ..registerLazySingleton<LoadBillUseCase>(
      () => LoadBillUseCase(sl<BillHistoryRepository>()),
    )
    ..registerLazySingleton<DeleteBillUseCase>(
      () => DeleteBillUseCase(sl<BillHistoryRepository>()),
    )
    ..registerLazySingleton<BuildWhatsAppSummaryTextUseCase>(
      BuildWhatsAppSummaryTextUseCase.new,
    )
    ..registerLazySingleton<ExportSummaryUseCase>(
      () => ExportSummaryUseCase(
        shareRepository: sl<ShareRepository>(),
        buildTextUseCase: sl<BuildWhatsAppSummaryTextUseCase>(),
      ),
    )
    ..registerLazySingleton<GenerateGuestInviteLinkUseCase>(
      () => GenerateGuestInviteLinkUseCase(
        compressor: sl<PayloadCompressor>(),
      ),
    )
    ..registerLazySingleton<DecodeGuestInviteLinkUseCase>(
      () => DecodeGuestInviteLinkUseCase(sl<PayloadCompressor>()),
    )

    // Presentation Cubits
    ..registerFactory<ReceiptScannerCubit>(
      () => ReceiptScannerCubit(
        scanReceiptUseCase: sl<ScanReceiptUseCase>(),
        imagePicker: sl<ReceiptImagePicker>(),
        parserStrategy: sl<ReceiptParserStrategy>(),
      ),
    )
    ..registerFactory<BillSplitterCubit>(
      () => BillSplitterCubit(
        calculateBillSplit: sl<CalculateBillSplitUseCase>(),
        setItemClaim: sl<SetItemClaimUseCase>(),
        distributeUnassigned: sl<DistributeUnassignedItemsUseCase>(),
        initialStrategy: sl<SplitStrategy>(),
      ),
    )
    ..registerFactory<HistoryCubit>(
      () => HistoryCubit(
        getBillHistory: sl<GetBillHistoryUseCase>(),
        saveBill: sl<SaveBillUseCase>(),
        loadBill: sl<LoadBillUseCase>(),
        deleteBill: sl<DeleteBillUseCase>(),
      ),
    )
    ..registerFactory<SummaryExportCubit>(
      () => SummaryExportCubit(
        exportSummary: sl<ExportSummaryUseCase>(),
        saveBill: sl<SaveBillUseCase>(),
      ),
    )
    ..registerFactory<InviteLinkCubit>(
      () => InviteLinkCubit(
        generateInviteLink: sl<GenerateGuestInviteLinkUseCase>(),
        shareRepository: sl<ShareRepository>(),
      ),
    )
    ..registerFactory<P2pHostCubit>(
      () => P2pHostCubit(
        sessionRepository: sl<P2pHostSessionRepository>(),
        generateInviteLink: sl<GenerateGuestInviteLinkUseCase>(),
        saveBill: sl<SaveBillUseCase>(),
      ),
    )
    ..registerFactory<UserProfileCubit>(
      () => UserProfileCubit(repository: sl<UserProfileRepository>()),
    );
}
