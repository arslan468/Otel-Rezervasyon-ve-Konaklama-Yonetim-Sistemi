// =============================================================================
// DOSYA   : deploy/api-koprusu/src/index.js
// AMAÇ    : İnternetten gelen API isteklerini Cloudflare Tunnel üzerinden Alp'in
//           Mac'inde Docker'da çalışan backend'e (backend:8080) ileten köprü Worker.
//
// NEDEN BÖYLE?
//   Alan adımızın DNS'i Metunic'te duruyor ve mevcut ayarlara dokunulmaması istendi.
//   Cloudflare Tunnel'a "api.otel.<alan-adı>" gibi bir genel adres vermek için ise alan
//   adının DNS'inin Cloudflare'de olması gerekirdi. Bunun yerine:
//     Tarayıcı -> https://<worker>.workers.dev -> (Workers VPC bağlantısı) -> Tunnel
//              -> cloudflared konteyneri -> backend:8080
//   Tunnel'ın hiçbir genel adresi yoktur; backend'e yalnızca bu Worker ulaşabilir.
//
// BAĞLANTILAR:
//   - wrangler.toml içindeki [[vpc_services]] bağlantısı "BACKEND" adıyla gelir.
//     VPC Service, Cloudflare'de "backend" ana bilgisayar adı ve 8080 portuyla
//     tanımlıdır; fetch() adresindeki host/port yönlendirmede kullanılmaz,
//     yalnızca Host başlığını belirler (Cloudflare Workers VPC belgeleri).
//   - CORS kontrolünü backend yapar (WebConfig + FRONTEND_ORIGIN); Worker başlıklara
//     dokunmadan iletir, böylece kural tek yerde kalır.
// =============================================================================

// Backend'e giden isteklerde kullanılan iç adres. Yönlendirmeyi VPC Service yaptığı için
// buradaki host yalnızca "Host" başlığı olarak backend'e ulaşır.
const IC_ADRES = 'http://backend:8080';

export default {
  /**
   * Her HTTP isteğinde çalışır.
   * @param {Request} istek  Tarayıcıdan gelen istek (yöntem, yol, başlıklar, gövde).
   * @param {{BACKEND: Fetcher}} env  wrangler.toml'daki bağlantılar.
   * @returns {Promise<Response>} Backend'in yanıtı ya da 502 hata yanıtı.
   */
  async fetch(istek, env) {
    // Gelen adresin yalnızca yol + sorgu kısmını alıp iç adrese ekliyoruz
    // (ör. /api/v1/hotels?city=Istanbul -> http://backend:8080/api/v1/hotels?city=Istanbul).
    const gelenAdres = new URL(istek.url);
    const hedefAdres = IC_ADRES + gelenAdres.pathname + gelenAdres.search;

    // Yeni Request, orijinal isteğin yöntemini, başlıklarını (Authorization, Origin,
    // Content-Type...) ve gövdesini aynen taşır. redirect: 'manual' ile backend'in
    // yönlendirmeleri Worker içinde takip edilmez, tarayıcıya olduğu gibi döner.
    const iletilecekIstek = new Request(hedefAdres, {
      method: istek.method,
      headers: istek.headers,
      body: ['GET', 'HEAD'].includes(istek.method) ? undefined : istek.body,
      redirect: 'manual',
    });

    try {
      // VPC bağlantısı isteği tünel üzerinden Mac'teki backend'e götürür.
      return await env.BACKEND.fetch(iletilecekIstek);
    } catch (hata) {
      // Tünel kapalıysa (Mac uykuda, Docker durmuş vb.) fetch() hata fırlatır.
      // Tarayıcıya anlaşılır bir JSON ve 502 (Bad Gateway) dönüyoruz; ayrıntı loglarda kalır.
      console.error('Backend\'e ulaşılamadı:', hata);
      return new Response(
        JSON.stringify({
          status: 502,
          message: 'Sunucuya şu anda ulaşılamıyor. Lütfen biraz sonra tekrar deneyin.',
        }),
        {
          status: 502,
          headers: {
            'Content-Type': 'application/json; charset=utf-8',
            // Hata yanıtı backend'den gelmediği için CORS başlığını burada eklememiz
            // gerekir; yoksa tarayıcı mesajı okuyamaz ve yalnızca "CORS hatası" görünür.
            'Access-Control-Allow-Origin': istek.headers.get('Origin') ?? '*',
          },
        },
      );
    }
  },
};
