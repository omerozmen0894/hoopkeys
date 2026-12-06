part of '../main.dart';

/// Short sound effects and the haptics that go with them.
///
/// Every cue keeps a couple of preloaded low-latency players so rapid sounds
/// (bounces, coins) start instantly. Sound never blocks or breaks gameplay:
/// any audio error is swallowed.
class GameSound {
  GameSound._();

  static final GameSound instance = GameSound._();
  static const _prefsKey = 'sound_enabled';

  final Map<String, Future<_SfxVoices?>> _voices = {};
  final Map<String, DateTime> _lastPlayed = {};
  bool _enabled = true;
  bool _loaded = false;

  bool get enabled => _enabled;

  static const Map<GameSfx, _Cue> _cues = {
    GameSfx.launch: _Cue('launch.wav', 0.7, 60),
    GameSfx.bounce: _Cue('bounce.wav', 0.8, 70, voices: 3),
    GameSfx.wall: _Cue('wall.wav', 0.55, 70, voices: 3),
    GameSfx.bumper: _Cue('bumper.wav', 0.75, 80, voices: 2),
    GameSfx.gate: _Cue('gate.wav', 0.8, 120),
    GameSfx.coin: _Cue('coin.wav', 0.7, 50, voices: 3),
    GameSfx.key: _Cue('key.wav', 0.75, 120),
    GameSfx.boost: _Cue('boost.wav', 0.45, 220),
    GameSfx.nudge: _Cue('nudge.wav', 0.6, 50, voices: 2),
    GameSfx.denied: _Cue('denied.wav', 0.6, 120),
    GameSfx.rim: _Cue('rim.wav', 0.7, 90, voices: 2),
    GameSfx.swish: _Cue('swish.wav', 0.95, 300),
    GameSfx.score: _Cue('score.wav', 0.95, 300),
    GameSfx.fail: _Cue('fail.wav', 0.6, 400),
    GameSfx.joker: _Cue('joker.wav', 0.75, 150),
  };

  Future<void> init() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(_prefsKey) ?? true;
    } catch (_) {
      _enabled = true;
    }
    for (final cue in _cues.values) {
      unawaited(_load(cue.file, cue.volume, cue.voices));
    }
    for (final file in const [
      'win.wav',
      'star1.wav',
      'star2.wav',
      'star3.wav',
      'tap.wav',
    ]) {
      unawaited(_load(file, 0.8, 1));
    }
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsKey, value);
    } catch (_) {
      // Preference is a nicety; keep the in-memory value.
    }
  }

  /// Gameplay cue with its matching haptic.
  void play(GameSfx sfx) {
    _haptic(sfx);
    final cue = _cues[sfx];
    if (cue == null) return;
    _play(
      cue.file,
      cue.volume,
      cue.voices,
      Duration(milliseconds: cue.cooldownMs),
    );
  }

  void win() => _play('win.wav', 0.85, 1, const Duration(milliseconds: 600));

  /// Result-card star reveal, rising in pitch from 1 to 3.
  void star(int index) {
    HapticFeedback.lightImpact();
    _play(
      'star${index.clamp(1, 3)}.wav',
      0.8,
      1,
      const Duration(milliseconds: 60),
    );
  }

  void tap() => _play('tap.wav', 0.6, 1, const Duration(milliseconds: 40));

  void _haptic(GameSfx sfx) {
    switch (sfx) {
      case GameSfx.launch:
      case GameSfx.bumper:
      case GameSfx.gate:
        HapticFeedback.mediumImpact();
      case GameSfx.swish:
      case GameSfx.score:
      case GameSfx.fail:
        HapticFeedback.heavyImpact();
      case GameSfx.wall:
      case GameSfx.rim:
      case GameSfx.coin:
      case GameSfx.key:
      case GameSfx.joker:
        HapticFeedback.lightImpact();
      case GameSfx.nudge:
      case GameSfx.denied:
        HapticFeedback.selectionClick();
      case GameSfx.bounce:
      case GameSfx.boost:
        break;
    }
  }

  Future<_SfxVoices?> _load(String file, double volume, int voices) {
    return _voices.putIfAbsent(file, () async {
      try {
        final players = <AudioPlayer>[];
        for (var i = 0; i < voices; i++) {
          final player = AudioPlayer(playerId: 'hk_${file}_$i');
          await player.setReleaseMode(ReleaseMode.stop);
          await player.setPlayerMode(PlayerMode.lowLatency);
          await player.setSource(AssetSource('audio/$file'));
          await player.setVolume(volume);
          players.add(player);
        }
        return _SfxVoices(players);
      } catch (_) {
        return null;
      }
    });
  }

  void _play(String file, double volume, int voices, Duration cooldown) {
    if (!_enabled) return;
    final now = DateTime.now();
    final last = _lastPlayed[file];
    if (last != null && now.difference(last) < cooldown) return;
    _lastPlayed[file] = now;
    unawaited(() async {
      try {
        final loaded = await _load(file, volume, voices);
        if (loaded == null) return;
        final player = loaded.next();
        await player.stop();
        await player.resume();
      } catch (_) {
        // Missing audio device, interrupted session...: stay silent.
      }
    }());
  }
}

class _Cue {
  const _Cue(this.file, this.volume, this.cooldownMs, {this.voices = 1});

  final String file;
  final double volume;
  final int cooldownMs;
  final int voices;
}

class _SfxVoices {
  _SfxVoices(this.players);

  final List<AudioPlayer> players;
  int _next = 0;

  AudioPlayer next() {
    final player = players[_next % players.length];
    _next++;
    return player;
  }
}
