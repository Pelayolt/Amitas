import 'dart:async';

import 'package:amitas/core/theme/amitas_widgets.dart';
import 'package:amitas/core/theme/app_theme.dart';
import 'package:amitas/features/user_profile/domain/entities/user_profile.dart';
import 'package:amitas/features/user_profile/presentation/cubit/user_profile_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// First-launch onboarding page asking the user for their local display name
/// and avatar color so every new bill starts with them already at the table.
class UserProfileOnboardingPage extends StatelessWidget {
  /// Creates a [UserProfileOnboardingPage].
  const UserProfileOnboardingPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;

    return Scaffold(
      appBar: AppBar(
        actions: const [
          ThemeToggleButton(),
          SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: colors.card,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: colors.hairline),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: AmitasMark(size: 42)),
                    const SizedBox(height: 12),
                    Text(
                      '¿Cómo te llamas en la mesa?',
                      textAlign: TextAlign.center,
                      style:
                          Theme.of(context).textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.6,
                                color: colors.ink,
                              ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Te añadiremos automáticamente como comensal en cada '
                      'cuenta nueva. Solo se guarda en tu móvil.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.inkMuted,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 18),
                    _UserProfileForm(
                      submitLabel: 'Empezar',
                      onSubmit: (name, colorIndex) async {
                        await context.read<UserProfileCubit>().saveProfile(
                              name: name,
                              colorIndex: colorIndex,
                            );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens a compact bottom sheet to edit the saved local display name & color.
Future<void> showEditUserProfileSheet(
  BuildContext context, {
  required UserProfile currentProfile,
}) {
  final cubit = context.read<UserProfileCubit>();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) {
      final bottomInset = MediaQuery.of(sheetContext).viewInsets.bottom;
      return Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, bottomInset + 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Tu perfil en la mesa',
                style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                'Se usará por defecto al crear nuevas cuentas.',
                style: TextStyle(
                  fontSize: 13,
                  color: sheetContext.amitasColors.inkMuted,
                ),
              ),
              const SizedBox(height: 18),
              _UserProfileForm(
                initialName: currentProfile.name,
                initialColorIndex: currentProfile.colorIndex,
                submitLabel: 'Guardar perfil',
                onSubmit: (name, colorIndex) async {
                  final ok = await cubit.saveProfile(
                    name: name,
                    colorIndex: colorIndex,
                  );
                  if (ok && sheetContext.mounted) {
                    Navigator.of(sheetContext).pop();
                  }
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _UserProfileForm extends StatefulWidget {
  const _UserProfileForm({
    required this.submitLabel,
    required this.onSubmit,
    this.initialName = '',
    this.initialColorIndex = 0,
  });

  final String initialName;
  final int initialColorIndex;
  final String submitLabel;
  final Future<void> Function(String name, int colorIndex) onSubmit;

  @override
  State<_UserProfileForm> createState() => _UserProfileFormState();
}

class _UserProfileFormState extends State<_UserProfileForm> {
  late final TextEditingController _nameController;
  late int _colorIndex;
  String? _errorText;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _colorIndex = widget.initialColorIndex;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _errorText = 'Escribe tu nombre o apodo para continuar.');
      return;
    }
    setState(() {
      _errorText = null;
      _saving = true;
    });
    unawaited(HapticFeedback.mediumImpact());
    await widget.onSubmit(name, _colorIndex);
    if (mounted) {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.amitasColors;
    final previewProfile = UserProfile(
      name: _nameController.text.trim().isEmpty ? '?' : _nameController.text,
      colorIndex: _colorIndex,
    );
    final activeColor = AppTheme.avatarColorFor(_colorIndex);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 64,
            height: 64,
            padding: const EdgeInsets.all(3.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: activeColor, width: 2.6),
            ),
            child: CircleAvatar(
              backgroundColor: activeColor,
              child: Text(
                previewProfile.initials,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _nameController,
          autofocus: widget.initialName.isEmpty,
          textCapitalization: TextCapitalization.words,
          maxLength: 28,
          onChanged: (_) => setState(() => _errorText = null),
          onSubmitted: (_) => _handleSubmit(),
          decoration: const InputDecoration(
            labelText: 'Tu nombre',
            hintText: 'Ej. Pelayo, Ana, Brais...',
            counterText: '',
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: AppTheme.avatarPalette.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final dotColor = AppTheme.avatarColorFor(index);
              final selected = index == _colorIndex;
              return GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _colorIndex = index);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? colors.ink : Colors.transparent,
                      width: 2.5,
                    ),
                  ),
                  child: selected
                      ? const Icon(
                          Icons.check_rounded,
                          size: 16,
                          color: Colors.white,
                        )
                      : null,
                ),
              );
            },
          ),
        ),
        if (_errorText != null) ...[
          const SizedBox(height: 10),
          Text(
            _errorText!,
            style: TextStyle(
              color: Theme.of(context).colorScheme.error,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _saving ? null : _handleSubmit,
          child: Text(widget.submitLabel),
        ),
      ],
    );
  }
}
