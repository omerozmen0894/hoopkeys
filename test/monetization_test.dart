import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tap_drop_arena/main.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('products map to the right rewards', () {
    expect(HkProducts.coinsFor(HkProducts.coinsSmall), 1000);
    expect(HkProducts.coinsFor(HkProducts.coinsMedium), 6000);
    expect(HkProducts.coinsFor(HkProducts.coinsLarge), 15000);
    expect(HkProducts.coinsFor(HkProducts.premium), 0);
    expect(HkProducts.consumables.contains(HkProducts.premium), isFalse);
    expect(HkProducts.all, containsAll(HkProducts.consumables));
  });

  test(
    'one-time items are granted once; a restore is not a new grant',
    () async {
      final owned = HkEntitlements.instance;
      await owned.load();
      expect(owned.starterPack, isFalse);
      expect(await owned.grant(HkProducts.starterPack), isTrue);
      expect(await owned.grant(HkProducts.starterPack), isFalse);
      expect(await owned.grant(HkProducts.premium), isTrue);
      // A fresh load (next launch) keeps what was bought.
      await owned.load();
      expect(owned.premium, isTrue);
      expect(owned.starterPack, isTrue);
    },
  );

  test('rewarded ads have a daily limit', () async {
    expect(await HkAdRewards.canUse('life', 2), isTrue);
    await HkAdRewards.markUsed('life');
    expect(await HkAdRewards.canUse('life', 2), isTrue);
    await HkAdRewards.markUsed('life');
    expect(await HkAdRewards.canUse('life', 2), isFalse);
    // Other placements count separately.
    expect(await HkAdRewards.canUse('coins', 2), isTrue);
  });

  test('KVKK applies to Türkiye by device locale', () {
    expect(HkAds.isTurkey('tr_TR', const []), isTrue);
    expect(HkAds.isTurkey('en_TR', const []), isTrue);
    expect(HkAds.isTurkey('tr', const []), isTrue);
    expect(HkAds.isTurkey('en_US', const [Locale('en', 'US')]), isFalse);
    expect(HkAds.isTurkey('de_DE.UTF-8', const [Locale('de', 'DE')]), isFalse);
    expect(
      HkAds.isTurkey('en_US', const [Locale('en', 'US'), Locale('tr')]),
      isTrue,
    );
    expect(HkAds.isTurkey('en_GB', const [Locale('en', 'TR')]), isTrue);
  });

  test('the KVKK choice is saved and can be changed', () async {
    final prefs = await SharedPreferences.getInstance();
    await HkAds.instance.setKvkkConsent(false);
    expect(HkAds.instance.kvkkConsent, isFalse);
    expect(prefs.getBool('hk_kvkk_personalized_ads'), isFalse);
    await HkAds.instance.setKvkkConsent(true);
    expect(HkAds.instance.kvkkConsent, isTrue);
    expect(prefs.getBool('hk_kvkk_personalized_ads'), isTrue);
  });

  test('no ads or store calls off mobile (tests, desktop)', () {
    expect(HkAds.platformSupported, isFalse);
    expect(HkAdIds.rewarded, isNull);
    expect(HkAdIds.interstitial, isNull);
    expect(HkAds.instance.rewardedReady, isFalse);
  });
}
