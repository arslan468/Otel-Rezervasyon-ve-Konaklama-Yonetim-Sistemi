// =============================================================================
// pages/public/RegisterPage.tsx — misafir kayıt formu
// -----------------------------------------------------------------------------
// NE YAPAR? POST /auth/register ile yeni misafir hesabı açar. Backend tek transaction'da
// guests tablosuna kişi kaydını, user_accounts tablosuna GUEST rollü hesabı (BCrypt
// parola özetiyle) yazar ve doğrudan oturum açılmış JWT döner; kullanıcı ayrıca giriş yapmaz.
// ALANLAR (AuthDtos.RegisterRequest ile aynı):
//   ad, soyad, belge türü (TC kimlik / pasaport), belge ülkesi (2 harf, ör. TR),
//   belge numarası, doğum tarihi, telefon, e-posta, parola (10–72 karakter, Türkçe harf hariç).
// NEDEN BELGE BİLGİSİ? Konaklama yasal olarak kimlik bildirimi gerektirir; guests tablosunda
// (document_type, document_country, document_number) üçlüsü UNIQUE'tir, aynı kişi iki
// kez kaydedilemez.
// HATA GÖSTERİMİ:
//   400 VALIDATION_ERROR -> fieldErrors her alanın altına yazılır (FormField error).
//   409 (EMAIL_TAKEN / aynı belge) -> form üstünde açıklama kutusu.
// BAĞLANTILAR: auth/AuthProvider.register, LoginPage (safeNextPath), api/types RegisterRequest.
// =============================================================================
import { useState, type CSSProperties, type FormEvent } from 'react'
import { Link, Navigate, useNavigate, useSearchParams } from 'react-router'
import { ApiError } from '../../api/client'
import { todayInIstanbul } from '../../api/format'
import type { DocumentType, RegisterRequest } from '../../api/types'
import { homePathFor, useAuth } from '../../auth/AuthContext'
import { Button } from '../../components/Button'
import { ErrorNotice } from '../../components/ErrorNotice'
import { FormField } from '../../components/FormField'
import { safeNextPath } from './LoginPage'
import { LOBBY_IMAGE, photoUrl } from '../../media/images'

// Boş form; belge ülkesi en yaygın değer olan TR ile başlar.
const EMPTY_FORM: RegisterRequest = {
  firstName: '', lastName: '', documentType: 'NATIONAL_ID', documentCountry: 'TR', documentNumber: '',
  birthDate: '', phone: '', email: '', password: '',
}

// Backend'deki desenin aynısı: yalnız yazdırılabilir ASCII (boşluk..~), 10–72 karakter.
// 72 sınırı BCrypt'in özetlediği en uzun parola uzunluğudur; fazlası sessizce kesilirdi.
const PASSWORD_PATTERN = /^[\x20-\x7E]{10,72}$/

export function RegisterPage() {
  const { user, register } = useAuth()
  const navigate = useNavigate()
  const [params] = useSearchParams()
  const next = safeNextPath(params.get('next'))

  const [form, setForm] = useState<RegisterRequest>(EMPTY_FORM)
  const [passwordAgain, setPasswordAgain] = useState('')
  const [localErrors, setLocalErrors] = useState<Partial<Record<keyof RegisterRequest | 'passwordAgain', string>>>({})
  const [error, setError] = useState<ApiError | null>(null)
  const [submitting, setSubmitting] = useState(false)

  if (user) return <Navigate to={next ?? homePathFor(user)} replace />

  function update<K extends keyof RegisterRequest>(key: K, value: RegisterRequest[K]) {
    setForm((prev) => ({ ...prev, [key]: value }))
  }

  // İstemci tarafı ön kontrol: boş alan, parola kuralı ve parola tekrarı.
  // Diğer kurallar (e-posta biçimi, geçmiş tarih) backend'in @Valid doğrulamasına bırakılır.
  function validateLocally(): boolean {
    const errors: typeof localErrors = {}
    const required: (keyof RegisterRequest)[] = ['firstName', 'lastName', 'documentNumber', 'birthDate', 'phone', 'email']
    for (const key of required) if (!String(form[key]).trim()) errors[key] = 'Bu alan zorunludur.'
    if (!/^[A-Za-z]{2}$/.test(form.documentCountry)) errors.documentCountry = 'İki harfli ülke kodu girin (ör. TR).'
    if (!PASSWORD_PATTERN.test(form.password)) errors.password = 'Parola 10–72 karakter olmalı ve Türkçe harf içermemeli.'
    if (form.password !== passwordAgain) errors.passwordAgain = 'Parolalar eşleşmiyor.'
    setLocalErrors(errors)
    return Object.keys(errors).length === 0
  }

  async function handleSubmit(event: FormEvent) {
    event.preventDefault()
    setError(null)
    if (!validateLocally()) return
    setSubmitting(true)
    try {
      const created = await register({
        ...form,
        firstName: form.firstName.trim(),
        lastName: form.lastName.trim(),
        // Ülke kodu ISO 3166 biçiminde büyük harf saklanır (guests.document_country).
        documentCountry: form.documentCountry.toUpperCase(),
        documentNumber: form.documentNumber.trim(),
        phone: form.phone.trim(),
        email: form.email.trim(),
      })
      navigate(next ?? homePathFor(created), { replace: true })
    } catch (err) {
      setError(err instanceof ApiError ? err : new ApiError(0, 'UNKNOWN', 'Beklenmeyen bir hata oluştu.'))
    } finally {
      setSubmitting(false)
    }
  }

  // Bir alanın gösterilecek hatası: önce istemci, sonra backend alan hatası.
  const fieldError = (key: keyof RegisterRequest | 'passwordAgain') =>
    localErrors[key] ?? (key === 'passwordAgain' ? undefined : error?.fieldMessage(key))

  return (
    // Arka plan: lobi fotoğrafı CSS değişkeni olarak verilir (--auth-bg); styles/pages.css
    // ".auth-page" fotoğrafı koyu degradeyle kaplar, form kartı üstünde "cam" görünümde durur.
    // Fotoğraf inmezse yalnız degrade kalır; form her durumda okunur (modern arayüz, 17 Ara).
    <section className="auth-page full-bleed" style={{ '--auth-bg': `url(${photoUrl(LOBBY_IMAGE, 1600)})` } as CSSProperties}>
      <div className="card auth-card auth-card--wide">
        <h1>Kayıt ol</h1>
        <p className="muted">Kimlik bilgileriniz konaklama kaydı için gereklidir ve yalnızca otel personeli tarafından görülür.</p>
        <form onSubmit={handleSubmit} noValidate>
          <div className="form-grid">
            <FormField label="Ad" autoComplete="given-name" value={form.firstName}
                       onChange={(e) => update('firstName', e.target.value)} error={fieldError('firstName')} />
            <FormField label="Soyad" autoComplete="family-name" value={form.lastName}
                       onChange={(e) => update('lastName', e.target.value)} error={fieldError('lastName')} />
            <FormField
              label="Belge türü"
              error={fieldError('documentType')}
              render={(id, describedBy) => (
                <select id={id} className="field__input" aria-describedby={describedBy} value={form.documentType}
                        onChange={(e) => update('documentType', e.target.value as DocumentType)}>
                  <option value="NATIONAL_ID">T.C. kimlik kartı</option>
                  <option value="PASSPORT">Pasaport</option>
                </select>
              )}
            />
            <FormField label="Belge ülkesi" maxLength={2} value={form.documentCountry} hint="İki harf, ör. TR"
                       onChange={(e) => update('documentCountry', e.target.value)} error={fieldError('documentCountry')} />
            <FormField label="Belge numarası" value={form.documentNumber} maxLength={30}
                       onChange={(e) => update('documentNumber', e.target.value)} error={fieldError('documentNumber')} />
            {/* max=bugün: tarayıcı takviminde gelecek tarih seçilemez (backend @Past ile aynı kural). */}
            <FormField label="Doğum tarihi" type="date" max={todayInIstanbul()} autoComplete="bday" value={form.birthDate}
                       onChange={(e) => update('birthDate', e.target.value)} error={fieldError('birthDate')} />
            <FormField label="Telefon" type="tel" autoComplete="tel" value={form.phone} maxLength={25}
                       onChange={(e) => update('phone', e.target.value)} error={fieldError('phone')} />
            <FormField label="E-posta" type="email" autoComplete="email" value={form.email}
                       onChange={(e) => update('email', e.target.value)} error={fieldError('email')} />
            <FormField label="Parola" type="password" autoComplete="new-password" value={form.password}
                       hint="10–72 karakter; Türkçe harf (ç, ğ, ı, ö, ş, ü) kullanmayın."
                       onChange={(e) => update('password', e.target.value)} error={fieldError('password')} />
            <FormField label="Parola (tekrar)" type="password" autoComplete="new-password" value={passwordAgain}
                       onChange={(e) => setPasswordAgain(e.target.value)} error={fieldError('passwordAgain')} />
          </div>
          {/* 409 (e-posta veya belge zaten kayıtlı), ağ hatası gibi alana bağlı olmayan hatalar. */}
          {error && error.fieldErrors.length === 0 && (
            <ErrorNotice error={error} title={error.status === 409 ? 'Bu bilgilerle kayıtlı bir hesap var' : undefined} />
          )}
          <div className="form-actions">
            <Button type="submit" loading={submitting}>Hesap oluştur</Button>
            <span className="muted">Zaten hesabınız var mı? <Link to="/login">Giriş yapın</Link></span>
          </div>
        </form>
      </div>
    </section>
  )
}
