# Hoop Keys — Para kazanma kurulumu

Kodda hazır olanlar:
- Google AdMob reklamları:
  - Ödüllü reklamlar (oyuncu isterse izler):
    - Can bitince "+1 can" (günde 5).
    - Bölüm sonunda "2× coin" (günde 20).
    - Joker bitince "+1 joker" (günde 6).
    - Market'te "ücretsiz coin" (+120, günde 5).
  - Geçiş reklamı yalnızca "Sonraki bölüm"e basınca çıkar. Sınırları: 8. bölümden önce yok, en fazla 3 bölümde ve 3 dakikada bir, oturumun ilk 2 dakikasında ve kayıptan sonra yok.
  - Reklam içeriği aile dostu (PG) ile sınırlı.
- Avrupa izin formu (Google UMP) ve Profil > "Gizlilik seçenekleri".
- **KVKK (Türkiye):** Google'ın formu yalnızca Avrupa'da çıkar. Türkiye'deki oyunculara Android'de bir kez "Kişiselleştirilmiş reklam" izni sorulur ("İzin ver" / "İzin verme" eşit seçenekler); Profil'deki "Kişiselleştirilmiş reklamlar" düğmesiyle değiştirilir. iOS'ta izin, takip (ATT) penceresidir. İzin yoksa reklamlar kişiselleştirilmeden istenir. Tam metin: `https://innovaciontec.com/mobil-oyunlar/kvkk/`.
- iOS takip izni (ATT) penceresi.
- Uygulama içi satın almalar:
  - Premium, Reklamsız, Başlangıç Paketi ve 3 coin paketi.
  - Profil'de ve Market'te "Satın alımları geri yükle".
  - Ödeme bekleyen (pending) satın almalar uygulama kapansa bile teslim edilir.
  - Coin paketleri asla iki kez verilmez.
- Uygulama içi gizlilik politikası (Profil > Gizlilik politikası).

Senin yapman gerekenler aşağıda. Kimlikleri bana gönderdiğinde koda ben eklerim.

## 1. AdMob (admob.google.com)

1. **Uygulamalar > Uygulama ekle**:
   - **Hoop Keys – Android**: "Uygulama mağazada yayında mı?" sorusuna Evet de, `com.omergames.hoopkeys` paketini seç.
   - **Hoop Keys – iOS**: App Store'daki uygulamayı seç.
2. Her iki uygulamada **Reklam birimleri > Reklam birimi ekle**:
   - **Ödüllü** (Rewarded), adı ör. `hk_rewarded`.
   - **Geçiş** (Interstitial), adı ör. `hk_interstitial`.
3. **Bana gönder (gizli değiller, uygulamanın içinde zaten görünürler):**
   - 2 uygulama kimliği, biçimi: `ca-app-pub-XXXXXXXXXXXXXXXX~YYYYYYYYYY`.
   - 4 reklam birimi kimliği, biçimi: `ca-app-pub-XXXXXXXXXXXXXXXX/ZZZZZZZZZZ`.
   - Bunlar girilene kadar mağaza sürümü hiç reklam göstermez. Test reklamı da göstermez.
4. **Gizlilik ve mesajlaşma > GDPR**: Avrupa izin mesajı oluştur ve yayınla (uygulamadaki izin formu budur).
5. **app-ads.txt**: AdMob'un verdiği satırı geliştirici web sitenin köküne (`https://siten.com/app-ads.txt`) koy. Mağaza sayfasındaki "Web sitesi" alanı bu siteyi göstermeli. Bu yapılmazsa reklam geliri kısıtlanabilir.
6. **Ödemeler**: banka ve vergi bilgilerini gir.

## 2. Uygulama içi ürünler (iki mağazada aynı kimliklerle)

| Ürün kimliği | Tür | İçerik | Önerilen fiyat |
|---|---|---|---|
| `hoopkeys_premium` | Tüketilmeyen (Non-consumable) | Geçiş reklamları kapanır, bölüm coin ödülleri 2 kat, Galaksi top | 4,99 $ |
| `hoopkeys_remove_ads` | Tüketilmeyen | Geçiş reklamları kalıcı kapanır | 2,99 $ |
| `hoopkeys_starter_pack` | Tüketilmeyen | 2.500 coin, 3'er joker, Neon top (tek sefer) | 1,99 $ |
| `hoopkeys_coins_1000` | Tüketilebilir (Consumable) | 1.000 coin | 0,99 $ |
| `hoopkeys_coins_6000` | Tüketilebilir | 6.000 coin | 4,99 $ |
| `hoopkeys_coins_15000` | Tüketilebilir | 15.000 coin | 9,99 $ |

Mağazalar her ülke için fiyatı kendisi dönüştürür; Türkiye fiyatını ayrıca düşük tutabilirsin.

- **Google Play Console**:
  1. **Ayarlar > Ödeme profili**'ni tamamla.
  2. Yeni sürümü (bu sürümde faturalandırma izni var) önce **Dahili test**e yükle.
  3. Sonra **Para kazanma > Ürünler > Uygulama içi ürünler**'den yukarıdaki 6 ürünü oluştur ve **Etkinleştir**.
- **App Store Connect**:
  1. **İş (Business)** bölümünde **Paid Apps** sözleşmesini, banka ve vergi formlarını tamamla.
  2. **Small Business Program**'a başvur (komisyon %15).
  3. Uygulama > **Uygulama İçi Satın Alımlar > +** ile 6 ürünü oluştur. Her ürün için ad, açıklama, fiyat ve bir inceleme ekran görüntüsü (mağaza ekranından) gir.
  4. İlk ürünleri yeni sürümle birlikte incelemeye gönder.

## 3. Mağaza beyanları

**Google Play Console > Uygulama içeriği**:
- **Reklamlar**: "Evet, uygulamam reklam içeriyor".
- **Reklam kimliği**: "Evet" ve amaç olarak "Reklam veya pazarlama".
- **Hedef kitle**: 13 yaş ve üzeri; uygulama çocuklara yönelik değil.
- **İçerik derecelendirmesi**: anketi yeniden doldur (reklam ve uygulama içi satın alma var).
- **Veri güvenliği** (mevcut Firebase beyanlarına ek olarak, Google AdMob için):
  - Konum: Yaklaşık konum. Toplanır, paylaşılır. Amaç: Reklam, Dolandırıcılık önleme.
  - Uygulama etkinliği: Uygulama etkileşimleri. Toplanır, paylaşılır. Amaç: Reklam, Analiz.
  - Uygulama bilgileri ve performansı: Kilitlenme günlükleri, Tanılama. Toplanır, paylaşılır. Amaç: Analiz, Dolandırıcılık önleme.
  - Cihaz veya diğer kimlikler: Toplanır, paylaşılır. Amaç: Reklam, Analiz, Dolandırıcılık önleme.
  - Son hali için Google'ın "Google Play veri güvenliği formu için AdMob" yardım sayfasıyla karşılaştır.

**App Store Connect > Uygulama Gizliliği**:
- **Takip (Tracking): Evet.** Uygulama ATT izni istiyor ve reklam kimliği üçüncü taraf reklam için kullanılıyor.
- **Tanımlayıcılar > Aygıt Kimliği**: Üçüncü taraf reklamcılık; takip için kullanılır.
- **Kullanım Verileri > Reklam Verileri**: Üçüncü taraf reklamcılık.
- **Konum > Yaklaşık Konum**: Üçüncü taraf reklamcılık.
- **Tanılama > Çökme ve Performans Verileri**: Uygulama işlevselliği.
- **Satın Almalar > Satın Alma Geçmişi**: Uygulama işlevselliği (premium hesaba kaydediliyor).

**Gizlilik politikası**: `store/privacy_policy.html` reklam ve satın alma bölümleriyle güncellendi. Politikayı yayınladığın adresteki dosyayı bununla değiştir; iki mağazadaki politika adresi aynı kalabilir.

## 4. iOS için SKAdNetwork

`ios/Runner/Info.plist` dosyasında Google'ın kendi kimliği (`cstr6suwn9.skadnetwork`) var. Google, üçüncü taraf alıcıların listesini de eklemeyi öneriyor. Liste developers.google.com/admob/ios/3p-skadnetworks sayfasında; bu ortamdan o sayfaya erişilemedi. Listeyi oradan kopyalayıp bana gönderirsen eklerim. Eklenmezse uygulama çalışır, yalnızca iOS reklam ölçümü biraz eksik kalır.

## 5. Test

- Önizleme APK'sı `--dart-define=ADS_TEST=true` ile derlenir ve Google'ın **test reklamlarını** gösterir.
- Mağaza ürünleri yalnızca Play'den (dahili test kanalı) yüklenen sürümde görünür.
- Gerçek reklamlara kendi telefonundan tıklama. AdMob hesabı askıya alınabilir. Kendi cihazını AdMob > Ayarlar > Test cihazları'na ekle.

## Web sitesi (innovaciontec.com)

- Sayfalar "Innovaciontec Mobil Oyunlar" WordPress eklentisiyle gelir (Araçlar > Mobil Oyunlar).
- Gizlilik politikası URL'si: `https://innovaciontec.com/mobil-oyunlar/hoop-keys-gizlilik-politikasi/`
- Hesap silme URL'si (Play > Veri güvenliği): `https://innovaciontec.com/mobil-oyunlar/hoop-keys-hesap-silme/`
- KVKK aydınlatma metni: `https://innovaciontec.com/mobil-oyunlar/kvkk/`
- Web sitesi / pazarlama URL'si: `https://innovaciontec.com` (AdMob app-ads.txt'yi buradan okur: `https://innovaciontec.com/app-ads.txt`).
