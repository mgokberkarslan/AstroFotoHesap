# Astro Foto Hesap

Yıldız ve gökyüzü fotoğrafı çekerken iki soruya cevap veren küçük bir Mac uygulaması:

- **Kaç saniye pozlanmalı?** Yıldızların çizgiye dönmeden nokta gibi kalacağı en uzun süre.
- **Neresi net çıkacak?** Odakladığın mesafeye göre netliğin nerede başlayıp nerede bittiği.

*A small macOS app (Turkish interface) for astrophotography: longest exposure without star trails, and depth of field for your focus distance. Works offline. English is not supported yet, but it may be added if there is enough demand. Requests can be submitted in [Issues](../../issues).*

![Astro Foto Hesap](ekran-goruntusu.png)

## Özellikler

- Kamera sensörü, lens ve diyaframa göre süre ve netlik hesabı
- Ön plandaki nesnenin ve yıldızların net olup olmadığını gösteren mesafe çubuğu
- Koordinat, kameranın yönü ve açısıyla daha hassas süre hesabı
- Bu yön ve açının iPhone ile nasıl ölçüleceğini gösteren animasyon
- Karanlıkta gözü yormayan kırmızı gece modu (⇧⌘N)
- İnternet gerekmez. Girdiğin bilgiler yalnızca kendi Mac'inde saklanır.

## Kurulum

**Gerekenler:** Apple işlemcili bir Mac (M1 ve sonrası), macOS 14 ya da üstü.

1. [Releases](../../releases) sayfasından `AstroFotoHesap-1.0.zip` dosyasını indirip aç.
2. **Astro Foto Hesap** uygulamasını Uygulamalar klasörüne taşı.
3. Uygulamayı aç. Apple onaylı olmadığı için macOS ilk seferde engeller, uyarıyı kapat.
4. Sistem Ayarları'nda **Gizlilik ve Güvenlik** (Privacy & Security) bölümüne gir, aşağıda uygulamanın adının yanındaki **Yine de Aç** (Open Anyway) düğmesine bas.

Bu adım yalnızca ilk açılışta gerekir.

## Kaynak koddan derleme

Apple'ın Komut Satırı Araçları gerekir (`xcode-select --install`).

```bash
./build_app.sh
```

`Astro Foto Hesap.app` aynı klasörde oluşur.

## Hesaplar

| Ne? | Formül |
|---|---|
| En uzun süre (NPF kuralı) | (16,856·N + 0,0997·f + 13,713·p) / (f · cos δ) |
| Hiperfokal mesafe | H = f² / (N·c) + f |
| Netliğin başladığı yer | s·(H − f) / (H + s − 2f) |
| Netliğin bittiği yer | s·(H − f) / (H − s), s ≥ H ise sonsuz |

f: odak uzaklığı, N: diyafram, p: piksel boyutu (µm), c: kabul edilen bulanıklık, s: odak mesafesi, δ: kadrajdaki en hızlı kayan yıldızın gök ekvatoruna uzaklığı (derece).

Sonuçlar hesaba dayanır. Çekimden sonra fotoğrafı yakınlaştırıp köşelerdeki yıldızlara bak, çizgiye dönmüşlerse süreyi biraz kısalt.

## Geri bildirim

Hata bildirmek ya da öneride bulunmak için [Issues](../../issues) sayfasına yazabilirsin. macOS sürümünü ve mümkünse bir ekran görüntüsünü ekle.

Yeni özellik planlanmıyor, ama önemli hatalar düzeltilebilir.

## Lisans

[MIT + Commons Clause](LICENSE). Kaynak kodu açıktır, ama uygulamanın satılması yasaktır.

- Uygulamayı ücretsiz kullanabilir, kodunu inceleyip değiştirebilir ve lisans metnini koruyarak ücretsiz paylaşabilirsin.
- Uygulamayla çektiğin fotoğrafları satabilir, ücretli çekimlerde kullanabilirsin.
- Uygulamanın kendisini ya da değiştirilmiş halini satamazsın.

Bu maddeler özettir, geçerli olan [LICENSE](LICENSE) dosyasındaki metindir.
