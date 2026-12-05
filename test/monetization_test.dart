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

  test('no ads or store calls off mobile (tests, desktop)', () {
    expect(HkAds.platformSupported, isFalse);
    expect(HkAdIds.rewarded, isNull);
    expect(HkAdIds.interstitial, isNull);
    expect(HkAds.instance.rewardedReady, isFalse);
  });
}
