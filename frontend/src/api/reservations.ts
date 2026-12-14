// =============================================================================
// api/reservations.ts — misafir rezervasyon akışı (ReservationController, PaymentController)
// -----------------------------------------------------------------------------
// Akış: müsaitlik seçilir -> createReservation (30 dk'lık PENDING "hold", usp_create_reservation_hold)
// -> demoPayment (usp_pay_reservation, CONFIRMED) -> fetchMyReservations ile listelenir.
// İptal: cancelReservation (usp_cancel_reservation, iade kuralları prosedürde).
// idempotencyKey: aynı ödeme/iptal isteği iki kez gönderilirse (çift tıklama, ağ tekrar
// denemesi) backend ikinci kez para almaz; anahtar ekranda bir kez üretilip saklanır.
// Bu modülün ekranları Gün 14'te yazılır; tipler ve çağrılar altyapı olarak burada hazır.
// =============================================================================
import { api } from './client'
import type {
  CreateReservationRequest, DocumentType, PageResponse, PaymentMethod, ReservationResponse, ReservationStatus,
  ReservationSummary,
} from './types'

// POST /reservations -> 201 + ayrıntı (holdExpiresAt ile geri sayım gösterilir).
export function createReservation(request: CreateReservationRequest): Promise<ReservationResponse> {
  return api.post<ReservationResponse>('/reservations', request)
}

// GET /reservations/{id}: sahibi olmayan misafir 404 alır (varlığı bile sızdırılmaz).
export function fetchReservation(id: number, signal?: AbortSignal): Promise<ReservationResponse> {
  return api.get<ReservationResponse>(`/reservations/${id}`, undefined, signal)
}

// /me/reservations kapsamı: ACTIVE (gelecek/süren), PAST (geçmiş), ALL.
export type ReservationScope = 'ACTIVE' | 'PAST' | 'ALL'

export function fetchMyReservations(scope: ReservationScope, page = 0, size = 20,
                                    signal?: AbortSignal): Promise<PageResponse<ReservationSummary>> {
  return api.get<PageResponse<ReservationSummary>>('/me/reservations', { scope, page, size }, signal)
}

// GET /payment-methods: demo ödeme ekranındaki yöntem listesi.
export function fetchPaymentMethods(signal?: AbortSignal): Promise<PaymentMethod[]> {
  return api.get<PaymentMethod[]>('/payment-methods', undefined, signal)
}

// Ödeme parçası: tutar backend'e string olarak gider ("1250.00"), BigDecimal'e çevrilir.
export interface PaymentPartInput {
  methodCode: string
  amount: string
}

export interface PaymentResult {
  reservationId: number
  status: ReservationStatus
  operationId: number | null
  paidAmount: string
  netPaidAmount: string
  confirmedAt: string | null
  isDemo: boolean
}

export function demoPayment(id: number, idempotencyKey: string, parts: PaymentPartInput[]): Promise<PaymentResult> {
  return api.post<PaymentResult>(`/reservations/${id}/demo-payment`, { idempotencyKey, parts })
}

export interface CancellationResult {
  reservationId: number
  status: ReservationStatus
  refundAmount: string
  netPaidAmount: string
  isDemo: boolean
}

export function cancelReservation(id: number, idempotencyKey: string, reason: string): Promise<CancellationResult> {
  return api.post<CancellationResult>(`/reservations/${id}/cancel`, { reason, idempotencyKey })
}

// ---- Konaklayan kişiler (14. gün) -------------------------------------------------
// PUT /reservations/{id}/occupants: listenin TAMAMI gönderilir, eskisinin yerine geçer
// (OccupantController, OccupantService). Belgeyle bulunan misafir kaydı kullanılır,
// yoksa yeni misafir kaydı açılır. Kişi sayısı rezervasyondaki partySize'ı aşamaz.
export interface OccupantInput {
  firstName: string
  lastName: string
  documentType: DocumentType
  documentCountry: string
  documentNumber: string
  birthDate: string
  phone?: string | null
  email?: string | null
}

export function replaceOccupants(id: number, occupants: OccupantInput[]): Promise<ReservationResponse> {
  return api.put<ReservationResponse>(`/reservations/${id}/occupants`, { occupants })
}
