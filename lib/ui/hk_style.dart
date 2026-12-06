part of '../main.dart';

/// Visual language of Hoop Keys: a night arena. Deep navy darkness, warm
/// spotlights, a polished court, basketball orange as the main accent and
/// electric cyan for interactive highlights.
class Hk {
  Hk._();

  static const bg0 = Color(0xff04060d);
  static const bg1 = Color(0xff0a0f1d);
  static const bg2 = Color(0xff111a2e);
  static const panel = Color(0xff0e1528);
  static const panelHi = Color(0xff17213a);
  static const line = Color(0x1fffffff);

  static const text = Color(0xfff4f6fb);
  static const textSoft = Color(0xffb7c0d6);
  static const textMuted = Color(0xff6f7a94);

  static const orange = Color(0xffff7a1a);
  static const orangeDeep = Color(0xffe2531a);
  static const cyan = Color(0xff3be3ff);
  static const gold = Color(0xffffc94d);
  static const red = Color(0xffff4d6a);
  static const green = Color(0xff3ff0a0);
  static const violet = Color(0xff9b7bff);

  static const displayFont = 'BarlowCondensed';
  static const bodyFont = 'Barlow';

  /// Broadcast-style headline (condensed, extra bold, optional italic).
  static TextStyle headline(
    double size, {
    Color color = text,
    bool italic = false,
    double spacing = 0.5,
  }) => TextStyle(
    fontFamily: displayFont,
    fontWeight: FontWeight.w800,
    fontStyle: italic ? FontStyle.italic : FontStyle.normal,
    fontSize: size,
    height: 1.0,
    letterSpacing: spacing,
    color: color,
  );

  static TextStyle title(double size, {Color color = text}) => TextStyle(
    fontFamily: displayFont,
    fontWeight: FontWeight.w700,
    fontSize: size,
    height: 1.1,
    letterSpacing: 0.4,
    color: color,
  );

  static TextStyle label(double size, {Color color = text}) => TextStyle(
    fontFamily: bodyFont,
    fontWeight: FontWeight.w600,
    fontSize: size,
    height: 1.2,
    color: color,
  );

  static TextStyle body(double size, {Color color = textSoft}) => TextStyle(
    fontFamily: bodyFont,
    fontWeight: FontWeight.w500,
    fontSize: size,
    height: 1.35,
    color: color,
  );

  static TextStyle caps(double size, {Color color = textMuted}) => TextStyle(
    fontFamily: displayFont,
    fontWeight: FontWeight.w700,
    fontSize: size,
    letterSpacing: size * 0.18,
    color: color,
  );

  static TextStyle number(double size, {Color color = text}) => TextStyle(
    fontFamily: displayFont,
    fontWeight: FontWeight.w800,
    fontSize: size,
    height: 1.0,
    color: color,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  static ThemeData theme() {
    final scheme = ColorScheme.fromSeed(
      seedColor: orange,
      brightness: Brightness.dark,
    ).copyWith(
      primary: orange,
      onPrimary: const Color(0xff1a0d04),
      secondary: cyan,
      onSecondary: const Color(0xff041218),
      tertiary: gold,
      surface: panel,
      onSurface: text,
      onSurfaceVariant: textSoft,
      surfaceContainerLowest: bg0,
      surfaceContainerLow: bg1,
      surfaceContainer: panel,
      surfaceContainerHigh: panelHi,
      surfaceContainerHighest: const Color(0xff1e2a47),
      outline: const Color(0x40ffffff),
      outlineVariant: line,
      error: red,
    );
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      fontFamily: bodyFont,
      scaffoldBackgroundColor: bg0,
    );
    final r14 = BorderRadius.circular(14);
    return base.copyWith(
      textTheme: base.textTheme.copyWith(
        displayLarge: headline(52),
        displayMedium: headline(42),
        displaySmall: headline(34),
        headlineLarge: headline(30),
        headlineMedium: headline(26),
        headlineSmall: headline(22),
        titleLarge: title(20),
        titleMedium: label(16),
        titleSmall: label(14),
        bodyLarge: body(16, color: text),
        bodyMedium: body(14),
        bodySmall: body(12, color: textMuted),
        labelLarge: label(15),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: headline(22, spacing: 1.5),
      ),
      cardTheme: CardThemeData(
        color: panel,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: line),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: const Color(0xff0f172b),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: line),
        ),
        titleTextStyle: headline(24),
        contentTextStyle: body(15),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Color(0xff0f172b),
        surfaceTintColor: Colors.transparent,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xff17213a),
        contentTextStyle: label(14),
        shape: RoundedRectangleBorder(
          borderRadius: r14,
          side: const BorderSide(color: line),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: orange,
          foregroundColor: const Color(0xff1a0d04),
          textStyle: headline(18, spacing: 1),
          minimumSize: const Size(64, 50),
          shape: RoundedRectangleBorder(borderRadius: r14),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: orange,
          foregroundColor: const Color(0xff1a0d04),
          textStyle: headline(18, spacing: 1),
          minimumSize: const Size(64, 50),
          shape: RoundedRectangleBorder(borderRadius: r14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          side: const BorderSide(color: Color(0x33ffffff)),
          textStyle: label(15),
          minimumSize: const Size(64, 48),
          shape: RoundedRectangleBorder(borderRadius: r14),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: cyan,
          textStyle: label(15),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0x0dffffff),
        labelStyle: body(15, color: textMuted),
        hintStyle: body(15, color: textMuted),
        prefixIconColor: textSoft,
        border: OutlineInputBorder(
          borderRadius: r14,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: r14,
          borderSide: const BorderSide(color: line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: r14,
          borderSide: const BorderSide(color: cyan, width: 1.5),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: const Color(0x0affffff),
          foregroundColor: textSoft,
          selectedBackgroundColor: orange.withValues(alpha: 0.18),
          selectedForegroundColor: text,
          side: const BorderSide(color: line),
          textStyle: label(14),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: const Color(0x0fffffff),
        side: const BorderSide(color: line),
        labelStyle: label(13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      dividerTheme: const DividerThemeData(color: line, thickness: 1),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: orange,
        linearTrackColor: Color(0x14ffffff),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: text,
        unselectedLabelColor: textMuted,
        labelStyle: title(16),
        unselectedLabelStyle: title(16),
        indicatorColor: orange,
        dividerColor: Colors.transparent,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected)
                  ? const Color(0xff1a0d04)
                  : textSoft,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected)
                  ? orange
                  : const Color(0x1fffffff),
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
    );
  }
}

/// Glass card on top of the arena backdrop.
class HkPanel extends StatelessWidget {
  const HkPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 20,
    this.accent,
    this.glow = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? accent;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xe0131c33), Color(0xd90a1020)],
        ),
        border: Border.all(
          color: accent?.withValues(alpha: 0.35) ?? const Color(0x17ffffff),
        ),
        boxShadow: [
          if (glow && accent != null)
            BoxShadow(
              color: accent!.withValues(alpha: 0.22),
              blurRadius: 30,
              spreadRadius: -6,
            ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Rounded square with a tinted icon.
class HkIconTile extends StatelessWidget {
  const HkIconTile({
    super.key,
    required this.icon,
    this.color = Hk.orange,
    this.size = 40,
  });

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.3),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color.withValues(alpha: 0.24),
            color.withValues(alpha: 0.07),
          ],
        ),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      alignment: Alignment.center,
      child: Icon(
        icon,
        size: size * 0.52,
        color: Color.lerp(color, Colors.white, 0.15),
      ),
    );
  }
}

/// Night-arena backdrop: dark gradient, overhead spotlights, a hint of a
/// crowd in bokeh and a vignette. Drawn once per size; it does not animate,
/// so it costs nothing while the game runs on top of it.
class HkArenaBackdrop extends StatelessWidget {
  const HkArenaBackdrop({super.key, this.child, this.accent = Hk.orange});

  final Widget? child;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _ArenaBackdropPainter(accent),
      child: child ?? const SizedBox.expand(),
    );
  }
}

class _ArenaBackdropPainter extends CustomPainter {
  _ArenaBackdropPainter(this.accent);

  final Color accent;

  static double _hash(double n) {
    final x = math.sin(n) * 43758.5453;
    return x - x.floorToDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff0c1324), Color(0xff070b16), Hk.bg0],
          stops: [0, 0.45, 1],
        ).createShader(rect),
    );
    // Crowd in the dark: soft blurred dots near the top.
    final dot = Paint();
    for (var i = 0; i < 70; i++) {
      final x = _hash(i * 12.9898) * size.width;
      final y = size.height * (0.02 + _hash(i * 4.1414) * 0.2);
      final r = 1.5 + _hash(i * 7.7) * 3.5;
      final warm = _hash(i * 2.3) > 0.55;
      dot.color = (warm ? const Color(0xffffb36b) : const Color(0xff9fb8ff))
          .withValues(alpha: 0.05 + _hash(i * 9.1) * 0.08);
      canvas.drawCircle(Offset(x, y), r, dot);
    }
    // Soft overhead light.
    final light = Offset(size.width / 2, -size.height * 0.12);
    canvas.drawCircle(
      light,
      size.height * 0.75,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xff9fb8ff).withValues(alpha: 0.10),
            const Color(0xff9fb8ff).withValues(alpha: 0.0),
          ],
        ).createShader(
          Rect.fromCircle(center: light, radius: size.height * 0.75),
        ),
    );
    // Warm glow of the court from below.
    final glowCenter = Offset(size.width / 2, size.height * 1.02);
    canvas.drawCircle(
      glowCenter,
      size.width * 1.1,
      Paint()
        ..shader = RadialGradient(
          colors: [
            accent.withValues(alpha: 0.16),
            accent.withValues(alpha: 0.0),
          ],
        ).createShader(
          Rect.fromCircle(center: glowCenter, radius: size.width * 1.1),
        ),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.2),
          radius: 1.1,
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.55)],
          stops: const [0.55, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _ArenaBackdropPainter oldDelegate) =>
      oldDelegate.accent != accent;
}

/// Main call to action: orange, glowing, condensed italic label.
class HkPrimaryButton extends StatefulWidget {
  const HkPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon = Icons.play_arrow_rounded,
    this.height = 62,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData icon;
  final double height;

  @override
  State<HkPrimaryButton> createState() => _HkPrimaryButtonState();
}

class _HkPrimaryButtonState extends State<HkPrimaryButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    return GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapCancel: () => setState(() => _down = false),
      onTapUp:
          enabled
              ? (_) {
                setState(() => _down = false);
                HapticFeedback.mediumImpact();
                widget.onPressed!();
              }
              : null,
      child: AnimatedScale(
        scale: _down ? 0.97 : 1,
        duration: const Duration(milliseconds: 90),
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 180),
          opacity: enabled ? 1 : 0.5,
          child: Container(
            height: widget.height,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xffff9a3c), Hk.orange, Hk.orangeDeep],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
              boxShadow: [
                BoxShadow(
                  color: Hk.orange.withValues(alpha: _down ? 0.25 : 0.45),
                  blurRadius: 28,
                  spreadRadius: -4,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.white.withValues(alpha: 0.18),
                  Colors.white.withValues(alpha: 0),
                ],
                stops: const [0, 0.55],
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(widget.icon, size: 30, color: const Color(0xff1a0d04)),
                const SizedBox(width: 8),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      style: Hk.headline(
                        28,
                        color: const Color(0xff1a0d04),
                        italic: true,
                        spacing: 1.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Square shortcut tile with an icon and a caption.
class HkQuickAction extends StatelessWidget {
  const HkQuickAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = Hk.cyan,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Ink(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xe0131c33), Color(0xd90a1020)],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              HkIconTile(icon: icon, color: color, size: 38),
              const SizedBox(height: 8),
              Text(
                label.toUpperCase(),
                style: Hk.caps(10.5, color: Hk.textSoft),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class HkSectionHeader extends StatelessWidget {
  const HkSectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 14,
            decoration: BoxDecoration(
              color: Hk.orange,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(title, style: Hk.caps(12, color: Hk.textSoft))),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Secondary action: glass pill with an icon and a condensed label.
class HkGhostButton extends StatelessWidget {
  const HkGhostButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.color = Hk.text,
    this.height = 50,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Material(
        color: Colors.white.withValues(alpha: 0.06),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap:
              enabled
                  ? () {
                    HapticFeedback.selectionClick();
                    onPressed!();
                  }
                  : null,
          child: SizedBox(
            height: height,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20, color: color),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Hk.title(17, color: color),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Thousands separated with a dot, as written in Turkish (12.450).
String hkNumber(int value) {
  final digits = value.abs().toString();
  final buffer = StringBuffer(value < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}
