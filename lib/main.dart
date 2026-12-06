import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:app_tracking_transparency/app_tracking_transparency.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
// Flutter 3.47+ flags this import in favour of the separate material_ui
// package; it still works, and switching packages is a separate migration.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_options.dart';

part 'game/arena_painter.dart';
part 'game/game_sound.dart';
part 'monetization/hk_monetization.dart';
part 'ui/hk_overlays.dart';
part 'ui/hk_style.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // A vertical drop game: phones stay in portrait. (Large screens may still
  // rotate; the play screen keeps the court portrait-shaped there.)
  unawaited(
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]),
  );
  unawaited(GameSound.instance.init());
  // Purchases are listened to from launch so a payment that finished while
  // the app was closed is still delivered.
  unawaited(
    HkEntitlements.instance.load().then((_) => HkStore.instance.start()),
  );
  runApp(const TapDropArenaApp());
}

class TapDropArenaApp extends StatefulWidget {
  const TapDropArenaApp({
    super.key,
    bool? firebaseReady,
    bool? initialFirebaseReady,
  }) : initialFirebaseReady = initialFirebaseReady ?? firebaseReady;

  final bool? initialFirebaseReady;

  @override
  State<TapDropArenaApp> createState() => _TapDropArenaAppState();
}

class _TapDropArenaAppState extends State<TapDropArenaApp> {
  late bool _firebaseReady;
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    _firebaseReady = widget.initialFirebaseReady ?? false;
    if (widget.initialFirebaseReady == null) {
      unawaited(_bootFirebase());
    }
    // Consent form, tracking prompt and ads once the first frame is up.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(HkAds.instance.start(askKvkk: _askKvkk)),
    );
  }

  /// The KVKK question about personalised ads (players in Türkiye).
  Future<bool?> _askKvkk() async {
    final context = _navigatorKey.currentContext;
    if (context == null || !context.mounted) return null;
    return showHkKvkkConsentDialog(context);
  }

  Future<void> _bootFirebase() async {
    final ready = await GameBackend.boot();
    if (!mounted) return;
    setState(() => _firebaseReady = ready);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'Hoop Keys',
      theme: Hk.theme(),
      home: AuthGate(firebaseReady: _firebaseReady),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key, required this.firebaseReady});

  final bool firebaseReady;

  @override
  Widget build(BuildContext context) {
    if (!firebaseReady) {
      return const AuthScreen(firebaseReady: false);
    }
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        final user = snapshot.data;
        if (user == null) return const AuthScreen(firebaseReady: true);
        return GameShell(
          key: ValueKey(user.uid),
          player: PlayerProfile.fromFirebase(user),
        );
      },
    );
  }
}

class PlayerProfile {
  const PlayerProfile({
    required this.uid,
    required this.name,
    required this.emailLabel,
    required this.isAnonymous,
    required this.isFirebaseBacked,
  });

  factory PlayerProfile.fromFirebase(User user) {
    final email = user.email ?? '';
    final fallbackName = email.split('@').first.trim();
    return PlayerProfile(
      uid: user.uid,
      name:
          user.displayName ?? (fallbackName.isEmpty ? 'Oyuncu' : fallbackName),
      emailLabel: user.isAnonymous ? 'Misafir oyuncu' : email,
      isAnonymous: user.isAnonymous,
      isFirebaseBacked: true,
    );
  }

  factory PlayerProfile.offlineGuest() {
    return const PlayerProfile(
      uid: GameBackend.offlineGuestUid,
      name: 'Misafir',
      emailLabel: 'Misafir oyuncu',
      isAnonymous: true,
      isFirebaseBacked: false,
    );
  }

  final String uid;
  final String name;
  final String emailLabel;
  final bool isAnonymous;
  final bool isFirebaseBacked;
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.firebaseReady});

  final bool firebaseReady;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  bool _register = false;
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!widget.firebaseReady) {
      setState(() => _message = 'Firebase bağlantısı hazır değil.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (_register) {
        final credential = await FirebaseAuth.instance
            .createUserWithEmailAndPassword(
              email: _email.text.trim(),
              password: _password.text,
            );
        await credential.user?.updateDisplayName(
          _name.text.trim().isEmpty ? 'Oyuncu' : _name.text.trim(),
        );
        await GameBackend().saveProfileName(
          _name.text.trim().isEmpty ? 'Oyuncu' : _name.text.trim(),
        );
      } else {
        await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: _email.text.trim(),
          password: _password.text,
        );
      }
    } on FirebaseAuthException catch (error) {
      setState(() => _message = AuthCopy.message(error));
    } catch (error) {
      setState(() => _message = AuthCopy.generic(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _guestLogin() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (!widget.firebaseReady) {
        _openOfflineGuest();
        return;
      }
      final credential = await FirebaseAuth.instance.signInAnonymously();
      await credential.user?.updateDisplayName('Misafir');
      await GameBackend().saveProfileName('Misafir');
    } catch (_) {
      _openOfflineGuest();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openOfflineGuest() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder:
            (_) => GameShell(
              key: const ValueKey(GameBackend.offlineGuestUid),
              player: PlayerProfile.offlineGuest(),
            ),
      ),
    );
  }

  Future<void> _resetPassword() async {
    if (_email.text.trim().isEmpty) {
      setState(() => _message = 'Şifre sıfırlama için email yaz.');
      return;
    }
    setState(() => _busy = true);
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(
        email: _email.text.trim(),
      );
      setState(() => _message = 'Şifre sıfırlama maili gönderildi.');
    } on FirebaseAuthException catch (error) {
      setState(() => _message = AuthCopy.message(error));
    } catch (error) {
      setState(() => _message = AuthCopy.generic(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: HkArenaBackdrop()),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 430),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const LoginGameMark(),
                      const SizedBox(height: 22),
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: const Color(0xff0e1528).withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(26),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.1),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(
                                0xffff7a1a,
                              ).withValues(alpha: 0.12),
                              blurRadius: 34,
                              offset: const Offset(0, 18),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SegmentedButton<bool>(
                              segments: const [
                                ButtonSegment(
                                  value: false,
                                  label: Text('Giriş'),
                                  icon: Icon(Icons.login),
                                ),
                                ButtonSegment(
                                  value: true,
                                  label: Text('Kayıt'),
                                  icon: Icon(Icons.person_add),
                                ),
                              ],
                              selected: {_register},
                              onSelectionChanged:
                                  _busy
                                      ? null
                                      : (value) => setState(
                                        () => _register = value.single,
                                      ),
                            ),
                            if (!widget.firebaseReady) ...[
                              const SizedBox(height: 12),
                              const OfflineFirebaseBanner(),
                            ],
                            if (_register) ...[
                              const SizedBox(height: 12),
                              TextField(
                                controller: _name,
                                decoration: const InputDecoration(
                                  labelText: 'Oyuncu adi',
                                  prefixIcon: Icon(Icons.badge_outlined),
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            TextField(
                              controller: _email,
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(
                                labelText: 'Email',
                                prefixIcon: Icon(Icons.email_outlined),
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _password,
                              obscureText: true,
                              decoration: const InputDecoration(
                                labelText: 'Şifre',
                                prefixIcon: Icon(Icons.lock_outline),
                                border: OutlineInputBorder(),
                              ),
                            ),
                            if (_message != null) ...[
                              const SizedBox(height: 12),
                              Text(
                                _message!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Color(0xffffc46b),
                                ),
                              ),
                            ],
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: _busy ? null : _submit,
                              icon: Icon(
                                _register ? Icons.person_add : Icons.login,
                              ),
                              label: Text(_register ? 'Kayıt Ol' : 'Giriş Yap'),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: _busy ? null : _guestLogin,
                              icon: const Icon(Icons.person_outline),
                              label: const Text('Misafir Olarak Başla'),
                            ),
                            TextButton(
                              onPressed: _busy ? null : _resetPassword,
                              child: const Text('Şifremi unuttum'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class GameShell extends StatefulWidget {
  const GameShell({super.key, required this.player});

  final PlayerProfile player;

  @override
  State<GameShell> createState() => _GameShellState();
}

class _GameShellState extends State<GameShell> {
  final _backend = GameBackend();
  int _tab = 0;
  int _selectedLevelIndex = 0;
  int _unlockedLevelIndex = 0;
  int _coins = 0;
  int _routeJokers = 3;
  int _breakerJokers = 3;
  int _keyJokers = 3;
  int _seasonXp = 0;
  int _dailyWins = 0;
  int _dailyBonusCoins = 0;
  int _dailyStars = 0;
  int _dailyClaimMask = 0;
  int _bestStreak = 0;
  int _currentStreak = 0;
  int _totalStars = 0;
  int _totalWins = 0;
  String _lastLoginRewardKey = '';
  int _lives = 5;
  String _lastLifeRefillIso = '';
  int _achievementMask = 0;
  String _seasonRewardKey = '';
  int _chestClaimMask = 0;
  int _skinShards = 0;
  String _inviteCode = '';
  BallSkin _activeSkin = BallSkin.classic;
  Set<BallSkin> _ownedSkins = {BallSkin.classic};
  CourtTheme _activeCourtTheme = CourtTheme.classic;
  Set<CourtTheme> _ownedCourtThemes = {CourtTheme.classic};
  bool _premium = false;
  String _playerName = 'Oyuncu';
  String _dailyKey = DailyQuest.todayKey();
  Timer? _lifeTimer;

  static const lifeRefillPrice = 150;

  @override
  void initState() {
    super.initState();
    _playerName = widget.player.name;
    _loadProgress();
    _loadEconomy();
    // Lives come back every few minutes while the app is open, too.
    _lifeTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _refillLivesIfDue(),
    );
    HkStore.instance.attach(_onStoreGrant);
  }

  @override
  void dispose() {
    _lifeTimer?.cancel();
    HkStore.instance.detach(_onStoreGrant);
    super.dispose();
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// Delivers a store purchase into this player's game.
  void _onStoreGrant(String productId, bool firstTime) {
    if (!mounted) return;
    switch (productId) {
      case HkProducts.premium:
        setState(() => _ownedSkins = {..._ownedSkins, BallSkin.galaxy});
        unawaited(_activatePremium());
        _toast('Premium aktif: reklamsız oyun, 2 kat coin, Galaksi top.');
      case HkProducts.removeAds:
        _toast('Araya giren reklamlar kapatıldı. Teşekkürler!');
      case HkProducts.starterPack:
        if (!firstTime) {
          _toast('Başlangıç paketi zaten hesabında.');
          return;
        }
        setState(() {
          _coins += HkProducts.starterCoins;
          _routeJokers += HkProducts.starterJokers;
          _breakerJokers += HkProducts.starterJokers;
          _keyJokers += HkProducts.starterJokers;
          _ownedSkins = {..._ownedSkins, BallSkin.neon};
        });
        unawaited(_saveEconomySnapshot());
        _toast(
          'Başlangıç paketi eklendi: ${hkNumber(HkProducts.starterCoins)} coin, jokerler ve Neon top.',
        );
      default:
        final coins = HkProducts.coinsFor(productId);
        if (coins <= 0) return;
        // Bought coins are not doubled by Premium: that is for level rewards.
        setState(() => _coins += coins);
        unawaited(_saveEconomySnapshot());
        _toast('${hkNumber(coins)} coin eklendi. Teşekkürler!');
    }
  }

  /// Rewarded ad for a placement with a daily limit; true when watched.
  Future<bool> _watchRewarded(String kind, int limit) async {
    if (!await HkAdRewards.canUse(kind, limit)) {
      _toast('Bugünlük reklam hakkın doldu, yarın yenilenir.');
      return false;
    }
    if (!HkAds.instance.rewardedReady) {
      _toast('Reklam şu an hazır değil, birazdan tekrar dene.');
      return false;
    }
    final watched = await HkAds.instance.showRewarded();
    if (watched) await HkAdRewards.markUsed(kind);
    return watched;
  }

  Future<bool> _adForLife() async {
    if (_lives >= GameEconomy.maxLives) return true;
    if (!await _watchRewarded('life', HkAdRewards.lifeLimit)) return false;
    if (!mounted) return false;
    setState(() {
      _lives = math.min(GameEconomy.maxLives, _lives + 1);
      if (_lives >= GameEconomy.maxLives) {
        _lastLifeRefillIso = DateTime.now().toIso8601String();
      }
    });
    unawaited(_saveEconomySnapshot());
    return true;
  }

  Future<bool> _adForCoins() async {
    if (!await _watchRewarded('coins', HkAdRewards.coinsLimit)) return false;
    if (!mounted) return false;
    setState(() => _coins += HkAdRewards.coinsReward);
    unawaited(_saveEconomySnapshot());
    _toast('+${HkAdRewards.coinsReward} coin eklendi.');
    return true;
  }

  Future<bool> _adForJoker(PowerUpKind kind) async {
    if (!await _watchRewarded('joker', HkAdRewards.jokerLimit)) return false;
    if (!mounted) return false;
    setState(() {
      switch (kind) {
        case PowerUpKind.route:
          _routeJokers += 1;
        case PowerUpKind.breaker:
          _breakerJokers += 1;
        case PowerUpKind.key:
          _keyJokers += 1;
      }
    });
    unawaited(_saveEconomySnapshot());
    return true;
  }

  /// The level's coin reward once more, for watching an ad on the result.
  Future<bool> _adForDoubleReward(int coins) async {
    if (!await _watchRewarded('double', 20)) return false;
    await _addCoins(coins);
    return true;
  }

  Duration get _lifeInterval =>
      const Duration(minutes: GameEconomy.lifeRefillMinutes);

  DateTime get _lastLifeRefill =>
      DateTime.tryParse(_lastLifeRefillIso) ?? DateTime.now();

  /// Time until the next life, or null when lives are full.
  Duration? get _nextLifeIn {
    if (_lives >= GameEconomy.maxLives) return null;
    final left = _lastLifeRefill.add(_lifeInterval).difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  void _refillLivesIfDue() {
    if (!mounted || _lives >= GameEconomy.maxLives) return;
    final last = _lastLifeRefill;
    final gained =
        DateTime.now().difference(last).inMinutes ~/
        GameEconomy.lifeRefillMinutes;
    if (gained <= 0) {
      // Only the countdown moved; refresh it on the screen.
      setState(() {});
      return;
    }
    setState(() {
      _lives = math.min(GameEconomy.maxLives, _lives + gained);
      _lastLifeRefillIso =
          _lives >= GameEconomy.maxLives
              ? DateTime.now().toIso8601String()
              : last.add(_lifeInterval * gained).toIso8601String();
    });
    unawaited(_saveEconomySnapshot());
  }

  Future<bool> _buyLifeRefill() async {
    if (_coins < lifeRefillPrice || _lives >= GameEconomy.maxLives) {
      return _lives > 0;
    }
    setState(() {
      _coins -= lifeRefillPrice;
      _lives = GameEconomy.maxLives;
      _lastLifeRefillIso = DateTime.now().toIso8601String();
    });
    await _saveEconomySnapshot();
    return true;
  }

  Future<void> _loadProgress() async {
    final savedName = await _backend.loadProfileName(widget.player.uid);
    final progress = (await _backend.loadProgress(
      widget.player.uid,
    )).clamp(0, GameLevel.samples.length - 1);
    if (!mounted) return;
    setState(() {
      if (savedName != null && savedName.trim().isNotEmpty) {
        _playerName = savedName;
      }
      _unlockedLevelIndex = progress;
      _selectedLevelIndex = progress;
    });
  }

  Future<void> _loadEconomy() async {
    final economy = await _backend.loadEconomy(widget.player.uid);
    if (!mounted) return;
    setState(() {
      _coins = economy.coins;
      _routeJokers = economy.routeJokers;
      _breakerJokers = economy.breakerJokers;
      _keyJokers = economy.keyJokers;
      _seasonXp = economy.seasonXp;
      _dailyWins = economy.dailyWins;
      _dailyBonusCoins = economy.dailyBonusCoins;
      _dailyStars = economy.dailyStars;
      _dailyClaimMask = economy.dailyClaimMask;
      _bestStreak = economy.bestStreak;
      _currentStreak = economy.currentStreak;
      _totalStars = economy.totalStars;
      _totalWins = economy.totalWins;
      _lastLoginRewardKey = economy.lastLoginRewardKey;
      _lives = economy.lives;
      _lastLifeRefillIso = economy.lastLifeRefillIso;
      _dailyKey = economy.dailyKey;
      _achievementMask = economy.achievementMask;
      _seasonRewardKey = economy.seasonRewardKey;
      _chestClaimMask = economy.chestClaimMask;
      _skinShards = economy.skinShards;
      _inviteCode =
          economy.inviteCode.isEmpty
              ? InviteReward.codeFor(widget.player.uid)
              : economy.inviteCode;
      _activeSkin = economy.activeSkin;
      _ownedSkins = economy.ownedSkins;
      _activeCourtTheme = economy.activeCourtTheme;
      _ownedCourtThemes = economy.ownedCourtThemes;
      _premium = economy.premium;
    });
    if (HkEntitlements.instance.premium && !_premium) {
      // Bought on this device's store account: applies to this player too.
      setState(() => _ownedSkins = {..._ownedSkins, BallSkin.galaxy});
      unawaited(_activatePremium());
    }
    unawaited(_claimLoginRewardIfNeeded());
    unawaited(_claimSeasonRewardIfReady());
  }

  Future<void> _unlockNext(int finishedLevel) async {
    final next = math.min(finishedLevel + 1, GameLevel.samples.length - 1);
    if (next <= _unlockedLevelIndex) return;
    await _backend.saveProgress(widget.player.uid, next);
    if (mounted) setState(() => _unlockedLevelIndex = next);
  }

  Future<void> _addCoins(int value) async {
    final reward = _premium ? value * 2 : value;
    final coins = _coins + reward;
    await _backend.saveEconomy(
      widget.player.uid,
      coins: coins,
      premium: _premium,
      routeJokers: _routeJokers,
      breakerJokers: _breakerJokers,
      keyJokers: _keyJokers,
      seasonXp: _seasonXp,
      dailyWins: _dailyWins,
      dailyBonusCoins: _dailyBonusCoins,
      dailyStars: _dailyStars,
      dailyClaimMask: _dailyClaimMask,
      bestStreak: _bestStreak,
      currentStreak: _currentStreak,
      totalStars: _totalStars,
      totalWins: _totalWins,
      lastLoginRewardKey: _lastLoginRewardKey,
      lives: _lives,
      lastLifeRefillIso: _lastLifeRefillIso,
      achievementMask: _achievementMask,
      seasonRewardKey: _seasonRewardKey,
      chestClaimMask: _chestClaimMask,
      skinShards: _skinShards,
      inviteCode: _inviteCode,
      activeSkin: _activeSkin,
      ownedSkins: _ownedSkins,
      activeCourtTheme: _activeCourtTheme,
      ownedCourtThemes: _ownedCourtThemes,
    );
    if (mounted) setState(() => _coins = coins);
  }

  Future<void> _activatePremium() async {
    await _backend.saveEconomy(
      widget.player.uid,
      coins: _coins,
      premium: true,
      routeJokers: _routeJokers,
      breakerJokers: _breakerJokers,
      keyJokers: _keyJokers,
      seasonXp: _seasonXp,
      dailyWins: _dailyWins,
      dailyBonusCoins: _dailyBonusCoins,
      dailyStars: _dailyStars,
      dailyClaimMask: _dailyClaimMask,
      bestStreak: _bestStreak,
      currentStreak: _currentStreak,
      totalStars: _totalStars,
      totalWins: _totalWins,
      lastLoginRewardKey: _lastLoginRewardKey,
      lives: _lives,
      lastLifeRefillIso: _lastLifeRefillIso,
      achievementMask: _achievementMask,
      seasonRewardKey: _seasonRewardKey,
      chestClaimMask: _chestClaimMask,
      skinShards: _skinShards,
      inviteCode: _inviteCode,
      activeSkin: _activeSkin,
      ownedSkins: _ownedSkins,
      activeCourtTheme: _activeCourtTheme,
      ownedCourtThemes: _ownedCourtThemes,
    );
    if (mounted) setState(() => _premium = true);
  }

  Future<void> _equipSkin(BallSkin skin) async {
    if (!_ownedSkins.contains(skin)) return;
    setState(() => _activeSkin = skin);
    await _saveEconomySnapshot();
  }

  Future<void> _buySkin(BallSkin skin) async {
    if (_ownedSkins.contains(skin) || _coins < skin.price) return;
    setState(() {
      _coins -= skin.price;
      _ownedSkins = {..._ownedSkins, skin};
      _activeSkin = skin;
    });
    await _saveEconomySnapshot();
  }

  Future<void> _equipCourtTheme(CourtTheme theme) async {
    if (!_ownedCourtThemes.contains(theme)) return;
    setState(() => _activeCourtTheme = theme);
    await _saveEconomySnapshot();
  }

  Future<void> _buyCourtTheme(CourtTheme theme) async {
    if (_ownedCourtThemes.contains(theme) || _coins < theme.price) return;
    setState(() {
      _coins -= theme.price;
      _ownedCourtThemes = {..._ownedCourtThemes, theme};
      _activeCourtTheme = theme;
    });
    await _saveEconomySnapshot();
  }

  Future<void> _recordLevelFinish(GameLevel level, GameRun run) async {
    if (!mounted) return;
    // Daily counters live in memory; a new day starts them from zero.
    final today = DailyQuest.todayKey();
    final sameDay = _dailyKey == today;
    var wins = sameDay ? _dailyWins : 0;
    var bonusCoins = sameDay ? _dailyBonusCoins : 0;
    var stars = sameDay ? _dailyStars : 0;
    var claimMask = sameDay ? _dailyClaimMask : 0;
    wins += 1;
    bonusCoins += run.collectedCoins;
    stars += run.starRating;
    var reward = 0;
    final values = [wins, bonusCoins, stars];
    for (var i = 0; i < DailyQuest.items.length; i++) {
      final bit = 1 << i;
      if (claimMask & bit == 0 && values[i] >= DailyQuest.items[i].target) {
        claimMask |= bit;
        reward += DailyQuest.items[i].rewardCoins;
      }
    }
    final streak = _currentStreak + 1;
    final seasonGain =
        35 + run.starRating * 24 + run.collectedCoins * 6 + level.index ~/ 4;
    setState(() {
      _dailyKey = today;
      _dailyWins = wins;
      _dailyBonusCoins = bonusCoins;
      _dailyStars = stars;
      _dailyClaimMask = claimMask;
      _seasonXp += seasonGain;
      _currentStreak = streak;
      _bestStreak = math.max(_bestStreak, streak);
      _totalWins += 1;
      _totalStars += run.starRating;
      _lives = math.min(
        GameEconomy.maxLives,
        _lives + (run.starRating == 3 ? 1 : 0),
      );
      _achievementMask = AchievementRule.updatedMask(
        currentMask: _achievementMask,
        totalWins: _totalWins,
        totalStars: _totalStars,
        bestStreak: _bestStreak,
        ownedSkins: _ownedSkins.length + _ownedCourtThemes.length,
        run: run,
      );
      if (reward > 0) _coins += reward;
      if ((level.index + 1) % 5 == 0) _skinShards += 1;
    });
    unawaited(_backend.submitLevelTelemetry(level: level, run: run));
    await _saveEconomySnapshot(
      dailyKey: today,
      dailyWins: wins,
      dailyBonusCoins: bonusCoins,
      dailyStars: stars,
      dailyClaimMask: claimMask,
      coins: _coins,
    );
  }

  Future<void> _saveEconomySnapshot({
    String? dailyKey,
    int? dailyWins,
    int? dailyBonusCoins,
    int? dailyStars,
    int? dailyClaimMask,
    int? coins,
  }) {
    return _backend.saveEconomy(
      widget.player.uid,
      coins: coins ?? _coins,
      premium: _premium,
      routeJokers: _routeJokers,
      breakerJokers: _breakerJokers,
      keyJokers: _keyJokers,
      seasonXp: _seasonXp,
      dailyKey: dailyKey,
      dailyWins: dailyWins ?? _dailyWins,
      dailyBonusCoins: dailyBonusCoins ?? _dailyBonusCoins,
      dailyStars: dailyStars ?? _dailyStars,
      dailyClaimMask: dailyClaimMask ?? _dailyClaimMask,
      bestStreak: _bestStreak,
      currentStreak: _currentStreak,
      totalStars: _totalStars,
      totalWins: _totalWins,
      lastLoginRewardKey: _lastLoginRewardKey,
      lives: _lives,
      lastLifeRefillIso: _lastLifeRefillIso,
      achievementMask: _achievementMask,
      seasonRewardKey: _seasonRewardKey,
      chestClaimMask: _chestClaimMask,
      skinShards: _skinShards,
      inviteCode: _inviteCode,
      activeSkin: _activeSkin,
      ownedSkins: _ownedSkins,
      activeCourtTheme: _activeCourtTheme,
      ownedCourtThemes: _ownedCourtThemes,
    );
  }

  Future<void> _claimSeasonRewardIfReady() async {
    final key = SeasonReward.currentKey();
    if (_seasonRewardKey == key || _seasonXp < 550) return;
    final reward = SeasonReward.forXp(_seasonXp);
    if (!mounted) return;
    setState(() {
      _seasonRewardKey = key;
      _coins += reward.coins;
      _routeJokers += reward.routeJokers;
      _breakerJokers += reward.breakerJokers;
      _keyJokers += reward.keyJokers;
    });
    await _saveEconomySnapshot();
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Sezon ödülü: ${reward.summary}')));
  }

  Future<void> _claimLoginRewardIfNeeded() async {
    final today = DailyQuest.todayKey();
    if (_lastLoginRewardKey == today) return;
    final reward = DailyReward.rewardFor(DateTime.now());
    if (!mounted) return;
    setState(() {
      _lastLoginRewardKey = today;
      _coins += reward.coins;
      _routeJokers += reward.routeJokers;
      _breakerJokers += reward.breakerJokers;
      _keyJokers += reward.keyJokers;
      _lives = math.min(GameEconomy.maxLives, _lives + 1);
    });
    await _saveEconomySnapshot();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Günlük ödül alındı: ${reward.summary}')),
    );
  }

  Future<void> _buyJokerPack(PowerUpKind kind) async {
    const price = 180;
    if (_coins < price) return;
    setState(() {
      _coins -= price;
      switch (kind) {
        case PowerUpKind.route:
          _routeJokers += 3;
        case PowerUpKind.breaker:
          _breakerJokers += 3;
        case PowerUpKind.key:
          _keyJokers += 3;
      }
    });
    await _saveEconomySnapshot();
  }

  Future<void> _claimChest(int chestIndex) async {
    if (chestIndex < 0 || chestIndex >= ChestReward.maxChests) return;
    final requiredLevel = (chestIndex + 1) * 5 - 1;
    final bit = 1 << chestIndex;
    if (_unlockedLevelIndex < requiredLevel || _chestClaimMask & bit != 0) {
      return;
    }
    final reward = ChestReward.forIndex(chestIndex);
    setState(() {
      _chestClaimMask |= bit;
      _coins += reward.coins;
      _routeJokers += reward.routeJokers;
      _breakerJokers += reward.breakerJokers;
      _keyJokers += reward.keyJokers;
      _skinShards += reward.skinShards;
    });
    await _saveEconomySnapshot();
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Sandık açıldı: ${reward.summary}')));
  }

  Future<void> _claimInviteReward() async {
    if (_achievementMask & InviteReward.claimBit != 0) return;
    setState(() {
      _achievementMask |= InviteReward.claimBit;
      _coins += InviteReward.coins;
      _routeJokers += 1;
      _keyJokers += 1;
    });
    await _saveEconomySnapshot();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Davet ödülü alındı: 150 coin + joker')),
    );
  }

  Future<void> _craftSkin(BallSkin skin) async {
    if (skin == BallSkin.classic || _ownedSkins.contains(skin)) return;
    if (_skinShards < SkinCraft.requiredShards) return;
    setState(() {
      _skinShards -= SkinCraft.requiredShards;
      _ownedSkins = {..._ownedSkins, skin};
      _activeSkin = skin;
    });
    await _saveEconomySnapshot();
  }

  Future<void> _loseLife(GameLevel level, GameRun run) async {
    if (_lives <= 0) return;
    setState(() {
      if (_lives >= GameEconomy.maxLives) {
        _lastLifeRefillIso = DateTime.now().toIso8601String();
      }
      _lives -= 1;
    });
    unawaited(_backend.submitLevelTelemetry(level: level, run: run));
    await _saveEconomySnapshot();
  }

  Future<bool> _spendJoker(PowerUpKind kind) async {
    final route = _routeJokers - (kind == PowerUpKind.route ? 1 : 0);
    final breaker = _breakerJokers - (kind == PowerUpKind.breaker ? 1 : 0);
    final key = _keyJokers - (kind == PowerUpKind.key ? 1 : 0);
    if (route < 0 || breaker < 0 || key < 0) return false;
    setState(() {
      _routeJokers = route;
      _breakerJokers = breaker;
      _keyJokers = key;
    });
    unawaited(
      _backend
          .saveEconomy(
            widget.player.uid,
            coins: _coins,
            premium: _premium,
            routeJokers: route,
            breakerJokers: breaker,
            keyJokers: key,
            seasonXp: _seasonXp,
            dailyWins: _dailyWins,
            dailyBonusCoins: _dailyBonusCoins,
            dailyStars: _dailyStars,
            dailyClaimMask: _dailyClaimMask,
            bestStreak: _bestStreak,
            currentStreak: _currentStreak,
            totalStars: _totalStars,
            totalWins: _totalWins,
            lastLoginRewardKey: _lastLoginRewardKey,
            lives: _lives,
            lastLifeRefillIso: _lastLifeRefillIso,
            achievementMask: _achievementMask,
            seasonRewardKey: _seasonRewardKey,
            chestClaimMask: _chestClaimMask,
            skinShards: _skinShards,
            inviteCode: _inviteCode,
            activeSkin: _activeSkin,
            ownedSkins: _ownedSkins,
            activeCourtTheme: _activeCourtTheme,
            ownedCourtThemes: _ownedCourtThemes,
          )
          .timeout(const Duration(seconds: 3), onTimeout: () {}),
    );
    return true;
  }

  @override
  Widget build(BuildContext context) {
    void goMenu() => setState(() => _tab = 0);
    void outOfLives() {
      final wait = _nextLifeIn;
      final minutes = wait == null ? 0 : math.max(1, wait.inMinutes);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            wait == null
                ? 'Canın kalmadı.'
                : 'Canın kalmadı. Yeni can $minutes dk içinde; marketten de doldurabilirsin.',
          ),
        ),
      );
      setState(() => _tab = 4);
    }

    void continueGame() {
      if (_lives <= 0) {
        outOfLives();
        return;
      }
      setState(() {
        _selectedLevelIndex = _unlockedLevelIndex;
        _tab = 1;
      });
    }

    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _tab != 0) goMenu();
      },
      child: Scaffold(
        body: HkArenaBackdrop(
          child: SafeArea(
            child: IndexedStack(
              index: _tab,
              children: [
                for (final (i, child)
                    in [
                      MainMenuScreen(
                        playerName: _playerName,
                        coins: _coins,
                        premium: _premium,
                        seasonXp: _seasonXp,
                        bestStreak: _bestStreak,
                        activeSkin: _activeSkin,
                        dailyWins: _dailyWins,
                        dailyBonusCoins: _dailyBonusCoins,
                        dailyStars: _dailyStars,
                        dailyClaimMask: _dailyClaimMask,
                        unlockedLevelIndex: _unlockedLevelIndex,
                        totalStars: _totalStars,
                        totalWins: _totalWins,
                        lastLoginRewardKey: _lastLoginRewardKey,
                        lives: _lives,
                        achievementMask: _achievementMask,
                        seasonRewardKey: _seasonRewardKey,
                        chestClaimMask: _chestClaimMask,
                        skinShards: _skinShards,
                        inviteCode: _inviteCode,
                        onOpen: (value) => setState(() => _tab = value),
                        onContinue: continueGame,
                        onClaimChest: _claimChest,
                        onClaimInviteReward: _claimInviteReward,
                      ),
                      PlayScreen(
                        backend: _backend,
                        playerName: _playerName,
                        coins: _coins,
                        lives: _lives,
                        nextLifeIn: _nextLifeIn,
                        refillPrice: lifeRefillPrice,
                        routeJokers: _routeJokers,
                        breakerJokers: _breakerJokers,
                        keyJokers: _keyJokers,
                        premium: _premium,
                        activeSkin: _activeSkin,
                        activeCourtTheme: _activeCourtTheme,
                        selectedLevelIndex: _selectedLevelIndex,
                        unlockedLevelIndex: _unlockedLevelIndex,
                        onLevelSelected:
                            (value) =>
                                setState(() => _selectedLevelIndex = value),
                        onLevelCompleted: _unlockNext,
                        onRunCompleted: _recordLevelFinish,
                        onRunFailed: _loseLife,
                        onCoinsEarned: _addCoins,
                        onSpendJoker: _spendJoker,
                        onRefillLives: _buyLifeRefill,
                        onOutOfLives: outOfLives,
                        onAdForLife: _adForLife,
                        onAdForDoubleReward: _adForDoubleReward,
                        onAdForJoker: _adForJoker,
                        onOpenStore: () => setState(() => _tab = 4),
                        onBack: goMenu,
                      ),
                      LeaderboardScreen(backend: _backend, onBack: goMenu),
                      ArenaScreen(
                        backend: _backend,
                        playerName: _playerName,
                        selectedLevelIndex: _selectedLevelIndex,
                        onLevelSelected:
                            (value) =>
                                setState(() => _selectedLevelIndex = value),
                        onBack: goMenu,
                      ),
                      StoreScreen(
                        coins: _coins,
                        lives: _lives,
                        nextLifeIn: _nextLifeIn,
                        refillPrice: lifeRefillPrice,
                        onRefillLives: _buyLifeRefill,
                        premium: _premium,
                        activeSkin: _activeSkin,
                        ownedSkins: _ownedSkins,
                        skinShards: _skinShards,
                        activeCourtTheme: _activeCourtTheme,
                        ownedCourtThemes: _ownedCourtThemes,
                        onEquipSkin: _equipSkin,
                        onBuySkin: _buySkin,
                        onCraftSkin: _craftSkin,
                        onEquipCourtTheme: _equipCourtTheme,
                        onBuyCourtTheme: _buyCourtTheme,
                        onBuyJokerPack: _buyJokerPack,
                        onAdForCoins: _adForCoins,
                        onBack: goMenu,
                      ),
                      HowToPlayScreen(onBack: goMenu),
                      AccountScreen(
                        backend: _backend,
                        playerName: _playerName,
                        email: widget.player.emailLabel,
                        canDeleteAccount: widget.player.isFirebaseBacked,
                        coins: _coins,
                        premium: _premium,
                        seasonXp: _seasonXp,
                        bestStreak: _bestStreak,
                        currentStreak: _currentStreak,
                        totalStars: _totalStars,
                        totalWins: _totalWins,
                        lives: _lives,
                        achievementMask: _achievementMask,
                        activeSkin: _activeSkin,
                        onSignOut: () => _signOut(context),
                        onChanged:
                            (value) => setState(() => _playerName = value),
                        onBack: goMenu,
                      ),
                    ].indexed)
                  // Hidden tabs keep their state but must not tick: a game left
                  // running in the background would burn time and lives.
                  TickerMode(
                    enabled: i == _tab,
                    // Menu and play screen lay themselves out; the other tabs
                    // read best as a centred column on tablets.
                    child: i <= 1 ? child : _TabletColumn(child: child),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _signOut(BuildContext context) async {
    if (widget.player.isFirebaseBacked) {
      await FirebaseAuth.instance.signOut();
      return;
    }
    if (!context.mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => AuthGate(firebaseReady: Firebase.apps.isNotEmpty),
      ),
    );
  }
}

/// Keeps list screens to a readable width on tablets, centred.
class _TabletColumn extends StatelessWidget {
  const _TabletColumn({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: child,
      ),
    );
  }
}

class MainMenuScreen extends StatelessWidget {
  const MainMenuScreen({
    super.key,
    required this.playerName,
    required this.coins,
    required this.premium,
    required this.seasonXp,
    required this.bestStreak,
    required this.activeSkin,
    required this.dailyWins,
    required this.dailyBonusCoins,
    required this.dailyStars,
    required this.dailyClaimMask,
    required this.unlockedLevelIndex,
    required this.totalStars,
    required this.totalWins,
    required this.lastLoginRewardKey,
    required this.lives,
    required this.achievementMask,
    required this.seasonRewardKey,
    required this.chestClaimMask,
    required this.skinShards,
    required this.inviteCode,
    required this.onOpen,
    required this.onContinue,
    required this.onClaimChest,
    required this.onClaimInviteReward,
  });

  final String playerName;
  final int coins;
  final bool premium;
  final int seasonXp;
  final int bestStreak;
  final BallSkin activeSkin;
  final int dailyWins;
  final int dailyBonusCoins;
  final int dailyStars;
  final int dailyClaimMask;
  final int unlockedLevelIndex;
  final int totalStars;
  final int totalWins;
  final String lastLoginRewardKey;
  final int lives;
  final int achievementMask;
  final String seasonRewardKey;
  final int chestClaimMask;
  final int skinShards;
  final String inviteCode;
  final ValueChanged<int> onOpen;
  final VoidCallback onContinue;
  final ValueChanged<int> onClaimChest;
  final VoidCallback onClaimInviteReward;

  @override
  Widget build(BuildContext context) {
    return GameLobbyMenu(
      playerName: playerName,
      coins: coins,
      premium: premium,
      seasonXp: seasonXp,
      bestStreak: bestStreak,
      activeSkin: activeSkin,
      dailyWins: dailyWins,
      dailyBonusCoins: dailyBonusCoins,
      dailyStars: dailyStars,
      dailyClaimMask: dailyClaimMask,
      unlockedLevelIndex: unlockedLevelIndex,
      totalStars: totalStars,
      totalWins: totalWins,
      lastLoginRewardKey: lastLoginRewardKey,
      lives: lives,
      achievementMask: achievementMask,
      seasonRewardKey: seasonRewardKey,
      chestClaimMask: chestClaimMask,
      skinShards: skinShards,
      inviteCode: inviteCode,
      onOpen: onOpen,
      onContinue: onContinue,
      onClaimChest: onClaimChest,
      onClaimInviteReward: onClaimInviteReward,
    );
  }
}

class GameLobbyMenu extends StatelessWidget {
  const GameLobbyMenu({
    super.key,
    required this.playerName,
    required this.coins,
    required this.premium,
    required this.seasonXp,
    required this.bestStreak,
    required this.activeSkin,
    required this.dailyWins,
    required this.dailyBonusCoins,
    required this.dailyStars,
    required this.dailyClaimMask,
    required this.unlockedLevelIndex,
    required this.totalStars,
    required this.totalWins,
    required this.lastLoginRewardKey,
    required this.lives,
    required this.achievementMask,
    required this.seasonRewardKey,
    required this.chestClaimMask,
    required this.skinShards,
    required this.inviteCode,
    required this.onOpen,
    required this.onContinue,
    required this.onClaimChest,
    required this.onClaimInviteReward,
  });

  final String playerName;
  final int coins;
  final bool premium;
  final int seasonXp;
  final int bestStreak;
  final BallSkin activeSkin;
  final int dailyWins;
  final int dailyBonusCoins;
  final int dailyStars;
  final int dailyClaimMask;
  final int unlockedLevelIndex;
  final int totalStars;
  final int totalWins;
  final String lastLoginRewardKey;
  final int lives;
  final int achievementMask;
  final String seasonRewardKey;
  final int chestClaimMask;
  final int skinShards;
  final String inviteCode;
  final ValueChanged<int> onOpen;
  final VoidCallback onContinue;
  final ValueChanged<int> onClaimChest;
  final VoidCallback onClaimInviteReward;

  @override
  Widget build(BuildContext context) {
    final nextLevel = unlockedLevelIndex + 1;
    final total = GameLevel.samples.length;
    final progress = (nextLevel / total).clamp(0.0, 1.0);
    final levelName =
        GameLevel.samples[unlockedLevelIndex.clamp(0, total - 1)].name;
    return HkArenaBackdrop(
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _PlayerBadge(
                        playerName: playerName,
                        premium: premium,
                        onAccount: () => onOpen(6),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _CoinBadge(coins: coins),
                  ],
                ),
                const SizedBox(height: 16),
                HkPanel(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
                  radius: 26,
                  accent: Hk.orange,
                  glow: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'HOOP KEYS',
                                  style: Hk.caps(12, color: Hk.orange),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'BÖLÜM $nextLevel',
                                  style: Hk.headline(44, italic: true),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  levelName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Hk.body(15),
                                ),
                              ],
                            ),
                          ),
                          const _MenuBallEmblem(compact: true),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: progress,
                                minHeight: 6,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            '$nextLevel / $total',
                            style: Hk.number(14, color: Hk.textSoft),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      HkPrimaryButton(label: 'OYNA', onPressed: onContinue),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: HkQuickAction(
                        icon: Icons.leaderboard_rounded,
                        label: 'Sıralama',
                        color: Hk.gold,
                        onTap: () => onOpen(2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: HkQuickAction(
                        icon: Icons.storefront_rounded,
                        label: 'Market',
                        color: Hk.orange,
                        onTap: () => onOpen(4),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: HkQuickAction(
                        icon: Icons.menu_book_rounded,
                        label: 'Rehber',
                        color: Hk.cyan,
                        onTap: () => onOpen(5),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: HkQuickAction(
                        icon: Icons.groups_rounded,
                        label: 'Arena',
                        color: Hk.violet,
                        onTap: () => onOpen(3),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                const HkSectionHeader('SEZON'),
                _SeasonLeagueStrip(
                  seasonXp: seasonXp,
                  bestStreak: bestStreak,
                  activeSkin: activeSkin,
                  seasonRewardKey: seasonRewardKey,
                ),
                const SizedBox(height: 10),
                _PlayerProfileStrip(
                  totalStars: totalStars,
                  totalWins: totalWins,
                  unlockedLevelIndex: unlockedLevelIndex,
                  lives: lives,
                  achievementMask: achievementMask,
                ),
                const SizedBox(height: 22),
                const HkSectionHeader('GÜNLÜK'),
                _DailyQuestPanel(
                  wins: dailyWins,
                  bonusCoins: dailyBonusCoins,
                  stars: dailyStars,
                  claimMask: dailyClaimMask,
                ),
                const SizedBox(height: 10),
                DailyRewardCalendar(
                  claimedToday: lastLoginRewardKey == DailyQuest.todayKey(),
                ),
                const SizedBox(height: 22),
                const HkSectionHeader('ÖDÜLLER VE ETKİNLİKLER'),
                LiveEventPanel(
                  unlockedLevelIndex: unlockedLevelIndex,
                  skinShards: skinShards,
                ),
                const SizedBox(height: 10),
                ChestRoadPanel(
                  unlockedLevelIndex: unlockedLevelIndex,
                  claimMask: chestClaimMask,
                  onClaim: onClaimChest,
                ),
                const SizedBox(height: 10),
                InvitePanel(
                  code: inviteCode,
                  claimed: achievementMask & InviteReward.claimBit != 0,
                  onClaim: onClaimInviteReward,
                ),
                const SizedBox(height: 10),
                HkPanel(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  child: _ProgressRunway(progress: progress, level: nextLevel),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LoginGameMark extends StatelessWidget {
  const LoginGameMark({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const _MenuBallEmblem(compact: true),
        const SizedBox(height: 14),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: 'HOOP ',
                style: Hk.headline(48, italic: true, spacing: 2),
              ),
              TextSpan(
                text: 'KEYS',
                style: Hk.headline(
                  48,
                  color: Hk.orange,
                  italic: true,
                  spacing: 2,
                ),
              ),
            ],
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          'Sek, hızlan, bonus topla, potaya gir.',
          textAlign: TextAlign.center,
          style: Hk.body(15),
        ),
      ],
    );
  }
}

class _PlayerBadge extends StatelessWidget {
  const _PlayerBadge({
    required this.playerName,
    required this.premium,
    required this.onAccount,
  });

  final String playerName;
  final bool premium;
  final VoidCallback onAccount;

  @override
  Widget build(BuildContext context) {
    final name = playerName.trim().isEmpty ? 'Oyuncu' : playerName.trim();
    return Align(
      alignment: Alignment.centerLeft,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onAccount,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 2, 10, 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  padding: const EdgeInsets.all(2),
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(colors: [Hk.orange, Hk.gold]),
                  ),
                  child: Container(
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xff111a2e),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      name.characters.first.toUpperCase(),
                      style: Hk.headline(18),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Hk.label(15),
                      ),
                      Text(
                        premium ? 'PREMIUM' : 'PROFİL',
                        style: Hk.caps(
                          9.5,
                          color: premium ? Hk.gold : Hk.textMuted,
                        ),
                      ),
                    ],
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

class _CoinBadge extends StatelessWidget {
  const _CoinBadge({required this.coins});

  final int coins;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      padding: const EdgeInsets.fromLTRB(6, 0, 14, 0),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(19),
        color: Colors.white.withValues(alpha: 0.06),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xffffe9a8), Hk.gold, Color(0xffc9781a)],
              ),
            ),
            child: const Icon(
              Icons.toll_rounded,
              size: 16,
              color: Color(0xff5b3b00),
            ),
          ),
          const SizedBox(width: 8),
          Text('$coins', style: Hk.number(18)),
        ],
      ),
    );
  }
}

class _MenuBallEmblem extends StatelessWidget {
  const _MenuBallEmblem({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 96.0 : 128.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: const Color(0xffff7a1a).withValues(alpha: 0.42),
            blurRadius: 34,
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          const CustomPaint(
            painter: _BasketballEmblemPainter(),
            child: SizedBox.expand(),
          ),
          Positioned(
            right: compact ? 14 : 18,
            bottom: compact ? 12 : 16,
            child: Container(
              width: compact ? 30 : 38,
              height: compact ? 30 : 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xffffc94d),
                border: Border.all(color: Colors.black87, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.30),
                    blurRadius: 8,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Icon(
                Icons.key,
                color: const Color(0xff0c1222),
                size: compact ? 18 : 23,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BasketballEmblemPainter extends CustomPainter {
  const _BasketballEmblemPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final ballPaint =
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-0.35, -0.45),
            colors: [Color(0xfffff2a8), Color(0xffff7a1a), Color(0xff7c2e0d)],
          ).createShader(rect);
    canvas.drawOval(rect.deflate(size.width * 0.04), ballPaint);

    final seam =
        Paint()
          ..color = const Color(0xff1b120d).withValues(alpha: 0.82)
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * 0.045
          ..strokeCap = StrokeCap.round;
    final inner = rect.deflate(size.width * 0.13);
    canvas.drawLine(
      Offset(size.width * 0.50, inner.top),
      Offset(size.width * 0.50, inner.bottom),
      seam,
    );
    canvas.drawArc(inner, -math.pi * 0.05, math.pi * 1.10, false, seam);
    canvas.drawArc(inner, math.pi * 0.95, math.pi * 1.10, false, seam);
    canvas.drawArc(
      Rect.fromLTWH(
        size.width * 0.05,
        size.height * 0.24,
        size.width * 0.90,
        size.height * 0.52,
      ),
      0,
      math.pi,
      false,
      seam,
    );

    final shine =
        Paint()
          ..color = Colors.white.withValues(alpha: 0.22)
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * 0.035
          ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromLTWH(
        size.width * 0.20,
        size.height * 0.12,
        size.width * 0.42,
        size.height * 0.28,
      ),
      math.pi * 1.05,
      math.pi * 0.42,
      false,
      shine,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ProgressRunway extends StatelessWidget {
  const _ProgressRunway({required this.progress, required this.level});

  final double progress;
  final int level;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            const Text('Sezon yolu', style: TextStyle(color: Colors.white70)),
            const Spacer(),
            Text(
              '$level/${GameLevel.samples.length}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            minHeight: 12,
            value: progress,
            backgroundColor: Colors.black.withValues(alpha: 0.35),
            valueColor: const AlwaysStoppedAnimation(Color(0xff3be3ff)),
          ),
        ),
      ],
    );
  }
}

class _SeasonLeagueStrip extends StatelessWidget {
  const _SeasonLeagueStrip({
    required this.seasonXp,
    required this.bestStreak,
    required this.activeSkin,
    required this.seasonRewardKey,
  });

  final int seasonXp;
  final int bestStreak;
  final BallSkin activeSkin;
  final String seasonRewardKey;

  @override
  Widget build(BuildContext context) {
    final league = PlayerLeague.fromXp(seasonXp);
    final rewardReady =
        seasonXp >= 550 && seasonRewardKey != SeasonReward.currentKey();
    final next = league.ceiling;
    return HkPanel(
      accent: league.color,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                center: const Alignment(-0.3, -0.4),
                colors: [
                  Color.lerp(league.color, Colors.white, 0.35)!,
                  league.color,
                  Color.lerp(league.color, Colors.black, 0.45)!,
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: league.color.withValues(alpha: 0.35),
                  blurRadius: 16,
                ),
              ],
            ),
            child: Icon(league.icon, color: Hk.bg0, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${league.name.toUpperCase()} LİGİ',
                        style: Hk.title(19),
                      ),
                    ),
                    Text(
                      '${hkNumber(seasonXp)} XP',
                      style: Hk.number(16, color: league.color),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: Stack(
                    children: [
                      Container(
                        height: 7,
                        color: Colors.white.withValues(alpha: 0.07),
                      ),
                      FractionallySizedBox(
                        widthFactor: league.progress.clamp(0.02, 1.0),
                        child: Container(
                          height: 7,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                league.color,
                                Color.lerp(league.color, Colors.white, 0.4)!,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  rewardReady
                      ? 'Sezon ödülü hazır  ·  Seri $bestStreak'
                      : 'Sonraki lig ${hkNumber(next)} XP  ·  Seri $bestStreak',
                  style: Hk.body(
                    12,
                    color: rewardReady ? Hk.gold : Hk.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DailyQuestPanel extends StatelessWidget {
  const _DailyQuestPanel({
    required this.wins,
    required this.bonusCoins,
    required this.stars,
    required this.claimMask,
  });

  final int wins;
  final int bonusCoins;
  final int stars;
  final int claimMask;

  @override
  Widget build(BuildContext context) {
    final values = [wins, bonusCoins, stars];
    return HkPanel(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const HkIconTile(
                icon: Icons.flag_rounded,
                color: Hk.cyan,
                size: 34,
              ),
              const SizedBox(width: 10),
              Expanded(child: Text('GÜNLÜK GÖREVLER', style: Hk.title(17))),
              Text(
                '${List.generate(DailyQuest.items.length, (i) => claimMask & (1 << i) != 0).where((c) => c).length}/${DailyQuest.items.length}',
                style: Hk.number(15, color: Hk.textSoft),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...List.generate(DailyQuest.items.length, (index) {
            final quest = DailyQuest.items[index];
            final value = values[index];
            final done = value >= quest.target;
            final claimed = claimMask & (1 << index) != 0;
            final progress = (value / quest.target).clamp(0.0, 1.0);
            final color = claimed || done ? Hk.gold : Hk.cyan;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Icon(
                    claimed ? Icons.check_circle_rounded : quest.icon,
                    color: claimed || done ? Hk.gold : Hk.textMuted,
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                quest.title,
                                style: Hk.label(
                                  13.5,
                                  color: claimed ? Hk.textSoft : Hk.text,
                                ),
                              ),
                            ),
                            Text(
                              '${math.min(value, quest.target)}/${quest.target}',
                              style: Hk.number(13, color: Hk.textSoft),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            minHeight: 5,
                            value: progress,
                            backgroundColor: Colors.white.withValues(
                              alpha: 0.07,
                            ),
                            valueColor: AlwaysStoppedAnimation(color),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      color: Hk.gold.withValues(alpha: claimed ? 0.16 : 0.07),
                    ),
                    child: Text(
                      claimed
                          ? '+${quest.rewardCoins}'
                          : '${quest.rewardCoins}',
                      style: Hk.number(
                        13,
                        color: claimed ? Hk.gold : Hk.textSoft,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _PlayerProfileStrip extends StatelessWidget {
  const _PlayerProfileStrip({
    required this.totalStars,
    required this.totalWins,
    required this.unlockedLevelIndex,
    required this.lives,
    required this.achievementMask,
  });

  final int totalStars;
  final int totalWins;
  final int unlockedLevelIndex;
  final int lives;
  final int achievementMask;

  @override
  Widget build(BuildContext context) {
    final items = [
      (Icons.favorite_rounded, '$lives/${GameEconomy.maxLives}', 'CAN', Hk.red),
      (Icons.star_rounded, '$totalStars', 'YILDIZ', Hk.gold),
      (Icons.sports_score_rounded, '$totalWins', 'BİTİŞ', Hk.cyan),
      (
        Icons.emoji_events_rounded,
        '${AchievementRule.completedCount(achievementMask)}/${AchievementRule.items.length}',
        'ROZET',
        Hk.violet,
      ),
    ];
    return HkPanel(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            Expanded(
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(items[i].$1, color: items[i].$4, size: 18),
                      const SizedBox(width: 5),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(items[i].$2, style: Hk.number(20)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(items[i].$3, style: Hk.caps(9.5)),
                ],
              ),
            ),
            if (i != items.length - 1)
              Container(
                width: 1,
                height: 30,
                color: Colors.white.withValues(alpha: 0.08),
              ),
          ],
        ],
      ),
    );
  }
}

class DailyRewardCalendar extends StatelessWidget {
  const DailyRewardCalendar({super.key, required this.claimedToday});

  final bool claimedToday;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final todayIndex =
        today.difference(DateTime(2026)).inDays.abs() %
        DailyReward.rewards.length;
    return HkPanel(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const HkIconTile(
                icon: Icons.redeem_rounded,
                color: Hk.gold,
                size: 34,
              ),
              const SizedBox(width: 10),
              Expanded(child: Text('GİRİŞ ÖDÜLLERİ', style: Hk.title(17))),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  color: (claimedToday ? Hk.green : Hk.gold).withValues(
                    alpha: 0.12,
                  ),
                ),
                child: Text(
                  claimedToday ? 'BUGÜN ALINDI' : 'HAZIR',
                  style: Hk.caps(10, color: claimedToday ? Hk.green : Hk.gold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 92,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: DailyReward.rewards.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final reward = DailyReward.rewards[index];
                final active = index == todayIndex;
                final big = index == DailyReward.rewards.length - 1;
                return Container(
                  width: 78,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors:
                          active
                              ? [
                                Hk.gold.withValues(alpha: 0.24),
                                Hk.gold.withValues(alpha: 0.06),
                              ]
                              : [
                                Colors.white.withValues(alpha: 0.05),
                                Colors.white.withValues(alpha: 0.02),
                              ],
                    ),
                    border: Border.all(
                      color:
                          active
                              ? Hk.gold.withValues(alpha: 0.8)
                              : Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        reward.title.toUpperCase(),
                        maxLines: 1,
                        style: Hk.caps(
                          9.5,
                          color: active ? Hk.gold : Hk.textMuted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Icon(
                        active && claimedToday
                            ? Icons.check_circle_rounded
                            : big
                            ? Icons.workspace_premium_rounded
                            : Icons.toll_rounded,
                        color:
                            active ? Hk.gold : (big ? Hk.orange : Hk.textSoft),
                        size: 22,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${reward.coins}',
                        style: Hk.number(
                          16,
                          color: active ? Hk.text : Hk.textSoft,
                        ),
                      ),
                    ],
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

class LiveEventPanel extends StatelessWidget {
  const LiveEventPanel({
    super.key,
    required this.unlockedLevelIndex,
    required this.skinShards,
  });

  final int unlockedLevelIndex;
  final int skinShards;

  @override
  Widget build(BuildContext context) {
    final event = LiveEvent.today();
    return HkPanel(
      accent: Hk.violet,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          HkIconTile(icon: event.icon, color: Hk.violet, size: 46),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('GÜNÜN ETKİNLİĞİ', style: Hk.caps(10, color: Hk.violet)),
                const SizedBox(height: 2),
                Text(event.title, style: Hk.title(17)),
                const SizedBox(height: 2),
                Text(
                  event.body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Hk.body(12.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            children: [
              Text('$skinShards', style: Hk.number(20, color: Hk.violet)),
              Text('PARÇA', style: Hk.caps(9)),
            ],
          ),
        ],
      ),
    );
  }
}

class ChestRoadPanel extends StatelessWidget {
  const ChestRoadPanel({
    super.key,
    required this.unlockedLevelIndex,
    required this.claimMask,
    required this.onClaim,
  });

  final int unlockedLevelIndex;
  final int claimMask;
  final ValueChanged<int> onClaim;

  @override
  Widget build(BuildContext context) {
    final start = (unlockedLevelIndex ~/ 5 - 1).clamp(
      0,
      ChestReward.maxChests - 4,
    );
    final visible = [
      for (var i = start; i < math.min(ChestReward.maxChests, start + 4); i++)
        i,
    ];
    return HkPanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const HkIconTile(
                icon: Icons.inventory_2_rounded,
                color: Hk.orange,
                size: 34,
              ),
              const SizedBox(width: 10),
              Expanded(child: Text('SANDIK YOLU', style: Hk.title(17))),
              Text(
                'Her 5 bölümde bir',
                style: Hk.body(12, color: Hk.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final index in visible)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: _ChestNode(
                      index: index,
                      unlockedLevelIndex: unlockedLevelIndex,
                      claimed: claimMask & (1 << index) != 0,
                      onClaim: () => onClaim(index),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChestNode extends StatelessWidget {
  const _ChestNode({
    required this.index,
    required this.unlockedLevelIndex,
    required this.claimed,
    required this.onClaim,
  });

  final int index;
  final int unlockedLevelIndex;
  final bool claimed;
  final VoidCallback onClaim;

  @override
  Widget build(BuildContext context) {
    final requiredLevel = (index + 1) * 5;
    final ready = unlockedLevelIndex + 1 >= requiredLevel && !claimed;
    final locked = unlockedLevelIndex + 1 < requiredLevel;
    final color =
        ready
            ? Hk.gold
            : claimed
            ? Hk.green
            : Hk.textMuted;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: ready ? onClaim : null,
        child: Ink(
          height: 92,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors:
                  ready
                      ? [
                        Hk.gold.withValues(alpha: 0.26),
                        Hk.orange.withValues(alpha: 0.08),
                      ]
                      : [
                        Colors.white.withValues(alpha: 0.05),
                        Colors.white.withValues(alpha: 0.02),
                      ],
            ),
            border: Border.all(
              color: ready ? Hk.gold : Colors.white.withValues(alpha: 0.08),
            ),
            boxShadow: [
              if (ready)
                BoxShadow(
                  color: Hk.gold.withValues(alpha: 0.25),
                  blurRadius: 16,
                  spreadRadius: -4,
                ),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                claimed
                    ? Icons.check_circle_rounded
                    : locked
                    ? Icons.lock_rounded
                    : Icons.inventory_2_rounded,
                color: color,
                size: ready ? 26 : 22,
              ),
              const SizedBox(height: 6),
              Text(
                'B$requiredLevel',
                style: Hk.number(16, color: locked ? Hk.textMuted : Hk.text),
              ),
              const SizedBox(height: 2),
              Text(
                claimed
                    ? 'ALINDI'
                    : ready
                    ? 'AÇ'
                    : 'KİLİTLİ',
                style: Hk.caps(9.5, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class InvitePanel extends StatelessWidget {
  const InvitePanel({
    super.key,
    required this.code,
    required this.claimed,
    required this.onClaim,
  });

  final String code;
  final bool claimed;
  final VoidCallback onClaim;

  @override
  Widget build(BuildContext context) {
    return HkPanel(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          const HkIconTile(
            icon: Icons.group_add_rounded,
            color: Hk.cyan,
            size: 46,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ARKADAŞ DAVETİ', style: Hk.title(17)),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    style: Hk.body(12.5),
                    children: [
                      const TextSpan(text: 'Kodun  '),
                      TextSpan(
                        text: code,
                        style: Hk.number(13.5, color: Hk.cyan),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 96,
            child: HkGhostButton(
              label: claimed ? 'ALINDI' : 'ÖDÜL',
              icon: claimed ? Icons.check_rounded : Icons.card_giftcard_rounded,
              color: claimed ? Hk.textMuted : Hk.gold,
              height: 42,
              onPressed: claimed ? null : onClaim,
            ),
          ),
        ],
      ),
    );
  }
}

class PlayScreen extends StatefulWidget {
  const PlayScreen({
    super.key,
    required this.backend,
    required this.playerName,
    required this.coins,
    required this.lives,
    required this.nextLifeIn,
    required this.refillPrice,
    required this.routeJokers,
    required this.breakerJokers,
    required this.keyJokers,
    required this.premium,
    required this.activeSkin,
    required this.activeCourtTheme,
    required this.selectedLevelIndex,
    required this.unlockedLevelIndex,
    required this.onLevelSelected,
    required this.onLevelCompleted,
    required this.onRunCompleted,
    required this.onRunFailed,
    required this.onCoinsEarned,
    required this.onSpendJoker,
    required this.onRefillLives,
    required this.onOutOfLives,
    required this.onAdForLife,
    required this.onAdForDoubleReward,
    required this.onAdForJoker,
    required this.onOpenStore,
    required this.onBack,
  });

  final GameBackend backend;
  final String playerName;
  final int coins;
  final int lives;
  final Duration? nextLifeIn;
  final int refillPrice;
  final int routeJokers;
  final int breakerJokers;
  final int keyJokers;
  final bool premium;
  final BallSkin activeSkin;
  final CourtTheme activeCourtTheme;
  final int selectedLevelIndex;
  final int unlockedLevelIndex;
  final ValueChanged<int> onLevelSelected;
  final Future<void> Function(int levelIndex) onLevelCompleted;
  final Future<void> Function(GameLevel level, GameRun run) onRunCompleted;
  final Future<void> Function(GameLevel level, GameRun run) onRunFailed;
  final Future<void> Function(int coins) onCoinsEarned;
  final Future<bool> Function(PowerUpKind kind) onSpendJoker;
  final Future<bool> Function() onRefillLives;
  final VoidCallback onOutOfLives;
  final Future<bool> Function() onAdForLife;
  final Future<bool> Function(int coins) onAdForDoubleReward;
  final Future<bool> Function(PowerUpKind kind) onAdForJoker;
  final VoidCallback onOpenStore;
  final VoidCallback onBack;

  @override
  State<PlayScreen> createState() => _PlayScreenState();
}

class _PlayScreenState extends State<PlayScreen>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  late GameLevel _level;
  late GameRun _run;
  GameRun? _completedRun;
  bool _showFail = false;
  Duration _lastTick = Duration.zero;
  bool _scoreSubmitted = false;
  bool _failSubmitted = false;
  bool _showTutorial = false;
  bool _tutorialChecked = false;
  // Bumped on every (re)load so delayed callbacks of an old run do nothing.
  int _runToken = 0;
  // A sheet or dialog is open over the court: the run waits.
  bool _paused = false;
  bool _advancing = false;

  @override
  void initState() {
    super.initState();
    _loadLevel(widget.selectedLevelIndex);
    _maybeShowTutorial();
    _ticker = createTicker(_tick)..start();
  }

  @override
  void didUpdateWidget(covariant PlayScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedLevelIndex != widget.selectedLevelIndex &&
        widget.selectedLevelIndex != _level.index) {
      _loadLevel(widget.selectedLevelIndex);
      _maybeShowTutorial();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _loadLevel(int index) {
    final safeIndex = index.clamp(0, GameLevel.samples.length - 1);
    _level = GameLevel.samples[safeIndex];
    _run = GameRun(level: _level);
    _completedRun = null;
    _showFail = false;
    _lastTick = Duration.zero;
    _scoreSubmitted = false;
    _failSubmitted = false;
    _runToken++;
  }

  Future<void> _maybeShowTutorial() async {
    if (_tutorialChecked || widget.selectedLevelIndex != 0) return;
    _tutorialChecked = true;
    final prefs = await SharedPreferences.getInstance();
    final key = 'tutorial_seen_${widget.backend.uid}';
    if (!mounted || prefs.getBool(key) == true) return;
    setState(() => _showTutorial = true);
  }

  Future<void> _dismissTutorial() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('tutorial_seen_${widget.backend.uid}', true);
    if (mounted) setState(() => _showTutorial = false);
  }

  void _tick(Duration elapsed) {
    if (_lastTick == Duration.zero) {
      _lastTick = elapsed;
      return;
    }
    final dt =
        (elapsed - _lastTick).inMicroseconds / Duration.microsecondsPerSecond;
    _lastTick = elapsed;
    if (!mounted || _paused) return;
    final changed = _run.step(dt.clamp(0, 0.033).toDouble());
    _playEvents();
    if (_run.won && !_scoreSubmitted) {
      _scoreSubmitted = true;
      unawaited(_finishLevel());
    }
    if (_run.failed && !_failSubmitted) {
      _failSubmitted = true;
      unawaited(_handleFail());
    }
    if (changed) setState(() {});
  }

  void _playEvents() {
    for (final event in _run.takeEvents()) {
      GameSound.instance.play(event);
    }
  }

  Future<void> _finishLevel() async {
    final finishedLevel = _level;
    final finishedRun = _run;
    final token = _runToken;
    unawaited(_persistLevelFinish(finishedLevel, finishedRun));
    // Let the swish, the net and the popup play before the card comes in.
    await Future<void>.delayed(const Duration(milliseconds: 950));
    if (!mounted || token != _runToken) return;
    setState(() => _completedRun = finishedRun);
  }

  Future<void> _handleFail() async {
    final token = _runToken;
    unawaited(widget.onRunFailed(_level, _run));
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted || token != _runToken) return;
    setState(() => _showFail = true);
  }

  Future<void> _persistLevelFinish(GameLevel level, GameRun run) async {
    // Local progress and rewards first; none of it may wait on the network.
    try {
      await widget.onLevelCompleted(level.index);
    } catch (_) {}
    try {
      await widget.onCoinsEarned(levelCoinReward(run));
    } catch (_) {}
    try {
      await widget.onRunCompleted(level, run);
    } catch (_) {}
    unawaited(
      widget.backend
          .submitScore(
            name: widget.playerName,
            score: run.score,
            level: level.name,
            levelIndex: level.index,
            moves: run.moves,
            durationMs: run.elapsed.inMilliseconds,
          )
          .timeout(const Duration(seconds: 8))
          .catchError((Object _) {}),
    );
  }

  void _restart() {
    if (widget.lives <= 0 && (_run.failed || _showFail)) {
      widget.onOutOfLives();
      return;
    }
    setState(() => _loadLevel(_level.index));
  }

  Future<void> _nextLevel() async {
    if (_advancing) return;
    final next = _level.index + 1;
    if (next >= GameLevel.samples.length) {
      widget.onBack();
      return;
    }
    _advancing = true;
    try {
      // Natural break between levels: the only place an interstitial may
      // appear, and only under the caps in HkAds.
      await HkAds.instance.maybeShowInterstitial(levelIndex: _level.index);
    } finally {
      _advancing = false;
    }
    if (!mounted) return;
    setState(() => _loadLevel(next));
    widget.onLevelSelected(next);
  }

  Future<void> _offerJoker(PowerUpKind kind) async {
    if (_run.won || _run.failed) return;
    final name = switch (kind) {
      PowerUpKind.route => 'ROTA',
      PowerUpKind.breaker => 'KIRICI',
      PowerUpKind.key => 'ANAHTAR',
    };
    setState(() => _paused = true);
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xff0a1020),
      showDragHandle: true,
      builder:
          (context) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: ListenableBuilder(
                listenable: HkAds.instance,
                builder: (context, _) {
                  final ready = HkAds.instance.rewardedReady;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '$name JOKERİN KALMADI',
                        textAlign: TextAlign.center,
                        style: Hk.headline(28, italic: true),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        ready
                            ? 'Kısa bir reklam izle, 1 tane hemen gelsin. Ya da marketten 3\'lü paket al.'
                            : 'Marketten 3\'lü paket alabilirsin.',
                        textAlign: TextAlign.center,
                        style: Hk.body(14),
                      ),
                      const SizedBox(height: 18),
                      if (ready) ...[
                        HkPrimaryButton(
                          label: 'REKLAM İZLE · +1',
                          icon: Icons.ondemand_video_rounded,
                          height: 56,
                          onPressed: () => Navigator.of(context).pop('ad'),
                        ),
                        const SizedBox(height: 10),
                      ],
                      HkGhostButton(
                        label: 'MARKETE GİT',
                        icon: Icons.storefront_rounded,
                        onPressed: () => Navigator.of(context).pop('store'),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
    );
    if (!mounted) return;
    if (choice == 'ad') {
      final got = await widget.onAdForJoker(kind);
      if (got && mounted) await _useJoker(kind);
    } else if (choice == 'store') {
      widget.onOpenStore();
    }
    if (mounted) setState(() => _paused = false);
  }

  Future<void> _refillAndRetry() async {
    if (!await widget.onRefillLives()) return;
    if (!mounted) return;
    setState(() => _loadLevel(_level.index));
  }

  Future<void> _useJoker(PowerUpKind kind) async {
    if (_run.won || _run.failed) return;
    if (!await widget.onSpendJoker(kind)) return;
    if (!mounted || _run.won || _run.failed) return;
    setState(() {
      switch (kind) {
        case PowerUpKind.route:
          _run.addControlJoker();
        case PowerUpKind.breaker:
          _run.addBreakerJoker();
        case PowerUpKind.key:
          _run.openGateJoker();
      }
    });
    _playEvents();
  }

  @override
  Widget build(BuildContext context) {
    final status =
        _run.won
            ? (_run.swish ? 'Temiz atış!' : 'Basket!')
            : _run.failed
            ? 'Tekrar dene'
            : !_run.launched
            ? 'Sürükle ve bırak'
            : _run.remainingNudges == 0
            ? 'Kontrol bitti'
            : _level.hint;
    final hudStatus =
        _run.totalKeys > 0
            ? '$status  ·  Anahtar ${_run.availableKeys}/${_run.totalKeys}  ·  Bonus ${_run.collectedCoins}/${_run.totalBonusCoins}'
            : '$status  ·  Bonus ${_run.collectedCoins}/${_run.totalBonusCoins}';
    final runOver = _run.won || _run.failed;
    return HkArenaBackdrop(
      child: Stack(
        children: [
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isTablet = constraints.maxWidth >= 700;
                final maxContentWidth =
                    isTablet
                        ? math
                            .min(
                              constraints.maxWidth - 32,
                              constraints.maxWidth > constraints.maxHeight
                                  ? 920
                                  : 760,
                            )
                            .toDouble()
                        : constraints.maxWidth;
                final sidePadding = isTablet ? 16.0 : 0.0;
                final boardPadding =
                    isTablet
                        ? const EdgeInsets.fromLTRB(14, 10, 14, 10)
                        : const EdgeInsets.fromLTRB(10, 8, 10, 8);
                return Center(
                  child: SizedBox(
                    width: maxContentWidth,
                    child: Column(
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            12 + sidePadding,
                            8,
                            12 + sidePadding,
                            0,
                          ),
                          child: MobileGameHud(
                            title: 'B${_level.index + 1}  ${_level.name}',
                            status: hudStatus,
                            run: _run,
                            coins: widget.coins,
                            premium: widget.premium,
                            onRestart: _restart,
                            onLevels: _showLevelSheet,
                            onBack: widget.onBack,
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: boardPadding,
                            child: _PortraitCourt(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(18),
                                child: GameBoard(
                                  run: _run,
                                  skin: widget.activeSkin,
                                  courtTheme: widget.activeCourtTheme,
                                  onNudge: (force) {
                                    setState(() => _run.nudge(force));
                                    _playEvents();
                                  },
                                  onAim:
                                      (force) =>
                                          setState(() => _run.aim(force)),
                                  onShoot: (force) {
                                    setState(() => _run.shoot(force));
                                    _playEvents();
                                  },
                                  onRestart: () {
                                    if (_showFail) _restart();
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            12 + sidePadding,
                            0,
                            12 + sidePadding,
                            10,
                          ),
                          child: MobileJokerDock(
                            enabled: !runOver,
                            onEmpty: _offerJoker,
                            routeCount: widget.routeJokers,
                            breakerCount: widget.breakerJokers,
                            keyCount: widget.keyJokers,
                            onExtraControl: () => _useJoker(PowerUpKind.route),
                            onExtraTime: () => _useJoker(PowerUpKind.breaker),
                            onExtraKey: () => _useJoker(PowerUpKind.key),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          if (_showTutorial)
            Positioned.fill(
              child: GameTutorialOverlay(onClose: _dismissTutorial),
            ),
          if (_completedRun != null)
            Positioned.fill(
              child: LevelResultOverlay(
                key: ValueKey('result$_runToken'),
                run: _completedRun!,
                premium: widget.premium,
                onDoubleReward:
                    () => widget.onAdForDoubleReward(
                      levelCoinReward(_completedRun!),
                    ),
                isLastLevel: _level.index >= GameLevel.samples.length - 1,
                onNext: _nextLevel,
                onRetry: () => setState(() => _loadLevel(_level.index)),
                onMenu: widget.onBack,
              ),
            ),
          if (_showFail && _completedRun == null)
            Positioned.fill(
              child: RunFailedOverlay(
                key: ValueKey('fail$_runToken'),
                run: _run,
                lives: widget.lives,
                nextLifeIn: widget.nextLifeIn,
                coins: widget.coins,
                refillPrice: widget.refillPrice,
                onRetry: _restart,
                onRefill: _refillAndRetry,
                onWatchAd: widget.onAdForLife,
                onLevels: _showLevelSheet,
                onMenu: widget.onBack,
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _showLevelSheet() async {
    setState(() => _paused = true);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xff0a1020),
      showDragHandle: true,
      isScrollControlled: true,
      builder:
          (context) => LevelSelectSheet(
            selectedIndex: _level.index,
            unlockedIndex: widget.unlockedLevelIndex,
            onSelected: (index) {
              if (index > widget.unlockedLevelIndex) return;
              Navigator.of(context).pop();
              setState(() => _loadLevel(index));
              widget.onLevelSelected(index);
            },
          ),
    );
    if (mounted) setState(() => _paused = false);
  }
}

/// Keeps the court at most 0.78 wide per unit of height, centred, so levels
/// laid out for portrait are not stretched on wide or rotated screens.
class _PortraitCourt extends StatelessWidget {
  const _PortraitCourt({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(
          constraints.maxWidth,
          constraints.maxHeight * 0.78,
        );
        return Center(
          child: SizedBox(
            width: width,
            height: constraints.maxHeight,
            child: child,
          ),
        );
      },
    );
  }
}

enum PowerUpKind { route, breaker, key }

enum BallSkin {
  classic,
  neon,
  gold,
  ice,
  galaxy;

  String get id => name;

  String get title => switch (this) {
    BallSkin.classic => 'Klasik',
    BallSkin.neon => 'Neon',
    BallSkin.gold => 'Altın',
    BallSkin.ice => 'Buz',
    BallSkin.galaxy => 'Galaksi',
  };

  int get price => switch (this) {
    BallSkin.classic => 0,
    BallSkin.neon => 420,
    BallSkin.gold => 780,
    BallSkin.ice => 620,
    BallSkin.galaxy => 1200,
  };

  Color get base => switch (this) {
    BallSkin.classic => const Color(0xffff7a1a),
    BallSkin.neon => const Color(0xff3be3ff),
    BallSkin.gold => const Color(0xffffc94d),
    BallSkin.ice => const Color(0xff7cc4ff),
    BallSkin.galaxy => const Color(0xff8b5cf6),
  };

  Color get highlight => switch (this) {
    BallSkin.classic => const Color(0xffffd28a),
    BallSkin.neon => const Color(0xffd8fff8),
    BallSkin.gold => const Color(0xffffffff),
    BallSkin.ice => const Color(0xfff0fdff),
    BallSkin.galaxy => const Color(0xfff5d0fe),
  };

  Color get shadow => switch (this) {
    BallSkin.classic => const Color(0xff9a3d12),
    BallSkin.neon => const Color(0xff064e3b),
    BallSkin.gold => const Color(0xff8a5b00),
    BallSkin.ice => const Color(0xff075985),
    BallSkin.galaxy => const Color(0xff1e1b4b),
  };

  Color get seam => switch (this) {
    BallSkin.classic => const Color(0xff3f1a0a),
    BallSkin.neon => const Color(0xff022c22),
    BallSkin.gold => const Color(0xff5b3b00),
    BallSkin.ice => const Color(0xff0c4a6e),
    BallSkin.galaxy => const Color(0xff020617),
  };

  Color get glow => base;
  Color get trailStart => highlight;
  Color get trailEnd => base;

  static BallSkin fromId(String? id) => BallSkin.values.firstWhere(
    (item) => item.id == id,
    orElse: () => BallSkin.classic,
  );
}

enum CourtTheme {
  classic,
  neonNight,
  street,
  proArena;

  String get id => name;

  String get title => switch (this) {
    CourtTheme.classic => 'Klasik Parke',
    CourtTheme.neonNight => 'Neon Gece',
    CourtTheme.street => 'Sokak Sahası',
    CourtTheme.proArena => 'Pro Arena',
  };

  int get price => switch (this) {
    CourtTheme.classic => 0,
    CourtTheme.neonNight => 700,
    CourtTheme.street => 520,
    CourtTheme.proArena => 980,
  };

  Color get top => switch (this) {
    CourtTheme.classic => const Color(0xffb9793c),
    CourtTheme.neonNight => const Color(0xff14213d),
    CourtTheme.street => const Color(0xff475569),
    CourtTheme.proArena => const Color(0xff2f1d10),
  };

  Color get mid => switch (this) {
    CourtTheme.classic => const Color(0xff8d5427),
    CourtTheme.neonNight => const Color(0xff07111f),
    CourtTheme.street => const Color(0xff334155),
    CourtTheme.proArena => const Color(0xff7c2d12),
  };

  Color get bottom => switch (this) {
    CourtTheme.classic => const Color(0xff5b3217),
    CourtTheme.neonNight => const Color(0xff0b1120),
    CourtTheme.street => const Color(0xff1f2937),
    CourtTheme.proArena => const Color(0xff0b1120),
  };

  Color get line => switch (this) {
    CourtTheme.classic => const Color(0xfffff1c7),
    CourtTheme.neonNight => const Color(0xff67e8f9),
    CourtTheme.street => const Color(0xffe2e8f0),
    CourtTheme.proArena => const Color(0xffffc94d),
  };

  Color get accent => switch (this) {
    CourtTheme.classic => const Color(0xffffc94d),
    CourtTheme.neonNight => const Color(0xff3be3ff),
    CourtTheme.street => const Color(0xffff7a1a),
    CourtTheme.proArena => const Color(0xffffc94d),
  };

  static CourtTheme fromId(String? id) => CourtTheme.values.firstWhere(
    (item) => item.id == id,
    orElse: () => CourtTheme.classic,
  );
}

class DailyQuest {
  const DailyQuest({
    required this.title,
    required this.target,
    required this.rewardCoins,
    required this.icon,
  });

  final String title;
  final int target;
  final int rewardCoins;
  final IconData icon;

  static String todayKey([DateTime? date]) {
    final value = date ?? DateTime.now();
    return '${value.year}-${value.month}-${value.day}';
  }

  static const items = [
    DailyQuest(
      title: '3 bölüm bitir',
      target: 3,
      rewardCoins: 90,
      icon: Icons.flag,
    ),
    DailyQuest(
      title: '5 bonus coin topla',
      target: 5,
      rewardCoins: 120,
      icon: Icons.monetization_on,
    ),
    DailyQuest(
      title: '6 yıldız kazan',
      target: 6,
      rewardCoins: 150,
      icon: Icons.star,
    ),
  ];
}

class DailyReward {
  const DailyReward({
    required this.title,
    required this.coins,
    this.routeJokers = 0,
    this.breakerJokers = 0,
    this.keyJokers = 0,
  });

  final String title;
  final int coins;
  final int routeJokers;
  final int breakerJokers;
  final int keyJokers;

  String get summary {
    final parts = <String>[];
    if (coins > 0) parts.add('$coins coin');
    if (routeJokers > 0) parts.add('$routeJokers rota');
    if (breakerJokers > 0) parts.add('$breakerJokers kırıcı');
    if (keyJokers > 0) parts.add('$keyJokers anahtar');
    return parts.join(' + ');
  }

  static DailyReward rewardFor(DateTime date) {
    final index = date.difference(DateTime(2026)).inDays.abs() % rewards.length;
    return rewards[index];
  }

  static const rewards = [
    DailyReward(title: 'Gün 1', coins: 55),
    DailyReward(title: 'Gün 2', coins: 70, routeJokers: 1),
    DailyReward(title: 'Gün 3', coins: 80, keyJokers: 1),
    DailyReward(title: 'Gün 4', coins: 95, breakerJokers: 1),
    DailyReward(title: 'Gün 5', coins: 120),
    DailyReward(title: 'Gün 6', coins: 140, routeJokers: 1, keyJokers: 1),
    DailyReward(
      title: 'Büyük Gün',
      coins: 180,
      routeJokers: 1,
      breakerJokers: 1,
      keyJokers: 1,
    ),
  ];
}

class SeasonReward {
  const SeasonReward({
    required this.coins,
    required this.routeJokers,
    required this.breakerJokers,
    required this.keyJokers,
  });

  final int coins;
  final int routeJokers;
  final int breakerJokers;
  final int keyJokers;

  String get summary =>
      '$coins coin + $routeJokers rota + $breakerJokers kırıcı + $keyJokers anahtar';

  static String currentKey([DateTime? now]) {
    final date = now ?? DateTime.now();
    final week = ((date.difference(DateTime(date.year)).inDays) / 7).floor();
    return '${date.year}-w$week';
  }

  static SeasonReward forXp(int xp) {
    if (xp >= 5200) {
      return const SeasonReward(
        coins: 900,
        routeJokers: 3,
        breakerJokers: 3,
        keyJokers: 3,
      );
    }
    if (xp >= 2800) {
      return const SeasonReward(
        coins: 620,
        routeJokers: 2,
        breakerJokers: 2,
        keyJokers: 2,
      );
    }
    if (xp >= 1400) {
      return const SeasonReward(
        coins: 420,
        routeJokers: 2,
        breakerJokers: 1,
        keyJokers: 2,
      );
    }
    return const SeasonReward(
      coins: 220,
      routeJokers: 1,
      breakerJokers: 1,
      keyJokers: 1,
    );
  }
}

class AchievementRule {
  const AchievementRule({
    required this.title,
    required this.icon,
    required this.description,
  });

  final String title;
  final IconData icon;
  final String description;

  static const items = [
    AchievementRule(
      title: 'İlk Seri',
      icon: Icons.bolt,
      description: '5 bölüm bitir.',
    ),
    AchievementRule(
      title: 'Yıldız Avcısı',
      icon: Icons.star,
      description: '30 toplam yıldız kazan.',
    ),
    AchievementRule(
      title: 'Usta Seri',
      icon: Icons.local_fire_department,
      description: '8 seri yakala.',
    ),
    AchievementRule(
      title: 'Koleksiyoncu',
      icon: Icons.palette,
      description: '3 kozmetik aç.',
    ),
    AchievementRule(
      title: 'Temiz Atış',
      icon: Icons.sports_basketball,
      description: 'Mükemmel basket at.',
    ),
  ];

  static int updatedMask({
    required int currentMask,
    required int totalWins,
    required int totalStars,
    required int bestStreak,
    required int ownedSkins,
    required GameRun run,
  }) {
    var mask = currentMask;
    final checks = [
      totalWins >= 5,
      totalStars >= 30,
      bestStreak >= 8,
      ownedSkins >= 3,
      run.perfectShot,
    ];
    for (var i = 0; i < checks.length; i++) {
      if (checks[i]) mask |= 1 << i;
    }
    return mask;
  }

  static int completedCount(int mask) {
    var count = 0;
    for (var i = 0; i < items.length; i++) {
      if (mask & (1 << i) != 0) count++;
    }
    return count;
  }
}

class ChestReward {
  const ChestReward({
    required this.coins,
    required this.routeJokers,
    required this.breakerJokers,
    required this.keyJokers,
    required this.skinShards,
  });

  final int coins;
  final int routeJokers;
  final int breakerJokers;
  final int keyJokers;
  final int skinShards;

  static const maxChests = 20;

  String get summary =>
      '$coins coin + $skinShards parça + $routeJokers/$breakerJokers/$keyJokers joker';

  static ChestReward forIndex(int index) {
    final tier = index ~/ 4;
    return ChestReward(
      coins: 90 + tier * 45,
      routeJokers: index.isEven ? 1 : 0,
      breakerJokers: index % 3 == 0 ? 1 : 0,
      keyJokers: index % 2 == 1 ? 1 : 0,
      skinShards: 1 + (index % 5 == 4 ? 1 : 0),
    );
  }
}

class SkinCraft {
  static const requiredShards = 10;
}

class InviteReward {
  static const coins = 150;
  static const claimBit = 1 << 12;

  static String codeFor(String uid) {
    final clean = uid.replaceAll(RegExp('[^A-Za-z0-9]'), '').toUpperCase();
    if (clean.length >= 6) return 'HK-${clean.substring(0, 6)}';
    return 'HK-${clean.padRight(6, '7')}';
  }
}

class LiveEvent {
  const LiveEvent({
    required this.title,
    required this.body,
    required this.multiplierLabel,
    required this.icon,
  });

  final String title;
  final String body;
  final String multiplierLabel;
  final IconData icon;

  static LiveEvent today([DateTime? date]) {
    final day = (date ?? DateTime.now()).weekday;
    return switch (day) {
      DateTime.saturday || DateTime.sunday => const LiveEvent(
        title: 'Hafta Sonu Turnuvası',
        body: 'Haftalık sıralamada skor kas, final sandıkları daha değerli.',
        multiplierLabel: 'Turnuva',
        icon: Icons.emoji_events,
      ),
      DateTime.wednesday => const LiveEvent(
        title: 'Çift Parça Günü',
        body: '5 bölümlük sandıklardan skin parçası toplamaya odaklan.',
        multiplierLabel: 'Parça',
        icon: Icons.auto_awesome,
      ),
      _ => const LiveEvent(
        title: 'Günlük Seri',
        body: 'Canını koru, 3 yıldızlı bölümlerde ekstra tempo yakala.',
        multiplierLabel: 'Seri',
        icon: Icons.local_fire_department,
      ),
    };
  }
}

class PlayerLeague {
  const PlayerLeague({
    required this.name,
    required this.floor,
    required this.ceiling,
    required this.color,
    required this.icon,
  });

  final String name;
  final int floor;
  final int ceiling;
  final Color color;
  final IconData icon;

  double get progress =>
      ((currentXp - floor) / math.max(1, ceiling - floor)).clamp(0.0, 1.0);

  static int currentXp = 0;

  static PlayerLeague fromXp(int xp) {
    currentXp = xp;
    return tiers.lastWhere((tier) => xp >= tier.floor);
  }

  static const tiers = [
    PlayerLeague(
      name: 'Bronz',
      floor: 0,
      ceiling: 550,
      color: Color(0xffcd7f32),
      icon: Icons.military_tech,
    ),
    PlayerLeague(
      name: 'Gümüş',
      floor: 550,
      ceiling: 1400,
      color: Color(0xffcbd5e1),
      icon: Icons.shield,
    ),
    PlayerLeague(
      name: 'Altın',
      floor: 1400,
      ceiling: 2800,
      color: Color(0xffffc94d),
      icon: Icons.workspace_premium,
    ),
    PlayerLeague(
      name: 'Elmas',
      floor: 2800,
      ceiling: 5200,
      color: Color(0xff67e8f9),
      icon: Icons.diamond,
    ),
    PlayerLeague(
      name: 'Efsane',
      floor: 5200,
      ceiling: 9000,
      color: Color(0xffc084fc),
      icon: Icons.auto_awesome,
    ),
  ];
}

/// First-run guide: the three things a player needs, in the game's look.
class GameTutorialOverlay extends StatelessWidget {
  const GameTutorialOverlay({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return _OverlayScrim(
      progress: 1,
      child: HkPanel(
        accent: Hk.orange,
        glow: true,
        radius: 26,
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'İLK ATIŞ',
              textAlign: TextAlign.center,
              style: Hk.caps(12, color: Hk.orange),
            ),
            const SizedBox(height: 6),
            Text(
              'TOPU AT, POTAYA İNDİR',
              textAlign: TextAlign.center,
              style: Hk.headline(34, italic: true, spacing: 0.8),
            ),
            const SizedBox(height: 18),
            const _TutorialStep(
              number: 1,
              icon: Icons.swipe_down_alt_rounded,
              color: Hk.orange,
              title: 'SÜRÜKLE VE BIRAK',
              body:
                  'Topu çek. Beyaz noktalar uçuşun başını, halka atışın gücünü gösterir.',
            ),
            const _TutorialStep(
              number: 2,
              icon: Icons.touch_app_rounded,
              color: Hk.cyan,
              title: 'HAVADA YÖN VER',
              body:
                  'Uçan topu kısa bir sürüklemeyle düzelt. Her dokunuş 1 kontrol hakkı harcar.',
            ),
            const _TutorialStep(
              number: 3,
              icon: Icons.sports_basketball_rounded,
              color: Hk.gold,
              title: 'POTAYA İNDİR',
              body:
                  'Çemberin içinden geçen top sayılır. Çembere değmeden girerse SWISH!',
            ),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                color: Hk.gold.withValues(alpha: 0.08),
                border: Border.all(color: Hk.gold.withValues(alpha: 0.25)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.key_rounded, size: 18, color: Hk.gold),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'İleride: altın anahtarı topla, kırmızı kilitli kapılar açılır.',
                      style: Hk.body(13),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            HkPrimaryButton(label: 'BAŞLA', height: 58, onPressed: onClose),
          ],
        ),
      ),
    );
  }
}

class _TutorialStep extends StatelessWidget {
  const _TutorialStep({
    required this.number,
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
  });

  final int number;
  final IconData icon;
  final Color color;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              HkIconTile(icon: icon, color: color, size: 46),
              Positioned(
                right: -5,
                top: -5,
                child: Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(color: Hk.bg1, width: 2),
                  ),
                  child: Text('$number', style: Hk.number(11, color: Hk.bg0)),
                ),
              ),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Hk.title(17)),
                const SizedBox(height: 3),
                Text(body, style: Hk.body(13.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({
    super.key,
    required this.backend,
    required this.onBack,
  });

  final GameBackend backend;
  final VoidCallback onBack;

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  LeaderboardPeriod _period = LeaderboardPeriod.daily;
  // One stream per period: building a new Firestore query on every rebuild
  // re-subscribed constantly and flashed placeholder rows while it loaded.
  final Map<LeaderboardPeriod, Stream<List<LeaderboardEntry>>> _streams = {};

  Stream<List<LeaderboardEntry>> _streamFor(LeaderboardPeriod period) =>
      _streams.putIfAbsent(
        period,
        () => widget.backend.watchLeaderboard(period: period),
      );

  @override
  Widget build(BuildContext context) {
    final demo = !widget.backend.ready;
    return Column(
      children: [
        GameHeader(
          title: 'Sıralama',
          subtitle:
              demo
                  ? 'Çevrimdışı: örnek tablo gösteriliyor.'
                  : '${_period.label} liderleri ve toplam skor yarışı.',
          actions: [
            IconButton(
              tooltip: 'Geri',
              onPressed: widget.onBack,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: SegmentedButton<LeaderboardPeriod>(
            showSelectedIcon: false,
            segments:
                LeaderboardPeriod.values
                    .map(
                      (period) => ButtonSegment(
                        value: period,
                        label: Text(period.label),
                        icon: Icon(period.icon, size: 18),
                      ),
                    )
                    .toList(),
            selected: {_period},
            onSelectionChanged:
                (value) => setState(() => _period = value.single),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<LeaderboardEntry>>(
            stream: _streamFor(_period),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const EmptyPanel(
                  icon: Icons.cloud_off_rounded,
                  title: 'Sıralama yüklenemedi',
                  body:
                      'Bağlantını kontrol et; tablo geri gelince burada görünür.',
                );
              }
              if (!snapshot.hasData) {
                return const Center(
                  child: SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Hk.orange,
                    ),
                  ),
                );
              }
              final entries = snapshot.data!;
              if (entries.isEmpty) {
                return const EmptyPanel(
                  icon: Icons.emoji_events_outlined,
                  title: 'Henüz skor yok',
                  body: 'Bu dönemde ilk bitiren oyuncu zirveye yazılır.',
                );
              }
              final topEntries = entries.take(3).toList();
              final restEntries = entries.skip(3).toList();
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
                itemCount: restEntries.length + 1,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Column(
                      children: [
                        TournamentBanner(period: _period),
                        const SizedBox(height: 10),
                        TopThreePodium(entries: topEntries),
                      ],
                    );
                  }
                  return LeaderboardTile(
                    entry: restEntries[index - 1],
                    rank: index + 3,
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class TournamentBanner extends StatelessWidget {
  const TournamentBanner({super.key, required this.period});

  final LeaderboardPeriod period;

  @override
  Widget build(BuildContext context) {
    final weekly = period == LeaderboardPeriod.weekly;
    return HkPanel(
      accent: Hk.gold,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          const HkIconTile(
            icon: Icons.emoji_events_rounded,
            color: Hk.gold,
            size: 44,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  weekly
                      ? 'HAFTALIK TURNUVA'
                      : '${period.label.toUpperCase()} YARIŞ',
                  style: Hk.title(17),
                ),
                const SizedBox(height: 2),
                Text(
                  weekly
                      ? 'Bu haftaki toplam skorunla podyuma çık.'
                      : 'Bitirdiğin her bölüm skorunu tabloya ekler.',
                  style: Hk.body(12.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ArenaScreen extends StatefulWidget {
  const ArenaScreen({
    super.key,
    required this.backend,
    required this.playerName,
    required this.selectedLevelIndex,
    required this.onLevelSelected,
    required this.onBack,
  });

  final GameBackend backend;
  final String playerName;
  final int selectedLevelIndex;
  final ValueChanged<int> onLevelSelected;
  final VoidCallback onBack;

  @override
  State<ArenaScreen> createState() => _ArenaScreenState();
}

class _ArenaScreenState extends State<ArenaScreen>
    with SingleTickerProviderStateMixin {
  final _roomCode = TextEditingController();
  StreamSubscription<ArenaRoom?>? _roomSub;
  late final Ticker _ticker;
  ArenaRoom? _room;
  GameRun? _run;
  Duration _lastTick = Duration.zero;
  bool _busy = false;
  bool _submitted = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _roomSub?.cancel();
    _roomCode.dispose();
    super.dispose();
  }

  void _tick(Duration elapsed) {
    final run = _run;
    final room = _room;
    if (run == null || room == null) return;
    if (_lastTick == Duration.zero) {
      _lastTick = elapsed;
      return;
    }
    final dt =
        (elapsed - _lastTick).inMicroseconds / Duration.microsecondsPerSecond;
    _lastTick = elapsed;
    final changed = run.step(dt.clamp(0, 0.033).toDouble());
    for (final event in run.takeEvents()) {
      GameSound.instance.play(event);
    }
    if (run.won && !_submitted) {
      _submitted = true;
      unawaited(
        widget.backend
            .submitArenaScore(room.id, run.score)
            .catchError((Object _) {}),
      );
    }
    if (changed && mounted) setState(() {});
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Without a signed-in, synced account there is no shared room; the
  /// player still gets the room's level to practise on.
  void _openLocalRoom(ArenaRoom room) {
    setState(() {
      _room = room;
      _run = GameRun(level: GameLevel.samples[room.levelIndex]);
      _lastTick = Duration.zero;
      _submitted = false;
    });
  }

  Future<void> _createRoom() async {
    setState(() => _busy = true);
    try {
      final room = await widget.backend
          .createArenaRoom(widget.playerName, widget.selectedLevelIndex)
          .timeout(const Duration(seconds: 10));
      if (!widget.backend.canSync) {
        _openLocalRoom(room);
        _toast(
          'Çevrimdışı: oda yalnızca bu cihazda. Arkadaşınla oynamak için giriş yap.',
        );
      } else {
        await _watch(room.id);
      }
    } catch (_) {
      _toast('Oda kurulamadı. Bağlantını kontrol edip tekrar dene.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _joinRoom() async {
    final code = _roomCode.text.trim().toUpperCase();
    if (code.isEmpty) return;
    if (!widget.backend.canSync) {
      _toast(
        'Odaya katılmak için giriş yapman ve internet bağlantısı gerekir.',
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final room = await widget.backend
          .joinArenaRoom(code, widget.playerName)
          .timeout(const Duration(seconds: 10));
      await _watch(room.id);
    } on StateError {
      _toast('$code kodlu oda bulunamadı.');
    } catch (_) {
      _toast('Odaya katılılamadı. Bağlantını kontrol edip tekrar dene.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _watch(String id) async {
    await _roomSub?.cancel();
    _roomSub = widget.backend.watchArenaRoom(id).listen((room) {
      if (room == null || !mounted) return;
      final shouldCreateRun = _room?.id != room.id || _run == null;
      setState(() {
        _room = room;
        if (shouldCreateRun) {
          _run = GameRun(level: GameLevel.samples[room.levelIndex]);
          _lastTick = Duration.zero;
          _submitted = false;
        }
      });
    });
  }

  void _restartArenaRun() {
    final room = _room;
    if (room == null) return;
    setState(() {
      _run = GameRun(level: GameLevel.samples[room.levelIndex]);
      _lastTick = Duration.zero;
      _submitted = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final room = _room;
    final run = _run;
    return Column(
      children: [
        GameHeader(
          title: 'Arena',
          subtitle: 'Oda kur, kodu paylaş, aynı potada skor yarışı yap.',
          actions: [
            IconButton(
              tooltip: 'Geri',
              onPressed: widget.onBack,
              icon: const Icon(Icons.arrow_back),
            ),
          ],
        ),
        LevelSelector(
          selectedIndex: widget.selectedLevelIndex,
          unlockedIndex: GameLevel.samples.length - 1,
          onSelected: widget.onLevelSelected,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : _createRoom,
                  icon: const Icon(Icons.add_circle_outline),
                  label: const Text('Oda Kur'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _roomCode,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Oda kodu',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Katıl',
                onPressed: _busy ? null : _joinRoom,
                icon: const Icon(Icons.login),
              ),
            ],
          ),
        ),
        if (room == null)
          const Expanded(
            child: EmptyPanel(
              icon: Icons.groups_2_outlined,
              title: 'Arena bekliyor',
              body: 'Bir oda kur veya arkadaşının koduyla katıl.',
            ),
          )
        else
          Expanded(
            child: Column(
              children: [
                ArenaRoomStrip(room: room),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                    child:
                        run == null
                            ? const SizedBox.shrink()
                            : GameBoard(
                              run: run,
                              skin: BallSkin.classic,
                              courtTheme: CourtTheme.classic,
                              onNudge:
                                  (force) => setState(() => run.nudge(force)),
                              onAim: (force) => setState(() => run.aim(force)),
                              onShoot:
                                  (force) => setState(() => run.shoot(force)),
                              onRestart: _restartArenaRun,
                            ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class ArenaRoomStrip extends StatelessWidget {
  const ArenaRoomStrip({super.key, required this.room});

  final ArenaRoom room;

  @override
  Widget build(BuildContext context) {
    final winner = room.winnerName;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: HkPanel(
        accent: Hk.cyan,
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: Hk.cyan.withValues(alpha: 0.14),
                border: Border.all(color: Hk.cyan.withValues(alpha: 0.5)),
              ),
              child: Text(room.id, style: Hk.number(18, color: Hk.cyan)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'B${room.levelIndex + 1}  ·  ODA',
                    style: Hk.caps(10, color: Hk.textSoft),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${room.hostName} ${room.hostScore == null ? '—' : hkNumber(room.hostScore!)}   ·   '
                    '${room.guestName ?? 'Rakip bekleniyor'} ${room.guestScore == null ? '' : hkNumber(room.guestScore!)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Hk.label(13),
                  ),
                ],
              ),
            ),
            if (winner != null) ...[
              const SizedBox(width: 8),
              const Icon(Icons.emoji_events_rounded, color: Hk.gold, size: 20),
              const SizedBox(width: 4),
              Text(winner, style: Hk.title(14, color: Hk.gold)),
            ],
          ],
        ),
      ),
    );
  }
}

class StoreScreen extends StatelessWidget {
  const StoreScreen({
    super.key,
    required this.coins,
    required this.lives,
    required this.nextLifeIn,
    required this.refillPrice,
    required this.onRefillLives,
    required this.premium,
    required this.activeSkin,
    required this.ownedSkins,
    required this.skinShards,
    required this.activeCourtTheme,
    required this.ownedCourtThemes,
    required this.onEquipSkin,
    required this.onBuySkin,
    required this.onCraftSkin,
    required this.onEquipCourtTheme,
    required this.onBuyCourtTheme,
    required this.onBuyJokerPack,
    required this.onAdForCoins,
    required this.onBack,
  });

  final int coins;
  final int lives;
  final Duration? nextLifeIn;
  final int refillPrice;
  final Future<bool> Function() onRefillLives;
  final bool premium;
  final BallSkin activeSkin;
  final Set<BallSkin> ownedSkins;
  final int skinShards;
  final CourtTheme activeCourtTheme;
  final Set<CourtTheme> ownedCourtThemes;
  final ValueChanged<BallSkin> onEquipSkin;
  final ValueChanged<BallSkin> onBuySkin;
  final ValueChanged<BallSkin> onCraftSkin;
  final ValueChanged<CourtTheme> onEquipCourtTheme;
  final ValueChanged<CourtTheme> onBuyCourtTheme;
  final ValueChanged<PowerUpKind> onBuyJokerPack;
  final Future<bool> Function() onAdForCoins;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
      children: [
        GameHeader(
          title: 'Market',
          subtitle:
              '${hkNumber(coins)} coin  ·  Jokerler oyun içinde kullanılır.',
          actions: [
            IconButton(
              tooltip: 'Geri',
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back),
            ),
          ],
        ),
        HkShopSection(onFreeCoins: onAdForCoins),
        const SizedBox(height: 8),
        const HkSectionHeader('COIN İLE'),
        StoreOffer(
          icon: Icons.favorite_rounded,
          color: Hk.red,
          title: 'Can Paketi',
          body:
              lives >= GameEconomy.maxLives
                  ? 'Canların dolu (${GameEconomy.maxLives}/${GameEconomy.maxLives}).'
                  : 'Canlarını hemen ${GameEconomy.maxLives}/${GameEconomy.maxLives} yapar. Şu an $lives can'
                      '${nextLifeIn == null ? '' : ', yeni can ${math.max(1, nextLifeIn!.inMinutes)} dk içinde'}.',
          action: '$refillPrice',
          onTap:
              coins >= refillPrice && lives < GameEconomy.maxLives
                  ? () => onRefillLives()
                  : null,
        ),
        const SizedBox(height: 10),
        const SizedBox(height: 8),
        const HkSectionHeader('JOKERLER  ·  3 ADETLİK PAKET'),
        StoreOffer(
          icon: Icons.route_rounded,
          color: Hk.cyan,
          title: 'Rota Jokeri',
          body: 'Topu potaya doğru güçlü şekilde yönlendirir.',
          action: '180',
          onTap: coins >= 180 ? () => onBuyJokerPack(PowerUpKind.route) : null,
        ),
        const SizedBox(height: 10),
        StoreOffer(
          icon: Icons.flash_on_rounded,
          color: const Color(0xff7cc4ff),
          title: 'Kırıcı Joker',
          body: 'Önündeki en yakın engeli sahadan kaldırır.',
          action: '180',
          onTap:
              coins >= 180 ? () => onBuyJokerPack(PowerUpKind.breaker) : null,
        ),
        const SizedBox(height: 10),
        StoreOffer(
          icon: Icons.key_rounded,
          title: 'Anahtar Jokeri',
          body: 'En yakın kapının kilidini anında açar.',
          action: '180',
          onTap: coins >= 180 ? () => onBuyJokerPack(PowerUpKind.key) : null,
        ),
        const SizedBox(height: 18),
        const SizedBox(height: 8),
        HkSectionHeader(
          'TOPLAR',
          trailing: Text(
            '$skinShards/${SkinCraft.requiredShards} PARÇA',
            style: Hk.caps(10.5, color: Hk.violet),
          ),
        ),
        ...BallSkin.values.map(
          (skin) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SkinOffer(
              skin: skin,
              owned: ownedSkins.contains(skin),
              active: activeSkin == skin,
              coins: coins,
              shards: skinShards,
              onEquip: () => onEquipSkin(skin),
              onBuy: () => onBuySkin(skin),
              onCraft: () => onCraftSkin(skin),
            ),
          ),
        ),
        const SizedBox(height: 18),
        const SizedBox(height: 8),
        const HkSectionHeader('SAHALAR'),
        ...CourtTheme.values.map(
          (theme) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: CourtThemeOffer(
              theme: theme,
              owned: ownedCourtThemes.contains(theme),
              active: activeCourtTheme == theme,
              coins: coins,
              onEquip: () => onEquipCourtTheme(theme),
              onBuy: () => onBuyCourtTheme(theme),
            ),
          ),
        ),
      ],
    );
  }
}

class CourtThemeOffer extends StatelessWidget {
  const CourtThemeOffer({
    super.key,
    required this.theme,
    required this.owned,
    required this.active,
    required this.coins,
    required this.onEquip,
    required this.onBuy,
  });

  final CourtTheme theme;
  final bool owned;
  final bool active;
  final int coins;
  final VoidCallback onEquip;
  final VoidCallback onBuy;

  @override
  Widget build(BuildContext context) {
    return HkPanel(
      accent: active ? theme.accent : null,
      glow: active,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 74,
              height: 52,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [theme.top, theme.mid, theme.bottom],
                      ),
                    ),
                  ),
                  CustomPaint(painter: _CourtSwatchPainter(theme)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(theme.title.toUpperCase(), style: Hk.title(17)),
                const SizedBox(height: 3),
                Text(
                  active
                      ? 'Şu an sahada.'
                      : owned
                      ? 'Senin. Seçip sahaya koy.'
                      : 'Saha teması, sadece görünüm.',
                  style: Hk.body(12.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          HkPriceButton(
            label:
                active
                    ? 'Aktif'
                    : owned
                    ? 'Seç'
                    : '${theme.price}',
            coin: !active && !owned,
            color: active ? Hk.green : theme.accent,
            onPressed:
                active
                    ? null
                    : owned
                    ? onEquip
                    : coins >= theme.price
                    ? onBuy
                    : null,
          ),
        ],
      ),
    );
  }
}

class _CourtSwatchPainter extends CustomPainter {
  const _CourtSwatchPainter(this.theme);

  final CourtTheme theme;

  @override
  void paint(Canvas canvas, Size size) {
    final line =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = Colors.white.withValues(alpha: 0.45);
    for (var i = 1; i < 5; i++) {
      final x = size.width * i / 5;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()..color = Colors.black.withValues(alpha: 0.18),
      );
    }
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      line,
    );
    canvas.drawCircle(size.center(Offset.zero), size.height * 0.26, line);
    canvas.drawRect(
      Rect.fromCenter(
        center: Offset(size.width / 2, size.height),
        width: size.width * 0.34,
        height: size.height * 0.5,
      ),
      Paint()..color = theme.accent.withValues(alpha: 0.35),
    );
  }

  @override
  bool shouldRepaint(covariant _CourtSwatchPainter oldDelegate) =>
      oldDelegate.theme != theme;
}

class SkinOffer extends StatelessWidget {
  const SkinOffer({
    super.key,
    required this.skin,
    required this.owned,
    required this.active,
    required this.coins,
    required this.shards,
    required this.onEquip,
    required this.onBuy,
    required this.onCraft,
  });

  final BallSkin skin;
  final bool owned;
  final bool active;
  final int coins;
  final int shards;
  final VoidCallback onEquip;
  final VoidCallback onBuy;
  final VoidCallback onCraft;

  @override
  Widget build(BuildContext context) {
    final canCraft =
        !owned &&
        skin != BallSkin.classic &&
        shards >= SkinCraft.requiredShards;
    return HkPanel(
      accent: active ? skin.base : null,
      glow: active,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                center: const Alignment(-0.35, -0.45),
                colors: [skin.highlight, skin.base, skin.shadow],
                stops: const [0, 0.55, 1],
              ),
              boxShadow: [
                BoxShadow(
                  color: skin.glow.withValues(alpha: 0.45),
                  blurRadius: 16,
                ),
              ],
            ),
            child: CustomPaint(painter: _SkinSeamPainter(skin.seam)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(skin.title.toUpperCase(), style: Hk.title(17)),
                const SizedBox(height: 3),
                Text(
                  active
                      ? 'Şu an elinde.'
                      : owned
                      ? 'Senin. Seç ve oyna.'
                      : skin == BallSkin.classic
                      ? 'Varsayılan top.'
                      : 'Sadece görünüm · ${SkinCraft.requiredShards} parçayla da açılır.',
                  style: Hk.body(12.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              HkPriceButton(
                label:
                    active
                        ? 'Aktif'
                        : owned
                        ? 'Seç'
                        : '${skin.price}',
                coin: !active && !owned,
                color: active ? Hk.green : Hk.orange,
                onPressed:
                    active
                        ? null
                        : owned
                        ? onEquip
                        : coins >= skin.price
                        ? onBuy
                        : null,
              ),
              if (canCraft) ...[
                const SizedBox(height: 6),
                HkPriceButton(
                  label: 'Parçayla aç',
                  color: Hk.violet,
                  onPressed: onCraft,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _SkinSeamPainter extends CustomPainter {
  const _SkinSeamPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final c = size.center(Offset.zero);
    final seam =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = color.withValues(alpha: 0.75);
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r)));
    canvas.drawLine(c - Offset(r, 0), c + Offset(r, 0), seam);
    canvas.drawLine(c - Offset(0, r), c + Offset(0, r), seam);
    canvas.drawArc(
      Rect.fromCenter(
        center: c - Offset(r * 0.95, 0),
        width: r * 1.3,
        height: r * 2.1,
      ),
      -math.pi / 2,
      math.pi,
      false,
      seam,
    );
    canvas.drawArc(
      Rect.fromCenter(
        center: c + Offset(r * 0.95, 0),
        width: r * 1.3,
        height: r * 2.1,
      ),
      math.pi / 2,
      math.pi,
      false,
      seam,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SkinSeamPainter oldDelegate) =>
      oldDelegate.color != color;
}

class StoreOffer extends StatelessWidget {
  const StoreOffer({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    required this.action,
    this.onTap,
    this.color = Hk.gold,
  });

  final IconData icon;
  final String title;
  final String body;
  final String action;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return HkPanel(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          HkIconTile(icon: icon, color: color, size: 48),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title.toUpperCase(), style: Hk.title(17)),
                const SizedBox(height: 3),
                Text(body, style: Hk.body(12.5)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          HkPriceButton(
            label: action,
            onPressed: onTap,
            color: color,
            coin: int.tryParse(action) != null,
          ),
        ],
      ),
    );
  }
}

/// Compact pill for prices and small confirmations in lists.
class HkPriceButton extends StatelessWidget {
  const HkPriceButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.color = Hk.gold,
    this.coin = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final Color color;
  final bool coin;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap:
            enabled
                ? () {
                  HapticFeedback.selectionClick();
                  onPressed!();
                }
                : null,
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient:
                enabled
                    ? LinearGradient(
                      colors: [
                        color.withValues(alpha: 0.28),
                        color.withValues(alpha: 0.12),
                      ],
                    )
                    : null,
            color: enabled ? null : Colors.white.withValues(alpha: 0.04),
            border: Border.all(
              color:
                  enabled
                      ? color.withValues(alpha: 0.6)
                      : Colors.white.withValues(alpha: 0.08),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (coin) ...[
                Icon(
                  Icons.toll_rounded,
                  size: 15,
                  color: enabled ? color : Hk.textMuted,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label.toUpperCase(),
                style: Hk.title(
                  15,
                  color: enabled ? Colors.white : Hk.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class HowToPlayScreen extends StatelessWidget {
  const HowToPlayScreen({super.key, required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    const items = [
      (
        Icons.swipe_down_alt_rounded,
        Hk.orange,
        'Atış',
        'Topu sürükle ve bırak. Beyaz noktalar uçuşun başını, topun etrafındaki halka atış gücünü gösterir.',
      ),
      (
        Icons.touch_app_rounded,
        Hk.cyan,
        'Havada kontrol',
        'Uçan topa kısa bir sürüklemeyle yön ver. Her dokunuş bir kontrol hakkı harcar; hakların üst panelde.',
      ),
      (
        Icons.sports_basketball_rounded,
        Hk.gold,
        'Basket ve swish',
        'Çemberin içinden aşağı geçen top sayılır. Çembere değmeden girerse SWISH: ekstra puan.',
      ),
      (
        Icons.key_rounded,
        Hk.gold,
        'Anahtarlı kapılar',
        'Kırmızı kapılar kilitlidir. Top önce altın anahtarı alır, sonra kapıya çarpınca kapı açılır.',
      ),
      (
        Icons.double_arrow_rounded,
        Hk.cyan,
        'Aksiyon alanları',
        'Mavi şerit topu potaya doğru hızlandırır, mor rüzgar yana iter, yeşil alan topu merkezine çeker. Sarı tampon sektirir.',
      ),
      (
        Icons.auto_awesome_rounded,
        Hk.violet,
        'Jokerler',
        'Rota topu potaya yönlendirir, Kırıcı önündeki engeli kaldırır, Anahtar en yakın kapıyı açar.',
      ),
      (
        Icons.star_rounded,
        Hk.gold,
        'Yıldızlar ve skor',
        'Hızlı bitir, az hamle yap, bonus coinleri topla: her biri bir yıldız. Üç yıldız bir can kazandırır.',
      ),
      (
        Icons.favorite_rounded,
        Hk.red,
        'Canlar',
        'Kaçan her atış bir can götürür. Canlar 25 dakikada bir dolar; marketten hemen de doldurabilirsin.',
      ),
      (
        Icons.groups_rounded,
        Hk.violet,
        'Arena',
        'Oda kur, kodu arkadaşına gönder; aynı bölümde skor yarışı yapın.',
      ),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 18),
      children: [
        GameHeader(
          title: 'Nasıl Oynanır',
          subtitle: 'Temiz atış, doğru rota, üç yıldız.',
          actions: [
            IconButton(
              tooltip: 'Geri',
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
          ],
        ),
        for (final item in items)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: HkPanel(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HkIconTile(icon: item.$1, color: item.$2, size: 44),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.$3.toUpperCase(), style: Hk.title(17)),
                        const SizedBox(height: 4),
                        Text(item.$4, style: Hk.body(13.5)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class AccountScreen extends StatefulWidget {
  const AccountScreen({
    super.key,
    required this.backend,
    required this.playerName,
    required this.email,
    required this.canDeleteAccount,
    required this.coins,
    required this.premium,
    required this.seasonXp,
    required this.bestStreak,
    required this.currentStreak,
    required this.totalStars,
    required this.totalWins,
    required this.lives,
    required this.achievementMask,
    required this.activeSkin,
    required this.onSignOut,
    required this.onChanged,
    required this.onBack,
  });

  final GameBackend backend;
  final String playerName;
  final String email;
  final bool canDeleteAccount;
  final int coins;
  final bool premium;
  final int seasonXp;
  final int bestStreak;
  final int currentStreak;
  final int totalStars;
  final int totalWins;
  final int lives;
  final int achievementMask;
  final BallSkin activeSkin;
  final Future<void> Function() onSignOut;
  final ValueChanged<String> onChanged;
  final VoidCallback onBack;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  bool _sound = GameSound.instance.enabled;
  late final TextEditingController _name;
  bool _deletingAccount = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.playerName);
  }

  @override
  void didUpdateWidget(covariant AccountScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The saved name loads after this screen is built; show it unless the
    // player is typing.
    if (oldWidget.playerName != widget.playerName &&
        _name.text != widget.playerName) {
      _name.text = widget.playerName;
    }
    _sound = GameSound.instance.enabled;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _saveName() async {
    final value = _name.text.trim().isEmpty ? 'Oyuncu' : _name.text.trim();
    widget.onChanged(value);
    FocusScope.of(context).unfocus();
    await widget.backend.saveProfileName(value);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Oyuncu adı güncellendi.')));
  }

  Future<void> _deleteAccount() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _deletingAccount) return;
    final password = await _confirmDeleteAccount(user);
    if (password == null) return;
    setState(() => _deletingAccount = true);
    try {
      if (!user.isAnonymous && (user.email ?? '').isNotEmpty) {
        final credential = EmailAuthProvider.credential(
          email: user.email!,
          password: password,
        );
        await user.reauthenticateWithCredential(credential);
      }
      await widget.backend.deleteAccountData(user.uid);
      await user.delete();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Hesap ve oyun verileri silindi.')),
      );
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      final message = switch (error.code) {
        'wrong-password' => 'Şifre hatalı. Tekrar deneyebilirsin.',
        'invalid-credential' => 'Giriş bilgisi doğrulanamadı.',
        'requires-recent-login' =>
          'Güvenlik için tekrar giriş yapıp hesap silmeyi yeniden dene.',
        _ => AuthCopy.message(error),
      };
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Hesap silinemedi. Bağlantını kontrol edip tekrar dene.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _deletingAccount = false);
    }
  }

  Future<String?> _confirmDeleteAccount(User user) {
    final needsPassword = !user.isAnonymous && (user.email ?? '').isNotEmpty;
    return showDialog<String?>(
      context: context,
      barrierDismissible: !_deletingAccount,
      builder: (context) => _DeleteAccountDialog(needsPassword: needsPassword),
    );
  }

  @override
  Widget build(BuildContext context) {
    final league = PlayerLeague.fromXp(widget.seasonXp);
    final guest = !widget.canDeleteAccount;
    final initial =
        widget.playerName.trim().isEmpty
            ? 'O'
            : widget.playerName.trim().characters.first.toUpperCase();
    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
      children: [
        GameHeader(
          title: 'Profil',
          subtitle: 'Sıralamalarda bu adla görünürsün.',
          actions: [
            IconButton(
              tooltip: 'Geri',
              onPressed: widget.onBack,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HkPanel(
                accent: league.color,
                glow: true,
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Hk.panelHi,
                            border: Border.all(color: league.color, width: 3),
                            boxShadow: [
                              BoxShadow(
                                color: league.color.withValues(alpha: 0.35),
                                blurRadius: 18,
                              ),
                            ],
                          ),
                          child: Text(
                            initial,
                            style: Hk.headline(30, color: league.color),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.playerName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Hk.headline(26, italic: true),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Icon(
                                    league.icon,
                                    size: 16,
                                    color: league.color,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    '${league.name.toUpperCase()} LİGİ  ·  ${hkNumber(widget.seasonXp)} XP',
                                    style: Hk.caps(10.5, color: league.color),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (widget.premium)
                          const HkIconTile(
                            icon: Icons.workspace_premium_rounded,
                            color: Hk.violet,
                            size: 38,
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    GridView.count(
                      crossAxisCount: 4,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 1.15,
                      children: [
                        _ProfileStat(
                          label: 'Coin',
                          value: hkNumber(widget.coins),
                        ),
                        _ProfileStat(
                          label: 'Can',
                          value: '${widget.lives}/${GameEconomy.maxLives}',
                        ),
                        _ProfileStat(
                          label: 'Yıldız',
                          value: '${widget.totalStars}',
                        ),
                        _ProfileStat(
                          label: 'Bitiş',
                          value: '${widget.totalWins}',
                        ),
                        _ProfileStat(
                          label: 'Seri',
                          value: '${widget.currentStreak}',
                        ),
                        _ProfileStat(
                          label: 'En iyi',
                          value: '${widget.bestStreak}',
                        ),
                        _ProfileStat(
                          label: 'Rozet',
                          value:
                              '${AchievementRule.completedCount(widget.achievementMask)}/${AchievementRule.items.length}',
                        ),
                        _ProfileStat(
                          label: 'Top',
                          value: widget.activeSkin.title,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              const HkSectionHeader('OYUNCU ADI'),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _name,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _saveName(),
                      decoration: const InputDecoration(
                        hintText: 'Oyuncu adı',
                        prefixIcon: Icon(Icons.badge_outlined),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 110,
                    child: HkGhostButton(
                      label: 'KAYDET',
                      icon: Icons.check_rounded,
                      color: Hk.orange,
                      height: 54,
                      onPressed: _saveName,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const HkSectionHeader('AYARLAR'),
              HkPanel(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    const HkIconTile(
                      icon: Icons.volume_up_rounded,
                      color: Hk.cyan,
                      size: 38,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('SES EFEKTLERİ', style: Hk.title(16)),
                          Text(
                            'Sekme, file, ödül sesleri',
                            style: Hk.body(12, color: Hk.textMuted),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: _sound,
                      onChanged: (value) {
                        setState(() => _sound = value);
                        unawaited(GameSound.instance.setEnabled(value));
                        if (value) GameSound.instance.tap();
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              ListenableBuilder(
                listenable: HkAds.instance,
                builder: (context, _) {
                  if (!HkAds.instance.privacyOptionsRequired) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: HkSettingsRow(
                      icon: Icons.tune_rounded,
                      title: 'GİZLİLİK SEÇENEKLERİ',
                      subtitle: 'Reklam izinlerini gözden geçir',
                      color: Hk.cyan,
                      onTap: () => HkAds.instance.showPrivacyOptions(),
                    ),
                  );
                },
              ),
              ListenableBuilder(
                listenable: HkAds.instance,
                builder: (context, _) {
                  if (!HkAds.instance.kvkkSwitchVisible) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: HkPanel(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      child: Row(
                        children: [
                          const HkIconTile(
                            icon: Icons.ads_click_rounded,
                            color: Hk.cyan,
                            size: 38,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'KİŞİSELLEŞTİRİLMİŞ REKLAMLAR',
                                  style: Hk.title(16),
                                ),
                                Text(
                                  'İlgi alanına göre reklam (KVKK izni)',
                                  style: Hk.body(12, color: Hk.textMuted),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: HkAds.instance.kvkkConsent == true,
                            onChanged: HkAds.instance.setKvkkConsent,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              HkSettingsRow(
                icon: Icons.privacy_tip_outlined,
                title: 'GİZLİLİK POLİTİKASI',
                subtitle: 'Hangi veriler, neden kullanılıyor',
                onTap:
                    () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const HkPrivacyPolicyPage(),
                      ),
                    ),
              ),
              if (HkAds.platformSupported) ...[
                const SizedBox(height: 10),
                HkSettingsRow(
                  icon: Icons.restore_rounded,
                  title: 'SATIN ALIMLARI GERİ YÜKLE',
                  subtitle: 'Premium ve reklamsızı bu cihaza geri getir',
                  color: Hk.violet,
                  onTap: () {
                    unawaited(HkStore.instance.restore());
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Satın alımların kontrol ediliyor…'),
                      ),
                    );
                  },
                ),
              ],
              const SizedBox(height: 18),
              const HkSectionHeader('HESAP'),
              HkPanel(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    HkIconTile(
                      icon:
                          guest
                              ? Icons.person_outline_rounded
                              : Icons.alternate_email_rounded,
                      color: Hk.textSoft,
                      size: 38,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Hk.title(16),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            guest
                                ? 'Misafir: ilerlemen bu cihazda saklanır. Kaybetmemek için hesapla giriş yap.'
                                : 'E-posta ile giriş yapıldı; ilerlemen hesabına kayıtlı.',
                            style: Hk.body(12.5),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              HkGhostButton(
                label: 'ÇIKIŞ YAP',
                icon: Icons.logout_rounded,
                onPressed: widget.onSignOut,
              ),
              if (widget.canDeleteAccount) ...[
                const SizedBox(height: 24),
                const HkSectionHeader('TEHLİKELİ ALAN'),
                Text(
                  'Hesabını silersen ilerlemen, coinlerin ve sıralama verilerin kalıcı olarak kaldırılır.',
                  style: Hk.body(13),
                ),
                const SizedBox(height: 10),
                HkGhostButton(
                  label: _deletingAccount ? 'SİLİNİYOR…' : 'HESABIMI SİL',
                  icon: Icons.delete_forever_rounded,
                  color: const Color(0xffff8a8a),
                  onPressed: _deletingAccount ? null : _deleteAccount,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Owns its password field, so the controller lives exactly as long as the
/// dialog (it used to be disposed while the dialog was still open).
class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog({required this.needsPassword});

  final bool needsPassword;

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Hesabı sil'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Hesabın, kayıtlı ilerlemen, coinlerin ve sıralama verilerin silinecek. Bu işlem geri alınamaz.',
          ),
          if (widget.needsPassword) ...[
            const SizedBox(height: 16),
            TextField(
              controller: _password,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Şifren'),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xffb3261e),
          ),
          onPressed: () {
            if (widget.needsPassword && _password.text.isEmpty) return;
            Navigator.of(context).pop(_password.text);
          },
          child: const Text('Kalıcı Olarak Sil'),
        ),
      ],
    );
  }
}

class GameBoard extends StatefulWidget {
  const GameBoard({
    super.key,
    required this.run,
    required this.skin,
    required this.courtTheme,
    required this.onNudge,
    required this.onAim,
    required this.onShoot,
    required this.onRestart,
  });

  final GameRun run;
  final BallSkin skin;
  final CourtTheme courtTheme;
  final ValueChanged<Offset> onNudge;
  final ValueChanged<Offset> onAim;
  final ValueChanged<Offset> onShoot;
  final VoidCallback onRestart;

  @override
  State<GameBoard> createState() => _GameBoardState();
}

class _GameBoardState extends State<GameBoard> {
  Offset? _dragStart;
  Offset? _dragEnd;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        if (size.width > 0 && size.height > 0) {
          widget.run.aspect = size.width / size.height;
        }
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (details) {
            if (widget.run.failed) return;
            _dragStart = details.localPosition;
            _dragEnd = details.localPosition;
          },
          onPanUpdate: (details) {
            if (widget.run.failed || _dragStart == null) return;
            _dragEnd = details.localPosition;
            final drag = _dragEnd! - _dragStart!;
            final force = Offset(drag.dx / size.width, drag.dy / size.height);
            if (!widget.run.launched) widget.onAim(force);
          },
          onPanEnd: (_) {
            if (widget.run.failed || _dragStart == null || _dragEnd == null) {
              _dragStart = null;
              _dragEnd = null;
              return;
            }
            final drag = _dragEnd! - _dragStart!;
            final force = Offset(drag.dx / size.width, drag.dy / size.height);
            if (widget.run.launched) {
              widget.onNudge(force);
            } else {
              widget.onShoot(force);
            }
            _dragStart = null;
            _dragEnd = null;
          },
          onTapDown: (details) {
            if (widget.run.failed) {
              widget.onRestart();
              return;
            }
            final local = details.localPosition;
            if (widget.run.launched) return;
            widget.onAim(
              Offset(
                (local.dx / size.width - widget.run.ball.dx) * 0.25,
                (local.dy / size.height - widget.run.ball.dy) * 0.25,
              ),
            );
          },
          child: CustomPaint(
            painter: GamePainter(
              widget.run,
              widget.skin,
              widget.courtTheme,
              pixelRatio: MediaQuery.devicePixelRatioOf(context),
            ),
            child: const SizedBox.expand(),
          ),
        );
      },
    );
  }
}

/// Why a run ended without a basket.
enum FailReason { timeout, dropped, caught }

/// Moments the screen turns into sound and haptics.
enum GameSfx {
  launch,
  bounce,
  wall,
  bumper,
  gate,
  coin,
  key,
  boost,
  nudge,
  denied,
  rim,
  swish,
  score,
  fail,
  joker,
}

/// Short floating text on the court ("+320", "SWISH!").
class GamePopup {
  GamePopup({
    required this.position,
    required this.text,
    required this.color,
    this.big = false,
  });

  final Offset position;
  final String text;
  final Color color;
  final bool big;
  double age = 0;
}

class GameRun {
  GameRun({required this.level})
    : obstacles = level.obstacles.map((item) => item.copy()).toList(),
      ball = Offset(level.dropX, 0.20),
      velocity = Offset.zero;

  /// Rim lips sit at goal centre ± goal width × [rimSpan].
  static const rimSpan = 0.48;
  static const lipRadius = 0.008;

  final GameLevel level;
  final List<GameObstacle> obstacles;
  final List<Offset> trail = [];
  final List<GameParticle> particles = [];
  final List<GamePopup> popups = [];
  final List<GameSfx> _events = [];
  final Set<int> collectedCoinIndexes = {};
  final Set<int> collectedKeyIndexes = {};
  Offset ball;
  Offset velocity;
  Offset aimVector = const Offset(0.10, 0.36);

  /// The player has started aiming (hides the drag hint).
  bool aimTouched = false;

  /// Board width / height on screen. Positions are normalised per axis, so
  /// the vertical ball radius is scaled by this to keep collisions round.
  double aspect = 0.6;
  bool launched = false;
  int moves = 0;
  int nudges = 0;
  int bonusNudges = 0;
  int bonusSeconds = 0;
  int bonusKeys = 0;
  double guideSeconds = 0;
  double slowMoSeconds = 0;
  int usedKeys = 0;
  bool won = false;
  bool failed = false;
  FailReason? failReason;
  bool rimTouched = false;
  double winAnimation = 0;
  double impactPulse = 0;
  double shake = 0;
  double squash = 0;
  double spin = 0;

  // Game time only advances while the run is simulated, so pausing the
  // screen (other tab, app in background) also pauses the shot clock.
  double _clock = 0;
  double _shotTime = 0;
  double _stuckSeconds = 0;
  Offset _stuckProbe = Offset.zero;
  double _boostFx = 0;
  bool _inBoost = false;
  int _fxSeed = 0;

  // GameLevel builds these lists on every call; the physics loop reads
  // them every sub-step, so keep one copy per run.
  late final List<Offset> coinTargets = level.coinTargets;
  late final List<Offset> keyTargets = level.keyTargets;

  double get ballRadius => (0.023 + level.index * 0.00012).clamp(0.023, 0.034);
  double get _ry => ballRadius * aspect;
  int get maxNudges => math.max(4, 7 - (level.index ~/ 28)) + bonusNudges;
  int get remainingNudges => math.max(0, maxNudges - nudges);
  int get shotClockSeconds =>
      math.max(20, 28 - (level.index ~/ 16)) + bonusSeconds;
  int get timeLeftSeconds =>
      launched
          ? math.max(0, shotClockSeconds - _shotTime.floor())
          : shotClockSeconds;
  bool get perfectShot => moves <= 2 && nudges <= 2;
  bool get swish => won && !rimTouched;
  bool get earnedTimeStar =>
      won && timeLeftSeconds >= (shotClockSeconds * 0.28).round();
  bool get earnedSkillStar => won && moves <= 3 + level.index ~/ 35;
  bool get earnedBonusStar =>
      won &&
      collectedCoins >= math.max(1, (totalBonusCoins * 0.60).ceil()) &&
      nudges <= math.max(2, maxNudges - 2);
  int get starRating {
    if (!won) return 0;
    var stars = 1;
    if (earnedTimeStar && earnedSkillStar) stars++;
    if (earnedBonusStar) stars++;
    return stars.clamp(1, 3);
  }

  int get collectedCoins => collectedCoinIndexes.length;
  int get totalBonusCoins => coinTargets.length;
  int get coinValue => 320 + level.index * 35;
  int get gateCount =>
      obstacles.where((item) => item.kind == ObstacleKind.gate).length;
  int get starterKeys => 0;

  int get availableKeys => math.max(
    0,
    starterKeys + collectedKeyIndexes.length + bonusKeys - usedKeys,
  );
  int get totalKeys => starterKeys + keyTargets.length + bonusKeys;

  /// Where the ball would go in the first moments of a shot with the
  /// current aim, obstacles included. Drawn as the aim preview.
  List<Offset> previewPath({double seconds = 0.55, int points = 14}) {
    final ghost =
        GameRun(level: level)
          ..aspect = aspect
          ..bonusKeys = bonusKeys
          ..ball = ball
          .._clock = _clock;
    for (var i = 0; i < obstacles.length; i++) {
      ghost.obstacles[i] = obstacles[i];
    }
    ghost.collectedKeyIndexes.addAll(collectedKeyIndexes);
    ghost.shoot(aimVector);
    final path = <Offset>[];
    final frames = (seconds * 60).round();
    final every = math.max(1, frames ~/ points);
    for (var frame = 1; frame <= frames; frame++) {
      ghost.step(1 / 60);
      if (frame % every == 0) path.add(ghost.ball);
      if (ghost.won || ghost.failed) {
        path.add(ghost.ball);
        break;
      }
    }
    return path;
  }

  /// Seconds since the shot (0 before launch).
  Duration get elapsed => Duration(
    microseconds: (_shotTime * Duration.microsecondsPerSecond).round(),
  );

  /// Seconds since the run was created; drives idle animations and the hoop.
  double get animTime => _clock;

  Rect get currentGoal => level.goalAtSeconds(_clock);

  Rect goalRect(Size size) {
    final goal = currentGoal;
    return Rect.fromLTRB(
      goal.left * size.width,
      goal.top * size.height,
      goal.right * size.width,
      goal.bottom * size.height,
    );
  }

  (Offset, Offset) get rimLips {
    final goal = currentGoal;
    final y = goal.center.dy;
    return (
      Offset(goal.center.dx - goal.width * rimSpan, y),
      Offset(goal.center.dx + goal.width * rimSpan, y),
    );
  }

  int get score {
    final timePenalty =
        elapsed.inMilliseconds ~/ (75 - level.index).clamp(42, 75);
    final movePenalty = moves * (95 + level.index * 14);
    final nudgePenalty = nudges * (135 + level.index * 18);
    final perfectBonus = perfectShot && won ? 900 + level.index * 120 : 0;
    final clutchBonus = remainingNudges == 0 && won ? 450 : 0;
    final swishBonus = swish ? 250 + level.index * 10 : 0;
    final coinBonus = collectedCoins * coinValue;
    final levelBonus = 1000 + level.index * 420;
    return math.max(
      50,
      6000 +
          levelBonus +
          perfectBonus +
          clutchBonus +
          swishBonus +
          coinBonus -
          timePenalty -
          movePenalty -
          nudgePenalty,
    );
  }

  /// Sound and haptic cues raised since the last call.
  List<GameSfx> takeEvents() {
    if (_events.isEmpty) return const [];
    final events = List<GameSfx>.of(_events);
    _events.clear();
    return events;
  }

  void aim(Offset force) {
    if (won || failed || launched) return;
    aimTouched = true;
    aimVector = Offset(force.dx.clamp(-0.42, 0.42), force.dy.clamp(0.07, 0.64));
  }

  void shoot(Offset force) {
    if (won || failed || launched) return;
    aim(force);
    launched = true;
    moves++;
    _shotTime = 0;
    velocity = Offset(
      aimVector.dx * (1.86 + level.index * 0.018).clamp(1.86, 3.08) +
          level.startVX,
      aimVector.dy * (1.16 + level.index * 0.010).clamp(1.16, 2.02),
    );
    _burst(ball, const Color(0xffffc94d), count: 12);
    _emit(GameSfx.launch);
  }

  void nudge(Offset force) {
    if (won || failed || !launched) return;
    if (remainingNudges <= 0) {
      _burst(ball, const Color(0xffff5d73), count: 3);
      _emit(GameSfx.denied);
      return;
    }
    nudges++;
    final strength = (0.90 + level.index * 0.010).clamp(0.90, 1.42);
    velocity += Offset(
      force.dx.clamp(-0.038, 0.038) * strength,
      force.dy.clamp(-0.034, 0.024) * strength,
    );
    _burst(ball, const Color(0xff7cc4ff), count: 4);
    _emit(GameSfx.nudge);
  }

  void addControlJoker() {
    if (won || failed) return;
    bonusNudges += 1;
    guideSeconds = math.max(guideSeconds, 5.5);
    final rim = currentGoal.center;
    final direction = rim - ball;
    final length = math.max(0.001, direction.distance);
    final guideVelocity = Offset(
      direction.dx / length * 0.76,
      direction.dy / length * 0.58,
    );
    velocity = launched ? velocity * 0.38 + guideVelocity : guideVelocity;
    _burst(ball, const Color(0xff3be3ff), count: 24);
    _popup(ball - const Offset(0, 0.05), 'ROTA', const Color(0xff3be3ff));
    _emit(GameSfx.joker);
  }

  void addBreakerJoker() {
    if (won || failed) return;
    const targetKinds = {
      ObstacleKind.wall,
      ObstacleKind.bumper,
      ObstacleKind.fanLeft,
      ObstacleKind.fanRight,
      ObstacleKind.gravity,
    };
    var nearestIndex = -1;
    var nearestScore = double.infinity;
    for (var i = 0; i < obstacles.length; i++) {
      final obstacle = obstacles[i];
      if (obstacle.open || !targetKinds.contains(obstacle.kind)) continue;
      final center = obstacle.normalized.center;
      // Prefer what is still ahead of the ball (below it), nearest first.
      final ahead = center.dy > ball.dy - 0.04;
      final score = (center - ball).distance * (ahead ? 1 : 3);
      if (score < nearestScore) {
        nearestScore = score;
        nearestIndex = i;
      }
    }
    _emit(GameSfx.joker);
    if (nearestIndex == -1) {
      slowMoSeconds = math.max(slowMoSeconds, 2.0);
      _burst(ball, const Color(0xff7cc4ff), count: 12);
      _popup(
        ball - const Offset(0, 0.05),
        'YAVAŞ ÇEKİM',
        const Color(0xff7cc4ff),
      );
      return;
    }
    final obstacle = obstacles[nearestIndex];
    obstacles[nearestIndex] = obstacle.copy(open: true);
    moves++;
    slowMoSeconds = math.max(slowMoSeconds, 1.4);
    shake = math.max(shake, 0.5);
    _burst(obstacle.normalized.center, const Color(0xff7cc4ff), count: 26);
    _burst(ball, const Color(0xff7cc4ff), count: 12);
    _popup(obstacle.normalized.center, 'KIRILDI', const Color(0xff7cc4ff));
  }

  void openGateJoker() {
    if (won || failed) return;
    var nearestGateIndex = -1;
    var nearestDistance = double.infinity;
    for (var i = 0; i < obstacles.length; i++) {
      final obstacle = obstacles[i];
      if (obstacle.kind != ObstacleKind.gate || obstacle.open) continue;
      final distance = (obstacle.normalized.center - ball).distance;
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearestGateIndex = i;
      }
    }
    _emit(GameSfx.joker);
    if (nearestGateIndex == -1) {
      bonusKeys++;
      _burst(ball, const Color(0xffffc94d), count: 14);
      _popup(
        ball - const Offset(0, 0.05),
        '+1 ANAHTAR',
        const Color(0xffffc94d),
      );
      return;
    }
    obstacles[nearestGateIndex] = obstacles[nearestGateIndex].copy(open: true);
    moves++;
    final center = obstacles[nearestGateIndex].normalized.center;
    _burst(center, const Color(0xffffc94d), count: 26);
    _burst(ball, const Color(0xffffc94d), count: 10);
    _popup(center, 'KİLİT AÇILDI', const Color(0xff3be3ff));
  }

  bool step(double dt) {
    _clock += dt;
    _ageEffects(dt);
    if (won) {
      winAnimation = (winAnimation + dt * 1.25).clamp(0, 1);
      return particles.isNotEmpty || popups.isNotEmpty || winAnimation < 1;
    }
    if (failed) {
      return particles.isNotEmpty || popups.isNotEmpty || shake > 0;
    }
    if (!launched) return true;
    _shotTime += dt;
    if (_shotTime >= shotClockSeconds) {
      _fail(FailReason.timeout);
      return true;
    }

    _applyPowerUps(dt);
    _applyChaserPressure(dt);
    if (failed) return true;

    // Sub-steps keep a fast ball from tunnelling through thin obstacles.
    final travel = velocity.distance * dt;
    final steps = (travel / (ballRadius * 0.4)).ceil().clamp(1, 10);
    final h = dt / steps;
    var inBoost = false;
    for (var i = 0; i < steps; i++) {
      inBoost = _substep(h) || inBoost;
      if (won || failed) break;
    }
    if (inBoost && !_inBoost) _emit(GameSfx.boost);
    _inBoost = inBoost;
    if (!won && !failed) _unstickIfNeeded(dt);
    spin += velocity.dx * dt * 14;
    trail.add(ball);
    if (trail.length > 18) trail.removeAt(0);
    return true;
  }

  /// One integration step; returns true while the ball is in a boost lane.
  bool _substep(double h) {
    final rx = ballRadius;
    final ry = _ry;
    var inBoost = false;
    final gravityScale = slowMoSeconds > 0 ? 0.42 : 1.0;
    velocity +=
        Offset(0, (0.56 + level.index * 0.003).clamp(0.56, 0.86) * h) *
        gravityScale;
    velocity = Offset(
      velocity.dx * (1 - 0.10 * h),
      velocity.dy * (1 - 0.025 * h),
    );
    final prev = ball;
    var next = ball + velocity * h;

    if (next.dx < rx || next.dx > 1 - rx) {
      final speed = velocity.dx.abs();
      velocity = Offset(-velocity.dx * 0.72, velocity.dy);
      next = Offset(next.dx.clamp(rx, 1 - rx), next.dy);
      _impact(next, const Color(0xff59a7ff), speed, GameSfx.bounce);
    }
    if (next.dy < ry && velocity.dy < 0) {
      final speed = velocity.dy.abs();
      velocity = Offset(velocity.dx, speed * 0.5);
      next = Offset(next.dx, ry);
      _impact(next, const Color(0xff59a7ff), speed, GameSfx.bounce);
    }

    for (
      var obstacleIndex = 0;
      obstacleIndex < obstacles.length;
      obstacleIndex++
    ) {
      final obstacle = obstacles[obstacleIndex];
      if (obstacle.open) continue;
      final zone = _inflate(obstacle.normalized, rx, ry, 1.0);
      if (obstacle.kind == ObstacleKind.fanLeft) {
        if (zone.contains(next)) velocity += Offset(-0.42 * h, -0.06 * h);
        continue;
      }
      if (obstacle.kind == ObstacleKind.fanRight) {
        if (zone.contains(next)) velocity += Offset(0.42 * h, -0.06 * h);
        continue;
      }
      if (obstacle.kind == ObstacleKind.boost) {
        if (zone.contains(next)) {
          final towardHoop = currentGoal.center.dx >= next.dx ? 1.0 : -1.0;
          velocity += Offset(towardHoop * 0.50 * h, -0.18 * h);
          inBoost = true;
          if (_boostFx <= 0) {
            _boostFx = 0.07;
            _burst(next, const Color(0xff38bdf8), count: 2, pulse: false);
          }
        }
        continue;
      }
      if (obstacle.kind == ObstacleKind.gravity) {
        if (zone.contains(next)) {
          final pull = obstacle.normalized.center - next;
          velocity += Offset(pull.dx * 0.95 * h, pull.dy * 0.46 * h);
        }
        continue;
      }
      final rect = _inflate(obstacle.normalized, rx, ry, 0.85);
      if (!rect.contains(next)) continue;
      if (obstacle.kind == ObstacleKind.gate && availableKeys > 0) {
        usedKeys++;
        moves++;
        obstacles[obstacleIndex] = obstacle.copy(open: true);
        _burst(obstacle.normalized.center, const Color(0xff3be3ff), count: 16);
        _burst(next, const Color(0xffffc94d), count: 8);
        _popup(
          obstacle.normalized.center,
          'KİLİT AÇILDI',
          const Color(0xff3be3ff),
        );
        shake = math.max(shake, 0.35);
        _emit(GameSfx.gate);
        continue;
      }
      if (obstacle.kind == ObstacleKind.bumper) {
        if (prev.dy > rect.center.dy && velocity.dy < 0) {
          velocity = Offset(
            velocity.dx * 0.92,
            velocity.dy.abs() * 0.70 + 0.10,
          );
          next = Offset(next.dx, rect.bottom + ry * 0.2);
        } else {
          velocity = Offset(
            velocity.dx * 1.10,
            -velocity.dy.abs() * 0.98 - 0.16,
          );
          next = Offset(next.dx, rect.top - ry * 0.2);
        }
        _burst(next, const Color(0xffffc94d), count: 12);
        squash = 1;
        shake = math.max(shake, 0.45);
        _emit(GameSfx.bumper);
        continue;
      }
      next = _resolveSolidCollision(rect, prev, next, rx, ry);
    }

    for (var i = 0; i < coinTargets.length; i++) {
      if (collectedCoinIndexes.contains(i)) continue;
      final target = coinTargets[i];
      if (_dist(next, target) <= rx * 2.9) {
        collectedCoinIndexes.add(i);
        _burst(target, const Color(0xffffc94d), count: 14);
        _popup(target, '+$coinValue', const Color(0xffffc94d));
        _emit(GameSfx.coin);
      }
    }

    for (var i = 0; i < keyTargets.length; i++) {
      if (collectedKeyIndexes.contains(i)) continue;
      final target = keyTargets[i];
      if (_dist(next, target) <= rx * 3.4) {
        collectedKeyIndexes.add(i);
        _burst(target, const Color(0xffffc94d), count: 12);
        _popup(target, 'ANAHTAR', const Color(0xffffc94d));
        _emit(GameSfx.key);
      }
    }

    // The rim lips are solid: shots that clip them rattle in or bounce out.
    final (lipLeft, lipRight) = rimLips;
    for (final lip in [lipLeft, lipRight]) {
      final minDistance = rx + lipRadius;
      final distance = _dist(next, lip);
      if (distance >= minDistance) continue;
      var nx = 0.0;
      var ny = -1.0;
      if (distance > 1e-6) {
        nx = (next.dx - lip.dx) / distance;
        ny = (next.dy - lip.dy) / aspect / distance;
      }
      var vx = velocity.dx;
      var vy = velocity.dy / aspect;
      final normalSpeed = vx * nx + vy * ny;
      if (normalSpeed < 0) {
        vx -= 1.55 * normalSpeed * nx;
        vy -= 1.55 * normalSpeed * ny;
      }
      velocity = Offset(vx * 0.92, vy * aspect * 0.92);
      next = Offset(
        lip.dx + nx * minDistance,
        lip.dy + ny * minDistance * aspect,
      );
      rimTouched = true;
      _impact(lip, const Color(0xffff7a1a), normalSpeed.abs(), GameSfx.rim);
    }

    final goal = currentGoal;
    final crossedRim =
        prev.dy < goal.center.dy &&
        next.dy >= goal.center.dy &&
        next.dx > lipLeft.dx &&
        next.dx < lipRight.dx &&
        velocity.dy > 0.05;
    if (crossedRim) {
      won = true;
      next = Offset(next.dx, goal.center.dy + ry);
      ball = next;
      _burst(next, const Color(0xff3be3ff), count: 18);
      _burst(goal.center, const Color(0xffffc94d), count: 22);
      _popup(
        Offset(goal.center.dx, goal.top - 0.07),
        swish ? 'SWISH!' : 'BASKET!',
        swish ? const Color(0xff3be3ff) : const Color(0xffffc94d),
        big: true,
      );
      shake = math.max(shake, 0.6);
      _emit(swish ? GameSfx.swish : GameSfx.score);
      return inBoost;
    }

    if (next.dy >= 0.985) {
      ball = Offset(next.dx, 0.985);
      _fail(FailReason.dropped);
      return inBoost;
    }

    ball = next;
    return inBoost;
  }

  Rect _inflate(Rect rect, double rx, double ry, double factor) =>
      Rect.fromLTRB(
        rect.left - rx * factor,
        rect.top - ry * factor,
        rect.right + rx * factor,
        rect.bottom + ry * factor,
      );

  /// Distance in board widths, with the vertical axis corrected by [aspect].
  double _dist(Offset a, Offset b) {
    final dx = a.dx - b.dx;
    final dy = (a.dy - b.dy) / aspect;
    return math.sqrt(dx * dx + dy * dy);
  }

  Offset? get chaserPosition {
    if (!level.hasChaser || !launched || won || failed) return null;
    final seconds = _shotTime;
    final y = (-0.10 + (seconds - 2.2) * level.chaserSpeed).clamp(-0.12, 0.92);
    if (y < -0.04) return null;
    final x =
        (level.dropX + math.sin(seconds * 1.35 + level.index) * 0.13)
            .clamp(0.10, 0.90)
            .toDouble();
    return Offset(x, y);
  }

  void _applyChaserPressure(double dt) {
    final chaser = chaserPosition;
    if (chaser == null) return;
    final distance = _dist(ball, chaser);
    if (distance > ballRadius * 3.4) return;
    final away = Offset(ball.dx - chaser.dx, (ball.dy - chaser.dy) / aspect);
    final length = math.max(0.001, away.distance);
    velocity += Offset(away.dx / length * 0.40, -0.10) * dt * 4;
    if (distance < ballRadius * 1.55) _fail(FailReason.caught);
  }

  void _applyPowerUps(double dt) {
    if (slowMoSeconds > 0) {
      slowMoSeconds = math.max(0, slowMoSeconds - dt);
      velocity *= (1 - 0.82 * dt).clamp(0.0, 1.0);
    }
    if (guideSeconds <= 0) return;
    guideSeconds = math.max(0, guideSeconds - dt);
    final rim = currentGoal.center;
    final direction = rim - ball;
    final length = math.max(0.001, direction.distance);
    velocity +=
        Offset(direction.dx / length * 0.78, direction.dy / length * 0.34) * dt;
    if (velocity.distance > 1.45) {
      velocity = Offset(
        velocity.dx / velocity.distance * 1.45,
        velocity.dy / velocity.distance * 1.45,
      );
    }
  }

  /// Pushes the ball out of [rect] through the face it came in by and
  /// bounces it. Deciding by the previous position (not the nearest face)
  /// stops a fast ball from popping out on the far side of a thin wall.
  Offset _resolveSolidCollision(
    Rect rect,
    Offset prev,
    Offset next,
    double rx,
    double ry,
  ) {
    final speed = velocity.distance;
    final above = prev.dy <= rect.top;
    final below = prev.dy >= rect.bottom;
    final leftOf = prev.dx <= rect.left;
    final rightOf = prev.dx >= rect.right;
    final vertical = above || below;
    final horizontal = leftOf || rightOf;
    late final int face; // 0 top, 1 bottom, 2 left, 3 right
    if (vertical && !horizontal) {
      face = above ? 0 : 1;
    } else if (horizontal && !vertical) {
      face = leftOf ? 2 : 3;
    } else if (vertical && horizontal) {
      final depthY = (above ? next.dy - rect.top : rect.bottom - next.dy) / ry;
      final depthX = (leftOf ? next.dx - rect.left : rect.right - next.dx) / rx;
      face = depthY <= depthX ? (above ? 0 : 1) : (leftOf ? 2 : 3);
    } else {
      final distances = [
        (next.dy - rect.top) / ry,
        (rect.bottom - next.dy) / ry,
        (next.dx - rect.left) / rx,
        (rect.right - next.dx) / rx,
      ];
      var best = 0;
      for (var i = 1; i < distances.length; i++) {
        if (distances[i] < distances[best]) best = i;
      }
      face = best;
    }
    final Offset resolved;
    switch (face) {
      case 0:
        velocity = Offset(
          velocity.dx * 0.90,
          -velocity.dy.abs() * 0.58 - 0.035,
        );
        resolved = Offset(next.dx, rect.top - ry * 0.15);
      case 1:
        velocity = Offset(velocity.dx * 0.90, velocity.dy.abs() * 0.58 + 0.035);
        resolved = Offset(next.dx, rect.bottom + ry * 0.15);
      case 2:
        velocity = Offset(
          -velocity.dx.abs() * 0.70 - 0.045,
          velocity.dy * 0.94,
        );
        resolved = Offset(rect.left - rx * 0.15, next.dy);
      default:
        velocity = Offset(velocity.dx.abs() * 0.70 + 0.045, velocity.dy * 0.94);
        resolved = Offset(rect.right + rx * 0.15, next.dy);
    }
    _impact(resolved, const Color(0xffdfe7f5), speed, GameSfx.wall);
    return resolved;
  }

  void _unstickIfNeeded(double dt) {
    final speed = velocity.distance;
    final moved = (ball - _stuckProbe).distance;
    if (moved > 0.020 || speed > 0.16) {
      _stuckSeconds = 0;
      _stuckProbe = ball;
      return;
    }
    _stuckSeconds += dt;
    if (_stuckSeconds < 0.50) return;
    final rim = currentGoal.center;
    final direction = rim - ball;
    final length = math.max(0.001, direction.distance);
    ball = Offset(
      (ball.dx + direction.dx / length * 0.018).clamp(0.04, 0.96),
      (ball.dy - 0.018).clamp(0.06, 0.94),
    );
    velocity += Offset(direction.dx / length * 0.22, -0.16);
    _burst(ball, const Color(0xff7cc4ff), count: 8);
    _stuckSeconds = 0;
    _stuckProbe = ball;
  }

  void _fail(FailReason reason) {
    if (failed || won) return;
    failed = true;
    failReason = reason;
    shake = math.max(shake, 0.7);
    _burst(ball, const Color(0xffff5d73), count: 20);
    _emit(GameSfx.fail);
  }

  /// Feedback for a hit; soft touches (resting on a wall) stay silent.
  void _impact(Offset at, Color color, double speed, GameSfx sfx) {
    if (speed < 0.14) return;
    final strength = (speed / 1.1).clamp(0.0, 1.0);
    _burst(at, color, count: 4 + (strength * 8).round());
    squash = math.max(squash, strength);
    if (strength > 0.55) shake = math.max(shake, strength * 0.5);
    _emit(sfx);
  }

  void _emit(GameSfx sfx) {
    if (_events.length < 16) _events.add(sfx);
  }

  void _popup(Offset at, String text, Color color, {bool big = false}) {
    popups.add(GamePopup(position: at, text: text, color: color, big: big));
    if (popups.length > 6) popups.removeAt(0);
  }

  void _burst(Offset center, Color color, {int count = 8, bool pulse = true}) {
    if (pulse) impactPulse = math.max(impactPulse, 0.65);
    final random = math.Random(++_fxSeed * 7919 + moves);
    for (var i = 0; i < count; i++) {
      final angle = random.nextDouble() * math.pi * 2;
      final speed = 0.08 + random.nextDouble() * 0.26;
      particles.add(
        GameParticle(
          position: center,
          velocity: Offset(math.cos(angle) * speed, math.sin(angle) * speed),
          color: color,
          radius: 0.010 + random.nextDouble() * 0.012,
        ),
      );
    }
    if (particles.length > 220) {
      particles.removeRange(0, particles.length - 220);
    }
  }

  void _ageEffects(double dt) {
    impactPulse = math.max(0, impactPulse - dt * 1.8);
    shake = math.max(0, shake - dt * 3.2);
    squash = math.max(0, squash - dt * 6);
    _boostFx = math.max(0, _boostFx - dt);
    for (final particle in particles) {
      particle.age += dt * 1.8;
      particle.position += particle.velocity * dt;
    }
    particles.removeWhere((particle) => particle.age >= 1);
    for (final popup in popups) {
      popup.age += dt * (popup.big ? 0.75 : 1.05);
    }
    popups.removeWhere((popup) => popup.age >= 1);
  }
}

class GameParticle {
  GameParticle({
    required this.position,
    required this.velocity,
    required this.color,
    required this.radius,
  });

  Offset position;
  final Offset velocity;
  final Color color;
  final double radius;
  double age = 0;
}

class GameLevel {
  const GameLevel({
    required this.index,
    required this.name,
    required this.hint,
    required this.dropX,
    required this.startVX,
    required this.goal,
    required this.obstacles,
    this.hoopMotion = 0,
    this.hoopSpeed = 0,
  });

  final int index;
  final String name;
  final String hint;
  final double dropX;
  final double startVX;
  final Rect goal;
  final List<GameObstacle> obstacles;
  final double hoopMotion;
  final double hoopSpeed;

  List<Offset> get coinTargets {
    final count = math.min(5, 2 + index ~/ 6);
    final pattern = switch (index % 4) {
      0 => const [
        Offset(0.28, 0.30),
        Offset(0.55, 0.44),
        Offset(0.72, 0.58),
        Offset(0.42, 0.74),
        Offset(0.64, 0.82),
      ],
      1 => const [
        Offset(0.66, 0.28),
        Offset(0.46, 0.42),
        Offset(0.30, 0.54),
        Offset(0.60, 0.72),
        Offset(0.36, 0.80),
      ],
      2 => const [
        Offset(0.44, 0.30),
        Offset(0.62, 0.44),
        Offset(0.74, 0.58),
        Offset(0.46, 0.70),
        Offset(0.25, 0.80),
      ],
      _ => const [
        Offset(0.58, 0.30),
        Offset(0.38, 0.43),
        Offset(0.24, 0.56),
        Offset(0.52, 0.70),
        Offset(0.69, 0.80),
      ],
    };
    return pattern.take(count).toList();
  }

  List<Offset> get keyTargets {
    final gates =
        obstacles.where((item) => item.kind == ObstacleKind.gate).toList();
    if (gates.isEmpty) return const [];
    return List.generate(gates.length, (keyIndex) {
      final gate = gates[keyIndex].normalized;
      final easy = index < 8;
      final side = keyIndex.isEven ? -1.0 : 1.0;
      final drift = easy ? 0.015 : (0.055 + (index / 160).clamp(0.0, 0.055));
      final verticalGap =
          easy ? 0.050 : (0.070 + (index / 180).clamp(0.0, 0.060));
      final aboveY = gate.top - verticalGap;
      final belowY = gate.bottom + verticalGap;
      final y =
          aboveY > 0.11
              ? aboveY
              : belowY < 0.82
              ? belowY
              : gate.center.dy;
      final x = gate.center.dx + side * drift * ((keyIndex % 3) + 1);
      return Offset(x.clamp(0.10, 0.90), y.clamp(0.12, 0.82));
    });
  }

  bool get hasChaser => index >= 24 && (index + 1) % 10 == 0;
  double get chaserSpeed => (0.030 + (index / 220)).clamp(0.030, 0.070);

  Rect goalAt(Duration elapsed) =>
      goalAtSeconds(elapsed.inMicroseconds / Duration.microsecondsPerSecond);

  Rect goalAtSeconds(double seconds) {
    if (hoopMotion == 0 || hoopSpeed == 0) return goal;
    final offset = math.sin(seconds * hoopSpeed * math.pi * 2) * hoopMotion;
    return goal.shift(Offset(offset, 0));
  }

  Rect goalRect(Size size, Duration elapsed) {
    final current = goalAt(elapsed);
    return Rect.fromLTRB(
      current.left * size.width,
      current.top * size.height,
      current.right * size.width,
      current.bottom * size.height,
    );
  }

  static final List<GameLevel> samples = [
    ..._baseSamples,
    for (var index = 10; index < 100; index++)
      generatedLevel(index, salt: _levelSalts[index - 10]),
  ];

  /// Per-level seed salt for the generated levels, picked offline with a
  /// shot-grid solver so every level is winnable and difficulty rises
  /// smoothly instead of jumping between trivial and near impossible.
  static const List<int> _levelSalts = [
    3, 0, 0, 1, 0, 4, 0, 1, 2, 0, //
    1, 1, 0, 2, 0, 0, 0, 4, 1, 0, //
    0, 2, 1, 1, 0, 0, 3, 0, 0, 1, //
    0, 0, 0, 0, 0, 3, 2, 1, 3, 1, //
    2, 3, 0, 1, 0, 5, 1, 2, 3, 0, //
    0, 0, 2, 0, 1, 1, 0, 1, 0, 0, //
    1, 1, 5, 1, 4, 16, 3, 1, 0, 1, //
    1, 1, 0, 0, 0, 3, 3, 2, 0, 1, //
    4, 1, 0, 2, 2, 0, 7, 2, 3, 3, //
  ];

  static const List<GameLevel> _baseSamples = [
    GameLevel(
      index: 0,
      name: 'İlk Basket',
      hint: 'Topu sürükle, bonusları topla ve potaya yumuşak indir.',
      dropX: 0.30,
      startVX: 0.08,
      goal: Rect.fromLTWH(0.56, 0.88, 0.26, 0.065),
      obstacles: [
        GameObstacle(
          id: 'rampa',
          kind: ObstacleKind.boost,
          normalized: Rect.fromLTWH(0.20, 0.42, 0.48, 0.045),
        ),
      ],
    ),
    GameLevel(
      index: 1,
      name: 'Zıplama Hattı',
      hint: 'Sarı tampon topu yukarı sektirir. Duvarın solundan potaya süzül.',
      dropX: 0.76,
      startVX: -0.08,
      goal: Rect.fromLTWH(0.12, 0.88, 0.25, 0.062),
      obstacles: [
        GameObstacle(
          id: 'a',
          kind: ObstacleKind.boost,
          normalized: Rect.fromLTWH(0.30, 0.34, 0.42, 0.045),
        ),
        GameObstacle(
          id: 'c',
          kind: ObstacleKind.bumper,
          normalized: Rect.fromLTWH(0.42, 0.62, 0.22, 0.04),
        ),
        GameObstacle(
          id: 'd',
          kind: ObstacleKind.wall,
          normalized: Rect.fromLTWH(0.46, 0.74, 0.32, 0.045),
        ),
      ],
    ),
    GameLevel(
      index: 2,
      name: 'Rüzgar Odası',
      hint: 'Mor rüzgar alanı topu sağa iter; onu yardımcı olarak kullan.',
      dropX: 0.50,
      startVX: 0.03,
      goal: Rect.fromLTWH(0.38, 0.88, 0.24, 0.062),
      obstacles: [
        GameObstacle(
          id: 'a',
          kind: ObstacleKind.wall,
          normalized: Rect.fromLTWH(0.08, 0.30, 0.30, 0.045),
        ),
        GameObstacle(
          id: 'fan',
          kind: ObstacleKind.fanRight,
          normalized: Rect.fromLTWH(0.18, 0.46, 0.24, 0.09),
        ),
        GameObstacle(
          id: 'c',
          kind: ObstacleKind.boost,
          normalized: Rect.fromLTWH(0.34, 0.64, 0.42, 0.045),
        ),
        GameObstacle(
          id: 'boost',
          kind: ObstacleKind.boost,
          normalized: Rect.fromLTWH(0.22, 0.74, 0.24, 0.05),
        ),
        GameObstacle(
          id: 'd',
          kind: ObstacleKind.bumper,
          normalized: Rect.fromLTWH(0.55, 0.76, 0.22, 0.04),
        ),
      ],
    ),
    GameLevel(
      index: 3,
      name: 'Çift Rota',
      hint: 'Hız şeridini yakala, tamponla yumuşat ve geniş potaya indir.',
      dropX: 0.22,
      startVX: 0.10,
      goal: Rect.fromLTWH(0.64, 0.87, 0.27, 0.066),
      hoopMotion: 0.0,
      hoopSpeed: 0.0,
      obstacles: [
        GameObstacle(
          id: 'a',
          kind: ObstacleKind.wall,
          normalized: Rect.fromLTWH(0.30, 0.34, 0.34, 0.034),
        ),
        GameObstacle(
          id: 'wall1',
          kind: ObstacleKind.wall,
          normalized: Rect.fromLTWH(0.58, 0.42, 0.24, 0.034),
        ),
        GameObstacle(
          id: 'b',
          kind: ObstacleKind.boost,
          normalized: Rect.fromLTWH(0.14, 0.54, 0.42, 0.046),
        ),
        GameObstacle(
          id: 'c',
          kind: ObstacleKind.bumper,
          normalized: Rect.fromLTWH(0.44, 0.70, 0.24, 0.038),
        ),
      ],
    ),
    GameLevel(
      index: 4,
      name: 'Dar Kuyu',
      hint: 'Anahtarı al, kilitli kapıdan geç. Az hamle daha çok skor.',
      dropX: 0.82,
      startVX: -0.20,
      goal: Rect.fromLTWH(0.08, 0.90, 0.20, 0.06),
      hoopMotion: 0.035,
      hoopSpeed: 0.24,
      obstacles: [
        GameObstacle(
          id: 'a',
          kind: ObstacleKind.boost,
          normalized: Rect.fromLTWH(0.42, 0.32, 0.40, 0.045),
        ),
        GameObstacle(
          id: 'b',
          kind: ObstacleKind.wall,
          normalized: Rect.fromLTWH(0.10, 0.31, 0.46, 0.045),
        ),
        GameObstacle(
          id: 'bumper',
          kind: ObstacleKind.bumper,
          normalized: Rect.fromLTWH(0.38, 0.46, 0.22, 0.04),
        ),
        GameObstacle(
          id: 'wall1',
          kind: ObstacleKind.wall,
          normalized: Rect.fromLTWH(0.68, 0.40, 0.055, 0.30),
        ),
        GameObstacle(
          id: 'c',
          kind: ObstacleKind.gate,
          normalized: Rect.fromLTWH(0.45, 0.58, 0.42, 0.045),
        ),
        GameObstacle(
          id: 'd',
          kind: ObstacleKind.boost,
          normalized: Rect.fromLTWH(0.12, 0.73, 0.40, 0.045),
        ),
      ],
    ),
    GameLevel(
      index: 5,
      name: 'Final Labirenti',
      hint: 'Rüzgar ve tamponu birlikte kullan, hedef dar.',
      dropX: 0.50,
      startVX: 0.16,
      goal: Rect.fromLTWH(0.40, 0.90, 0.20, 0.06),
      hoopMotion: 0.045,
      hoopSpeed: 0.28,
      obstacles: [
        GameObstacle(
          id: 'a',
          kind: ObstacleKind.wall,
          normalized: Rect.fromLTWH(0.07, 0.17, 0.31, 0.045),
        ),
        GameObstacle(
          id: 'b',
          kind: ObstacleKind.boost,
          normalized: Rect.fromLTWH(0.62, 0.17, 0.31, 0.045),
        ),
        GameObstacle(
          id: 'fan1',
          kind: ObstacleKind.fanRight,
          normalized: Rect.fromLTWH(0.15, 0.34, 0.25, 0.10),
        ),
        GameObstacle(
          id: 'c',
          kind: ObstacleKind.gate,
          normalized: Rect.fromLTWH(0.22, 0.48, 0.56, 0.045),
        ),
        GameObstacle(
          id: 'fan2',
          kind: ObstacleKind.fanLeft,
          normalized: Rect.fromLTWH(0.60, 0.61, 0.25, 0.10),
        ),
        GameObstacle(
          id: 'wall1',
          kind: ObstacleKind.wall,
          normalized: Rect.fromLTWH(0.47, 0.58, 0.055, 0.13),
        ),
        GameObstacle(
          id: 'd',
          kind: ObstacleKind.bumper,
          normalized: Rect.fromLTWH(0.68, 0.76, 0.20, 0.04),
        ),
      ],
    ),
    GameLevel(
      index: 6,
      name: 'Pota Arkası',
      hint: 'Topu önce yan duvardan sektir, sonra dar çembere indir.',
      dropX: 0.16,
      startVX: 0.22,
      goal: Rect.fromLTWH(0.67, 0.86, 0.18, 0.055),
      hoopMotion: 0.050,
      hoopSpeed: 0.32,
      obstacles: [
        GameObstacle(
          id: 'a',
          kind: ObstacleKind.wall,
          normalized: Rect.fromLTWH(0.30, 0.16, 0.48, 0.04),
        ),
        GameObstacle(
          id: 'fan',
          kind: ObstacleKind.fanRight,
          normalized: Rect.fromLTWH(0.10, 0.34, 0.25, 0.11),
        ),
        GameObstacle(
          id: 'b',
          kind: ObstacleKind.boost,
          normalized: Rect.fromLTWH(0.46, 0.48, 0.40, 0.04),
        ),
        GameObstacle(
          id: 'c',
          kind: ObstacleKind.bumper,
          normalized: Rect.fromLTWH(0.22, 0.67, 0.20, 0.04),
        ),
      ],
    ),
    GameLevel(
      index: 7,
      name: 'Rüzgarlı Turnike',
      hint: 'Rüzgarı ters kullan; topu potaya son anda yumuşat.',
      dropX: 0.82,
      startVX: -0.19,
      goal: Rect.fromLTWH(0.17, 0.86, 0.20, 0.055),
      hoopMotion: 0.035,
      hoopSpeed: 0.26,
      obstacles: [
        GameObstacle(
          id: 'a',
          kind: ObstacleKind.wall,
          normalized: Rect.fromLTWH(0.28, 0.18, 0.40, 0.04),
        ),
        GameObstacle(
          id: 'fan1',
          kind: ObstacleKind.fanLeft,
          normalized: Rect.fromLTWH(0.54, 0.33, 0.25, 0.11),
        ),
        GameObstacle(
          id: 'b',
          kind: ObstacleKind.gate,
          normalized: Rect.fromLTWH(0.10, 0.50, 0.45, 0.04),
        ),
        GameObstacle(
          id: 'fan2',
          kind: ObstacleKind.fanLeft,
          normalized: Rect.fromLTWH(0.30, 0.65, 0.24, 0.10),
        ),
        GameObstacle(
          id: 'c',
          kind: ObstacleKind.bumper,
          normalized: Rect.fromLTWH(0.61, 0.75, 0.18, 0.035),
        ),
      ],
    ),
    GameLevel(
      index: 8,
      name: 'Üçlük Çizgisi',
      hint: 'Az temasla uzun yol: bonus çizgisini yakala, rota için sek.',
      dropX: 0.48,
      startVX: 0.08,
      goal: Rect.fromLTWH(0.42, 0.85, 0.19, 0.052),
      hoopMotion: 0.040,
      hoopSpeed: 0.30,
      obstacles: [
        GameObstacle(
          id: 'a',
          kind: ObstacleKind.boost,
          normalized: Rect.fromLTWH(0.08, 0.16, 0.27, 0.04),
        ),
        GameObstacle(
          id: 'b',
          kind: ObstacleKind.wall,
          normalized: Rect.fromLTWH(0.65, 0.16, 0.27, 0.04),
        ),
        GameObstacle(
          id: 'c',
          kind: ObstacleKind.gate,
          normalized: Rect.fromLTWH(0.24, 0.34, 0.52, 0.04),
        ),
        GameObstacle(
          id: 'fan1',
          kind: ObstacleKind.fanRight,
          normalized: Rect.fromLTWH(0.10, 0.50, 0.25, 0.10),
        ),
        GameObstacle(
          id: 'fan2',
          kind: ObstacleKind.fanLeft,
          normalized: Rect.fromLTWH(0.65, 0.50, 0.25, 0.10),
        ),
        GameObstacle(
          id: 'd',
          kind: ObstacleKind.bumper,
          normalized: Rect.fromLTWH(0.12, 0.72, 0.18, 0.035),
        ),
      ],
    ),
    GameLevel(
      index: 9,
      name: 'Son Saniye',
      hint: 'En dar çember. Topu hızlı değil, kontrollü indir.',
      dropX: 0.28,
      startVX: 0.18,
      goal: Rect.fromLTWH(0.68, 0.84, 0.18, 0.052),
      hoopMotion: 0.045,
      hoopSpeed: 0.34,
      obstacles: [
        GameObstacle(
          id: 'a',
          kind: ObstacleKind.wall,
          normalized: Rect.fromLTWH(0.16, 0.32, 0.46, 0.038),
        ),
        GameObstacle(
          id: 'fan1',
          kind: ObstacleKind.fanRight,
          normalized: Rect.fromLTWH(0.10, 0.42, 0.24, 0.10),
        ),
        GameObstacle(
          id: 'b',
          kind: ObstacleKind.boost,
          normalized: Rect.fromLTWH(0.46, 0.43, 0.46, 0.038),
        ),
        GameObstacle(
          id: 'fan2',
          kind: ObstacleKind.fanLeft,
          normalized: Rect.fromLTWH(0.55, 0.56, 0.26, 0.10),
        ),
        GameObstacle(
          id: 'c',
          kind: ObstacleKind.gate,
          normalized: Rect.fromLTWH(0.16, 0.68, 0.42, 0.038),
        ),
        GameObstacle(
          id: 'd',
          kind: ObstacleKind.bumper,
          normalized: Rect.fromLTWH(0.46, 0.74, 0.16, 0.034),
        ),
      ],
    ),
  ];

  static GameLevel generatedLevel(int index, {int salt = 0}) {
    final random = math.Random(index * 9973 + salt * 104729);
    final tier = index ~/ 10;
    final stage = index ~/ 20;
    final leftGoal = index.isOdd;
    final hoopWidth = (0.25 - stage * 0.012).clamp(0.18, 0.25).toDouble();
    final dropX = 0.16 + random.nextDouble() * 0.68;
    final goalX =
        leftGoal
            ? 0.08 + random.nextDouble() * 0.16
            : 0.71 - random.nextDouble() * 0.16;
    final goalY = (0.88 - tier * 0.002).clamp(0.84, 0.90).toDouble();
    final goal = Rect.fromLTWH(goalX, goalY, hoopWidth, 0.052);
    final obstacles = <GameObstacle>[];

    bool tryAdd(GameObstacle obstacle, {double padding = 0.045}) {
      final rect = obstacle.normalized;
      if (rect.left < 0.045 ||
          rect.right > 0.955 ||
          rect.top < 0.12 ||
          rect.bottom > 0.82) {
        return false;
      }
      final startLane = Rect.fromLTWH(dropX - 0.08, 0.12, 0.16, 0.18);
      if (rect.inflate(0.025).overlaps(startLane)) return false;
      if (rect.inflate(0.085).overlaps(goal)) return false;
      for (final item in obstacles) {
        if (rect.inflate(padding).overlaps(item.normalized.inflate(padding))) {
          return false;
        }
      }
      obstacles.add(obstacle);
      return true;
    }

    Rect laneRect(double y, double width, {double wiggle = 0.18}) {
      final goalCenter = goal.center.dx;
      final t = ((y - 0.16) / 0.68).clamp(0.0, 1.0);
      final laneCenter = dropX + (goalCenter - dropX) * t;
      final side = random.nextBool() ? -1.0 : 1.0;
      final center =
          (laneCenter + side * (0.14 + random.nextDouble() * wiggle))
              .clamp(0.10 + width / 2, 0.90 - width / 2)
              .toDouble();
      return Rect.fromLTWH(center - width / 2, y, width, 0.038);
    }

    final gateCount =
        index < 35
            ? 0
            : index < 65
            ? 1
            : (index % 12 == 0 ? 2 : 1);
    final flowCount =
        index < 25
            ? 2
            : index < 60
            ? 3
            : 4;
    for (var i = 0; i < flowCount; i++) {
      final y = 0.17 + i * (0.58 / math.max(1, flowCount));
      final width = 0.28 + random.nextDouble() * 0.20;
      tryAdd(
        GameObstacle(
          id: 'flow$i',
          kind:
              i.isEven
                  ? ObstacleKind.boost
                  : index % 3 == 0
                  ? ObstacleKind.bumper
                  : ObstacleKind.wall,
          normalized: laneRect(
            (y + random.nextDouble() * 0.035).clamp(0.13, 0.78).toDouble(),
            width,
          ),
        ),
      );
    }
    for (var i = 0; i < gateCount; i++) {
      final y = 0.28 + i * (0.42 / math.max(1, gateCount));
      final width = 0.24 + random.nextDouble() * 0.16;
      tryAdd(
        GameObstacle(
          id: 'gate$i',
          kind: ObstacleKind.gate,
          normalized: laneRect(
            (y + random.nextDouble() * 0.045).clamp(0.18, 0.76).toDouble(),
            width,
            wiggle: 0.10,
          ),
        ),
        padding: 0.055,
      );
    }
    if (index >= 28 && index % 4 != 1) {
      tryAdd(
        GameObstacle(
          id: 'wall',
          kind: ObstacleKind.wall,
          normalized: Rect.fromLTWH(
            0.24 + random.nextDouble() * 0.44,
            0.30 + random.nextDouble() * 0.25,
            0.038 + random.nextDouble() * 0.018,
            0.14 + random.nextDouble() * 0.12,
          ),
        ),
        padding: 0.060,
      );
    }
    if (index >= 16 && index % 2 == 1) {
      tryAdd(
        GameObstacle(
          id: 'bumper',
          kind: ObstacleKind.bumper,
          normalized: Rect.fromLTWH(
            0.18 + random.nextDouble() * 0.56,
            0.48 + random.nextDouble() * 0.30,
            0.15 + random.nextDouble() * 0.09,
            0.034,
          ),
        ),
        padding: 0.065,
      );
    }
    if (index >= 10 && index % 3 != 0) {
      tryAdd(
        GameObstacle(
          id: 'boost',
          kind: ObstacleKind.boost,
          normalized: Rect.fromLTWH(
            0.16 + random.nextDouble() * 0.58,
            0.56 + random.nextDouble() * 0.22,
            0.18 + random.nextDouble() * 0.08,
            0.046,
          ),
        ),
        padding: 0.050,
      );
    }
    if (index >= 38) {
      tryAdd(
        GameObstacle(
          id: 'fan',
          kind: index.isEven ? ObstacleKind.fanRight : ObstacleKind.fanLeft,
          normalized: Rect.fromLTWH(
            0.10 + random.nextDouble() * 0.62,
            0.26 + random.nextDouble() * 0.42,
            0.20 + random.nextDouble() * 0.06,
            0.08 + random.nextDouble() * 0.025,
          ),
        ),
        padding: 0.055,
      );
    }
    if (index >= 58 && index % 5 == 0) {
      tryAdd(
        GameObstacle(
          id: 'gravity',
          kind: ObstacleKind.gravity,
          normalized: Rect.fromLTWH(
            0.22 + random.nextDouble() * 0.50,
            0.36 + random.nextDouble() * 0.30,
            0.18 + random.nextDouble() * 0.08,
            0.10,
          ),
        ),
        padding: 0.060,
      );
    }
    if (index >= 78 && index % 6 == 0) {
      tryAdd(
        GameObstacle(
          id: 'fan2',
          kind: index % 8 == 0 ? ObstacleKind.fanLeft : ObstacleKind.fanRight,
          normalized: Rect.fromLTWH(
            0.15 + random.nextDouble() * 0.55,
            0.55 + random.nextDouble() * 0.22,
            0.20 + random.nextDouble() * 0.08,
            0.085,
          ),
        ),
        padding: 0.055,
      );
    }
    var filler = 0;
    while (obstacles.length < 2 && filler < 4) {
      final y = 0.30 + filler * 0.16;
      tryAdd(
        GameObstacle(
          id: 'safe$filler',
          kind: filler.isEven ? ObstacleKind.boost : ObstacleKind.bumper,
          normalized: laneRect(y, 0.22, wiggle: 0.08),
        ),
        padding: 0.055,
      );
      filler++;
    }
    return GameLevel(
      index: index,
      name: _generatedName(index),
      hint: _generatedHint(index),
      dropX: dropX,
      startVX: (random.nextDouble() - 0.5) * (0.10 + stage * 0.024),
      goal: goal,
      hoopMotion: (0.010 + stage * 0.012).clamp(0.010, 0.058).toDouble(),
      hoopSpeed: (0.10 + stage * 0.070).clamp(0.10, 0.46).toDouble(),
      obstacles: obstacles,
    );
  }

  static String _generatedName(int index) {
    if (index >= 24 && (index + 1) % 10 == 0) {
      return 'Takip Baskısı ${index + 1}';
    }
    const names = [
      'Hız Koridoru',
      'Rüzgar Turnikesi',
      'Dar Çember',
      'Bonus Rotası',
      'Sekme Sahası',
      'Akış Labirenti',
      'Keskin Açı',
      'Son Hamle',
      'File Yolu',
      'Usta Parkur',
    ];
    return '${names[index % names.length]} ${index + 1}';
  }

  static String _generatedHint(int index) {
    if (index >= 24 && (index + 1) % 10 == 0) {
      return 'Kırmızı baskı seni kovalar; hızlı oyna, bonusu abartmadan potaya ak.';
    }
    if (index >= 70) {
      return 'Rota dar, pota hareketli. Önce akışı kur, sonra bonusu kovala.';
    }
    if (index >= 45) {
      return 'Rüzgar, sekme ve hız şeridini zincirle; kontrol jokerini sona sakla.';
    }
    if (index >= 25) {
      return 'Anahtar varsa rota açılır; yoksa sekme ve hız şeridiyle yolu bul.';
    }
    return 'Bonus çizgisini takip et, engelleri avantaja çevir, potaya yumuşak gir.';
  }
}

class _ProfileStat extends StatelessWidget {
  const _ProfileStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, maxLines: 1, style: Hk.number(19)),
          ),
          const SizedBox(height: 3),
          Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Hk.caps(9),
          ),
        ],
      ),
    );
  }
}

enum ObstacleKind { gate, wall, bumper, fanLeft, fanRight, boost, gravity }

class GameObstacle {
  const GameObstacle({
    required this.id,
    required this.normalized,
    this.kind = ObstacleKind.gate,
    this.open = false,
  });

  final String id;
  final Rect normalized;
  final ObstacleKind kind;
  final bool open;

  bool get isTapTarget => false;

  Rect rectFor(Size size) => Rect.fromLTRB(
    normalized.left * size.width,
    normalized.top * size.height,
    normalized.right * size.width,
    normalized.bottom * size.height,
  );

  GameObstacle copy({bool? open}) {
    return GameObstacle(
      id: id,
      normalized: normalized,
      kind: kind,
      open: open ?? this.open,
    );
  }
}

class GameBackend {
  static const offlineGuestUid = 'offline_guest';
  static bool _ready = false;

  static Future<bool> boot() async {
    if (!DefaultFirebaseOptions.isConfigured) return false;
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      _ready = true;
      return true;
    } catch (_) {
      _ready = false;
      return false;
    }
  }

  // FirebaseAuth.instance throws when Firebase never initialised (offline
  // guest), so check readiness first.
  String get uid =>
      _ready
          ? FirebaseAuth.instance.currentUser?.uid ?? offlineGuestUid
          : offlineGuestUid;
  bool get ready => _ready;

  /// True when writes reach Firestore (Firebase up and a user signed in).
  bool get canSync => _canSync();

  bool _canSync([String? targetUid]) {
    if (!_ready) return false;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;
    if (targetUid != null && targetUid != user.uid) return false;
    return true;
  }

  Future<int> loadProgress(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final local = prefs.getInt('unlocked_$uid') ?? 0;
    if (!_canSync(uid)) return local;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get()
          .timeout(const Duration(seconds: 6));
      final remote = doc.data()?['unlockedLevelIndex'] as int? ?? local;
      final best = math.max(local, remote);
      await prefs.setInt('unlocked_$uid', best);
      return best;
    } catch (_) {
      return local;
    }
  }

  Future<void> saveProgress(String uid, int unlockedLevelIndex) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('unlocked_$uid', unlockedLevelIndex);
    if (!_canSync(uid)) return;
    _sync(
      () => FirebaseFirestore.instance.collection('users').doc(uid).set({
        'unlockedLevelIndex': unlockedLevelIndex,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
  }

  /// Starts a Firestore write without waiting for the server. Firestore keeps
  /// the write in its offline cache and sends it when it can; awaiting it
  /// would freeze unlocks and rewards whenever the device is offline.
  void _sync(Future<void> Function() write) {
    unawaited(
      Future<void>.sync(write).catchError((Object _) {
        // Retried by Firestore itself; nothing to do here.
      }),
    );
  }

  Future<GameEconomy> loadEconomy(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final localCoins = prefs.getInt('coins_$uid') ?? 120;
    final localPremium = prefs.getBool('premium_$uid') ?? false;
    final localRouteJokers = prefs.getInt('route_jokers_$uid') ?? 3;
    final localBreakerJokers = prefs.getInt('breaker_jokers_$uid') ?? 3;
    final localKeyJokers = prefs.getInt('key_jokers_$uid') ?? 3;
    final today = DailyQuest.todayKey();
    final localDailyKey = prefs.getString('daily_key_$uid') ?? today;
    final dailyExpired = localDailyKey != today;
    final localSeasonXp = prefs.getInt('season_xp_$uid') ?? 0;
    final localDailyWins =
        dailyExpired ? 0 : prefs.getInt('daily_wins_$uid') ?? 0;
    final localDailyBonusCoins =
        dailyExpired ? 0 : prefs.getInt('daily_bonus_$uid') ?? 0;
    final localDailyStars =
        dailyExpired ? 0 : prefs.getInt('daily_stars_$uid') ?? 0;
    final localDailyClaimMask =
        dailyExpired ? 0 : prefs.getInt('daily_claims_$uid') ?? 0;
    final localBestStreak = prefs.getInt('best_streak_$uid') ?? 0;
    final localCurrentStreak = prefs.getInt('current_streak_$uid') ?? 0;
    final localTotalStars = prefs.getInt('total_stars_$uid') ?? 0;
    final localTotalWins = prefs.getInt('total_wins_$uid') ?? 0;
    final localLoginRewardKey = prefs.getString('login_reward_$uid') ?? '';
    final localLivesRaw = prefs.getInt('lives_$uid') ?? GameEconomy.maxLives;
    final (localLives, localLastLifeRefill) = _refilledLives(
      localLivesRaw,
      prefs.getString('life_refill_$uid') ?? DateTime.now().toIso8601String(),
    );
    final localAchievementMask = prefs.getInt('achievement_mask_$uid') ?? 0;
    final localSeasonRewardKey = prefs.getString('season_reward_$uid') ?? '';
    final localChestClaimMask = prefs.getInt('chest_claims_$uid') ?? 0;
    final localSkinShards = prefs.getInt('skin_shards_$uid') ?? 0;
    final localInviteCode =
        prefs.getString('invite_code_$uid') ?? InviteReward.codeFor(uid);
    final localActiveSkin = BallSkin.fromId(
      prefs.getString('active_skin_$uid'),
    );
    final localOwnedSkins =
        (prefs.getStringList('owned_skins_$uid') ?? [BallSkin.classic.id])
            .map(BallSkin.fromId)
            .toSet()
          ..add(BallSkin.classic);
    final localActiveCourtTheme = CourtTheme.fromId(
      prefs.getString('active_court_$uid'),
    );
    final localOwnedCourtThemes =
        (prefs.getStringList('owned_courts_$uid') ?? [CourtTheme.classic.id])
            .map(CourtTheme.fromId)
            .toSet()
          ..add(CourtTheme.classic);
    if (!_canSync(uid)) {
      return GameEconomy(
        coins: localCoins,
        premium: localPremium,
        routeJokers: localRouteJokers,
        breakerJokers: localBreakerJokers,
        keyJokers: localKeyJokers,
        seasonXp: localSeasonXp,
        dailyKey: today,
        dailyWins: localDailyWins,
        dailyBonusCoins: localDailyBonusCoins,
        dailyStars: localDailyStars,
        dailyClaimMask: localDailyClaimMask,
        bestStreak: localBestStreak,
        currentStreak: localCurrentStreak,
        totalStars: localTotalStars,
        totalWins: localTotalWins,
        lastLoginRewardKey: localLoginRewardKey,
        lives: localLives,
        lastLifeRefillIso: localLastLifeRefill,
        achievementMask: localAchievementMask,
        seasonRewardKey: localSeasonRewardKey,
        chestClaimMask: localChestClaimMask,
        skinShards: localSkinShards,
        inviteCode: localInviteCode,
        activeSkin:
            localOwnedSkins.contains(localActiveSkin)
                ? localActiveSkin
                : BallSkin.classic,
        ownedSkins: localOwnedSkins,
        activeCourtTheme:
            localOwnedCourtThemes.contains(localActiveCourtTheme)
                ? localActiveCourtTheme
                : CourtTheme.classic,
        ownedCourtThemes: localOwnedCourtThemes,
      );
    }
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get()
          .timeout(const Duration(seconds: 6));
      final data = doc.data() ?? {};
      final coins = data['coins'] as int? ?? localCoins;
      final premium = data['premium'] as bool? ?? localPremium;
      final routeJokers = data['routeJokers'] as int? ?? localRouteJokers;
      final breakerJokers = data['breakerJokers'] as int? ?? localBreakerJokers;
      final keyJokers = data['keyJokers'] as int? ?? localKeyJokers;
      final remoteDailyKey = data['dailyKey'] as String? ?? localDailyKey;
      final remoteDailyExpired = remoteDailyKey != today;
      final seasonXp = data['seasonXp'] as int? ?? localSeasonXp;
      final dailyWins =
          remoteDailyExpired ? 0 : data['dailyWins'] as int? ?? localDailyWins;
      final dailyBonusCoins =
          remoteDailyExpired
              ? 0
              : data['dailyBonusCoins'] as int? ?? localDailyBonusCoins;
      final dailyStars =
          remoteDailyExpired
              ? 0
              : data['dailyStars'] as int? ?? localDailyStars;
      final dailyClaimMask =
          remoteDailyExpired
              ? 0
              : data['dailyClaimMask'] as int? ?? localDailyClaimMask;
      final bestStreak = data['bestStreak'] as int? ?? localBestStreak;
      final currentStreak = data['currentStreak'] as int? ?? localCurrentStreak;
      final totalStars = data['totalStars'] as int? ?? localTotalStars;
      final totalWins = data['totalWins'] as int? ?? localTotalWins;
      final loginRewardKey =
          data['lastLoginRewardKey'] as String? ?? localLoginRewardKey;
      final (lives, lastLifeRefillIso) = _refilledLives(
        data['lives'] as int? ?? localLives,
        data['lastLifeRefillIso'] as String? ?? localLastLifeRefill,
      );
      final achievementMask =
          data['achievementMask'] as int? ?? localAchievementMask;
      final seasonRewardKey =
          data['seasonRewardKey'] as String? ?? localSeasonRewardKey;
      final chestClaimMask =
          data['chestClaimMask'] as int? ?? localChestClaimMask;
      final skinShards = data['skinShards'] as int? ?? localSkinShards;
      final inviteCode = data['inviteCode'] as String? ?? localInviteCode;
      final ownedSkins =
          ((data['ownedSkins'] as List?)?.whereType<String>().toList() ??
                  localOwnedSkins.map((item) => item.id).toList())
              .map(BallSkin.fromId)
              .toSet()
            ..add(BallSkin.classic);
      final activeSkin = BallSkin.fromId(data['activeSkin'] as String?);
      final ownedCourtThemes =
          ((data['ownedCourtThemes'] as List?)?.whereType<String>().toList() ??
                  localOwnedCourtThemes.map((item) => item.id).toList())
              .map(CourtTheme.fromId)
              .toSet()
            ..add(CourtTheme.classic);
      final activeCourtTheme = CourtTheme.fromId(
        data['activeCourtTheme'] as String?,
      );
      await prefs.setInt('coins_$uid', coins);
      await prefs.setBool('premium_$uid', premium);
      await prefs.setInt('route_jokers_$uid', routeJokers);
      await prefs.setInt('breaker_jokers_$uid', breakerJokers);
      await prefs.setInt('key_jokers_$uid', keyJokers);
      await prefs.setInt('season_xp_$uid', seasonXp);
      await prefs.setString('daily_key_$uid', today);
      await prefs.setInt('daily_wins_$uid', dailyWins);
      await prefs.setInt('daily_bonus_$uid', dailyBonusCoins);
      await prefs.setInt('daily_stars_$uid', dailyStars);
      await prefs.setInt('daily_claims_$uid', dailyClaimMask);
      await prefs.setInt('best_streak_$uid', bestStreak);
      await prefs.setInt('current_streak_$uid', currentStreak);
      await prefs.setInt('total_stars_$uid', totalStars);
      await prefs.setInt('total_wins_$uid', totalWins);
      await prefs.setString('login_reward_$uid', loginRewardKey);
      await prefs.setInt('lives_$uid', lives);
      await prefs.setString('life_refill_$uid', lastLifeRefillIso);
      await prefs.setInt('achievement_mask_$uid', achievementMask);
      await prefs.setString('season_reward_$uid', seasonRewardKey);
      await prefs.setInt('chest_claims_$uid', chestClaimMask);
      await prefs.setInt('skin_shards_$uid', skinShards);
      await prefs.setString('invite_code_$uid', inviteCode);
      await prefs.setString(
        'active_skin_$uid',
        ownedSkins.contains(activeSkin) ? activeSkin.id : BallSkin.classic.id,
      );
      await prefs.setStringList(
        'owned_skins_$uid',
        ownedSkins.map((item) => item.id).toList(),
      );
      await prefs.setString(
        'active_court_$uid',
        ownedCourtThemes.contains(activeCourtTheme)
            ? activeCourtTheme.id
            : CourtTheme.classic.id,
      );
      await prefs.setStringList(
        'owned_courts_$uid',
        ownedCourtThemes.map((item) => item.id).toList(),
      );
      return GameEconomy(
        coins: coins,
        premium: premium,
        routeJokers: routeJokers,
        breakerJokers: breakerJokers,
        keyJokers: keyJokers,
        seasonXp: seasonXp,
        dailyKey: today,
        dailyWins: dailyWins,
        dailyBonusCoins: dailyBonusCoins,
        dailyStars: dailyStars,
        dailyClaimMask: dailyClaimMask,
        bestStreak: bestStreak,
        currentStreak: currentStreak,
        totalStars: totalStars,
        totalWins: totalWins,
        lastLoginRewardKey: loginRewardKey,
        lives: lives,
        lastLifeRefillIso: lastLifeRefillIso,
        achievementMask: achievementMask,
        seasonRewardKey: seasonRewardKey,
        chestClaimMask: chestClaimMask,
        skinShards: skinShards,
        inviteCode: inviteCode,
        activeSkin:
            ownedSkins.contains(activeSkin) ? activeSkin : BallSkin.classic,
        ownedSkins: ownedSkins,
        activeCourtTheme:
            ownedCourtThemes.contains(activeCourtTheme)
                ? activeCourtTheme
                : CourtTheme.classic,
        ownedCourtThemes: ownedCourtThemes,
      );
    } catch (_) {
      return GameEconomy(
        coins: localCoins,
        premium: localPremium,
        routeJokers: localRouteJokers,
        breakerJokers: localBreakerJokers,
        keyJokers: localKeyJokers,
        seasonXp: localSeasonXp,
        dailyKey: today,
        dailyWins: localDailyWins,
        dailyBonusCoins: localDailyBonusCoins,
        dailyStars: localDailyStars,
        dailyClaimMask: localDailyClaimMask,
        bestStreak: localBestStreak,
        currentStreak: localCurrentStreak,
        totalStars: localTotalStars,
        totalWins: localTotalWins,
        lastLoginRewardKey: localLoginRewardKey,
        lives: localLives,
        lastLifeRefillIso: localLastLifeRefill,
        achievementMask: localAchievementMask,
        seasonRewardKey: localSeasonRewardKey,
        chestClaimMask: localChestClaimMask,
        skinShards: localSkinShards,
        inviteCode: localInviteCode,
        activeSkin:
            localOwnedSkins.contains(localActiveSkin)
                ? localActiveSkin
                : BallSkin.classic,
        ownedSkins: localOwnedSkins,
        activeCourtTheme:
            localOwnedCourtThemes.contains(localActiveCourtTheme)
                ? localActiveCourtTheme
                : CourtTheme.classic,
        ownedCourtThemes: localOwnedCourtThemes,
      );
    }
  }

  /// Lives after the time-based refill, and the refill clock moved past the
  /// lives it granted (so they are not granted again on the next load).
  (int, String) _refilledLives(int lives, String lastIso) {
    final now = DateTime.now();
    if (lives >= GameEconomy.maxLives) {
      return (GameEconomy.maxLives, now.toIso8601String());
    }
    final last = DateTime.tryParse(lastIso) ?? now;
    final gained = math.max(
      0,
      now.difference(last).inMinutes ~/ GameEconomy.lifeRefillMinutes,
    );
    final refilled = math.min(GameEconomy.maxLives, lives + gained);
    if (refilled >= GameEconomy.maxLives) {
      return (refilled, now.toIso8601String());
    }
    final clock = last.add(
      const Duration(minutes: GameEconomy.lifeRefillMinutes) * gained,
    );
    return (refilled, clock.toIso8601String());
  }

  Future<void> saveEconomy(
    String uid, {
    required int coins,
    required bool premium,
    required int routeJokers,
    required int breakerJokers,
    required int keyJokers,
    required int seasonXp,
    String? dailyKey,
    required int dailyWins,
    required int dailyBonusCoins,
    required int dailyStars,
    required int dailyClaimMask,
    required int bestStreak,
    required int currentStreak,
    required int totalStars,
    required int totalWins,
    required String lastLoginRewardKey,
    required int lives,
    required String lastLifeRefillIso,
    required int achievementMask,
    required String seasonRewardKey,
    required int chestClaimMask,
    required int skinShards,
    required String inviteCode,
    required BallSkin activeSkin,
    required Set<BallSkin> ownedSkins,
    required CourtTheme activeCourtTheme,
    required Set<CourtTheme> ownedCourtThemes,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final safeOwned = {...ownedSkins, BallSkin.classic};
    final safeActive =
        safeOwned.contains(activeSkin) ? activeSkin : BallSkin.classic;
    final safeOwnedCourt = {...ownedCourtThemes, CourtTheme.classic};
    final safeActiveCourt =
        safeOwnedCourt.contains(activeCourtTheme)
            ? activeCourtTheme
            : CourtTheme.classic;
    final key = dailyKey ?? DailyQuest.todayKey();
    final lifeRefill =
        lives >= GameEconomy.maxLives || lastLifeRefillIso.isEmpty
            ? DateTime.now().toIso8601String()
            : lastLifeRefillIso;
    await prefs.setInt('coins_$uid', coins);
    await prefs.setBool('premium_$uid', premium);
    await prefs.setInt('route_jokers_$uid', routeJokers);
    await prefs.setInt('breaker_jokers_$uid', breakerJokers);
    await prefs.setInt('key_jokers_$uid', keyJokers);
    await prefs.setInt('season_xp_$uid', seasonXp);
    await prefs.setString('daily_key_$uid', key);
    await prefs.setInt('daily_wins_$uid', dailyWins);
    await prefs.setInt('daily_bonus_$uid', dailyBonusCoins);
    await prefs.setInt('daily_stars_$uid', dailyStars);
    await prefs.setInt('daily_claims_$uid', dailyClaimMask);
    await prefs.setInt('best_streak_$uid', bestStreak);
    await prefs.setInt('current_streak_$uid', currentStreak);
    await prefs.setInt('total_stars_$uid', totalStars);
    await prefs.setInt('total_wins_$uid', totalWins);
    await prefs.setString('login_reward_$uid', lastLoginRewardKey);
    await prefs.setInt('lives_$uid', lives);
    await prefs.setString('life_refill_$uid', lifeRefill);
    await prefs.setInt('achievement_mask_$uid', achievementMask);
    await prefs.setString('season_reward_$uid', seasonRewardKey);
    await prefs.setInt('chest_claims_$uid', chestClaimMask);
    await prefs.setInt('skin_shards_$uid', skinShards);
    await prefs.setString(
      'invite_code_$uid',
      inviteCode.isEmpty ? InviteReward.codeFor(uid) : inviteCode,
    );
    await prefs.setString('active_skin_$uid', safeActive.id);
    await prefs.setStringList(
      'owned_skins_$uid',
      safeOwned.map((item) => item.id).toList(),
    );
    await prefs.setString('active_court_$uid', safeActiveCourt.id);
    await prefs.setStringList(
      'owned_courts_$uid',
      safeOwnedCourt.map((item) => item.id).toList(),
    );
    if (!_canSync(uid)) return;
    _sync(
      () => FirebaseFirestore.instance.collection('users').doc(uid).set({
        'coins': coins,
        'premium': premium,
        'routeJokers': routeJokers,
        'breakerJokers': breakerJokers,
        'keyJokers': keyJokers,
        'seasonXp': seasonXp,
        'dailyKey': key,
        'dailyWins': dailyWins,
        'dailyBonusCoins': dailyBonusCoins,
        'dailyStars': dailyStars,
        'dailyClaimMask': dailyClaimMask,
        'bestStreak': bestStreak,
        'currentStreak': currentStreak,
        'totalStars': totalStars,
        'totalWins': totalWins,
        'lastLoginRewardKey': lastLoginRewardKey,
        'lives': lives,
        'lastLifeRefillIso': lifeRefill,
        'achievementMask': achievementMask,
        'seasonRewardKey': seasonRewardKey,
        'chestClaimMask': chestClaimMask,
        'skinShards': skinShards,
        'inviteCode':
            inviteCode.isEmpty ? InviteReward.codeFor(uid) : inviteCode,
        'activeSkin': safeActive.id,
        'ownedSkins': safeOwned.map((item) => item.id).toList(),
        'activeCourtTheme': safeActiveCourt.id,
        'ownedCourtThemes': safeOwnedCourt.map((item) => item.id).toList(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
  }

  /// Saved on the device first (so guests keep their name too), then synced.
  Future<void> saveProfileName(String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('player_name_$uid', name);
    if (!_canSync()) return;
    final user = FirebaseAuth.instance.currentUser;
    _sync(() async => user?.updateDisplayName(name));
    _sync(
      () => FirebaseFirestore.instance.collection('users').doc(uid).set({
        'name': name,
        'email': user?.email,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
  }

  Future<String?> loadProfileName(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('player_name_$uid');
  }

  Future<void> deleteAccountData(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.remove('unlocked_$uid'),
      prefs.remove('coins_$uid'),
      prefs.remove('premium_$uid'),
      prefs.remove('route_jokers_$uid'),
      prefs.remove('breaker_jokers_$uid'),
      prefs.remove('key_jokers_$uid'),
      prefs.remove('season_xp_$uid'),
      prefs.remove('daily_key_$uid'),
      prefs.remove('daily_wins_$uid'),
      prefs.remove('daily_bonus_$uid'),
      prefs.remove('daily_stars_$uid'),
      prefs.remove('daily_claims_$uid'),
      prefs.remove('best_streak_$uid'),
      prefs.remove('current_streak_$uid'),
      prefs.remove('total_stars_$uid'),
      prefs.remove('total_wins_$uid'),
      prefs.remove('login_reward_$uid'),
      prefs.remove('lives_$uid'),
      prefs.remove('life_refill_$uid'),
      prefs.remove('achievement_mask_$uid'),
      prefs.remove('season_reward_$uid'),
      prefs.remove('chest_claims_$uid'),
      prefs.remove('skin_shards_$uid'),
      prefs.remove('invite_code_$uid'),
      prefs.remove('active_skin_$uid'),
      prefs.remove('owned_skins_$uid'),
      prefs.remove('active_court_$uid'),
      prefs.remove('owned_courts_$uid'),
      prefs.remove('player_name_$uid'),
      prefs.remove('tutorial_seen_$uid'),
    ]);
    if (!_canSync(uid)) return;
    final firestore = FirebaseFirestore.instance;
    await _deleteQuery(
      firestore.collection('leaderboard').where('uid', isEqualTo: uid),
    );
    await _deleteQuery(
      firestore.collectionGroup('entries').where('uid', isEqualTo: uid),
    );
    await _deleteQuery(
      firestore.collection('levelTelemetry').where('uid', isEqualTo: uid),
    );
    await _deleteQuery(
      firestore.collection('arenaRooms').where('hostUid', isEqualTo: uid),
    );
    await _deleteQuery(
      firestore.collection('arenaRooms').where('guestUid', isEqualTo: uid),
    );
    await firestore.collection('users').doc(uid).delete();
  }

  Future<void> _deleteQuery(Query<Map<String, dynamic>> query) async {
    while (true) {
      final snapshot = await query.limit(450).get();
      if (snapshot.docs.isEmpty) return;
      final batch = FirebaseFirestore.instance.batch();
      for (final doc in snapshot.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
      if (snapshot.docs.length < 450) return;
    }
  }

  Future<void> submitScore({
    required String name,
    required int score,
    required String level,
    required int levelIndex,
    required int moves,
    required int durationMs,
  }) async {
    if (!_canSync()) return;
    final batch = FirebaseFirestore.instance.batch();
    final now = DateTime.now();
    for (final period in LeaderboardPeriod.values) {
      final periodKey = period.keyFor(now);
      final ref = FirebaseFirestore.instance
          .collection('leaderboard')
          .doc('${period.name}_${periodKey}_${levelIndex}_$uid');
      final globalRef = FirebaseFirestore.instance
          .collection('leaderboardGlobal')
          .doc('${period.name}_$periodKey')
          .collection('entries')
          .doc(uid);
      batch.set(ref, {
        'uid': uid,
        'name': name,
        'score': score,
        'level': level,
        'levelIndex': levelIndex,
        'moves': moves,
        'durationMs': durationMs,
        'period': period.name,
        'periodKey': periodKey,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      batch.set(globalRef, {
        'uid': uid,
        'name': name,
        'totalScore': FieldValue.increment(score),
        'plays': FieldValue.increment(1),
        'lastScore': score,
        'lastLevel': level,
        'lastLevelIndex': levelIndex,
        'lastMoves': moves,
        'lastDurationMs': durationMs,
        'period': period.name,
        'periodKey': periodKey,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
    await batch.commit();
  }

  Future<void> submitLevelTelemetry({
    required GameLevel level,
    required GameRun run,
  }) async {
    if (!_canSync()) return;
    try {
      await FirebaseFirestore.instance.collection('levelTelemetry').add({
        'uid': uid,
        'levelIndex': level.index,
        'level': level.name,
        'won': run.won,
        'failed': run.failed,
        'stars': run.starRating,
        'moves': run.moves,
        'nudges': run.nudges,
        'coins': run.collectedCoins,
        'durationMs': run.elapsed.inMilliseconds,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      // Telemetry is best-effort and must never interrupt gameplay.
    }
  }

  Stream<List<LeaderboardEntry>> watchLeaderboard({
    required LeaderboardPeriod period,
  }) {
    if (!_ready) return Stream.value(LeaderboardEntry.demoGlobal());
    final periodKey = period.keyFor(DateTime.now());
    return FirebaseFirestore.instance
        .collection('leaderboardGlobal')
        .doc('${period.name}_$periodKey')
        .collection('entries')
        .orderBy('totalScore', descending: true)
        .limit(50)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs.map((doc) {
            final data = doc.data();
            return LeaderboardEntry(
              name: data['name'] as String? ?? 'Oyuncu',
              score: data['totalScore'] as int? ?? 0,
              level: data['lastLevel'] as String? ?? 'Genel',
              levelIndex: data['lastLevelIndex'] as int? ?? 0,
              moves: data['plays'] as int? ?? 0,
              durationMs: data['lastDurationMs'] as int? ?? 0,
            );
          }).toList();
        });
  }

  Future<ArenaRoom> createArenaRoom(String playerName, int levelIndex) async {
    final id = _roomCode();
    final room = ArenaRoom(
      id: id,
      hostUid: uid,
      hostName: playerName,
      levelIndex: levelIndex,
    );
    if (!_canSync()) return room;
    await FirebaseFirestore.instance.collection('arenaRooms').doc(id).set({
      'hostUid': uid,
      'hostName': playerName,
      'guestUid': null,
      'guestName': null,
      'levelIndex': levelIndex,
      'hostScore': null,
      'guestScore': null,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return room;
  }

  Future<ArenaRoom> joinArenaRoom(String id, String playerName) async {
    if (!_canSync()) {
      return ArenaRoom(
        id: id,
        hostUid: 'host',
        hostName: 'Ev Sahibi',
        guestUid: uid,
        guestName: playerName,
        levelIndex: 0,
      );
    }
    final ref = FirebaseFirestore.instance.collection('arenaRooms').doc(id);
    final snapshot = await ref.get();
    if (!snapshot.exists) {
      throw StateError('Oda bulunamadı.');
    }
    await ref.set({
      'guestUid': uid,
      'guestName': playerName,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    final updated = await ref.get();
    return ArenaRoom.fromMap(updated.id, updated.data() ?? {});
  }

  Stream<ArenaRoom?> watchArenaRoom(String id) {
    if (!_canSync()) return Stream.value(null);
    return FirebaseFirestore.instance
        .collection('arenaRooms')
        .doc(id)
        .snapshots()
        .map(
          (doc) =>
              doc.exists ? ArenaRoom.fromMap(doc.id, doc.data() ?? {}) : null,
        );
  }

  Future<void> submitArenaScore(String roomId, int score) async {
    if (!_canSync()) return;
    final ref = FirebaseFirestore.instance.collection('arenaRooms').doc(roomId);
    final snapshot = await ref.get();
    final room = ArenaRoom.fromMap(roomId, snapshot.data() ?? {});
    final isHost = room.hostUid == uid;
    await ref.set({
      isHost ? 'hostScore' : 'guestScore': score,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  String _roomCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = math.Random();
    return List.generate(5, (_) => chars[random.nextInt(chars.length)]).join();
  }
}

class GameEconomy {
  const GameEconomy({
    required this.coins,
    required this.premium,
    required this.routeJokers,
    required this.breakerJokers,
    required this.keyJokers,
    required this.seasonXp,
    required this.dailyKey,
    required this.dailyWins,
    required this.dailyBonusCoins,
    required this.dailyStars,
    required this.dailyClaimMask,
    required this.bestStreak,
    required this.currentStreak,
    required this.totalStars,
    required this.totalWins,
    required this.lastLoginRewardKey,
    required this.lives,
    required this.lastLifeRefillIso,
    required this.achievementMask,
    required this.seasonRewardKey,
    required this.chestClaimMask,
    required this.skinShards,
    required this.inviteCode,
    required this.activeSkin,
    required this.ownedSkins,
    required this.activeCourtTheme,
    required this.ownedCourtThemes,
  });

  static const maxLives = 5;
  static const lifeRefillMinutes = 25;

  final int coins;
  final bool premium;
  final int routeJokers;
  final int breakerJokers;
  final int keyJokers;
  final int seasonXp;
  final String dailyKey;
  final int dailyWins;
  final int dailyBonusCoins;
  final int dailyStars;
  final int dailyClaimMask;
  final int bestStreak;
  final int currentStreak;
  final int totalStars;
  final int totalWins;
  final String lastLoginRewardKey;
  final int lives;
  final String lastLifeRefillIso;
  final int achievementMask;
  final String seasonRewardKey;
  final int chestClaimMask;
  final int skinShards;
  final String inviteCode;
  final BallSkin activeSkin;
  final Set<BallSkin> ownedSkins;
  final CourtTheme activeCourtTheme;
  final Set<CourtTheme> ownedCourtThemes;
}

class ArenaRoom {
  const ArenaRoom({
    required this.id,
    required this.hostUid,
    required this.hostName,
    required this.levelIndex,
    this.guestUid,
    this.guestName,
    this.hostScore,
    this.guestScore,
  });

  final String id;
  final String hostUid;
  final String hostName;
  final int levelIndex;
  final String? guestUid;
  final String? guestName;
  final int? hostScore;
  final int? guestScore;

  String? get winnerName {
    if (hostScore == null || guestScore == null) return null;
    if (hostScore == guestScore) return 'Berabere';
    return (hostScore ?? 0) > (guestScore ?? 0)
        ? hostName
        : (guestName ?? 'Misafir');
  }

  static ArenaRoom fromMap(String id, Map<String, dynamic> data) {
    return ArenaRoom(
      id: id,
      hostUid: data['hostUid'] as String? ?? '',
      hostName: data['hostName'] as String? ?? 'Oyuncu',
      guestUid: data['guestUid'] as String?,
      guestName: data['guestName'] as String?,
      levelIndex: data['levelIndex'] as int? ?? 0,
      hostScore: data['hostScore'] as int?,
      guestScore: data['guestScore'] as int?,
    );
  }
}

enum LeaderboardPeriod {
  daily('Günlük', Icons.today),
  weekly('Haftalık', Icons.calendar_view_week),
  monthly('Aylık', Icons.calendar_month);

  const LeaderboardPeriod(this.label, this.icon);

  final String label;
  final IconData icon;

  String keyFor(DateTime date) {
    final utc = date.toUtc();
    final y = utc.year.toString().padLeft(4, '0');
    final m = utc.month.toString().padLeft(2, '0');
    final d = utc.day.toString().padLeft(2, '0');
    return switch (this) {
      LeaderboardPeriod.daily => '$y$m$d',
      LeaderboardPeriod.weekly =>
        '$y-W${_weekOfYear(utc).toString().padLeft(2, '0')}',
      LeaderboardPeriod.monthly => '$y$m',
    };
  }

  int _weekOfYear(DateTime date) {
    final first = DateTime.utc(date.year, 1, 1);
    return ((date.difference(first).inDays + first.weekday) / 7).ceil();
  }
}

class LeaderboardEntry {
  const LeaderboardEntry({
    required this.name,
    required this.score,
    required this.level,
    required this.levelIndex,
    required this.moves,
    required this.durationMs,
  });

  final String name;
  final int score;
  final String level;
  final int levelIndex;
  final int moves;
  final int durationMs;

  static const demo = [
    LeaderboardEntry(
      name: 'Mavi',
      score: 28420,
      level: 'Final Labirenti',
      levelIndex: 5,
      moves: 6,
      durationMs: 9500,
    ),
    LeaderboardEntry(
      name: 'Ada',
      score: 25180,
      level: 'Dar Kuyu',
      levelIndex: 4,
      moves: 5,
      durationMs: 10800,
    ),
    LeaderboardEntry(
      name: 'Kaan',
      score: 21940,
      level: 'Zıplama Hattı',
      levelIndex: 1,
      moves: 4,
      durationMs: 12800,
    ),
    LeaderboardEntry(
      name: 'Ece',
      score: 18320,
      level: 'Rüzgar Odası',
      levelIndex: 2,
      moves: 3,
      durationMs: 11600,
    ),
  ];

  static List<LeaderboardEntry> demoGlobal() =>
      [...demo]..sort((a, b) => b.score.compareTo(a.score));
}

class MobileGameHud extends StatelessWidget {
  const MobileGameHud({
    super.key,
    required this.title,
    required this.status,
    required this.run,
    required this.coins,
    required this.premium,
    required this.onRestart,
    required this.onLevels,
    required this.onBack,
  });

  final String title;
  final String status;
  final GameRun run;
  final int coins;
  final bool premium;
  final VoidCallback onRestart;
  final VoidCallback onLevels;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final match = RegExp(r'^B(\d+)\s+(.*)$').firstMatch(title);
    final kicker = match == null ? '' : 'BÖLÜM ${match.group(1)}';
    final name = match?.group(2) ?? title;
    final secs = run.timeLeftSeconds;
    final urgent = secs <= 5 && !run.won;
    return Column(
      children: [
        Row(
          children: [
            _HudIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Geri',
              onPressed: onBack,
            ),
            const SizedBox(width: 8),
            _HudIconButton(
              icon: Icons.grid_view_rounded,
              tooltip: 'Bölümler',
              onPressed: onLevels,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (kicker.isNotEmpty)
                    Text(kicker, style: Hk.caps(11, color: Hk.orange)),
                  Text(
                    name.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Hk.headline(22, italic: true),
                  ),
                ],
              ),
            ),
            _HudIconButton(
              icon: Icons.refresh_rounded,
              tooltip: 'Yeniden başlat',
              onPressed: onRestart,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          height: 58,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xe6141d35), Color(0xe60a1020)],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: HudChip(
                  label: 'SKOR',
                  value: '${run.score}',
                  color: Hk.orange,
                ),
              ),
              const _HudDivider(),
              Expanded(
                child: HudChip(
                  label: 'SÜRE',
                  value: '${secs}s',
                  color: urgent ? Hk.red : Hk.text,
                  icon: Icons.timer_outlined,
                ),
              ),
              const _HudDivider(),
              Expanded(
                child: HudChip(
                  label: 'KONTROL',
                  value: '${run.remainingNudges}/${run.maxNudges}',
                  icon: Icons.touch_app_outlined,
                ),
              ),
              const _HudDivider(),
              Expanded(
                child: HudChip(
                  label: premium ? 'P COIN' : 'COIN',
                  value: '$coins',
                  color: Hk.gold,
                  icon: Icons.toll_rounded,
                ),
              ),
            ],
          ),
        ),
        if (status.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            status,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Hk.body(12, color: Hk.textMuted),
          ),
        ],
      ],
    );
  }
}

class _HudDivider extends StatelessWidget {
  const _HudDivider();

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 30,
    color: Colors.white.withValues(alpha: 0.08),
  );
}

class _HudIconButton extends StatelessWidget {
  const _HudIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: 0.06),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          onTap: () {
            HapticFeedback.selectionClick();
            onPressed();
          },
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(icon, size: 21, color: Hk.text),
          ),
        ),
      ),
    );
  }
}

class HudChip extends StatelessWidget {
  const HudChip({
    super.key,
    required this.label,
    required this.value,
    this.color = Hk.text,
    this.icon,
  });

  final String label;
  final String value;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 11, color: Hk.textMuted),
              const SizedBox(width: 3),
            ],
            Text(label, style: Hk.caps(9.5)),
          ],
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value, maxLines: 1, style: Hk.number(21, color: color)),
        ),
      ],
    );
  }
}

class MobileJokerDock extends StatelessWidget {
  const MobileJokerDock({
    super.key,
    this.enabled = true,
    this.onEmpty,
    required this.routeCount,
    required this.breakerCount,
    required this.keyCount,
    required this.onExtraControl,
    required this.onExtraTime,
    required this.onExtraKey,
  });

  final bool enabled;

  /// Tapped joker with none left (offers an ad or the store).
  final ValueChanged<PowerUpKind>? onEmpty;

  VoidCallback? _action(int count, VoidCallback use, PowerUpKind kind) {
    if (!enabled) return null;
    if (count > 0) return use;
    final empty = onEmpty;
    return empty == null ? null : () => empty(kind);
  }

  final int routeCount;
  final int breakerCount;
  final int keyCount;
  final VoidCallback onExtraControl;
  final VoidCallback onExtraTime;
  final VoidCallback onExtraKey;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _PowerUpButton(
            onPressed: _action(routeCount, onExtraControl, PowerUpKind.route),
            icon: Icons.route_rounded,
            label: 'Rota',
            count: routeCount,
            color: Hk.cyan,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _PowerUpButton(
            onPressed: _action(breakerCount, onExtraTime, PowerUpKind.breaker),
            icon: Icons.flash_on_rounded,
            label: 'Kırıcı',
            count: breakerCount,
            color: const Color(0xff7cc4ff),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _PowerUpButton(
            onPressed: _action(keyCount, onExtraKey, PowerUpKind.key),
            icon: Icons.key_rounded,
            label: 'Anahtar',
            count: keyCount,
            color: Hk.gold,
          ),
        ),
      ],
    );
  }
}

class _PowerUpButton extends StatefulWidget {
  const _PowerUpButton({
    required this.onPressed,
    required this.icon,
    required this.label,
    required this.count,
    required this.color,
  });

  final VoidCallback? onPressed;
  final IconData icon;
  final String label;
  final int count;
  final Color color;

  @override
  State<_PowerUpButton> createState() => _PowerUpButtonState();
}

class _PowerUpButtonState extends State<_PowerUpButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final color = widget.color;
    return GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapCancel: () => setState(() => _down = false),
      onTapUp:
          enabled
              ? (_) {
                setState(() => _down = false);
                HapticFeedback.mediumImpact();
                widget.onPressed?.call();
              }
              : null,
      child: AnimatedScale(
        scale: _down ? 0.96 : 1,
        duration: const Duration(milliseconds: 90),
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 180),
          opacity: enabled ? 1 : 0.4,
          child: Container(
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(
                    color.withValues(alpha: 0.16),
                    const Color(0xe6121a30),
                  ),
                  const Color(0xe60a1020),
                ],
              ),
              border: Border.all(
                color: color.withValues(alpha: enabled ? 0.45 : 0.15),
              ),
              boxShadow: [
                if (enabled)
                  BoxShadow(
                    color: color.withValues(alpha: 0.18),
                    blurRadius: 18,
                    spreadRadius: -4,
                  ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  widget.icon,
                  size: 20,
                  color: Color.lerp(color, Colors.white, 0.2),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    widget.label.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Hk.title(15),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child:
                      widget.count > 0
                          ? Text(
                            '${widget.count}',
                            style: Hk.number(13, color: color),
                          )
                          : Icon(Icons.add_rounded, size: 15, color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LevelSelector extends StatelessWidget {
  const LevelSelector({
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
    return SizedBox(
      height: 84,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        scrollDirection: Axis.horizontal,
        itemCount: GameLevel.samples.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final level = GameLevel.samples[index];
          final selected = selectedIndex == index;
          final locked = index > unlockedIndex;
          final showdown = (index + 1) % 10 == 0;
          final accent = showdown ? Hk.orange : Hk.cyan;
          return SizedBox(
            width: 140,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: locked ? null : () => onSelected(index),
                child: Ink(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color.alphaBlend(
                          accent.withValues(alpha: selected ? 0.26 : 0.06),
                          const Color(0xff131c33),
                        ),
                        const Color(0xff0a1020),
                      ],
                    ),
                    border: Border.all(
                      color:
                          selected
                              ? accent
                              : Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Text(
                            'BÖLÜM ${index + 1}',
                            style: Hk.caps(
                              10,
                              color: selected ? accent : Hk.textMuted,
                            ),
                          ),
                          const Spacer(),
                          if (showdown)
                            const Icon(
                              Icons.local_fire_department_rounded,
                              size: 14,
                              color: Hk.orange,
                            ),
                          if (locked)
                            const Icon(
                              Icons.lock_rounded,
                              size: 14,
                              color: Hk.textMuted,
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        level.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Hk.title(
                          15,
                          color: locked ? Hk.textMuted : Hk.text,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class LeaderboardTile extends StatelessWidget {
  const LeaderboardTile({super.key, required this.entry, required this.rank});

  final LeaderboardEntry entry;
  final int rank;

  @override
  Widget build(BuildContext context) {
    return HkPanel(
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          SizedBox(
            width: 34,
            child: Text(
              '$rank',
              textAlign: TextAlign.center,
              style: Hk.headline(22, italic: true, color: Hk.textSoft),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Hk.title(17),
                ),
                const SizedBox(height: 2),
                Text(
                  '${entry.moves} oyun  ·  son B${entry.levelIndex + 1}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Hk.body(12, color: Hk.textMuted),
                ),
              ],
            ),
          ),
          Text(hkNumber(entry.score), style: Hk.number(20)),
        ],
      ),
    );
  }
}

class TopThreePodium extends StatelessWidget {
  const TopThreePodium({super.key, required this.entries});

  final List<LeaderboardEntry> entries;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child:
              entries.length > 1
                  ? PodiumCard(entry: entries[1], rank: 2)
                  : const SizedBox(),
        ),
        Expanded(
          child: PodiumCard(entry: entries.first, rank: 1, featured: true),
        ),
        Expanded(
          child:
              entries.length > 2
                  ? PodiumCard(entry: entries[2], rank: 3)
                  : const SizedBox(),
        ),
      ],
    );
  }
}

class PodiumCard extends StatelessWidget {
  const PodiumCard({
    super.key,
    required this.entry,
    required this.rank,
    this.featured = false,
  });

  final LeaderboardEntry entry;
  final int rank;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    final color = switch (rank) {
      1 => Hk.gold,
      2 => const Color(0xffd7dee8),
      _ => const Color(0xffd1905a),
    };
    final initial =
        entry.name.isEmpty ? '?' : entry.name.characters.first.toUpperCase();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        children: [
          Container(
            width: featured ? 66 : 54,
            height: featured ? 66 : 54,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Hk.panelHi,
              border: Border.all(color: color, width: featured ? 3 : 2),
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.35),
                  blurRadius: featured ? 22 : 12,
                ),
              ],
            ),
            child: Text(
              initial,
              style: Hk.headline(featured ? 28 : 22, color: color),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            entry.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: Hk.title(featured ? 16 : 14.5),
          ),
          Text(
            hkNumber(entry.score),
            maxLines: 1,
            style: Hk.number(featured ? 18 : 15, color: color),
          ),
          const SizedBox(height: 8),
          Container(
            height: featured ? 74 : (rank == 2 ? 54 : 40),
            alignment: Alignment.topCenter,
            padding: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(12),
              ),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  color.withValues(alpha: 0.32),
                  color.withValues(alpha: 0.06),
                ],
              ),
              border: Border(top: BorderSide(color: color, width: 2)),
            ),
            child: Text(
              '$rank',
              style: Hk.headline(
                featured ? 30 : 24,
                italic: true,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class GameHeader extends StatelessWidget {
  const GameHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.actions,
  });

  final String title;
  final String subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Actions (the back button) lead, as on every other game screen.
          for (final action in actions)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  color: Colors.white.withValues(alpha: 0.06),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.10),
                  ),
                ),
                child: IconTheme.merge(
                  data: const IconThemeData(color: Hk.text, size: 22),
                  child: action,
                ),
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('HOOP KEYS', style: Hk.caps(10.5, color: Hk.orange)),
                const SizedBox(height: 2),
                Text(
                  title.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Hk.headline(30, italic: true, spacing: 0.6),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(subtitle, style: Hk.body(13)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class OfflineFirebaseBanner extends StatelessWidget {
  const OfflineFirebaseBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xff33271a),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xff9f7736)),
      ),
      child: const Row(
        children: [
          Icon(Icons.info_outline, color: Color(0xffffc46b)),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Firebase bağlantısı yok. Email/şifre girişi için proje ayarı gerekir.',
            ),
          ),
        ],
      ),
    );
  }
}

class EmptyPanel extends StatelessWidget {
  const EmptyPanel({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            HkIconTile(icon: icon, color: Hk.textSoft, size: 56),
            const SizedBox(height: 14),
            Text(
              title.toUpperCase(),
              textAlign: TextAlign.center,
              style: Hk.headline(24, italic: true),
            ),
            const SizedBox(height: 6),
            Text(body, textAlign: TextAlign.center, style: Hk.body(14)),
          ],
        ),
      ),
    );
  }
}

class AuthCopy {
  static String message(FirebaseAuthException error) {
    final code = error.code.toLowerCase();
    final serverMessage = error.message ?? '';
    if (code == 'unknown' ||
        serverMessage.contains('CONFIGURATION_NOT_FOUND') ||
        serverMessage.contains('PASSWORD_LOGIN_DISABLED')) {
      return 'Firebase Authentication henüz açık değil. Console > Authentication > Sign-in method > Email/Password seçeneğini etkinleştir.';
    }
    return switch (code) {
      'email-already-in-use' => 'Bu email zaten kayıtlı.',
      'invalid-email' => 'Email formatı hatalı.',
      'weak-password' => 'Şifre en az 6 karakter olmalı.',
      'user-not-found' ||
      'wrong-password' ||
      'invalid-credential' => 'Email veya şifre hatalı.',
      'operation-not-allowed' =>
        'Firebase Console üzerinden Email/Password girişi açılmalı.',
      'network-request-failed' =>
        'İnternet bağlantısı yok veya Firebase erişilemiyor.',
      _ =>
        'İşlem tamamlanamadı: $code${serverMessage.isEmpty ? '' : ' - $serverMessage'}',
    };
  }

  static String generic(Object error) {
    return 'İşlem tamamlanamadı. Firebase Authentication ayarlarını kontrol et: $error';
  }
}
