// =============================================================================
// api/reception.ts — resepsiyon uç noktaları (ReceptionController, CleaningController)
// -----------------------------------------------------------------------------
// Tüm adresler /api/v1/reception altında; backend SecurityConfig yalnız RECEPTION ve ADMIN
// rolüne açar (misafir token'ı 403). OTEL KAPSAMI (ReceptionService.resolveHotel):
//   - RECEPTION: hotelId gönderilmez, token'daki kendi oteli kullanılır; başka otel -> 403.
//   - ADMIN    : hotelId ZORUNLU (hangi otelin panosuna baktığını söyler), yoksa 400.
// Bu yüzden liste fonksiyonları isteğe bağlı hotelId alır; ReceptionLayout doğru değeri verir.
// Tipler backend'deki dto/ReceptionDtos.java ve dto/CleaningDtos.java ile birebir.
// =============================================================================
import { api } from './client'
import type { NightPrice, PageResponse, ReservationStatus, ReservationSummary } from './types'

// ---- Tipler -------------------------------------------------------------------

// vw_today_arrivals_departures (V009): bugün giriş (ARRIVAL) veya çıkış (DEPARTURE) olan rezervasyonlar.
export interface ReceptionEvent {
  hotelId: number
  reservationId: number
  reservationCode: string
  roomNumber: string
  bookerName: string
  eventType: 'ARRIVAL' | 'DEPARTURE'
  plannedAt: string
  reservationStatus: ReservationStatus
}

// rooms.status (V001 CHECK). Durumu yalnız trigger'lar değiştirir (check-in, check-out, temizlik).
export type RoomStatus = 'AVAILABLE' | 'OCCUPIED' | 'CLEANING' | 'MAINTENANCE'

// Oda panosu satırı (vw_room_operational_status, V009): açık temizlik işi varsa id'si ve durumu.
export interface RoomBoardItem {
  roomId: number
  roomNumber: string
  floorNumber: number
  roomTypeName: string
  status: RoomStatus
  lastCleanedAt: string | null
  openCleaningTaskId: number | null
  openCleaningStatus: string | null
  assignedStaffId: number | null
}

// stays tablosu: check-in ile açılan konaklama kaydı. actualCheckOutAt null = hâlâ otelde.
export interface Stay {
  id: number
  reservationId: number
  hotelId: number
  roomNumber: string
  actualCheckInAt: string
  actualCheckOutAt: string | null
}

// stay_services satırı. status VOID = iptal edilmiş (silinmez, gerekçeyle işaretlenir).
export interface StayService {
  id: number
  stayId: number
  extraServiceId: number
  serviceName: string
  quantity: number
  unitPrice: string
  lineTotal: string
  status: 'ACTIVE' | 'VOID'
  servedAt: string
}

// Hesaptaki ödeme hareketi: CHARGE tahsilat, REFUND iade.
export interface BillPayment {
  id: number
  operationType: 'ROOM_PAYMENT' | 'CHECKOUT' | 'CANCELLATION'
  entryType: 'CHARGE' | 'REFUND'
  methodCode: string
  amount: string
  createdAt: string
}

// Ek ücret/indirim (ör. LATE_CHECKOUT geç çıkış ücreti).
export interface BillAdjustment {
  code: string
  description: string
  amount: string
}

// fn_stay_bill (V008): tüm toplamlar veritabanında hesaplanır; ekran yalnız gösterir.
// balanceAmount = totalAmount - netPaidAmount: check-out'ta tahsil edilmesi gereken tutar.
export interface Bill {
  stayId: number
  reservationId: number
  roomAmount: string
  servicesAmount: string
  adjustmentsAmount: string
  totalAmount: string
  chargedAmount: string
  refundedAmount: string
  netPaidAmount: string
  balanceAmount: string
  nights: NightPrice[]
  services: StayService[]
  adjustments: BillAdjustment[]
  payments: BillPayment[]
}

export interface CheckoutResult {
  stayId: number
  reservationId: number
  reservationStatus: ReservationStatus
  roomStatus: RoomStatus
  actualCheckOutAt: string
  bill: Bill
  isDemo: boolean
}

// Hizmet ekleme formu seçeneği (extra_services, otel bazlı fiyat).
export interface ExtraServiceOption {
  id: number
  code: string
  name: string
  unitPrice: string
}

// cleaning_tasks (V008): check-out trigger'ı açar. version = row_version (iyimser kilit).
export type CleaningStatus = 'PENDING' | 'IN_PROGRESS' | 'DONE'
export interface CleaningTask {
  id: number
  hotelId: number
  roomId: number
  roomNumber: string
  assignedStaffId: number | null
  assignedStaffName: string | null
  status: CleaningStatus
  notes: string | null
  createdAt: string
  startedAt: string | null
  completedAt: string | null
  version: string
}

export interface Housekeeper {
  id: number
  fullName: string
}

// ---- Uç noktalar ----------------------------------------------------------------

export const fetchEvents = (hotelId: number | undefined, signal?: AbortSignal) =>
  api.get<ReceptionEvent[]>('/reception/events', { hotelId }, signal)

export const fetchRooms = (hotelId: number | undefined, signal?: AbortSignal) =>
  api.get<RoomBoardItem[]>('/reception/rooms', { hotelId }, signal)

export const fetchExtraServices = (hotelId: number | undefined, signal?: AbortSignal) =>
  api.get<ExtraServiceOption[]>('/reception/extra-services', { hotelId }, signal)

// Rezervasyon arama: kod (parça eşleşme), durum, giriş tarihi aralığı; sayfalı.
export interface ReceptionSearch {
  hotelId?: number
  code?: string
  status?: ReservationStatus | ''
  fromDate?: string
  toDate?: string
  page: number
  size: number
}
export const searchReservations = (q: ReceptionSearch, signal?: AbortSignal) =>
  api.get<PageResponse<ReservationSummary>>('/reception/reservations', { ...q }, signal)

// Rezervasyonun konaklaması (check-in yapılmadıysa 404).
export const fetchStayForReservation = (reservationId: number, signal?: AbortSignal) =>
  api.get<Stay>(`/reception/reservations/${reservationId}/stay`, undefined, signal)

// usp_check_in (V007): oda atar, stays satırı açar; trigger odayı OCCUPIED yapar.
export const checkIn = (reservationId: number) =>
  api.post<Stay>(`/reception/reservations/${reservationId}/check-in`)

// usp_mark_no_show (V006): giriş gününün ertesi 14.00'ten sonra, gerekçeyle.
export const markNoShow = (reservationId: number, reason: string) =>
  api.post<unknown>(`/reception/reservations/${reservationId}/no-show`, { reason })

export const addStayService = (stayId: number, extraServiceId: number, quantity: number) =>
  api.post<StayService>(`/reception/stays/${stayId}/services`, { extraServiceId, quantity })

export const voidStayService = (stayServiceId: number, reason: string) =>
  api.post<StayService>(`/reception/stay-services/${stayServiceId}/void`, { reason })

export const fetchBill = (stayId: number, signal?: AbortSignal) =>
  api.get<Bill>(`/reception/stays/${stayId}/bill`, undefined, signal)

// usp_check_out (V008): geç çıkış ücreti + bakiye tahsilatı + COMPLETED; trigger odayı
// CLEANING yapar ve temizlik işi açar. parts toplamı kalan bakiyeye eşit olmalı (51004).
export const checkOut = (stayId: number, lateCheckout: boolean, idempotencyKey: string,
                         parts: { methodCode: string; amount: string }[]) =>
  api.post<CheckoutResult>(`/reception/stays/${stayId}/check-out`, { lateCheckout, idempotencyKey, parts })

export const fetchCleaningTasks = (hotelId: number | undefined, status: CleaningStatus | undefined, signal?: AbortSignal) =>
  api.get<CleaningTask[]>('/reception/cleaning-tasks', { hotelId, status }, signal)

export const fetchHousekeepers = (hotelId: number | undefined, signal?: AbortSignal) =>
  api.get<Housekeeper[]>('/reception/housekeepers', { hotelId }, signal)

// PENDING -> IN_PROGRESS (kat görevlisi atanır). version eşleşmezse 409 VERSION_CONFLICT.
export const startCleaning = (taskId: number, assignedStaffId: number, version: string) =>
  api.post<CleaningTask>(`/reception/cleaning-tasks/${taskId}/start`, { assignedStaffId, version })

// IN_PROGRESS -> DONE; V008 trigger'ı odayı AVAILABLE yapar.
export const completeCleaning = (taskId: number, version: string, notes?: string) =>
  api.post<CleaningTask>(`/reception/cleaning-tasks/${taskId}/complete`, { version, notes: notes || null })
