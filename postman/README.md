# Postman koleksiyonu

Bu klasör, API'nin uçtan uca senaryolarını içerir. Hocanın sorduğu üç konu burada
çalıştırılabilir hâldedir: çakışan rezervasyon (409), başarısız check-out ROLLBACK ve
yetkisiz erişim (401/403, kurcalanmış JWT).

| Dosya | Ne işe yarar |
| --- | --- |
| `anadolu-hotels.postman_collection.json` | Postman'a içe aktarılan koleksiyon (39 istek, 5 klasör) |
| `anadolu-hotels.postman_environment.json` | Ortam: `baseUrl` ve demo hesap e-postaları. `demoPassword` boştur |
| `build_collection.py` | Koleksiyonu üreten betik. İstekler ve test betikleri burada yorumlu olarak yazılır |

Koleksiyonu değiştirmek için JSON'a değil `build_collection.py`'ye dokunun, sonra
`python3 postman/build_collection.py` çalıştırın. CI, ikisinin aynı olduğunu kontrol eder.

## Postman uygulamasında çalıştırma

1. Backend'i `demo` profiliyle başlatın (`docker compose up` veya `SPRING_PROFILES_ACTIVE=demo`).
   Demo hesapları bu profilde oluşur.
2. Postman'da **Import** ile iki JSON dosyasını içe aktarın.
3. Sağ üstten **Anadolu Hotels - yerel** ortamını seçin. `demoPassword` satırının
   **Current value** alanına `.env` dosyasındaki `DEMO_PASSWORD` değerini yazın.
   Current value dışa aktarılmaz, yani parola dosyaya veya depoya girmez.
4. Canlı sistem için `baseUrl` değerini `https://api.otel.<alan-adı>` yapın.
5. Koleksiyona sağ tıklayıp **Run collection** deyin. Klasörler yukarıdan aşağı sırayla
   çalışmalıdır, çünkü sonraki istekler önceki isteklerin kaydettiği token ve id'leri kullanır.

"Odalar dolana kadar blokaj -> 409" isteği Runner'da kendini otomatik tekrarlar. Tek tek
çalıştırırken 409 gelene kadar birkaç kez **Send**'e basın.

"(İsteğe bağlı) Doğru tutarla check-out" demo verisindeki bir konaklamayı gerçekten kapatır.
Sunumda yanlış tutarla karşılaştırmak için vardır.

## Komut satırında çalıştırma (newman)

```bash
npx newman run postman/anadolu-hotels.postman_collection.json \
  -e postman/anadolu-hotels.postman_environment.json \
  --env-var "demoPassword=$DEMO_PASSWORD"
```

CI'daki `api` işi aynı komutu her PR'da gerçek SQL Server ve gerçek backend'e karşı koşar.
Sonuçların özeti için `docs/test-report.md`'ye bakın.
