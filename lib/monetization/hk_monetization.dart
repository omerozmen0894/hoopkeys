part of '../main.dart';

// ---------------------------------------------------------------------------
// Ad unit ids
// ---------------------------------------------------------------------------

/// AdMob ad unit ids. Fill in the ids from AdMob (Apps > Hoop Keys > Ad
/// units). Debug builds always use Google's test units; a release build with
/// an empty id simply shows no ads of that kind, it never shows test ads.
class HkAdIds {
  static const androidRewarded = 'ca-app-pub-5053181094115035/2020044000';
  static const androidInterstitial = 'ca-app-pub-5053181094115035/9258250670';
  static const iosRewarded = 'ca-app-pub-5053181094115035/5844398086';
  static const iosInterstitial = 'ca-app-pub-5053181094115035/2501270635';

  // Google's public test units (safe to load any number of times).
  static const _testAndroidRewarded = 'ca-app-pub-3940256099942544/5224354917';
  static const _testAndroidInterstitial =
      'ca-app-pub-3940256099942544/1033173712';
  static const _testIosRewarded = 'ca-app-pub-3940256099942544/1712485313';
  static const _testIosInterstitial = 'ca-app-pub-3940256099942544/4411468910';

  static String? get rewarded => _pick(
    android: androidRewarded,
    ios: iosRewarded,
    testAndroid: _testAndroidRewarded,
    testIos: _testIosRewarded,
  );

  static String? get interstitial => _pick(
    android: androidInterstitial,
    ios: iosInterstitial,
    testAndroid: _testAndroidInterstitial,
    testIos: _testIosInterstitial,
  );

  /// `--dart-define=ADS_TEST=true` makes a release build (a preview APK)
  /// show Google's test ads. Store builds are made without it.
  static const _forceTestAds = bool.fromEnvironment('ADS_TEST');

  static String? _pick({
    required String android,
    required String ios,
    required String testAndroid,
    required String testIos,
  }) {
    if (!HkAds.platformSupported) return null;
    if (kDebugMode || _forceTestAds) {
      return Platform.isIOS ? testIos : testAndroid;
    }
    final id = Platform.isIOS ? ios : android;
    return id.isEmpty ? null : id;
  }
}

// ---------------------------------------------------------------------------
// Ads: consent, tracking permission, rewarded and interstitial
// ---------------------------------------------------------------------------

/// Google Mobile Ads with the UMP consent flow (GDPR), the KVKK choice for
/// Türkiye, the iOS tracking prompt, a rewarded ad kept ready, and a capped
/// interstitial at natural breaks only.
///
/// KVKK: Google's consent form only covers the EEA, the UK and Switzerland.
/// Players in Türkiye get personalised ads only with explicit consent: on
/// Android the game asks once (Profil can change it), on iOS the system
/// tracking prompt is the consent. Otherwise ads are requested
/// non-personalised.
class HkAds extends ChangeNotifier {
  HkAds._();

  static final HkAds instance = HkAds._();

  static bool get platformSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static const _kvkkKey = 'hk_kvkk_personalized_ads';

  /// Whether the device settings point to Türkiye: the region of the system
  /// locale (`tr_TR`, `en_TR`) or Turkish among the preferred languages.
  @visibleForTesting
  static bool isTurkey(String localeName, List<Locale> locales) {
    final parts = localeName.toLowerCase().split(RegExp(r'[-_.@]'));
    if (parts.first == 'tr' || (parts.length > 1 && parts[1] == 'tr')) {
      return true;
    }
    return locales.any((l) => l.languageCode == 'tr' || l.countryCode == 'TR');
  }

  bool _started = false;
  bool _canRequestAds = false;
  bool _privacyOptionsRequired = false;
  bool _adsRemoved = false;
  RewardedAd? _rewarded;
  InterstitialAd? _interstitial;
  bool _loadingRewarded = false;
  bool _loadingInterstitial = false;
  int _rewardedFailures = 0;
  int _interstitialFailures = 0;
  int _winsSinceInterstitial = 0;
  DateTime? _lastFullScreenAd;
  final DateTime _sessionStart = DateTime.now();
  bool _kvkkRegion = false;
  bool? _kvkkConsent;
  bool _trackingAuthorized = false;

  bool get rewardedReady => _rewarded != null;
  bool get privacyOptionsRequired => _privacyOptionsRequired;

  /// True for players in Türkiye who are not covered by Google's form.
  bool get kvkkApplies => _kvkkRegion;

  /// The answer to the in-app question; null while not asked.
  bool? get kvkkConsent => _kvkkConsent;

  /// The personalised-ads switch on the profile screen. Android only: on
  /// iOS the choice is the system tracking setting.
  bool get kvkkSwitchVisible => _kvkkRegion && !Platform.isIOS;

  bool get _personalized {
    if (!_kvkkRegion) return true;
    if (Platform.isIOS) return _trackingAuthorized;
    return _kvkkConsent == true;
  }

  AdRequest get _adRequest => AdRequest(nonPersonalizedAds: !_personalized);

  /// Interstitials are off for Premium or "remove ads" owners; rewarded ads
  /// stay available because the player chooses them.
  set adsRemoved(bool value) {
    _adsRemoved = value;
    if (value) {
      _interstitial?.dispose();
      _interstitial = null;
    }
  }

  /// [askKvkk] asks a player in Türkiye about personalised ads and returns
  /// the answer (null when there was none).
  Future<void> start({Future<bool?> Function()? askKvkk}) async {
    if (_started || !platformSupported) return;
    _started = true;
    try {
      await _gatherConsent();
      await _checkKvkk();
      if (Platform.isIOS) {
        await _requestTracking();
      } else if (_kvkkRegion && _kvkkConsent == null && askKvkk != null) {
        final answer = await askKvkk();
        if (answer != null) await setKvkkConsent(answer);
      }
      _canRequestAds = await ConsentInformation.instance.canRequestAds();
      if (!_canRequestAds) return;
      await MobileAds.instance.initialize();
      await MobileAds.instance.updateRequestConfiguration(
        // A game for everyone: keep ads family friendly.
        RequestConfiguration(maxAdContentRating: MaxAdContentRating.pg),
      );
      _loadRewarded();
      _loadInterstitial();
    } catch (_) {
      // Ads are optional; the game never depends on them.
    }
  }

  Future<void> _gatherConsent() {
    final done = Completer<void>();
    void finish() {
      if (!done.isCompleted) done.complete();
    }

    try {
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () async {
          try {
            await ConsentForm.loadAndShowConsentFormIfRequired((_) {});
            await _refreshPrivacyStatus();
          } catch (_) {}
          finish();
        },
        (_) => finish(),
      );
    } catch (_) {
      finish();
    }
    return done.future.timeout(const Duration(seconds: 25), onTimeout: () {});
  }

  Future<void> _refreshPrivacyStatus() async {
    _privacyOptionsRequired =
        await ConsentInformation.instance
            .getPrivacyOptionsRequirementStatus() ==
        PrivacyOptionsRequirementStatus.required;
    notifyListeners();
  }

  Future<void> _checkKvkk() async {
    try {
      final status = await ConsentInformation.instance.getConsentStatus();
      final googleAsks =
          status == ConsentStatus.required || status == ConsentStatus.obtained;
      _kvkkRegion =
          !googleAsks &&
          isTurkey(
            Platform.localeName,
            WidgetsBinding.instance.platformDispatcher.locales,
          );
      final prefs = await SharedPreferences.getInstance();
      _kvkkConsent = prefs.getBool(_kvkkKey);
    } catch (_) {}
    notifyListeners();
  }

  /// Saves the KVKK choice; ads already loaded with the old one are reloaded.
  Future<void> setKvkkConsent(bool allow) async {
    final changed = _kvkkConsent != allow;
    _kvkkConsent = allow;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kvkkKey, allow);
    } catch (_) {}
    if (!changed || !_canRequestAds) return;
    _rewarded?.dispose();
    _rewarded = null;
    _interstitial?.dispose();
    _interstitial = null;
    notifyListeners();
    _loadRewarded();
    _loadInterstitial();
  }

  Future<void> _requestTracking() async {
    try {
      var status = await AppTrackingTransparency.trackingAuthorizationStatus;
      if (status == TrackingStatus.notDetermined) {
        // iOS only shows the prompt while the app is active.
        for (
          var i = 0;
          i < 20 &&
              WidgetsBinding.instance.lifecycleState !=
                  AppLifecycleState.resumed;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
        status = await AppTrackingTransparency.requestTrackingAuthorization();
      }
      _trackingAuthorized = status == TrackingStatus.authorized;
    } catch (_) {}
  }

  /// The "privacy options" entry point the consent rules require.
  Future<void> showPrivacyOptions() async {
    if (!platformSupported) return;
    try {
      await ConsentForm.showPrivacyOptionsForm((_) {});
      _canRequestAds = await ConsentInformation.instance.canRequestAds();
      await _refreshPrivacyStatus();
    } catch (_) {}
  }

  void _loadRewarded() {
    final id = HkAdIds.rewarded;
    if (id == null ||
        !_canRequestAds ||
        _loadingRewarded ||
        _rewarded != null) {
      return;
    }
    _loadingRewarded = true;
    RewardedAd.load(
      adUnitId: id,
      request: _adRequest,
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          _loadingRewarded = false;
          _rewardedFailures = 0;
          _rewarded = ad;
          notifyListeners();
        },
        onAdFailedToLoad: (_) {
          _loadingRewarded = false;
          _rewardedFailures++;
          Future<void>.delayed(
            Duration(
              seconds: math.min(120, 5 << math.min(5, _rewardedFailures)),
            ),
            _loadRewarded,
          );
        },
      ),
    );
  }

  void _loadInterstitial() {
    final id = HkAdIds.interstitial;
    if (id == null ||
        _adsRemoved ||
        !_canRequestAds ||
        _loadingInterstitial ||
        _interstitial != null) {
      return;
    }
    _loadingInterstitial = true;
    InterstitialAd.load(
      adUnitId: id,
      request: _adRequest,
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _loadingInterstitial = false;
          _interstitialFailures = 0;
          _interstitial = ad;
        },
        onAdFailedToLoad: (_) {
          _loadingInterstitial = false;
          _interstitialFailures++;
          Future<void>.delayed(
            Duration(
              seconds: math.min(180, 10 << math.min(4, _interstitialFailures)),
            ),
            _loadInterstitial,
          );
        },
      ),
    );
  }

  /// Shows the rewarded ad. Completes with true only when the player
  /// watched it to the reward.
  Future<bool> showRewarded() async {
    final ad = _rewarded;
    if (ad == null) {
      _loadRewarded();
      return false;
    }
    _rewarded = null;
    notifyListeners();
    final result = Completer<bool>();
    var earned = false;
    void finish() {
      // A reward callback can trail the dismissal by a moment.
      Future<void>.delayed(const Duration(milliseconds: 250), () {
        if (!result.isCompleted) result.complete(earned);
      });
    }

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        finish();
        _loadRewarded();
      },
      onAdFailedToShowFullScreenContent: (ad, _) {
        ad.dispose();
        if (!result.isCompleted) result.complete(false);
        _loadRewarded();
      },
    );
    try {
      await ad.show(onUserEarnedReward: (_, _) => earned = true);
    } catch (_) {
      if (!result.isCompleted) result.complete(false);
    }
    final watched = await result.future;
    _lastFullScreenAd = DateTime.now();
    return watched;
  }

  /// Called after a won level when the player moves on. Shows an
  /// interstitial at most every 3 wins and 3 minutes, never on the early
  /// levels, never in the first minutes of a session, never after a miss.
  Future<void> maybeShowInterstitial({required int levelIndex}) async {
    if (_adsRemoved || !_canRequestAds) return;
    _winsSinceInterstitial++;
    final now = DateTime.now();
    final last = _lastFullScreenAd;
    final ad = _interstitial;
    final allowed =
        levelIndex >= 7 &&
        _winsSinceInterstitial >= 3 &&
        now.difference(_sessionStart) >= const Duration(minutes: 2) &&
        (last == null || now.difference(last) >= const Duration(minutes: 3));
    if (!allowed || ad == null) {
      if (ad == null) _loadInterstitial();
      return;
    }
    _interstitial = null;
    _winsSinceInterstitial = 0;
    _lastFullScreenAd = now;
    final done = Completer<void>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        if (!done.isCompleted) done.complete();
        _loadInterstitial();
      },
      onAdFailedToShowFullScreenContent: (ad, _) {
        ad.dispose();
        if (!done.isCompleted) done.complete();
        _loadInterstitial();
      },
    );
    try {
      await ad.show();
      await done.future.timeout(const Duration(minutes: 2), onTimeout: () {});
    } catch (_) {}
  }
}

// ---------------------------------------------------------------------------
// Daily limits for rewarded ads
// ---------------------------------------------------------------------------

/// Rewarded placements have a daily limit so ads stay a bonus, not a grind.
class HkAdRewards {
  static const lifeLimit = 5;
  static const coinsLimit = 5;
  static const jokerLimit = 6;
  static const coinsReward = 120;

  static String _key(String kind) => 'hk_ad_${kind}_${DailyQuest.todayKey()}';

  static Future<int> usedToday(String kind) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_key(kind)) ?? 0;
  }

  static Future<bool> canUse(String kind, int limit) async =>
      await usedToday(kind) < limit;

  static Future<void> markUsed(String kind) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_key(kind), (prefs.getInt(_key(kind)) ?? 0) + 1);
  }
}

// ---------------------------------------------------------------------------
// In-app purchases
// ---------------------------------------------------------------------------

/// Product ids, created the same in Google Play Console and App Store Connect.
class HkProducts {
  static const premium = 'hoopkeys_premium';
  static const removeAds = 'hoopkeys_remove_ads';
  static const starterPack = 'hoopkeys_starter_pack';
  static const coinsSmall = 'hoopkeys_coins_1000';
  static const coinsMedium = 'hoopkeys_coins_6000';
  static const coinsLarge = 'hoopkeys_coins_15000';

  static const consumables = {coinsSmall, coinsMedium, coinsLarge};
  static const all = {
    premium,
    removeAds,
    starterPack,
    coinsSmall,
    coinsMedium,
    coinsLarge,
  };

  static const starterCoins = 2500;
  static const starterJokers = 3;

  static int coinsFor(String id) => switch (id) {
    coinsSmall => 1000,
    coinsMedium => 6000,
    coinsLarge => 15000,
    _ => 0,
  };

  static String title(String id) => switch (id) {
    premium => 'Hoop Keys Premium',
    removeAds => 'Reklamsız',
    starterPack => 'Başlangıç Paketi',
    coinsSmall => '1.000 coin',
    coinsMedium => '6.000 coin',
    coinsLarge => '15.000 coin',
    _ => id,
  };
}

/// What this device has bought. Kept on the device (store purchases belong
/// to the store account, not to the game account) and restorable.
class HkEntitlements extends ChangeNotifier {
  HkEntitlements._();

  static final HkEntitlements instance = HkEntitlements._();

  bool premium = false;
  bool adsRemoved = false;
  bool starterPack = false;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    premium = prefs.getBool('hk_owned_premium') ?? false;
    adsRemoved = prefs.getBool('hk_owned_remove_ads') ?? false;
    starterPack = prefs.getBool('hk_owned_starter') ?? false;
    HkAds.instance.adsRemoved = premium || adsRemoved;
    notifyListeners();
  }

  bool owns(String productId) => switch (productId) {
    HkProducts.premium => premium,
    HkProducts.removeAds => adsRemoved,
    HkProducts.starterPack => starterPack,
    _ => false,
  };

  /// Marks [productId] as owned; true when it was not owned before.
  Future<bool> grant(String productId) async {
    final firstTime = !owns(productId);
    final prefs = await SharedPreferences.getInstance();
    switch (productId) {
      case HkProducts.premium:
        premium = true;
        await prefs.setBool('hk_owned_premium', true);
      case HkProducts.removeAds:
        adsRemoved = true;
        await prefs.setBool('hk_owned_remove_ads', true);
      case HkProducts.starterPack:
        starterPack = true;
        await prefs.setBool('hk_owned_starter', true);
    }
    HkAds.instance.adsRemoved = premium || adsRemoved;
    notifyListeners();
    return firstTime;
  }
}

/// Store purchases through in_app_purchase. Rewards are handed to the game
/// through [attach]; purchases that arrive before the game screen exists
/// (for example a pending payment finished at launch) wait in a queue.
class HkStore extends ChangeNotifier {
  HkStore._();

  static final HkStore instance = HkStore._();
  static const _deliveredKey = 'hk_iap_delivered';

  final Map<String, ProductDetails> products = {};
  bool available = false;
  bool busy = false;
  String? notice;
  StreamSubscription<List<PurchaseDetails>>? _subscription;
  void Function(String productId, bool firstTime)? _grant;
  final List<(String, bool)> _queued = [];

  ProductDetails? product(String id) => products[id];

  Future<void> start() async {
    if (_subscription != null || !HkAds.platformSupported) return;
    final iap = InAppPurchase.instance;
    _subscription = iap.purchaseStream.listen(
      _onPurchases,
      onError: (_) {
        busy = false;
        notifyListeners();
      },
    );
    await refresh();
  }

  Future<void> refresh() async {
    if (!HkAds.platformSupported) return;
    try {
      final iap = InAppPurchase.instance;
      available = await iap.isAvailable();
      if (available) {
        final response = await iap.queryProductDetails(HkProducts.all);
        products
          ..clear()
          ..addEntries(response.productDetails.map((p) => MapEntry(p.id, p)));
      }
    } catch (_) {
      available = false;
    }
    notifyListeners();
  }

  /// [grant] receives each delivered product; `firstTime` is false when a
  /// restore re-delivers something this device already had (its one-time
  /// goods must not be given again).
  void attach(void Function(String productId, bool firstTime) grant) {
    _grant = grant;
    final queued = List<(String, bool)>.of(_queued);
    _queued.clear();
    for (final (id, firstTime) in queued) {
      grant(id, firstTime);
    }
  }

  void detach(void Function(String productId, bool firstTime) grant) {
    if (identical(_grant, grant)) _grant = null;
  }

  Future<void> buy(String productId) async {
    final details = products[productId];
    if (details == null || busy) return;
    busy = true;
    notice = null;
    notifyListeners();
    final param = PurchaseParam(productDetails: details);
    try {
      final started =
          HkProducts.consumables.contains(productId)
              ? await InAppPurchase.instance.buyConsumable(purchaseParam: param)
              : await InAppPurchase.instance.buyNonConsumable(
                purchaseParam: param,
              );
      if (!started) busy = false;
    } catch (_) {
      busy = false;
      notice = 'Satın alma başlatılamadı. Biraz sonra tekrar dene.';
    }
    notifyListeners();
  }

  Future<void> restore() async {
    if (!HkAds.platformSupported) return;
    notice = 'Satın alımlar kontrol ediliyor…';
    notifyListeners();
    try {
      await InAppPurchase.instance.restorePurchases();
      notice = 'Satın alımların kontrol edildi.';
    } catch (_) {
      notice = 'Geri yükleme şu an yapılamadı.';
    }
    notifyListeners();
  }

  Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      switch (purchase.status) {
        case PurchaseStatus.pending:
          notice = 'Ödeme onay bekliyor. Onaylanınca ödülün otomatik gelir.';
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          await _deliver(purchase);
          busy = false;
        case PurchaseStatus.error:
          busy = false;
          notice = 'Satın alma tamamlanamadı.';
        case PurchaseStatus.canceled:
          busy = false;
      }
      if (purchase.pendingCompletePurchase) {
        try {
          await InAppPurchase.instance.completePurchase(purchase);
        } catch (_) {}
      }
    }
    notifyListeners();
  }

  Future<void> _deliver(PurchaseDetails purchase) async {
    final id = purchase.productID;
    if (!HkProducts.all.contains(id)) return;
    var firstTime = true;
    if (HkProducts.consumables.contains(id)) {
      // A consumable must never be granted twice, even if the store
      // reports it again after a crash before it was completed.
      final prefs = await SharedPreferences.getInstance();
      final key =
          purchase.purchaseID ??
          '${purchase.productID}:${purchase.transactionDate}';
      final delivered = prefs.getStringList(_deliveredKey) ?? <String>[];
      if (delivered.contains(key)) return;
      delivered.add(key);
      if (delivered.length > 300) {
        delivered.removeRange(0, delivered.length - 300);
      }
      await prefs.setStringList(_deliveredKey, delivered);
    } else {
      firstTime = await HkEntitlements.instance.grant(id);
    }
    notice =
        firstTime
            ? '${HkProducts.title(id)} hesabına eklendi. Teşekkürler!'
            : '${HkProducts.title(id)} geri yüklendi.';
    final grant = _grant;
    if (grant != null) {
      grant(id, firstTime);
    } else {
      _queued.add((id, firstTime));
    }
  }
}

// ---------------------------------------------------------------------------
// Store UI
// ---------------------------------------------------------------------------

/// Paid products, a free-coins ad and "restore purchases" at the top of the
/// store. Prices always come from the store (localised, with tax).
class HkShopSection extends StatelessWidget {
  const HkShopSection({super.key, required this.onFreeCoins});

  final Future<bool> Function() onFreeCoins;

  @override
  Widget build(BuildContext context) {
    if (!HkAds.platformSupported) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([
        HkStore.instance,
        HkEntitlements.instance,
        HkAds.instance,
      ]),
      builder: (context, _) {
        final store = HkStore.instance;
        final owned = HkEntitlements.instance;
        final ready = store.available && store.products.isNotEmpty;
        VoidCallback? buy(String id) =>
            store.busy || store.product(id) == null
                ? null
                : () => store.buy(id);
        String price(String id) => store.product(id)?.price ?? '—';
        final items = <Widget>[
          const HkSectionHeader('PREMIUM VE PAKETLER'),
          if (!ready)
            HkPanel(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const HkIconTile(
                    icon: Icons.cloud_off_rounded,
                    color: Hk.textSoft,
                    size: 44,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Mağaza ürünleri şu an yüklenemedi. İnternet bağlantını kontrol edip tekrar dene.',
                      style: Hk.body(13),
                    ),
                  ),
                  const SizedBox(width: 8),
                  HkPriceButton(
                    label: 'Yenile',
                    color: Hk.cyan,
                    onPressed: () => store.refresh(),
                  ),
                ],
              ),
            )
          else ...[
            _PremiumCard(
              owned: owned.premium,
              price: price(HkProducts.premium),
              onBuy: owned.premium ? null : buy(HkProducts.premium),
            ),
            if (!owned.premium)
              StoreOffer(
                icon: Icons.block_rounded,
                color: Hk.cyan,
                title: owned.adsRemoved ? 'Reklamsız (aktif)' : 'Reklamsız',
                body:
                    'Araya giren reklamları kalıcı olarak kapatır. Ödüllü reklamlar isteğe bağlı kalır.',
                action:
                    owned.adsRemoved ? 'Aktif' : price(HkProducts.removeAds),
                onTap: owned.adsRemoved ? null : buy(HkProducts.removeAds),
              ),
            if (!owned.starterPack)
              StoreOffer(
                icon: Icons.card_giftcard_rounded,
                color: Hk.orange,
                title: 'Başlangıç Paketi',
                body:
                    '${hkNumber(HkProducts.starterCoins)} coin · 3\'er Rota, Kırıcı ve Anahtar jokeri · Neon top. Tek seferlik.',
                action: price(HkProducts.starterPack),
                onTap: buy(HkProducts.starterPack),
              ),
            for (final (id, note) in const [
              (HkProducts.coinsSmall, 'Hızlı takviye.'),
              (HkProducts.coinsMedium, 'En çok tercih edilen.'),
              (HkProducts.coinsLarge, 'En avantajlı paket.'),
            ])
              StoreOffer(
                icon: Icons.toll_rounded,
                title: HkProducts.title(id),
                body: note,
                action: price(id),
                onTap: buy(id),
              ),
          ],
          if (HkAds.instance.rewardedReady)
            StoreOffer(
              icon: Icons.ondemand_video_rounded,
              color: Hk.green,
              title: 'Ücretsiz Coin',
              body:
                  'Kısa bir reklam izle, +${HkAdRewards.coinsReward} coin kazan. Günde ${HkAdRewards.coinsLimit} kez.',
              action: 'İzle',
              onTap: () => onFreeCoins(),
            ),
          if (store.notice != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                store.notice!,
                textAlign: TextAlign.center,
                style: Hk.body(12.5, color: Hk.textSoft),
              ),
            ),
          HkGhostButton(
            label: 'SATIN ALIMLARI GERİ YÜKLE',
            icon: Icons.restore_rounded,
            height: 46,
            onPressed: () => store.restore(),
          ),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final item in items)
              Padding(padding: const EdgeInsets.only(bottom: 10), child: item),
          ],
        );
      },
    );
  }
}

class _PremiumCard extends StatelessWidget {
  const _PremiumCard({
    required this.owned,
    required this.price,
    required this.onBuy,
  });

  final bool owned;
  final String price;
  final VoidCallback? onBuy;

  @override
  Widget build(BuildContext context) {
    const perks = [
      (Icons.block_rounded, 'Araya giren reklamlar kapanır'),
      (Icons.toll_rounded, 'Bölüm sonu coin ödülleri 2 kat'),
      (Icons.sports_basketball_rounded, 'Galaksi top hediye'),
    ];
    return HkPanel(
      accent: Hk.violet,
      glow: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const HkIconTile(
                icon: Icons.workspace_premium_rounded,
                color: Hk.violet,
                size: 48,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('HOOP KEYS PREMIUM', style: Hk.title(19)),
                    Text(
                      owned ? 'Aktif. Teşekkürler!' : 'Tek seferlik satın alma',
                      style: Hk.body(
                        12.5,
                        color: owned ? Hk.green : Hk.textSoft,
                      ),
                    ),
                  ],
                ),
              ),
              HkPriceButton(
                label: owned ? 'Aktif' : price,
                color: owned ? Hk.green : Hk.violet,
                onPressed: onBuy,
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final (icon, text) in perks)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Icon(icon, size: 16, color: Hk.violet),
                  const SizedBox(width: 10),
                  Expanded(child: Text(text, style: Hk.label(13.5))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// KVKK question about personalised ads (players in Türkiye)
// ---------------------------------------------------------------------------

/// Asks a player in Türkiye whether ads may be personalised (explicit
/// consent under KVKK). Both answers are equally easy to pick and the game
/// works the same either way. Returns the answer.
Future<bool?> showHkKvkkConsentDialog(BuildContext context) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    builder: (_) => const _HkKvkkConsentDialog(),
  );
}

class _HkKvkkConsentDialog extends StatelessWidget {
  const _HkKvkkConsentDialog();

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Hk.bg0,
              borderRadius: BorderRadius.circular(24),
            ),
            child: HkPanel(
              radius: 24,
              accent: Hk.cyan,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const HkIconTile(
                          icon: Icons.ads_click_rounded,
                          color: Hk.cyan,
                          size: 44,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text('REKLAM TERCİHİN', style: Hk.title(19)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Hoop Keys ücretsiz kalsın diye reklam gösterir. İzin verirsen Google, reklam kimliğini ve cihaz bilgilerini kullanarak sana ilgi alanlarına göre reklam gösterebilir. Bu veriler yurt dışındaki Google sunucularına aktarılır.',
                      style: Hk.body(14),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'İzin vermezsen oyun aynen çalışır; yalnızca kişiselleştirilmemiş reklamlar görürsün. Kararını Profil ekranından istediğin zaman değiştirebilirsin.',
                      style: Hk.body(14),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                        onPressed:
                            () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const HkPrivacyPolicyPage(),
                              ),
                            ),
                        child: Text(
                          'KVKK aydınlatma metni',
                          style: Hk.body(13.5, color: Hk.cyan),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: HkGhostButton(
                            label: 'İzin verme',
                            icon: Icons.close_rounded,
                            onPressed: () => Navigator.of(context).pop(false),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: HkGhostButton(
                            label: 'İzin ver',
                            icon: Icons.check_rounded,
                            onPressed: () => Navigator.of(context).pop(true),
                          ),
                        ),
                      ],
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

// ---------------------------------------------------------------------------
// Privacy policy inside the app (App Store guideline 5.1.1 asks for it)
// ---------------------------------------------------------------------------

class HkPrivacyPolicyPage extends StatelessWidget {
  const HkPrivacyPolicyPage({super.key});

  static const _sections = [
    (
      'Toplanan veriler',
      'E-posta ile girişte e-posta adresin; oyuncu adın; ilerlemeni ayrı tutan kullanıcı kimliği; açılan bölümler, coin, joker, skor ve sıralama verileri. Misafir girişinde e-posta istenmez.',
    ),
    (
      'Kullanım amacı',
      'Hesap ve giriş, ilerlemenin kaydı, sıralamalar, arena odaları, güvenlik ve hata ayıklama.',
    ),
    (
      'Reklamlar (Google AdMob)',
      'Oyun ücretsiz kalsın diye isteğe bağlı ödüllü reklamlar ve bölüm aralarında sınırlı sayıda geçiş reklamı gösterilir. Google; reklam kimliği, cihaz ve uygulama bilgileri, IP\'den çıkarılan yaklaşık konum ve reklam etkileşimleri gibi verileri reklamları göstermek, ölçmek ve izin verdiysen kişiselleştirmek için işleyebilir. Avrupa\'daki kullanıcılardan Google\'ın formuyla, Türkiye\'deki kullanıcılardan uygulamada izin alınır; tercihini Profil ekranındaki gizlilik ayarlarından değiştirebilirsin. iOS\'ta takip izni vermezsen kişiselleştirilmemiş reklam görürsün. Reklamlar aile dostu içerikle sınırlıdır.',
    ),
    (
      'Satın almalar',
      'Ödemeler tamamen App Store veya Google Play tarafından işlenir; kart bilgilerin bize gelmez. Satın aldıkların cihazında ve giriş yaptıysan hesabında tutulur, "Satın alımları geri yükle" ile geri gelir.',
    ),
    (
      'Paylaşım',
      'Kişisel veriler satılmaz. Yalnızca gereken hizmet sağlayıcılarla (Google Firebase, Google AdMob, Apple ve Google ödeme sistemleri) bu amaçlarla paylaşılır.',
    ),
    (
      'KVKK (Türkiye)',
      'Kişisel verilerin 6698 sayılı KVKK kapsamında yukarıdaki amaçlarla işlenir. Hukuki sebepler: hizmetin sunulması (sözleşme), meşru menfaat (güvenlik, hata ayıklama, kişiselleştirilmemiş reklam) ve kişiselleştirilmiş reklam için açık rızan. Veriler, hizmet sağlayıcıların (Google, Apple) yurt dışındaki sunucularına aktarılır. Kişiselleştirilmiş reklam iznini Android\'de Profil > Kişiselleştirilmiş reklamlar, iOS\'ta telefonun Ayarlar > Gizlilik ve Güvenlik > Takip bölümünden geri alabilirsin. KVKK 11. maddedeki haklarını (bilgi isteme, düzeltme, silme, itiraz ve diğerleri) kullanmak için info@innovaciontec.com adresine yazabilirsin; başvurular en geç 30 gün içinde ücretsiz yanıtlanır. Aydınlatma metninin tamamı: innovaciontec.com/mobil-oyunlar/kvkk',
    ),
    ('Çocuklar', 'Hoop Keys 13 yaşından küçük çocuklara yönelik değildir.'),
    (
      'Silme ve iletişim',
      'Hesabını Profil ekranından kalıcı olarak silebilirsin. Sorular ve silme talepleri için: info@innovaciontec.com',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Hk.bg0,
      body: HkArenaBackdrop(
        child: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  GameHeader(
                    title: 'Gizlilik',
                    subtitle: 'Hoop Keys gizlilik politikası · 6 Aralık 2026',
                    actions: [
                      IconButton(
                        tooltip: 'Geri',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                    ],
                  ),
                  for (final (title, body) in _sections)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      child: HkPanel(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title.toUpperCase(), style: Hk.title(16)),
                            const SizedBox(height: 6),
                            Text(body, style: Hk.body(13.5)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One tappable settings line (icon, title, subtitle, chevron).
class HkSettingsRow extends StatelessWidget {
  const HkSettingsRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.color = Hk.textSoft,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: HkPanel(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              HkIconTile(icon: icon, color: color, size: 38),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Hk.title(16)),
                    Text(subtitle, style: Hk.body(12, color: Hk.textMuted)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Hk.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}
