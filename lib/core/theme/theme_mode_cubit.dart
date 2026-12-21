import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Lightweight Cubit managing A Mitas's adaptive Light («Papel de Mesa») and
/// Dark («Bistró Nocturno») theme mode.
///
/// Defaults to [ThemeMode.system] and provides a crisp 1-tap toggle so diners
/// can instantly adapt between sunny midday terraces and dim 22:45 restaurants.
final class ThemeModeCubit extends Cubit<ThemeMode> {
  /// Creates a [ThemeModeCubit].
  ThemeModeCubit({ThemeMode initialMode = ThemeMode.system})
      : super(initialMode);

  /// Toggles directly between light and dark based on the currently resolved
  /// [currentBrightness].
  void toggle(Brightness currentBrightness) {
    emit(
      currentBrightness == Brightness.dark ? ThemeMode.light : ThemeMode.dark,
    );
  }
}
