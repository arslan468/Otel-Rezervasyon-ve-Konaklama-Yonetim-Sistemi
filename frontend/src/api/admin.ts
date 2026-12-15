// =============================================================================
// api/admin.ts — yönetici tanım ekranlarının uç noktaları
// (controller/AdminCatalogController.java, controller/AdminStaffController.java)
// -----------------------------------------------------------------------------
// KURALLAR (backend'de uygulanır, ekran bunlara göre davranır):
//   - Silme yok, pasifleştirme var (isActive=false). Geçmiş rezervasyon ve raporlar bu
//     kayıtlara FK ile bağlı; silmek geçmişi bozar.
//   - İYİMSER KİLİT: Her kayıt "version" (row_version, hex metin) taşır. PUT isteğinde okunan
//     version geri gönderilir; arada başkası kaydettiyse backend 409 VERSION_CONFLICT döner.
//   - POST 201 + yeni kayıt döner; PUT güncel kaydı (yeni version ile) döner.
//   - Tutarlar (basePrice, nightlyPrice, unitPrice) "1250.00" biçiminde metin gönderilir,
//     backend BigDecimal'e çevirir (@DecimalMin 0.01, en fazla 2 ondalık).
// İşlem geçmişi (audit_log) rezervasyon ve ödeme tablolarını izler (V004 tr_reservations_audit,
// tr_payments_audit); katalog ve personel tabloları bu kapsamda değildir.
// =============================================================================
import { api } from './client'
import type { PageResponse } from './types'
import type { RoomStatus } from './reception'

// ---- Otel -----------------------------------------------------------------------
export interface AdminHotel {
  id: number; code: string; name: string; city: string; address: string; phone: string
  contactEmail: string; description: string; isActive: boolean; version: string
}
export type HotelInput = Omit<AdminHotel, 'id' | 'version'> & { version?: string }

export const fetchAdminHotels = (signal?: AbortSignal) => api.get<AdminHotel[]>('/admin/hotels', undefined, signal)
export const createHotel = (r: HotelInput) => api.post<AdminHotel>('/admin/hotels', r)
export const updateHotel = (id: number, r: HotelInput) => api.put<AdminHotel>(`/admin/hotels/${id}`, r)

// ---- Oda tipi (code yalnız STANDARD | DELUXE | SUITE; V001 CHECK) ------------------
export interface AdminRoomType {
  id: number; hotelId: number; code: string; name: string; capacity: number; description: string
  basePrice: string; isActive: boolean; version: string
}
export interface RoomTypeInput {
  hotelId: number; code: string; name: string; capacity: number; description: string
  basePrice: string; isActive: boolean; version?: string
}
export const fetchAdminRoomTypes = (hotelId: number, signal?: AbortSignal) =>
  api.get<AdminRoomType[]>(`/admin/hotels/${hotelId}/room-types`, undefined, signal)
export const createRoomType = (r: RoomTypeInput) => api.post<AdminRoomType>('/admin/room-types', r)
export const updateRoomType = (id: number, r: RoomTypeInput) => api.put<AdminRoomType>(`/admin/room-types/${id}`, r)

// ---- Oda --------------------------------------------------------------------------
export interface AdminRoom {
  id: number; hotelId: number; roomTypeId: number; roomTypeName: string; roomNumber: string
  floorNumber: number; openedOn: string; status: RoomStatus; isActive: boolean; version: string
}
export interface RoomInput {
  roomTypeId: number; roomNumber: string; floorNumber: number; openedOn: string; isActive: boolean; version?: string
}
export const fetchAdminRooms = (hotelId: number, signal?: AbortSignal) =>
  api.get<AdminRoom[]>(`/admin/hotels/${hotelId}/rooms`, undefined, signal)
export const createRoom = (r: RoomInput) => api.post<AdminRoom>('/admin/rooms', r)
export const updateRoom = (id: number, r: RoomInput) => api.put<AdminRoom>(`/admin/rooms/${id}`, r)
// Bakım aç/kapa: yalnız AVAILABLE <-> MAINTENANCE (diğer geçişler trigger'larda).
export const setRoomMaintenance = (id: number, maintenance: boolean, version: string) =>
  api.post<AdminRoom>(`/admin/rooms/${id}/maintenance`, { maintenance, version })

// ---- Sezon fiyatı (fn_night_prices bu tablodan okur; çakışan aktif dönem trigger'la engellenir) --
export interface SeasonPrice {
  id: number; roomTypeId: number; name: string; startDate: string; endDate: string
  nightlyPrice: string; isActive: boolean; version: string
}
export type SeasonPriceInput = Omit<SeasonPrice, 'id' | 'version'> & { version?: string }
export const fetchSeasonPrices = (roomTypeId: number, signal?: AbortSignal) =>
  api.get<SeasonPrice[]>(`/admin/room-types/${roomTypeId}/season-prices`, undefined, signal)
export const createSeasonPrice = (r: SeasonPriceInput) => api.post<SeasonPrice>('/admin/season-prices', r)
export const updateSeasonPrice = (id: number, r: SeasonPriceInput) => api.put<SeasonPrice>(`/admin/season-prices/${id}`, r)

// ---- Ek hizmet ------------------------------------------------------------------------
export interface AdminExtraService {
  id: number; hotelId: number; code: string; name: string; unitPrice: string; isActive: boolean; version: string
}
export type ExtraServiceInput = Omit<AdminExtraService, 'id' | 'version'> & { version?: string }
export const fetchAdminExtraServices = (hotelId: number, signal?: AbortSignal) =>
  api.get<AdminExtraService[]>(`/admin/hotels/${hotelId}/extra-services`, undefined, signal)
export const createExtraService = (r: ExtraServiceInput) => api.post<AdminExtraService>('/admin/extra-services', r)
export const updateExtraService = (id: number, r: ExtraServiceInput) => api.put<AdminExtraService>(`/admin/extra-services/${id}`, r)

// ---- Personel (staff) ve giriş hesabı (users) ------------------------------------------
// MANAGER (müdür) zincire bağlıdır, oteli boş olabilir; diğer görevlerde otel zorunlu.
export type JobTitle = 'RECEPTION' | 'HOUSEKEEPING' | 'MANAGER'
export interface Staff {
  id: number; hotelId: number | null; firstName: string; lastName: string; jobTitle: JobTitle
  phone: string | null; hireDate: string; isActive: boolean; version: string
  userId: number | null; accountEmail: string | null
}
export interface StaffInput {
  hotelId: number | null; firstName: string; lastName: string; jobTitle: JobTitle
  phone: string | null; hireDate: string; isActive: boolean; version?: string
}
export const fetchStaff = (hotelId: number | undefined, jobTitle: JobTitle | undefined, signal?: AbortSignal) =>
  api.get<Staff[]>('/admin/staff', { hotelId, jobTitle }, signal)
export const createStaff = (r: StaffInput) => api.post<Staff>('/admin/staff', r)
export const updateStaff = (id: number, r: StaffInput) => api.put<Staff>(`/admin/staff/${id}`, r)
// Hesap açma: rol görevden türetilir (RECEPTION -> RECEPTION, MANAGER -> ADMIN); kat görevlisine hesap yok.
export const createStaffAccount = (id: number, email: string, password: string) =>
  api.post<Staff>(`/admin/staff/${id}/account`, { email, password })

// ---- İşlem geçmişi (audit_log; yalnız trigger'lar yazar) ---------------------------------
export interface AuditLog {
  id: number; tableName: string; recordId: number; action: 'INSERT' | 'UPDATE' | 'DELETE'
  oldValues: string | null; newValues: string | null; actorUserId: number | null; actorEmail: string | null
  source: string; occurredAt: string
}
export interface AuditQuery {
  tableName?: string; recordId?: number; actorUserId?: number; fromDate?: string; toDate?: string
  page: number; size: number
}
export const fetchAuditLogs = (q: AuditQuery, signal?: AbortSignal) =>
  api.get<PageResponse<AuditLog>>('/admin/audit-logs', { ...q }, signal)
