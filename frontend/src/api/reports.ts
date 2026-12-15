// =============================================================================
// api/reports.ts — yönetici raporları (controller/AdminReportController.java)
// -----------------------------------------------------------------------------
// GET /admin/reports/period?hotelId=&fromDate=&toDate=
//     -> usp_report_period (V009): tek çağrıda 3 sonuç kümesi (özet, oda tipine göre
//        tahsilat, en çok satan hizmetler). Bitiş günü HARİÇTİR: [fromDate, toDate).
//        En fazla 366 gün (ReportService.MAX_DAYS), aşılırsa 400 INVALID_DATE_RANGE.
// GET /admin/reports/monthly?hotelId=&year=
//     -> yılın 12 ayı için aynı özet (grafik verisi). year 2025–2031.
// hotelId boş = dört otelin toplamı. Yalnız ADMIN (SecurityConfig /api/v1/admin/**).
// Tüm sayılar veritabanında hesaplanır; ekran hesaplama yapmaz, yalnız gösterir.
// =============================================================================
import { api } from './client'

// fn_report_period özeti. Yüzde ve para alanları string ("78.45", "125000.00").
export interface ReportSummary {
  capacityRoomNights: number       // satılabilir oda-gece (açık oda sayısı x gece)
  occupiedRoomNights: number       // gerçekten dolu oda-gece
  occupancyRatePercent: string     // dolu / kapasite x 100
  netCollectedAmount: string       // dönemde kasaya giren net para (tahsilat - iade)
  stayRevenueAmount: string        // dönemde check-out olan konaklamaların hesap toplamı
  reservationCount: number
  cancellationCount: number
  noShowCount: number
  cancellationRatePercent: string
}

export interface RoomTypeCollection {
  hotelId: number
  roomTypeId: number
  roomTypeCode: string
  roomTypeName: string
  netCollectedAmount: string
}

export interface TopService {
  hotelId: number
  serviceCode: string
  serviceName: string
  quantity: number
  totalAmount: string
}

export interface PeriodReport {
  hotelId: number | null
  fromDate: string
  toDate: string
  summary: ReportSummary
  roomTypeRevenue: RoomTypeCollection[]
  topServices: TopService[]
}

export interface MonthlyReport {
  hotelId: number | null
  year: number
  month: number
  summary: ReportSummary
}

export const fetchPeriodReport = (hotelId: number | undefined, fromDate: string, toDate: string, signal?: AbortSignal) =>
  api.get<PeriodReport>('/admin/reports/period', { hotelId, fromDate, toDate }, signal)

export const fetchMonthlyReport = (hotelId: number | undefined, year: number, signal?: AbortSignal) =>
  api.get<MonthlyReport[]>('/admin/reports/monthly', { hotelId, year }, signal)
