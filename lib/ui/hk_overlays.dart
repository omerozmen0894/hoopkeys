part of '../main.dart';

/// Coins a finished run pays out (doubled by premium in [_GameShellState]).
int levelCoinReward(GameRun run) =>
    45 + run.level.index * 7 + run.collectedCoins * 18;

/// Season XP a finished run adds.
int levelXpReward(GameRun run) =>
    35 + run.starRating * 24 + run.collectedCoins * 6 + run.level.index ~/ 4;

/// Dimmed, blurred layer that holds a result card in the middle of the
/// play screen.
class _OverlayScrim extends StatelessWidget {
  const _OverlayScrim({required this.progress, required this.child});

  final double progress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = progress.clamp(0.0, 1.0);
    return Stack(
      fit: StackFit.expand,
      children: [
        BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 6 * p, sigmaY: 6 * p),
          child: ColoredBox(
            color: const Color(0xff02040a).withValues(alpha: 0.62 * p),
          ),
        ),
        SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: child,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

double _interval(
  double t,
  double begin,
  double end, [
  Curve curve = Curves.easeOutCubic,
]) {
  if (t <= begin) return 0;
  if (t >= end) return 1;
  return curve.transform((t - begin) / (end - begin));
}

/// End-of-level card: stars land one by one with a chime, the score counts
/// up, rewards fade in, then the next step is the player's choice.
class LevelResultOverlay extends StatefulWidget {
  const LevelResultOverlay({
    super.key,
    required this.run,
    required this.premium,
    required this.isLastLevel,
    required this.onNext,
    required this.onRetry,
    required this.onMenu,
    this.onDoubleReward,
  });

  final GameRun run;
  final bool premium;
  final bool isLastLevel;
  final VoidCallback onNext;
  final VoidCallback onRetry;
  final VoidCallback onMenu;

  /// Watch a rewarded ad for the level's coins once more; true if granted.
  final Future<bool> Function()? onDoubleReward;

  @override
  State<LevelResultOverlay> createState() => _LevelResultOverlayState();
}

class _LevelResultOverlayState extends State<LevelResultOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  int _starsPlayed = 0;
  bool _watching = false;
  bool _doubled = false;

  Future<void> _double() async {
    final onDouble = widget.onDoubleReward;
    if (onDouble == null || _watching || _doubled) return;
    setState(() => _watching = true);
    final granted = await onDouble();
    if (!mounted) return;
    setState(() {
      _watching = false;
      _doubled = granted;
    });
  }

  static const _starStart = 0.30;
  static const _starGap = 0.12;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..addListener(_chime);
    GameSound.instance.win();
    _controller.forward();
  }

  void _chime() {
    final stars = widget.run.starRating;
    while (_starsPlayed < stars &&
        _controller.value >= _starStart + _starsPlayed * _starGap + 0.06) {
      _starsPlayed++;
      GameSound.instance.star(_starsPlayed);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final run = widget.run;
    final coins = levelCoinReward(run) * (widget.premium ? 2 : 1);
    final xp = levelXpReward(run);
    final title =
        run.swish
            ? 'SWISH!'
            : run.perfectShot
            ? 'MÜKEMMEL ATIŞ'
            : 'BASKET!';
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final enter = _interval(t, 0, 0.22);
        final count = _interval(t, 0.22, 0.72, Curves.easeOutQuart);
        final rewards = _interval(t, 0.62, 0.82);
        final actions = _interval(t, 0.74, 0.95);
        return _OverlayScrim(
          progress: enter,
          child: Opacity(
            opacity: enter,
            child: Transform.translate(
              offset: Offset(0, 36 * (1 - enter)),
              child: HkPanel(
                accent: Hk.gold,
                glow: true,
                radius: 26,
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'BÖLÜM ${run.level.index + 1}  ·  TAMAMLANDI',
                      style: Hk.caps(12, color: Hk.orange),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: Hk.headline(46, italic: true, spacing: 1),
                    ),
                    const SizedBox(height: 14),
                    _StarRow(rating: run.starRating, t: t),
                    const SizedBox(height: 14),
                    Text(
                      hkNumber((run.score * count).round()),
                      style: Hk.number(44, color: Colors.white),
                    ),
                    const SizedBox(height: 2),
                    Text('PUAN', style: Hk.caps(11)),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        _CriteriaCell(
                          label: 'HIZ',
                          value: '${run.timeLeftSeconds}s kaldı',
                          earned: run.earnedTimeStar,
                        ),
                        _CriteriaCell(
                          label: 'KONTROL',
                          value: '${run.moves} hamle',
                          earned: run.earnedSkillStar,
                        ),
                        _CriteriaCell(
                          label: 'BONUS',
                          value: '${run.collectedCoins}/${run.totalBonusCoins}',
                          earned: run.earnedBonusStar,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Opacity(
                      opacity: rewards,
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _RewardPill(
                            icon: Icons.toll_rounded,
                            label: _doubled ? '+${coins * 2}' : '+$coins',
                            color: Hk.gold,
                          ),
                          _RewardPill(
                            icon: Icons.bolt_rounded,
                            label: '+$xp XP',
                            color: Hk.cyan,
                          ),
                          if (run.starRating == 3)
                            const _RewardPill(
                              icon: Icons.favorite_rounded,
                              label: '+1 CAN',
                              color: Hk.red,
                            ),
                          if (run.swish)
                            const _RewardPill(
                              icon: Icons.blur_on_rounded,
                              label: 'TEMİZ ATIŞ',
                              color: Hk.green,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    IgnorePointer(
                      ignoring: actions < 0.5,
                      child: Opacity(
                        opacity: actions,
                        child: Column(
                          children: [
                            if (widget.onDoubleReward != null && !_doubled)
                              ListenableBuilder(
                                listenable: HkAds.instance,
                                builder: (context, _) {
                                  if (!HkAds.instance.rewardedReady &&
                                      !_watching) {
                                    return const SizedBox.shrink();
                                  }
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: HkGhostButton(
                                      label:
                                          _watching
                                              ? 'REKLAM AÇILIYOR…'
                                              : 'REKLAM İZLE · 2× COIN (+$coins)',
                                      icon: Icons.ondemand_video_rounded,
                                      color: Hk.gold,
                                      onPressed: _watching ? null : _double,
                                    ),
                                  );
                                },
                              ),
                            HkPrimaryButton(
                              label:
                                  widget.isLastLevel
                                      ? 'MENÜYE DÖN'
                                      : 'SONRAKİ BÖLÜM',
                              icon:
                                  widget.isLastLevel
                                      ? Icons.home_rounded
                                      : Icons.skip_next_rounded,
                              height: 58,
                              onPressed:
                                  widget.isLastLevel
                                      ? widget.onMenu
                                      : widget.onNext,
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: HkGhostButton(
                                    label: 'TEKRAR',
                                    icon: Icons.replay_rounded,
                                    onPressed: widget.onRetry,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: HkGhostButton(
                                    label: 'MENÜ',
                                    icon: Icons.home_rounded,
                                    onPressed: widget.onMenu,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StarRow extends StatelessWidget {
  const _StarRow({required this.rating, required this.t});

  final int rating;
  final double t;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 70,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(3, (i) {
          final start =
              _LevelResultOverlayState._starStart +
              i * _LevelResultOverlayState._starGap;
          final pop = _interval(t, start, start + 0.16, Curves.elasticOut);
          final earned = i < rating;
          final size = i == 1 ? 64.0 : 50.0;
          return Padding(
            padding: EdgeInsets.fromLTRB(6, 0, 6, i == 1 ? 10 : 0),
            child: SizedBox(
              width: size,
              height: size,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Empty socket, always visible.
                  CustomPaint(
                    size: Size.square(size),
                    painter: _StarPainter(
                      color: Colors.white.withValues(alpha: 0.12),
                      glow: false,
                    ),
                  ),
                  if (earned)
                    Transform.scale(
                      scale: pop,
                      child: CustomPaint(
                        size: Size.square(size),
                        painter: const _StarPainter(color: Hk.gold, glow: true),
                      ),
                    ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _StarPainter extends CustomPainter {
  const _StarPainter({required this.color, required this.glow});

  final Color color;
  final bool glow;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final radius = i.isEven ? r : r * 0.47;
      final a = -math.pi / 2 + i * math.pi / 5;
      final p = c + Offset(math.cos(a) * radius, math.sin(a) * radius);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    path.close();
    if (glow) {
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: 0.55)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
      );
      canvas.drawPath(
        path,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xfffff0b8), Hk.gold, Color(0xffe08a1e)],
          ).createShader(Offset.zero & size),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = Colors.white.withValues(alpha: 0.6),
      );
    } else {
      canvas.drawPath(path, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _StarPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.glow != glow;
}

class _CriteriaCell extends StatelessWidget {
  const _CriteriaCell({
    required this.label,
    required this.value,
    required this.earned,
  });

  final String label;
  final String value;
  final bool earned;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: (earned ? Hk.gold : Colors.white).withValues(
            alpha: earned ? 0.09 : 0.04,
          ),
          border: Border.all(
            color: (earned ? Hk.gold : Colors.white).withValues(
              alpha: earned ? 0.35 : 0.08,
            ),
          ),
        ),
        child: Column(
          children: [
            Icon(
              earned
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 16,
              color: earned ? Hk.gold : Hk.textMuted,
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                maxLines: 1,
                style: Hk.title(15, color: earned ? Hk.text : Hk.textSoft),
              ),
            ),
            const SizedBox(height: 2),
            Text(label, style: Hk.caps(9.5)),
          ],
        ),
      ),
    );
  }
}

class _RewardPill extends StatelessWidget {
  const _RewardPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        color: color.withValues(alpha: 0.12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: Hk.title(15, color: Color.lerp(color, Colors.white, 0.35)!),
          ),
        ],
      ),
    );
  }
}

/// Shown after a miss: why it failed, a tip, the lives left and what next.
class RunFailedOverlay extends StatefulWidget {
  const RunFailedOverlay({
    super.key,
    required this.run,
    required this.lives,
    required this.nextLifeIn,
    required this.coins,
    required this.refillPrice,
    required this.onRetry,
    required this.onRefill,
    required this.onLevels,
    required this.onMenu,
    this.onWatchAd,
  });

  /// Rewarded ad for one life (offered when no lives are left).
  final Future<bool> Function()? onWatchAd;

  final GameRun run;
  final int lives;
  final Duration? nextLifeIn;
  final int coins;
  final int refillPrice;
  final VoidCallback onRetry;
  final VoidCallback onRefill;
  final VoidCallback onLevels;
  final VoidCallback onMenu;

  @override
  State<RunFailedOverlay> createState() => _RunFailedOverlayState();
}

class _RunFailedOverlayState extends State<RunFailedOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  )..forward();
  bool _watching = false;

  Future<void> _watchAd() async {
    final onWatch = widget.onWatchAd;
    if (onWatch == null || _watching) return;
    setState(() => _watching = true);
    await onWatch();
    if (mounted) setState(() => _watching = false);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final run = widget.run;
    final (title, tip, icon) = switch (run.failReason) {
      FailReason.timeout => (
        'SÜRE DOLDU',
        'Daha direkt bir atış dene; kontrol dokunuşlarını erken kullan.',
        Icons.timer_off_rounded,
      ),
      FailReason.caught => (
        'BEKÇİ YAKALADI',
        'Kırmızı bekçi yukarıdan iner. Topu ondan uzak bir rotaya sok.',
        Icons.visibility_rounded,
      ),
      _ => (
        'TOP DÜŞTÜ',
        'Topu çemberin üstüne getir; son anda küçük bir dokunuşla düzelt.',
        Icons.south_rounded,
      ),
    };
    final outOfLives = widget.lives <= 0;
    final canRefill = widget.coins >= widget.refillPrice;
    final wait = widget.nextLifeIn;
    final livesLine =
        outOfLives
            ? (wait == null
                ? 'Canın kalmadı'
                : 'Canın kalmadı · yeni can ${_minutes(wait)} içinde')
            : '-1 can · ${widget.lives}/${GameEconomy.maxLives} kaldı';
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(_controller.value);
        return _OverlayScrim(
          progress: t,
          child: Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, 30 * (1 - t)),
              child: HkPanel(
                accent: Hk.red,
                glow: true,
                radius: 26,
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HkIconTile(icon: icon, color: Hk.red, size: 52),
                    const SizedBox(height: 12),
                    Text(
                      'BÖLÜM ${run.level.index + 1}',
                      style: Hk.caps(12, color: Hk.red),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: Hk.headline(42, italic: true, spacing: 1),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      tip,
                      textAlign: TextAlign.center,
                      style: Hk.body(14.5),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(GameEconomy.maxLives, (i) {
                        final full = i < widget.lives;
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Icon(
                            full
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            size: 24,
                            color:
                                full
                                    ? Hk.red
                                    : Colors.white.withValues(alpha: 0.22),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 6),
                    Text(livesLine, style: Hk.caps(11, color: Hk.textSoft)),
                    const SizedBox(height: 18),
                    if (!outOfLives)
                      HkPrimaryButton(
                        label: 'TEKRAR DENE',
                        icon: Icons.replay_rounded,
                        height: 58,
                        onPressed: widget.onRetry,
                      )
                    else
                      ListenableBuilder(
                        listenable: HkAds.instance,
                        builder: (context, _) {
                          final adReady =
                              widget.onWatchAd != null &&
                              (HkAds.instance.rewardedReady || _watching);
                          final refill = HkPrimaryButton(
                            label:
                                canRefill
                                    ? 'CANLARI DOLDUR · ${widget.refillPrice}'
                                    : 'COIN YETERSİZ',
                            icon: Icons.favorite_rounded,
                            height: 58,
                            onPressed: canRefill ? widget.onRefill : null,
                          );
                          if (!adReady) return refill;
                          return Column(
                            children: [
                              HkPrimaryButton(
                                label:
                                    _watching
                                        ? 'REKLAM AÇILIYOR…'
                                        : 'REKLAM İZLE · +1 CAN',
                                icon: Icons.ondemand_video_rounded,
                                height: 58,
                                onPressed: _watching ? null : _watchAd,
                              ),
                              const SizedBox(height: 10),
                              HkGhostButton(
                                label:
                                    canRefill
                                        ? 'CANLARI DOLDUR · ${widget.refillPrice} COIN'
                                        : 'COIN YETERSİZ',
                                icon: Icons.favorite_rounded,
                                color: Hk.red,
                                onPressed: canRefill ? widget.onRefill : null,
                              ),
                            ],
                          );
                        },
                      ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: HkGhostButton(
                            label: 'BÖLÜMLER',
                            icon: Icons.grid_view_rounded,
                            onPressed: widget.onLevels,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: HkGhostButton(
                            label: 'MENÜ',
                            icon: Icons.home_rounded,
                            onPressed: widget.onMenu,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static String _minutes(Duration d) {
    final minutes = d.inMinutes;
    if (minutes >= 1) return '$minutes dk';
    return '${math.max(1, d.inSeconds)} sn';
  }
}

/// Bottom sheet with every level in a grid; locked ones are dimmed.
class LevelSelectSheet extends StatelessWidget {
  const LevelSelectSheet({
    super.key,
    required this.selectedIndex,
    required this.unlockedIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final int unlockedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final total = GameLevel.samples.length;
    final height = MediaQuery.sizeOf(context).height * 0.72;
    return SizedBox(
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text('BÖLÜMLER', style: Hk.headline(30, italic: true)),
                ),
                Text(
                  '${math.min(unlockedIndex + 1, total)} / $total AÇIK',
                  style: Hk.caps(11, color: Hk.textSoft),
                ),
              ],
            ),
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 76,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
              ),
              itemCount: total,
              itemBuilder: (context, index) {
                final locked = index > unlockedIndex;
                final selected = index == selectedIndex;
                final current = index == unlockedIndex;
                final showdown = (index + 1) % 10 == 0;
                final accent = showdown ? Hk.orange : Hk.cyan;
                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: locked ? null : () => onSelected(index),
                    child: Ink(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors:
                              locked
                                  ? const [Color(0xff0c1222), Color(0xff080c18)]
                                  : [
                                    Color.alphaBlend(
                                      accent.withValues(
                                        alpha: selected ? 0.28 : 0.10,
                                      ),
                                      const Color(0xff131c33),
                                    ),
                                    const Color(0xff0a1020),
                                  ],
                        ),
                        border: Border.all(
                          color:
                              selected
                                  ? accent
                                  : current
                                  ? Hk.orange.withValues(alpha: 0.7)
                                  : Colors.white.withValues(
                                    alpha: locked ? 0.05 : 0.10,
                                  ),
                          width: selected ? 1.6 : 1,
                        ),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (locked)
                            Icon(
                              Icons.lock_rounded,
                              size: 18,
                              color: Colors.white.withValues(alpha: 0.25),
                            )
                          else
                            Text(
                              '${index + 1}',
                              style: Hk.headline(
                                26,
                                italic: true,
                                color: selected ? Colors.white : Hk.text,
                              ),
                            ),
                          if (showdown && !locked)
                            const Positioned(
                              top: 5,
                              right: 6,
                              child: Icon(
                                Icons.local_fire_department_rounded,
                                size: 13,
                                color: Hk.orange,
                              ),
                            ),
                          if (current && !selected)
                            Positioned(
                              bottom: 6,
                              child: Container(
                                width: 14,
                                height: 3,
                                decoration: BoxDecoration(
                                  color: Hk.orange,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
