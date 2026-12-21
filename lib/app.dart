import 'package:amitas/core/di/service_locator.dart';
import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/history/presentation/cubit/history_cubit.dart';
import 'package:amitas/features/receipt_scanner/presentation/cubit/receipt_scanner_cubit.dart';
import 'package:amitas/features/receipt_scanner/presentation/pages/receipt_capture_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Root Flutter widget for A Mitas.
class AmitasApp extends StatelessWidget {
  /// Creates an [AmitasApp].
  const AmitasApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<HistoryCubit>(
          create: (_) => sl<HistoryCubit>()..loadHistory(),
        ),
        BlocProvider<ReceiptScannerCubit>(
          create: (_) => sl<ReceiptScannerCubit>(),
        ),
      ],
      child: MaterialApp(
        title: 'A Mitas',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: const ReceiptCapturePage(),
      ),
    );
  }
}
