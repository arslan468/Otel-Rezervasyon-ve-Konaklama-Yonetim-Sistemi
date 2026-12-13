// =============================================================================
// api/auth.ts — kimlik doğrulama uç noktaları (controller/AuthController.java)
// -----------------------------------------------------------------------------
// POST /auth/login    : e-posta + parola -> JWT + kullanıcı özeti (BCrypt karşılaştırması backend'de)
// POST /auth/register : yeni MİSAFİR hesabı (guests + user_accounts satırı) -> JWT
// GET  /auth/me       : token'daki kullanıcının güncel bilgisi (sayfa yenilenince oturumu doğrular)
// Personel hesapları buradan açılamaz; yönetici /admin/staff/{id}/account ile açar.
// BAĞLANTI: auth/AuthProvider.tsx bu fonksiyonları çağırır.
// =============================================================================
import { api } from './client'
import type { AuthResponse, LoginRequest, RegisterRequest, UserSummary } from './types'

export function login(request: LoginRequest): Promise<AuthResponse> {
  return api.post<AuthResponse>('/auth/login', request)
}

export function register(request: RegisterRequest): Promise<AuthResponse> {
  return api.post<AuthResponse>('/auth/register', request)
}

export function fetchMe(signal?: AbortSignal): Promise<UserSummary> {
  return api.get<UserSummary>('/auth/me', undefined, signal)
}
