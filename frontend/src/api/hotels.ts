// =============================================================================
// api/hotels.ts — herkese açık katalog uç noktaları (controller/CatalogController.java)
// -----------------------------------------------------------------------------
// Bu uç noktalar token istemez (SecurityConfig'te permitAll); ziyaretçi giriş yapmadan
// otelleri, oda tiplerini ve müsaitliği görebilir. Veriler katalog tabloları, usp_find_available_rooms
// prosedürü ve fn_night_prices fonksiyonundan gelir (database/migrations V005).
// BAĞLANTI: pages/public/HomePage, HotelPage, AvailabilityPage.
// =============================================================================
import { api } from './client'
import type { AvailabilityResponse, HotelDetail, HotelSummary, RoomTypeResponse } from './types'

// GET /hotels: aktif oteller (4 otel: İstanbul, Kapadokya, Antalya, İzmir seed'i).
export function fetchHotels(signal?: AbortSignal): Promise<HotelSummary[]> {
  return api.get<HotelSummary[]>('/hotels', undefined, signal)
}

// GET /hotels/{id}: ayrıntı + olanaklar. Pasif/olmayan otel 404 döner.
export function fetchHotel(id: number, signal?: AbortSignal): Promise<HotelDetail> {
  return api.get<HotelDetail>(`/hotels/${id}`, undefined, signal)
}

// GET /hotels/{id}/room-types: otelin aktif oda tipleri ve taban fiyatları.
export function fetchRoomTypes(hotelId: number, signal?: AbortSignal): Promise<RoomTypeResponse[]> {
  return api.get<RoomTypeResponse[]>(`/hotels/${hotelId}/room-types`, undefined, signal)
}

// Müsaitlik arama parametreleri. Tarihler "YYYY-MM-DD"; partySize 1–10 (backend @Min/@Max).
export interface AvailabilityQuery {
  hotelId: number
  checkInDate: string
  checkOutDate: string
  partySize: number
  roomTypeId?: number
}

// GET /availability: tarih aralığında boş oda sayısı ve gece gece fiyat.
export function searchAvailability(query: AvailabilityQuery, signal?: AbortSignal): Promise<AvailabilityResponse> {
  return api.get<AvailabilityResponse>('/availability', { ...query }, signal)
}
