# Kilitli ekranda aktarım ve otomatik bağlanma: araştırma ve test planı

Tarih: 2026-12-01. Hedef: a6700'ün kendi deklanşörüyle çekilen fotoğraflar, iPhone kilitliyken FilmLab'e gelsin; Wi-Fi Direct menüsü her seferinde açılmasın.

**Durum: hedefin yapılabilir olduğu kanıtlanmadı.** Aşağıdaki teşhis sürümü, kararı verecek ölçümleri toplamak için var.

## Kaynaklardan çıkanlar

| Konu | Bulgu | Güven |
|---|---|---|
| BLE servisleri | `8000CC00` kamera kontrolü, `8000FF00` kumanda, `8000DD00` konum, `8000EE00` eşleştirme | Üçüncü taraf, eski modeller (Hypoxic, 2021) |
| `CC00` ve kumanda ayarı | `Bluetooth Rmt Ctrl` açıkken `CC00` kapalıymış | Hypoxic; a6700'de doğrulanmadı |
| Wi-Fi'yi BLE ile açma | `CC09`, `CC10`, `CC0F`, `CC03`, `CC0E` bildirimleri açıkken `CC08 = 01` yazınca Wi-Fi açılmış | shutter-bridge, **α7C II**; a6700'de doğrulanmadı |
| Ağ bilgisi | `CC06` / `CC07`: 3 bayt başlık + SSID / şifre | Aynı kaynak |
| Eşleştirme | Korumalı okuma ve `CC08` yazımı eşleştirme istemiş; kameranın Bluetooth Eşleştirme ekranı açıkken yapılmış | Aynı kaynak |
| PC Uzaktan | Açıkken Wi-Fi açılmamış; nedenin bu olduğu yazarın **tahmini** | Zayıf |
| Boşta kapanma | Kullanılmayan Wi-Fi yaklaşık 50 sn sonra kapanmış | α7C II ölçümü |
| Arka plan | Wi-Fi 73 sn kilitte kalmış; PTP/IP oturumu arka planda 5 sn dayanmamış (neden: tahminen iOS) | α7C II + o uygulama |
| BLE uyandırma | iOS uyandırınca yaklaşık 10 sn süre veriyor | Apple (2013 arşivi) |
| `apply()` | Hatasız dönmesi cihazın ağa katıldığı anlamına gelmiyor; yalnızca ağ yakındaysa katılmayı deniyor | Apple belgesi |
| `apply()` arka planda | `applicationIsNotInForeground` hata kodu var; hangi durumda döndüğü yazmıyor | Ölçülmeli |
| iOS Wi-Fi | Ekran kilidinden kısa süre sonra cihaz uykuya geçince Wi-Fi bırakılabiliyor | Apple DTS yazısı, resmi belge değil |
| Kamera SDK | Sony Camera Remote SDK listesinde ILCE-6700 ve Linux ARM var | Model bazında arayüz desteği okunmadı |

Fiziksel deklanşörün BLE bildirimi ürettiğine dair a6700 için kaynak bulunamadı.

## Teşhis sürümü

Ayarlar → **Bluetooth teşhisi (deneysel)**.

- Ayarlar → Kamera Wi-Fi’sine şimdi bağlan, kayıtlı ağı silmeden iOS katılma isteğini başlatır. Yeşil kamera durumu PTP oturumunu doğrular.
- Bluetooth teşhisinde **Wi-Fi’ye katıl (deney)** eşleşen kameradan ağ bilgilerini okumayı dener. **Bluetooth ile yeniden bağlan (deneysel)** açılırsa FilmLab öndeyken PTP bağlantısı kaybolduğunda aynı komut otomatik denenir.
- Şifre ve SSID günlüğe yazılmaz. Listede olmayan değerlerin yalnızca uzunluğu yazılır.
- Günlük: `Documents/ble-log.txt`. Her satırda uygulama durumu (ön/arka), kilit durumu ve Wi-Fi IP'si var. "kilitli" bilgisi yalnızca parola açıksa ve kilitten yaklaşık 10 sn sonra doğrudur.
- Arka planda bildirim gelince TCP 15740 yoklanır.
- `bluetooth-central` arka plan modu ve durum geri yükleme açık. Teşhis açık kaldıkça iOS uygulamayı yeniden başlatabilir; işiniz bitince **Durdur**'a basın.

## Gerçek cihazda yapılacak testler (sırayla)

Hazırlık: kamerada Bluetooth açık. Creators' App'i iPhone'da kapatın.

1. **Keşif.** Kamerada MENU → Ağ → Bluetooth → Eşleştirme ekranını açın. Uygulamada Başlat. Eşleştirmeyi iki tarafta onaylayın.
2. **Deklanşör.** Uygulama öndeyken 3 fotoğraf çekin. Hangi bildirim geliyor?
3. **Kilitli deklanşör.** Ekranı kilitleyin, 1 dk bekleyip 3 fotoğraf çekin. Günlükte "arka/kilitli" satırı var mı?
4. **Wi-Fi açma, PC Uzaktan açık.** "Wi-Fi aç (deney)". `CC09` durumu 2 oluyor mu, katılma sonucu ne?
5. **Wi-Fi açma, PC Uzaktan kapalı.** Aynı deney.
6. **Başka ağdayken.** iPhone'u ev Wi-Fi'sine bağlayıp 4 veya 5'i tekrarlayın. Ağ değişiyor mu?
7. **Kilitli JPEG deneyi.** Kamera bağlıyken Bluetooth teşhisinde deneyi hazırlayın. Telefonu kilitleyin, 6 saniye bekleyip bir JPEG çekin. 12 saniye sonra ekranı açıp günlüğü paylaşın. Deney son bağlı kamera adresinde en fazla 17 saniye çalışır, ilk kaydedilen JPEG'de biter. Günlük PTP'yi Bluetooth bildiriminin mi zamanlayıcının mı başlattığını gösterir. Bu kısa pencere uzun süre kilitli kalan telefonu deklanşörün uyandırdığını sınamaz.
8. **Kumanda ayarı.** `Bluetooth Rmt Ctrl` açık ve kapalı hâlde 1–3'ü karşılaştırın.
9. Her testten sonra "Günlüğü paylaş".

Ayrıca, teşhisten bağımsız: kamerayı kapatıp açın, hiçbir menüye girmeden 60 sn bekleyin; iPhone Wi-Fi listesinde `DIRECT-…` görünüyor mu?

## Karar noktaları

- Deklanşör bildirimi yoksa: BLE ile anlık tetikleme olmaz.
- Wi-Fi yalnızca PC Uzaktan kapalıyken açılıyorsa: mevcut PC Uzaktan istemcisi kullanılamaz; karttan listeleyip indiren ayrı bir aktarım adaptörü gerekir.
- Kilitliyken Wi-Fi'ye katılma ya da TCP başarısızsa: "kilitli/cepte" hedefi ek donanımsız karşılanamayabilir. Alternatif (satın alma kararı verilmedi): USB ile Linux ARM alıcı → dosya kuyruğu → HTTPS.

## Henüz yapılmayanlar

- Kalıcı aktarım kuyruğu, hash doğrulaması, eksikleri tamamlama.
- `0xFFFFC001`'in bağlantı yokken çekilen tüm kareleri verip vermediği ve karttan listeleme **doğrulanmadı**.
- Tek yeniden bağlanma koordinatörü; yapılandırma / Wi-Fi / PTP durumlarının arayüzde ayrılması.
- 30–60 dk kilitli ekran, seri çekim, kamera kapat-aç, menzil, sistem sonlandırması, telefon araması, pil kabul testleri. Force-quit ayrıca değerlendirilecek. Simülatör testi donanım doğrulaması sayılmaz.

## Kaynaklar

- https://helpguide.sony.net/ilc/2320/v1/en/contents/0903_pc_remote_function.html
- https://helpguide.sony.net/ilc/2320/v1/en/contents/0703_connect_while_power_off.html
- https://gethypoxic.com/blogs/technical/sony-camera-ble-control-protocol-di-remote-control
- https://github.com/UbiquitousBear/shutter-bridge (PR 31, 33, 34, 37, 38, 57–61)
- https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html
- https://developer.apple.com/documentation/networkextension/nehotspotconfigurationmanager/apply(_:completionhandler:)
- https://developer.apple.com/forums/thread/734361
- https://developer.apple.com/forums/thread/850111
- https://support.d-imaging.sony.co.jp/app/sdk/en/
