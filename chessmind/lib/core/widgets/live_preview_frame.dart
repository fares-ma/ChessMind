import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/platform_compat.dart';
import '../router/app_router.dart';
import '../storage/app_storage.dart';

enum PreviewDevicePreset {
  tablet10('10" Tablet', Size(1024, 768), EdgeInsets.only(top: 24, bottom: 16)),
  phone('Phone', Size(390, 844), EdgeInsets.only(top: 44, bottom: 24)),
  fullWindow('Full Window', Size.zero, EdgeInsets.zero);

  const PreviewDevicePreset(this.label, this.logicalSize, this.safePadding);

  final String label;
  final Size logicalSize;
  final EdgeInsets safePadding;
}

/// Lightweight Windows/Desktop interactive emulator frame (`Q1 -> A`).
/// Lets the user preview exact 10" Tablet and Phone layouts with instant
/// Hot Reload, rotation, Light/Dark/System switching, and Arabic/English RTL toggle.
/// Completely inactive on Android, iOS, Web, and automated `flutter test` runs.
class LivePreviewFrame extends ConsumerStatefulWidget {
  const LivePreviewFrame({super.key, required this.child});

  final Widget child;

  static const bool _forcePreview = bool.fromEnvironment(
    'LIVE_PREVIEW',
    defaultValue: false,
  );

  static bool get isActive {
    if (isFlutterTestEnv) return false;
    if (_forcePreview) return true;
    return kDebugMode && isDesktopPlatform;
  }

  @override
  ConsumerState<LivePreviewFrame> createState() => _LivePreviewFrameState();
}

class _LivePreviewFrameState extends ConsumerState<LivePreviewFrame> {
  PreviewDevicePreset _preset = PreviewDevicePreset.tablet10;
  bool _isPortrait = false;

  Size? _resolvedSize() {
    if (_preset == PreviewDevicePreset.fullWindow) return null;
    final base = _preset.logicalSize;
    if (_preset == PreviewDevicePreset.phone) {
      return _isPortrait ? Size(base.height, base.width) : base;
    }
    // Tablet default is landscape (1024x768); toggle rotates to portrait (768x1024).
    return _isPortrait ? Size(base.height, base.width) : base;
  }

  @override
  Widget build(BuildContext context) {
    if (!LivePreviewFrame.isActive) return widget.child;

    final settings = ref.watch(settingsProvider);
    final settingsCtrl = ref.read(settingsProvider.notifier);
    final frameSize = _resolvedSize();

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        color: const Color(0xFF0B0C0E),
        child: Column(
          children: [
            // Slim desktop live-preview control bar
            Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: const BoxDecoration(
                color: Color(0xFF14161A),
                border: Border(
                  bottom: BorderSide(color: Color(0xFF262A31), width: 1),
                ),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: Color(0xFF22C55E),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'ChessMind Live Preview',
                      style: TextStyle(
                        color: Color(0xFFE5E7EB),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.1,
                      ),
                    ),
                    const SizedBox(width: 14),
                    for (final preset in PreviewDevicePreset.values) ...[
                      _PreviewChip(
                        label: preset.label,
                        selected: _preset == preset,
                        onTap: () => setState(() {
                          _preset = preset;
                          _isPortrait = false;
                        }),
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (_preset != PreviewDevicePreset.fullWindow) ...[
                      const SizedBox(width: 4),
                      _PreviewIconBtn(
                        tooltip: 'Rotate device',
                        icon: Icons.screen_rotation_rounded,
                        onTap: () => setState(() => _isPortrait = !_isPortrait),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${frameSize!.width.toInt()}×${frameSize.height.toInt()}',
                        style: const TextStyle(
                          color: Color(0xFF9CA3AF),
                          fontSize: 11.5,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                    const SizedBox(width: 16),
                    // Jump to Onboarding preview anytime
                    _PreviewChip(
                      label: 'Onboarding',
                      icon: Icons.login_rounded,
                      selected: false,
                      onTap: () => ref.read(appRouterProvider).go('/onboarding'),
                    ),
                    const SizedBox(width: 6),
                    // Theme mode quick switch
                    _PreviewChip(
                      label: switch (settings.themeMode) {
                        ThemeMode.system => 'Auto',
                        ThemeMode.light => 'Light',
                        ThemeMode.dark => 'Dark',
                      },
                      icon: switch (settings.themeMode) {
                        ThemeMode.system => Icons.brightness_auto_rounded,
                        ThemeMode.light => Icons.light_mode_rounded,
                        ThemeMode.dark => Icons.dark_mode_rounded,
                      },
                      selected: false,
                      onTap: () {
                        final next = switch (settings.themeMode) {
                          ThemeMode.system => ThemeMode.dark,
                          ThemeMode.dark => ThemeMode.light,
                          ThemeMode.light => ThemeMode.system,
                        };
                        settingsCtrl.setThemeMode(next);
                      },
                    ),
                    const SizedBox(width: 6),
                    // Locale quick switch
                    _PreviewChip(
                      label: settings.isArabic ? 'عربي RTL' : 'EN LTR',
                      icon: Icons.translate_rounded,
                      selected: false,
                      onTap: settingsCtrl.toggleLocale,
                    ),
                  ],
                ),
              ),
            ),
            // Device bezel viewport
            Expanded(
              child: frameSize == null
                  ? Directionality(
                      textDirection: settings.isArabic
                          ? TextDirection.rtl
                          : TextDirection.ltr,
                      child: widget.child,
                    )
                  : Center(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: FittedBox(
                          fit: BoxFit.contain,
                          child: Container(
                            width: frameSize.width + 16,
                            height: frameSize.height + 16,
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1A1D22),
                              borderRadius: BorderRadius.circular(
                                _preset == PreviewDevicePreset.phone ? 42 : 28,
                              ),
                              border: Border.all(
                                color: const Color(0xFF343942),
                                width: 1.2,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x66000000),
                                  blurRadius: 32,
                                  offset: Offset(0, 14),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(
                                _preset == PreviewDevicePreset.phone ? 34 : 20,
                              ),
                              child: SizedBox(
                                width: frameSize.width,
                                height: frameSize.height,
                                child: MediaQuery(
                                  data: MediaQuery.of(context).copyWith(
                                    size: frameSize,
                                    padding: _preset.safePadding,
                                    viewPadding: _preset.safePadding,
                                  ),
                                  child: Directionality(
                                    textDirection: settings.isArabic
                                        ? TextDirection.rtl
                                        : TextDirection.ltr,
                                    child: widget.child,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewChip extends StatelessWidget {
  const _PreviewChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFF3F4F6) : const Color(0xFF1F2228),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? const Color(0xFFF3F4F6) : const Color(0xFF2D313A),
            width: 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 13,
                color: selected
                    ? const Color(0xFF111214)
                    : const Color(0xFFD1D5DB),
              ),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                color: selected
                    ? const Color(0xFF111214)
                    : const Color(0xFFD1D5DB),
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewIconBtn extends StatelessWidget {
  const _PreviewIconBtn({
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: tooltip,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0xFF1F2228),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF2D313A), width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: const Color(0xFFD1D5DB)),
              const SizedBox(width: 4),
              const Text(
                'Rotate',
                style: TextStyle(
                  color: Color(0xFFD1D5DB),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
