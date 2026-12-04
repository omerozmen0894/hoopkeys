part of '../main.dart';

/// Draws a run: a polished court under arena lights, the hoop with a glass
/// backboard and LED rim, obstacles as lit objects (no text labels), bonus
/// coins and keys, the ball with its trail, and the end-of-level panels.
class GamePainter extends CustomPainter {
  GamePainter(this.run, this.skin, this.courtTheme);

  final GameRun run;
  final BallSkin skin;
  final CourtTheme courtTheme;

  static const _radius = Radius.circular(18);

  @override
  void paint(Canvas canvas, Size size) {
    final board = RRect.fromRectAndRadius(Offset.zero & size, _radius);
    final t = run.animTime;
    canvas.save();
    canvas.clipRRect(board);
    _drawCourt(canvas, size, t);

    final goal = run.goalRect(size);
    final swish = Curves.easeOutCubic.transform(run.winAnimation.clamp(0.0, 1.0));
    final rimGlow = run.won ? 1 - (swish - 0.35).clamp(0.0, 1.0) : 0.0;
    final netSwing = run.won ? math.sin(swish * math.pi * 3) * (1 - swish) * 12 : 0.0;
    _drawHoopBack(canvas, goal, t, rimGlow);

    for (final obstacle in run.obstacles) {
      _drawObstacle(canvas, size, obstacle, t);
    }
    for (var i = 0; i < run.level.coinTargets.length; i++) {
      if (run.collectedCoinIndexes.contains(i)) continue;
      _drawCoin(canvas, size, run.level.coinTargets[i], t + i * 0.4);
    }
    for (var i = 0; i < run.level.keyTargets.length; i++) {
      if (run.collectedKeyIndexes.contains(i)) continue;
      _drawKey(canvas, size, run.level.keyTargets[i], t + i * 0.35);
    }
    for (final particle in run.particles) {
      final p = Offset(particle.position.dx * size.width, particle.position.dy * size.height);
      final r = particle.radius * size.shortestSide * (1 - particle.age);
      final alpha = (1 - particle.age).clamp(0.0, 1.0);
      canvas.drawCircle(p, r * 2.2, Paint()..color = particle.color.withValues(alpha: alpha * 0.25));
      canvas.drawCircle(p, r, Paint()..color = Color.lerp(particle.color, Colors.white, 0.35)!.withValues(alpha: alpha));
    }

    final rawBall = Offset(run.ball.dx * size.width, run.ball.dy * size.height);
    final ball = run.won
        ? Offset(
            rawBall.dx + (goal.center.dx - rawBall.dx) * swish * 0.35,
            rawBall.dy + goal.height * 1.15 * swish,
          )
        : rawBall;
    final ballRadius = run.ballRadius * size.shortestSide * (1 - swish * 0.16);

    if (!run.launched && !run.failed && !run.won) {
      _drawAim(canvas, size, ball, t);
    }
    _drawTrail(canvas, size, ballRadius);
    final chaser = run.chaserPosition;
    if (chaser != null) _drawChaser(canvas, size, chaser, t);
    if (run.guideSeconds > 0 || run.slowMoSeconds > 0) {
      _drawPowerAura(canvas, size, ball, ballRadius, t);
    }
    _drawBall(canvas, size, ball, ballRadius, swish);
    _drawRimFront(canvas, goal, t, rimGlow, swish, netSwing);

    if (run.impactPulse > 0) {
      canvas.drawRRect(
        board.deflate(1.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2 + run.impactPulse * 3
          ..color = Hk.orange.withValues(alpha: run.impactPulse * 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    if (run.guideSeconds > 0 || run.slowMoSeconds > 0) {
      _drawPowerStatus(canvas, size, t);
    }
    if (run.won && run.winAnimation < 0.78) {
      _text(
        canvas,
        goal.center - Offset(0, goal.height * 1.4 + 24 * (1 - swish)),
        '+${run.score}',
        Hk.headline(26 + 8 * rimGlow, color: Hk.gold.withValues(alpha: 0.5 + rimGlow * 0.5), italic: true),
      );
    }
    canvas.restore();

    canvas.drawRRect(
      board.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: 0.1),
    );

    if (run.won && run.winAnimation >= 0.78) {
      _drawWinResult(canvas, size, board);
    } else if (run.failed) {
      _drawFail(canvas, size, board);
    }
  }

  // ------------------------------------------------------------------ court
  Color _wood(Color c) => Color.lerp(c, const Color(0xff120c08), 0.46)!;

  void _drawCourt(Canvas canvas, Size size, double t) {
    final rect = Offset.zero & size;
    final top = _wood(courtTheme.top);
    final mid = _wood(courtTheme.mid);
    final bottom = _wood(courtTheme.bottom);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, mid, bottom],
        ).createShader(rect),
    );
    // Planks: subtle alternating tone and thin seams.
    const planks = 9;
    final w = size.width / planks;
    for (var i = 0; i < planks; i++) {
      final r = Rect.fromLTWH(i * w, 0, w, size.height);
      canvas.drawRect(
        r,
        Paint()..color = (i.isEven ? Colors.white : Colors.black).withValues(alpha: i.isEven ? 0.025 : 0.06),
      );
      canvas.drawLine(
        Offset(i * w, 0),
        Offset(i * w, size.height),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.28)
          ..strokeWidth = 1,
      );
      // board joints, staggered per plank
      final offset = (i * 0.37 % 1) * size.height * 0.5;
      for (var y = offset; y < size.height; y += size.height * 0.5) {
        canvas.drawLine(
          Offset(i * w, y),
          Offset((i + 1) * w, y),
          Paint()
            ..color = Colors.black.withValues(alpha: 0.18)
            ..strokeWidth = 1,
        );
      }
    }
    // Overhead spotlight and its glossy reflection.
    final light = Offset(size.width * 0.5, -size.height * 0.08);
    canvas.drawCircle(
      light,
      size.height * 0.85,
      Paint()
        ..shader = RadialGradient(colors: [
          Colors.white.withValues(alpha: 0.16),
          Colors.white.withValues(alpha: 0.0),
        ]).createShader(Rect.fromCircle(center: light, radius: size.height * 0.85)),
    );
    final gloss = Rect.fromCenter(
      center: Offset(size.width * 0.5, size.height * 0.36),
      width: size.width * 0.9,
      height: size.height * 0.34,
    );
    canvas.drawOval(
      gloss,
      Paint()
        ..shader = RadialGradient(colors: [
          Colors.white.withValues(alpha: 0.07),
          Colors.white.withValues(alpha: 0.0),
        ]).createShader(gloss),
    );

    // Painted lane under the hoop.
    final goalCenter = run.goalRect(size).center;
    final lane = Rect.fromCenter(
      center: Offset(size.width / 2, (goalCenter.dy + size.height) / 2 + size.height * 0.02),
      width: size.width * 0.38,
      height: size.height - goalCenter.dy + size.height * 0.08,
    );
    canvas.drawRect(lane, Paint()..color = courtTheme.accent.withValues(alpha: 0.12));

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.white.withValues(alpha: 0.32);
    canvas.drawRect(lane, line);
    canvas.drawLine(Offset(0, size.height * 0.5), Offset(size.width, size.height * 0.5), line);
    canvas.drawCircle(Offset(size.width * 0.5, size.height * 0.5), size.width * 0.17, line);
    canvas.drawCircle(
      Offset(size.width * 0.5, size.height * 0.5),
      size.width * 0.05,
      Paint()..color = courtTheme.accent.withValues(alpha: 0.25),
    );
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(size.width * 0.5, size.height * 0.98),
        width: size.width * 0.86,
        height: size.height * 0.5,
      ),
      math.pi,
      math.pi,
      false,
      line,
    );
    // Vignette towards the edges of the court.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.2),
          radius: 1.0,
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.42)],
          stops: const [0.5, 1],
        ).createShader(rect),
    );
  }

  // ------------------------------------------------------------------- hoop
  void _drawHoopBack(Canvas canvas, Rect goal, double t, double rimGlow) {
    final board = Rect.fromCenter(
      center: Offset(goal.center.dx, goal.center.dy - goal.height * 1.25),
      width: goal.width * 1.6,
      height: goal.height * 1.25,
    );
    final rr = RRect.fromRectAndRadius(board, const Radius.circular(6));
    canvas.drawRRect(
      rr.shift(const Offset(0, 8)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.drawRRect(
      rr,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.26),
            const Color(0xff9fc4ff).withValues(alpha: 0.12),
            Colors.white.withValues(alpha: 0.2),
          ],
        ).createShader(board),
    );
    // LED edge
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = Color.lerp(Colors.white, Hk.gold, rimGlow)!.withValues(alpha: 0.55 + rimGlow * 0.4),
    );
    if (rimGlow > 0) {
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..color = Hk.gold.withValues(alpha: rimGlow * 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    // shooter's square
    final square = Rect.fromCenter(
      center: Offset(board.center.dx, board.bottom - board.height * 0.36),
      width: goal.width * 0.6,
      height: board.height * 0.42,
    );
    canvas.drawRect(
      square,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = Colors.white.withValues(alpha: 0.6),
    );
    // glass reflection
    canvas.drawLine(
      board.topLeft + Offset(board.width * 0.08, board.height * 0.18),
      board.topLeft + Offset(board.width * 0.32, board.height * 0.18),
      Paint()
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.45),
    );
    // back half of the rim
    canvas.drawArc(
      Rect.fromCenter(center: goal.center, width: goal.width * 0.8, height: goal.height * 0.5),
      math.pi,
      math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0xffb34410),
    );
  }

  void _drawRimFront(Canvas canvas, Rect goal, double t, double rimGlow, double swish, double netSwing) {
    final rim = Rect.fromCenter(center: goal.center, width: goal.width * 0.8, height: goal.height * 0.5);
    // net
    final net = Paint()
      ..color = Colors.white.withValues(alpha: 0.55)
      ..strokeWidth = 1.1;
    final depth = goal.height * (1.15 + swish * 0.4);
    const strands = 7;
    final tops = <Offset>[];
    final bottoms = <Offset>[];
    for (var i = 0; i < strands; i++) {
      final f = i / (strands - 1);
      final x = rim.left + rim.width * f;
      final wave = math.sin(f * math.pi + swish * math.pi * 3) * netSwing;
      tops.add(Offset(x, rim.center.dy + math.sin(f * math.pi) * rim.height * 0.5));
      bottoms.add(Offset(goal.center.dx + (x - goal.center.dx) * 0.55 + wave, rim.center.dy + depth));
    }
    for (var i = 0; i < strands; i++) {
      canvas.drawLine(tops[i], bottoms[i], net);
      if (i + 1 < strands) {
        canvas.drawLine(tops[i], bottoms[i + 1], net..color = Colors.white.withValues(alpha: 0.3));
        net.color = Colors.white.withValues(alpha: 0.55);
      }
    }
    // front half of the rim with glow
    final pulse = (math.sin(t * 4) + 1) / 2;
    canvas.drawArc(
      rim,
      0,
      math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9 + rimGlow * 6
        ..color = Hk.orange.withValues(alpha: 0.25 + pulse * 0.1 + rimGlow * 0.3)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawArc(
      rim,
      0,
      math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..shader = const LinearGradient(colors: [Color(0xffff9a4a), Hk.orange, Color(0xffc24a10)])
            .createShader(rim),
    );
    if (rimGlow > 0) {
      canvas.drawCircle(
        goal.center,
        goal.width * (0.38 + swish * 0.2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Hk.gold.withValues(alpha: rimGlow * 0.4)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
  }

  // -------------------------------------------------------------- obstacles
  void _drawObstacle(Canvas canvas, Size size, GameObstacle o, double t) {
    final rect = o.rectFor(size);
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(math.min(10, rect.shortestSide * 0.45)));
    if (o.open && o.kind != ObstacleKind.gate) {
      // broken by the breaker joker: faint, cracked outline
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = Colors.white.withValues(alpha: 0.18),
      );
      final crack = Paint()
        ..color = Colors.white.withValues(alpha: 0.2)
        ..strokeWidth = 1.1;
      canvas.drawLine(rect.topLeft + Offset(rect.width * 0.2, 2), rect.center, crack);
      canvas.drawLine(rect.center, rect.bottomRight - Offset(rect.width * 0.25, 2), crack);
      canvas.drawLine(rect.center, rect.topRight - Offset(rect.width * 0.15, -3), crack);
      return;
    }
    switch (o.kind) {
      case ObstacleKind.gate:
        _drawGate(canvas, rect, rr, o.open, t);
      case ObstacleKind.wall:
        _drawWall(canvas, rect, rr);
      case ObstacleKind.bumper:
        _drawBumper(canvas, rect, rr, t);
      case ObstacleKind.fanLeft:
        _drawFlowZone(canvas, rect, rr, t, Hk.violet, const Offset(-1, 0));
      case ObstacleKind.fanRight:
        _drawFlowZone(canvas, rect, rr, t, Hk.violet, const Offset(1, 0));
      case ObstacleKind.boost:
        _drawFlowZone(canvas, rect, rr, t, Hk.cyan, const Offset(0, 1));
      case ObstacleKind.gravity:
        _drawGravity(canvas, rect, rr, t);
    }
  }

  void _glowEdge(Canvas canvas, RRect rr, Color color, {double alpha = 0.9, double width = 1.6}) {
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width * 4
        ..color = color.withValues(alpha: alpha * 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = color.withValues(alpha: alpha),
    );
  }

  void _drawGate(Canvas canvas, Rect rect, RRect rr, bool open, double t) {
    if (open) {
      final dash = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = Hk.cyan.withValues(alpha: 0.45);
      final path = Path()..addRRect(rr);
      for (final metric in path.computeMetrics()) {
        for (var d = 0.0; d < metric.length; d += 10) {
          canvas.drawPath(metric.extractPath(d, d + 5), dash);
        }
      }
      return;
    }
    canvas.drawRRect(
      rr,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [const Color(0xff3a1220), const Color(0xff1c0810)],
        ).createShader(rect),
    );
    // moving energy bars
    canvas.save();
    canvas.clipRRect(rr);
    final bar = Paint()
      ..strokeWidth = 2
      ..color = Hk.red.withValues(alpha: 0.5);
    final step = math.max(8.0, rect.height * 0.5);
    final shift = (t * 30) % step;
    for (var x = rect.left - rect.height + shift; x < rect.right; x += step) {
      canvas.drawLine(Offset(x, rect.bottom), Offset(x + rect.height, rect.top), bar);
    }
    canvas.restore();
    _glowEdge(canvas, rr, Hk.red);
    // lock glyph in the middle
    final c = rect.center;
    final s = math.min(rect.height * 0.55, 14.0);
    canvas.drawCircle(c, s * 0.95, Paint()..color = const Color(0xff1c0810));
    final body = Rect.fromCenter(center: c + Offset(0, s * 0.18), width: s * 0.9, height: s * 0.66);
    canvas.drawArc(
      Rect.fromCenter(center: c - Offset(0, s * 0.12), width: s * 0.56, height: s * 0.62),
      math.pi,
      math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.14
        ..color = Hk.red,
    );
    canvas.drawRRect(RRect.fromRectAndRadius(body, Radius.circular(s * 0.14)), Paint()..color = Hk.red);
  }

  void _drawWall(Canvas canvas, Rect rect, RRect rr) {
    canvas.drawRRect(
      rr.shift(const Offset(0, 4)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.4)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawRRect(
      rr,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff8b97ad), Color(0xff4b566c), Color(0xff2c3446)],
          stops: [0, 0.5, 1],
        ).createShader(rect),
    );
    // brushed lines
    canvas.save();
    canvas.clipRRect(rr);
    final brush = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 1;
    for (var y = rect.top + 2; y < rect.bottom; y += 3) {
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), brush);
    }
    canvas.restore();
    canvas.drawLine(
      rr.outerRect.topLeft + const Offset(6, 1.5),
      rr.outerRect.topRight + const Offset(-6, 1.5),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.5)
        ..strokeWidth = 1.2,
    );
    // rivets
    final rivet = Paint()..color = const Color(0xffc8d1e0).withValues(alpha: 0.8);
    final r = math.min(2.2, rect.shortestSide * 0.12);
    if (rect.width > rect.height) {
      canvas.drawCircle(Offset(rect.left + 7, rect.center.dy), r, rivet);
      canvas.drawCircle(Offset(rect.right - 7, rect.center.dy), r, rivet);
    } else {
      canvas.drawCircle(Offset(rect.center.dx, rect.top + 7), r, rivet);
      canvas.drawCircle(Offset(rect.center.dx, rect.bottom - 7), r, rivet);
    }
  }

  void _drawBumper(Canvas canvas, Rect rect, RRect rr, double t) {
    final pill = RRect.fromRectAndRadius(rect, Radius.circular(rect.shortestSide / 2));
    canvas.drawRRect(
      pill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [const Color(0xff4a3208), const Color(0xff221603)],
        ).createShader(rect),
    );
    _glowEdge(canvas, pill, Hk.gold, width: 2.2);
    final pulse = (math.sin(t * 5) + 1) / 2;
    canvas.drawRRect(
      pill.deflate(math.min(4, rect.shortestSide * 0.22)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Hk.gold.withValues(alpha: 0.3 + pulse * 0.3),
    );
  }

  void _drawFlowZone(Canvas canvas, Rect rect, RRect rr, double t, Color color, Offset dir) {
    canvas.drawRRect(rr, Paint()..color = color.withValues(alpha: 0.12));
    _glowEdge(canvas, rr, color, alpha: 0.6, width: 1.2);
    canvas.save();
    canvas.clipRRect(rr);
    final horizontal = dir.dy == 0;
    final s = math.min(rect.shortestSide * 0.42, 9.0);
    final span = horizontal ? rect.width : rect.height;
    final gap = s * 2.6;
    final move = (t * 40) % gap;
    final chevron = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.6, s * 0.32)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (var d = -gap + move; d < span + gap; d += gap) {
      final along = d / span;
      final fade = (math.sin(along.clamp(0.0, 1.0) * math.pi)).clamp(0.0, 1.0);
      chevron.color = Color.lerp(color, Colors.white, 0.3)!.withValues(alpha: 0.85 * fade);
      final p = Path();
      if (horizontal) {
        final x = dir.dx > 0 ? rect.left + d : rect.right - d;
        final cy = rect.center.dy;
        p
          ..moveTo(x - dir.dx * s * 0.6, cy - s)
          ..lineTo(x + dir.dx * s * 0.4, cy)
          ..lineTo(x - dir.dx * s * 0.6, cy + s);
      } else {
        final y = rect.top + d;
        final cx = rect.center.dx;
        p
          ..moveTo(cx - s, y - s * 0.6)
          ..lineTo(cx, y + s * 0.4)
          ..lineTo(cx + s, y - s * 0.6);
      }
      canvas.drawPath(p, chevron);
    }
    canvas.restore();
  }

  void _drawGravity(Canvas canvas, Rect rect, RRect rr, double t) {
    canvas.drawRRect(rr, Paint()..color = Hk.green.withValues(alpha: 0.08));
    _glowEdge(canvas, rr, Hk.green, alpha: 0.5, width: 1.2);
    canvas.save();
    canvas.clipRRect(rr);
    final c = rect.center;
    final maxR = rect.longestSide * 0.55;
    for (var i = 0; i < 3; i++) {
      final phase = ((t * 0.6 + i / 3) % 1.0);
      final r = maxR * (1 - phase);
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Hk.green.withValues(alpha: 0.6 * phase),
      );
    }
    canvas.drawCircle(c, math.min(4, rect.shortestSide * 0.2), Paint()..color = Hk.green);
    canvas.restore();
  }

  // ------------------------------------------------------------ collectibles
  void _drawCoin(Canvas canvas, Size size, Offset normalized, double t) {
    final c = Offset(normalized.dx * size.width, normalized.dy * size.height + math.sin(t * 2.4) * 2);
    final r = size.shortestSide * 0.021;
    canvas.drawCircle(
      c,
      r * 2.6,
      Paint()
        ..shader = RadialGradient(colors: [
          Hk.gold.withValues(alpha: 0.35),
          Hk.gold.withValues(alpha: 0),
        ]).createShader(Rect.fromCircle(center: c, radius: r * 2.6)),
    );
    final spin = math.cos(t * 2.2).abs() * 0.55 + 0.45;
    final face = Rect.fromCenter(center: c, width: r * 2 * spin, height: r * 2);
    canvas.drawOval(
      face,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffffe9a8), Hk.gold, Color(0xffc9781a)],
        ).createShader(face),
    );
    canvas.drawOval(
      face.deflate(r * 0.28),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.14
        ..color = const Color(0xfffff1c9).withValues(alpha: 0.7),
    );
  }

  void _drawKey(Canvas canvas, Size size, Offset normalized, double t) {
    final c = Offset(normalized.dx * size.width, normalized.dy * size.height + math.sin(t * 2) * 2.5);
    final r = size.shortestSide * 0.018;
    canvas.drawCircle(
      c,
      r * 3.4,
      Paint()
        ..shader = RadialGradient(colors: [
          Hk.cyan.withValues(alpha: 0.3),
          Hk.cyan.withValues(alpha: 0),
        ]).createShader(Rect.fromCircle(center: c, radius: r * 3.4)),
    );
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(-0.6 + math.sin(t * 1.6) * 0.1);
    final gold = Paint()
      ..shader = const LinearGradient(colors: [Color(0xffffe7a3), Hk.gold])
          .createShader(Rect.fromCircle(center: Offset.zero, radius: r * 3));
    canvas.drawCircle(
      Offset(-r * 1.2, 0),
      r * 0.95,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.55
        ..shader = gold.shader,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(-r * 0.3, -r * 0.28, r * 2.8, r * 0.56), Radius.circular(r * 0.28)),
      gold,
    );
    canvas.drawRect(Rect.fromLTWH(r * 1.6, 0, r * 0.45, r * 0.9), gold);
    canvas.drawRect(Rect.fromLTWH(r * 0.9, 0, r * 0.45, r * 0.65), gold);
    canvas.restore();
  }

  // ------------------------------------------------------------------- ball
  void _drawAim(Canvas canvas, Size size, Offset ball, double t) {
    final target = ball + Offset(run.aimVector.dx * size.width, run.aimVector.dy * size.height);
    final delta = target - ball;
    final len = delta.distance;
    if (len < 4) return;
    final dir = delta / len;
    final dots = (len / 14).floor();
    for (var i = 1; i <= dots; i++) {
      final f = i / (dots + 1);
      final p = ball + dir * (len * f);
      canvas.drawCircle(
        p,
        2.6 - f * 0.8,
        Paint()..color = Colors.white.withValues(alpha: 0.85 - f * 0.45),
      );
    }
    final pulse = (math.sin(t * 6) + 1) / 2;
    canvas.drawCircle(
      target,
      10 + pulse * 3,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Hk.orange.withValues(alpha: 0.9),
    );
    canvas.drawCircle(target, 3.5, Paint()..color = Hk.orange);
  }

  void _drawTrail(Canvas canvas, Size size, double ballRadius) {
    final trail = run.trail;
    if (trail.length < 2) return;
    for (var i = 1; i < trail.length; i++) {
      final f = i / (trail.length - 1);
      final a = Offset(trail[i - 1].dx * size.width, trail[i - 1].dy * size.height);
      final b = Offset(trail[i].dx * size.width, trail[i].dy * size.height);
      final color = Color.lerp(skin.trailStart, skin.trailEnd, f)!;
      canvas.drawLine(
        a,
        b,
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = ballRadius * (0.5 + f * 1.3)
          ..color = color.withValues(alpha: f * 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }
  }

  void _drawBall(Canvas canvas, Size size, Offset ball, double r, double swish) {
    // contact shadow on the court
    canvas.drawOval(
      Rect.fromCenter(center: ball + Offset(0, r * 1.05), width: r * 2.1, height: r * 0.7),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.4 * (1 - swish))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(
      ball,
      r * 1.6,
      Paint()
        ..shader = RadialGradient(colors: [
          skin.glow.withValues(alpha: (skin.glow.a * 0.9).clamp(0.0, 1.0)),
          skin.glow.withValues(alpha: 0),
        ]).createShader(Rect.fromCircle(center: ball, radius: r * 1.6)),
    );
    canvas.drawCircle(
      ball,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.45),
          radius: 1.05,
          colors: [skin.highlight, skin.base, skin.shadow],
          stops: const [0, 0.55, 1],
        ).createShader(Rect.fromCircle(center: ball, radius: r)),
    );
    final seam = Paint()
      ..color = skin.seam.withValues(alpha: 0.75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, r * 0.1);
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: ball, radius: r)));
    canvas.drawLine(ball + Offset(-r, 0), ball + Offset(r, 0), seam);
    canvas.drawLine(ball + Offset(0, -r), ball + Offset(0, r), seam);
    canvas.drawArc(Rect.fromCenter(center: ball + Offset(-r * 0.95, 0), width: r * 1.3, height: r * 2.1), -math.pi / 2, math.pi, false, seam);
    canvas.drawArc(Rect.fromCenter(center: ball + Offset(r * 0.95, 0), width: r * 1.3, height: r * 2.1), math.pi / 2, math.pi, false, seam);
    canvas.restore();
    canvas.drawCircle(
      ball + Offset(-r * 0.34, -r * 0.38),
      r * 0.28,
      Paint()
        ..shader = RadialGradient(colors: [
          Colors.white.withValues(alpha: 0.55),
          Colors.white.withValues(alpha: 0),
        ]).createShader(Rect.fromCircle(center: ball + Offset(-r * 0.34, -r * 0.38), radius: r * 0.28)),
    );
  }

  void _drawChaser(Canvas canvas, Size size, Offset normalized, double t) {
    final c = Offset(normalized.dx * size.width, normalized.dy * size.height);
    final r = size.shortestSide * 0.036;
    canvas.drawCircle(
      c,
      r * 2.6,
      Paint()
        ..shader = RadialGradient(colors: [
          Hk.red.withValues(alpha: 0.3),
          Hk.red.withValues(alpha: 0),
        ]).createShader(Rect.fromCircle(center: c, radius: r * 2.6)),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.3, -0.4),
          colors: [Color(0xff2b3350), Color(0xff0c0f1a)],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(
      c,
      r * 1.3,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Hk.red.withValues(alpha: 0.5 + math.sin(t * 6) * 0.2),
    );
    final slit = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c, width: r * 1.1, height: r * 0.32),
      Radius.circular(r * 0.16),
    );
    canvas.drawRRect(slit, Paint()..color = const Color(0xffff8fa0));
  }

  void _drawPowerAura(Canvas canvas, Size size, Offset ball, double r, double t) {
    final slow = run.slowMoSeconds > 0;
    final color = slow ? const Color(0xff7cc4ff) : Hk.cyan;
    final radius = r * (2.3 + math.sin(t * 8) * 0.15);
    canvas.drawCircle(
      ball,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color.withValues(alpha: 0.6),
    );
    canvas.drawCircle(
      ball,
      radius * 1.3,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..color = color.withValues(alpha: 0.12)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    if (run.guideSeconds <= 0) return;
    final rim = run.currentGoal;
    final target = Offset(rim.center.dx * size.width, rim.center.dy * size.height);
    final delta = target - ball;
    final len = delta.distance;
    if (len < 1) return;
    final dir = delta / len;
    final dash = Paint()
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..color = Hk.cyan.withValues(alpha: 0.45);
    for (var d = (t * 40) % 16; d < len; d += 16) {
      canvas.drawLine(ball + dir * d, ball + dir * math.min(len, d + 7), dash);
    }
  }

  void _drawPowerStatus(Canvas canvas, Size size, double t) {
    final text = run.slowMoSeconds > 0
        ? 'ENGEL KIRILDI'
        : run.guideSeconds > 0
            ? 'ROTA DESTEĞİ'
            : '';
    if (text.isEmpty) return;
    final color = run.slowMoSeconds > 0 ? const Color(0xff7cc4ff) : Hk.cyan;
    final rect = Rect.fromCenter(center: Offset(size.width / 2, 24), width: 150, height: 26);
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(13));
    canvas.drawRRect(rr, Paint()..color = const Color(0xe60a1020));
    _glowEdge(canvas, rr, color, alpha: 0.7 + math.sin(t * 6).abs() * 0.3, width: 1.2);
    _text(canvas, rect.center, text, Hk.caps(12, color: Colors.white));
  }

  // --------------------------------------------------------------- results
  void _drawWinResult(Canvas canvas, Size size, RRect board) {
    final reveal = Curves.easeOutCubic.transform(((run.winAnimation - 0.78) / 0.22).clamp(0.0, 1.0));
    canvas.drawRRect(board, Paint()..color = const Color(0xff02040a).withValues(alpha: 0.55 * reveal));
    final panel = Rect.fromCenter(
      center: size.center(Offset(0, 16 * (1 - reveal))),
      width: math.min(size.width * 0.86, 360),
      height: 214,
    );
    final rr = RRect.fromRectAndRadius(panel, const Radius.circular(22));
    canvas.drawRRect(
      rr.shift(const Offset(0, 12)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45 * reveal)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
    );
    canvas.drawRRect(
      rr,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [const Color(0xff161f38).withValues(alpha: reveal), const Color(0xff0a1020).withValues(alpha: reveal)],
        ).createShader(panel),
    );
    _glowEdge(canvas, rr, Hk.orange, alpha: 0.55 * reveal, width: 1.2);
    _text(canvas, panel.topCenter + const Offset(0, 26), 'BÖLÜM TAMAMLANDI', Hk.caps(13, color: Hk.orange.withValues(alpha: reveal)));
    _drawStars(canvas, panel.topCenter + const Offset(0, 62), run.starRating, reveal);
    _text(canvas, panel.center + const Offset(0, 4), '${run.score}', Hk.headline(40, color: Colors.white.withValues(alpha: reveal), italic: true));
    _text(canvas, panel.center + const Offset(0, 30), 'PUAN', Hk.caps(11, color: Hk.textMuted.withValues(alpha: reveal)));
    final rowY = panel.bottom - 40;
    _drawResultCell(canvas, Offset(panel.left + panel.width / 6, rowY), 'HIZ', '${run.timeLeftSeconds}s', run.earnedTimeStar, reveal);
    _drawResultCell(canvas, Offset(panel.center.dx, rowY), 'KONTROL', '${run.moves} hamle', run.earnedSkillStar, reveal);
    _drawResultCell(canvas, Offset(panel.right - panel.width / 6, rowY), 'BONUS', '${run.collectedCoins}/${run.totalBonusCoins}', run.earnedBonusStar, reveal);
  }

  void _drawResultCell(Canvas canvas, Offset c, String label, String value, bool earned, double reveal) {
    final color = earned ? Hk.gold : Colors.white.withValues(alpha: 0.35);
    _drawStar(canvas, c - const Offset(0, 14), 7, color.withValues(alpha: color.a * reveal));
    _text(canvas, c + const Offset(0, 4), value, Hk.number(15, color: (earned ? Colors.white : Hk.textSoft).withValues(alpha: reveal)));
    _text(canvas, c + const Offset(0, 21), label, Hk.caps(9.5, color: Hk.textMuted.withValues(alpha: reveal)));
  }

  void _drawFail(Canvas canvas, Size size, RRect board) {
    canvas.drawRRect(board, Paint()..color = const Color(0xff02040a).withValues(alpha: 0.6));
    final c = size.center(Offset.zero);
    canvas.drawCircle(
      c - const Offset(0, 56),
      26,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = Hk.red.withValues(alpha: 0.7),
    );
    final arrow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..color = Hk.red;
    canvas.drawArc(Rect.fromCircle(center: c - const Offset(0, 56), radius: 12), -math.pi * 0.2, math.pi * 1.5, false, arrow);
    _text(canvas, c - const Offset(0, 8), 'TEKRAR DENE', Hk.headline(34, italic: true));
    _text(canvas, c + const Offset(0, 24), 'Bölümü yeniden başlatmak için dokun', Hk.body(13.5));
  }

  void _drawStars(Canvas canvas, Offset center, int stars, double reveal) {
    for (var i = 0; i < 3; i++) {
      final dx = (i - 1) * 40.0;
      final big = i == 1;
      final on = i < stars;
      final c = center + Offset(dx, big ? -4 : 2);
      if (on) {
        canvas.drawCircle(
          c,
          big ? 22 : 18,
          Paint()
            ..shader = RadialGradient(colors: [
              Hk.gold.withValues(alpha: 0.4 * reveal),
              Hk.gold.withValues(alpha: 0),
            ]).createShader(Rect.fromCircle(center: c, radius: big ? 22 : 18)),
        );
      }
      _drawStar(canvas, c, big ? 15 : 12, on ? Hk.gold.withValues(alpha: reveal) : Colors.white.withValues(alpha: 0.18 * reveal));
    }
  }

  void _drawStar(Canvas canvas, Offset center, double radius, Color color) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final r = i.isEven ? radius : radius * 0.48;
      final a = -math.pi / 2 + i * math.pi / 5;
      final p = center + Offset(math.cos(a) * r, math.sin(a) * r);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _text(Canvas canvas, Offset center, String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 400);
    painter.paint(canvas, center - Offset(painter.width / 2, painter.height / 2));
  }

  @override
  bool shouldRepaint(covariant GamePainter oldDelegate) => true;
}
