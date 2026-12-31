# Güvenlik Politikası (SECURITY.md)

AAU Kurulum Asistanı projesinde güvenliği ciddiye alıyoruz. Bu belge hangi sürümlerin desteklendiğini, mevcut güvenlik kontrollerini ve bir güvenlik açığını nasıl bildirebileceğinizi açıklar.

## Desteklenen Sürümler

| Sürüm | Destek Durumu |
|:------|:--------------|
| 2.1.x (master) | ✅ Aktif destekleniyor |
| 2.0.x | ⚠️ Yalnızca 2.1.x'e güncelleme önerilir |
| < 2.0.0 | ❌ Desteklenmiyor |

## Uygulanan Güvenlik Kontrolleri

- **Doğrudan URL (`direct_url`) kurulumları:**
  - Yalnızca `https://` bağlantılarına izin verilir (`http://` reddedilir).
  - İndirme için zaman aşımı (180 sn) ve maksimum boyut sınırı (2 GB) uygulanır.
  - Her indirme benzersiz bir geçici klasörde yapılır ve işlem sonunda (`finally`) temizlenir.
  - Katalogda `Sha256` tanımlıysa SHA-256 doğrulaması yapılır; Authenticode dijital imza durumu (`Get-AuthenticodeSignature`) kontrol edilir.
  - Kurulum sonrasında yalnızca çıkış koduna güvenilmez; `Test-AppInstalled` ile gerçek kurulum doğrulaması denenir.
- **Güncelleme Sistemi (`Start-AAU.ps1`):**
  - GitHub API'den alınan commit SHA ile birebir eşleşen arşiv (`/archive/<SHA>.zip`) indirilir.
  - Tüm zorunlu dosya ve modüllerin varlığı staging klasöründe doğrulanır.
  - Güncelleme atomik olarak yapılır; hata durumunda otomatik rollback ile önceki sürüme dönülür.
  - `logs/`, `reports/` ve `data/backups/` korunur; değişen katalog/profil/ayar dosyaları güncelleme öncesi yedeklenir.
- **Katalog Doğrulaması (`Test-CatalogSchema`):**
  - Tekrarlanan uygulama ID'leri, tanımsız kategoriler, geçersiz kaynaklar ve HTTPS olmayan `direct_url` kayıtları reddedilir.
- **Sınırlamalar (Şeffaflık Notu):**
  - Proje PowerShell betikleri şu anda ticari bir EV/OV kod imzalama sertifikasıyla imzalanmamıştır; bu nedenle `AAU.cmd` PowerShell 5.1'i `-ExecutionPolicy Bypass` ile çalıştırır.
  - Uzak betikleri (`Start-AAU.ps1`) çalıştırmadan önce kaynak kodunu incelemeniz önerilir.
  - `AAU.cmd` varsayılan olarak tüm sistem özelliklerinin çalışması için UAC ister; salt-okunur inceleme için `--no-admin` parametresiyle standart kullanıcı modunda başlatılabilir.

## Güvenlik Açığı Bildirimi

Bir güvenlik açığı tespit ederseniz lütfen herkese açık Issue açmak yerine depo sahibine doğrudan bildirin:

- **GitHub:** https://github.com/ardaustunel55/AAU_Kurulum_Asistani/security/advisories/new
- **Resmi Web Sitesi:** https://ardaustunel55.github.io/AAU_Web_Sitesi
- Bildirimlerinizde lütfen etkilenen dosyayı, yeniden üretme adımlarını ve mümkünse önerilen çözümü paylaşın.
