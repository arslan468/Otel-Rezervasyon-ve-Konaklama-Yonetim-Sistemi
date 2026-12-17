// =============================================================================
// pages/public/LoginPage.tsx — giriş formu
// -----------------------------------------------------------------------------
// NE YAPAR? E-posta + parola ile POST /auth/login çağırır (AuthProvider.login). Backend
// parolayı BCrypt özetiyle karşılaştırır; doğruysa 60 dk geçerli JWT döner.
// Hatalı bilgide 401 INVALID_CREDENTIALS gelir ve "E-posta veya parola hatalı" yazılır.
// Hangi bilginin (e-posta mı parola mı) yanlış olduğu bilerek söylenmez: hangi e-postaların
// kayıtlı olduğu dışarıdan öğrenilemesin (kullanıcı numaralandırma saldırısı).
// YÖNLENDİRME: RequireRole korumalı bir sayfadan gönderdiyse adreste ?next=/account gibi
// dönüş yolu vardır; girişten sonra oraya gidilir. Yoksa role göre ana sayfaya.
// GÜVENLİK: next yalnız "/" ile başlayan site içi yol olabilir; "//kotu-site.com" veya
// "https://..." reddedilir (açık yönlendirme / open redirect açığı önlenir).
// BAĞLANTILAR: auth/AuthContext (useAuth, homePathFor), RegisterPage bağlantısı.
// =============================================================================
import { useState, type CSSProperties, type FormEvent } from 'react'
import { Link, Navigate, useNavigate, useSearchParams } from 'react-router'
import { ApiError } from '../../api/client'
import { homePathFor, useAuth } from '../../auth/AuthContext'
import { Button } from '../../components/Button'
import { ErrorNotice } from '../../components/ErrorNotice'
import { FormField } from '../../components/FormField'
import { LOBBY_IMAGE, photoUrl } from '../../media/images'

// Güvenli dönüş yolu: yalnız site içi mutlak yol kabul edilir.
export function safeNextPath(next: string | null): string | null {
  if (!next || !next.startsWith('/') || next.startsWith('//') || next.startsWith('/\\')) return null
  return next
}

export function LoginPage() {
  const { user, login } = useAuth()
  const navigate = useNavigate()
  const [params] = useSearchParams()
  const next = safeNextPath(params.get('next'))

  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [submitting, setSubmitting] = useState(false)
  const [error, setError] = useState<ApiError | null>(null)

  // Zaten giriş yapmış kullanıcı giriş formunu görmez.
  if (user) return <Navigate to={next ?? homePathFor(user)} replace />

  async function handleSubmit(event: FormEvent) {
    event.preventDefault()
    setSubmitting(true)
    setError(null)
    try {
      // E-posta backend'de de küçük harfe çevrilip kırpılır (AuthService.normalizeEmail);
      // burada trim, kopyala-yapıştırdaki boşluklar için.
      const loggedIn = await login({ email: email.trim(), password })
      navigate(next ?? homePathFor(loggedIn), { replace: true })
    } catch (err) {
      setError(err instanceof ApiError ? err : new ApiError(0, 'UNKNOWN', 'Beklenmeyen bir hata oluştu.'))
    } finally {
      setSubmitting(false)
    }
  }

  return (
    // Arka plan: lobi fotoğrafı CSS değişkeni olarak verilir (--auth-bg); styles/pages.css
    // ".auth-page" fotoğrafı koyu degradeyle kaplar, form kartı üstünde "cam" görünümde durur.
    // Fotoğraf inmezse yalnız degrade kalır; form her durumda okunur (modern arayüz, 17 Ara).
    <section className="auth-page full-bleed" style={{ '--auth-bg': `url(${photoUrl(LOBBY_IMAGE, 1600)})` } as CSSProperties}>
      <div className="card auth-card">
        <h1>Giriş yap</h1>
        <p className="muted">Misafir, resepsiyon ve yönetici hesapları aynı formdan giriş yapar; ekranlar role göre açılır.</p>
        <form onSubmit={handleSubmit} noValidate className="stack">
          {/* autoComplete değerleri tarayıcının parola yöneticisinin doğru alanı doldurmasını sağlar. */}
          <FormField label="E-posta" type="email" autoComplete="email" required value={email}
                     onChange={(e) => setEmail(e.target.value)} error={error?.fieldMessage('email')} />
          <FormField label="Parola" type="password" autoComplete="current-password" required value={password}
                     onChange={(e) => setPassword(e.target.value)} error={error?.fieldMessage('password')} />
          {/* Alan hatası dışındaki hatalar (401 hatalı bilgi, ağ hatası) form üstünde kutu olarak. */}
          {error && error.fieldErrors.length === 0 && (
            <ErrorNotice error={error} title={error.status === 401 ? 'Giriş başarısız' : undefined} />
          )}
          <Button type="submit" loading={submitting} disabled={!email || !password}>Giriş yap</Button>
        </form>
        <p className="auth-card__switch">Hesabınız yok mu? <Link to="/register">Kayıt olun</Link></p>
      </div>
    </section>
  )
}
