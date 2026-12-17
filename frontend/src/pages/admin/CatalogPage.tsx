// =============================================================================
// pages/admin/CatalogPage.tsx — otel kataloğu yönetimi
// -----------------------------------------------------------------------------
// NE YAPAR? Bir otel seçilir; altında dört bölüm sekme olarak açılır:
//   Otel bilgisi  : PUT /admin/hotels/{id}  (yeni otel: POST /admin/hotels)
//   Oda tipleri   : liste + ekle/düzenle; her tipin sezon fiyatları (SeasonPrices)
//   Odalar        : liste + ekle/düzenle + bakım aç/kapa
//   Ek hizmetler  : liste + ekle/düzenle
// Satıştan kaldırmanın olağan yolu "Aktif" kutusudur (pasifleştirme). Ayrıca oda tipi,
// sezon, oda ve ek hizmet satırlarında "Sil" düğmesi var (DeleteButton, iki adımlı onay):
// kayıt hiç kullanılmadıysa gerçekten silinir (DELETE -> 204); rezervasyon/konaklamada
// kullanıldıysa veritabanı FK'si engeller, backend 409 IN_USE döner ve mesaj bölümün
// üstünde görünür. Otel için "Sil" yok: otel tüm kataloğun kökü, yalnız pasifleştirilir.
// Güncellemede ve silmede okunan version gönderilir; arada başkası kaydettiyse 409.
// Benzersizlik (otel kodu, oda numarası, hizmet kodu) veritabanı UNIQUE kısıtlarıyla
// korunur; ihlalde 409 DUPLICATE mesajı formda görünür.
// BAĞLANTILAR: api/admin.ts, components/RecordForm, useRecordEditor.
// =============================================================================
import { useState } from 'react'
import { formatDate, formatMoney, todayInIstanbul } from '../../api/format'
import {
  createExtraService, createHotel, createRoom, createRoomType, createSeasonPrice, deleteExtraService, deleteRoom,
  deleteRoomType, deleteSeasonPrice, fetchAdminExtraServices, fetchAdminHotels,
  fetchAdminRooms, fetchAdminRoomTypes, fetchSeasonPrices, setRoomMaintenance, updateExtraService, updateHotel, updateRoom,
  updateRoomType, updateSeasonPrice, type AdminExtraService, type AdminHotel, type AdminRoom, type AdminRoomType,
  type SeasonPrice,
} from '../../api/admin'
import { ApiError } from '../../api/client'
import { useApi } from '../../api/useApi'
import { Button } from '../../components/Button'
import { DeleteButton } from '../../components/DeleteButton'
import { EmptyState } from '../../components/EmptyState'
import { ErrorNotice } from '../../components/ErrorNotice'
import { LoadingState } from '../../components/LoadingState'
import { RecordForm, type FieldDef } from '../../components/RecordForm'
import { ROOM_STATUS_LABELS } from '../reception/RoomsPage'
import { bool, num, str, useRecordEditor } from './useRecordEditor'

type Section = 'hotel' | 'roomTypes' | 'rooms' | 'services'
const SECTIONS: { value: Section; label: string }[] = [
  { value: 'hotel', label: 'Otel bilgisi' }, { value: 'roomTypes', label: 'Oda tipleri ve sezon fiyatları' },
  { value: 'rooms', label: 'Odalar' }, { value: 'services', label: 'Ek hizmetler' },
]

// Aktif/pasif rozeti (kullanılmış kayıtlar silinemez, pasifleştirilir).
const ActiveBadge = ({ active }: { active: boolean }) =>
  <span className={`badge ${active ? 'badge--confirmed' : 'badge--cancelled'}`}>{active ? 'Aktif' : 'Pasif'}</span>

export function CatalogPage() {
  const hotels = useApi((signal) => fetchAdminHotels(signal), [])
  const [hotelId, setHotelId] = useState<number | null>(null)
  const [section, setSection] = useState<Section>('hotel')

  // Otel formu (yeni veya mevcut). Seçili otel güncellenince liste yeniden çekilir.
  const hotelEditor = useRecordEditor<AdminHotel>((h) => ({
    code: h?.code ?? '', name: h?.name ?? '', city: h?.city ?? '', address: h?.address ?? '', phone: h?.phone ?? '',
    contactEmail: h?.contactEmail ?? '', description: h?.description ?? '', isActive: h?.isActive ?? true,
  }), hotels.reload)

  if (hotels.state.status === 'loading') return <LoadingState label="Oteller yükleniyor…" />
  if (hotels.state.status === 'error') return <ErrorNotice error={hotels.state.error} onRetry={hotels.reload} />
  const list = hotels.state.data
  const selected = list.find((h) => h.id === hotelId) ?? list[0] ?? null

  const hotelFields: FieldDef[] = [
    // Kodlar kayıt açıldıktan sonra ekranda kilitlenir: kod kalıcı tanıtıcıdır (raporlarda,
    // seed betiklerinde koda göre eşleşme yapılır); değişirse eski çıktılarla bağ kopar.
    { name: 'code', label: 'Kod', maxLength: 10, hint: '2–10 büyük harf/rakam, ör. IST', disabled: hotelEditor.editing?.record !== null },
    { name: 'name', label: 'Ad', maxLength: 120 }, { name: 'city', label: 'Şehir', maxLength: 60 },
    { name: 'address', label: 'Adres', maxLength: 300 }, { name: 'phone', label: 'Telefon', maxLength: 25 },
    { name: 'contactEmail', label: 'E-posta', type: 'email', maxLength: 254 },
    { name: 'description', label: 'Açıklama', type: 'textarea', maxLength: 2000 },
    { name: 'isActive', label: 'Aktif (satışta)', type: 'checkbox' },
  ]

  return (
    <div className="stack">
      <div className="inline-form">
        <label className="visually-hidden" htmlFor="catalog-hotel">Otel</label>
        <select id="catalog-hotel" className="field__input" value={selected?.id ?? ''} onChange={(e) => setHotelId(Number(e.target.value))}>
          {list.map((h) => <option key={h.id} value={h.id}>{h.name}{h.isActive ? '' : ' (pasif)'}</option>)}
        </select>
        <Button variant="secondary" onClick={() => hotelEditor.open(null)}>Yeni otel</Button>
      </div>

      {hotelEditor.editing && (
        <RecordForm title={hotelEditor.editing.record ? `${hotelEditor.editing.record.name} düzenle` : 'Yeni otel'}
          fields={hotelFields} values={hotelEditor.editing.values} onChange={hotelEditor.setValues}
          saving={hotelEditor.saving} error={hotelEditor.error} onCancel={hotelEditor.close}
          onSubmit={() => hotelEditor.save((rec, v) => {
            const body = {
              code: str(v, 'code').toUpperCase(), name: str(v, 'name'), city: str(v, 'city'), address: str(v, 'address'),
              phone: str(v, 'phone'), contactEmail: str(v, 'contactEmail'), description: str(v, 'description'), isActive: bool(v, 'isActive'),
            }
            return rec ? updateHotel(rec.id, { ...body, version: rec.version }) : createHotel(body)
          })} />
      )}

      {!selected ? <EmptyState title="Henüz otel yok" /> : (
        <>
          <div className="tabs" role="tablist" aria-label="Katalog bölümleri">
            {SECTIONS.map((s) => (
              <button key={s.value} type="button" role="tab" aria-selected={s.value === section}
                      className={`tabs__tab${s.value === section ? ' tabs__tab--active' : ''}`} onClick={() => setSection(s.value)}>
                {s.label}
              </button>
            ))}
          </div>
          {section === 'hotel' && (
            <section className="card">
              <div className="section-header">
                <h3>{selected.name} <ActiveBadge active={selected.isActive} /></h3>
                <Button variant="secondary" onClick={() => hotelEditor.open(selected)}>Düzenle</Button>
              </div>
              <dl className="facts">
                <dt>Kod</dt><dd>{selected.code}</dd><dt>Şehir</dt><dd>{selected.city}</dd>
                <dt>Adres</dt><dd>{selected.address}</dd><dt>Telefon</dt><dd>{selected.phone}</dd>
                <dt>E-posta</dt><dd>{selected.contactEmail}</dd>
              </dl>
            </section>
          )}
          {/* key={selected.id}: otel değişince bölüm durumu (açık form vb.) sıfırlansın. */}
          {section === 'roomTypes' && <RoomTypesSection key={selected.id} hotelId={selected.id} />}
          {section === 'rooms' && <RoomsSection key={selected.id} hotelId={selected.id} />}
          {section === 'services' && <ServicesSection key={selected.id} hotelId={selected.id} />}
        </>
      )}
    </div>
  )
}

// -----------------------------------------------------------------------------
// Oda tipleri (+ seçili tipin sezon fiyatları)
// -----------------------------------------------------------------------------
function RoomTypesSection({ hotelId }: { hotelId: number }) {
  const { state, reload } = useApi((signal) => fetchAdminRoomTypes(hotelId, signal), [hotelId])
  const [seasonFor, setSeasonFor] = useState<AdminRoomType | null>(null)
  // Silme hatası (ör. 409 IN_USE: tipe bağlı oda varsa). Tablonun üstünde gösterilir.
  const [deleteError, setDeleteError] = useState<ApiError | null>(null)
  const editor = useRecordEditor<AdminRoomType>((t) => ({
    code: t?.code ?? 'STANDARD', name: t?.name ?? '', capacity: String(t?.capacity ?? 2), description: t?.description ?? '',
    basePrice: t?.basePrice ?? '', isActive: t?.isActive ?? true,
  }), reload)

  if (state.status === 'loading') return <LoadingState />
  if (state.status === 'error') return <ErrorNotice error={state.error} onRetry={reload} />

  const fields: FieldDef[] = [
    // Kod listesi V001 CHECK kısıtı ile aynı; her otelde her tipten en fazla bir tane (UNIQUE).
    { name: 'code', label: 'Tip kodu', type: 'select', disabled: editor.editing?.record !== null,
      options: [{ value: 'STANDARD', label: 'Standart' }, { value: 'DELUXE', label: 'Deluxe' }, { value: 'SUITE', label: 'Suit' }] },
    { name: 'name', label: 'Ad', maxLength: 80 }, { name: 'capacity', label: 'Kapasite (kişi)', type: 'number' },
    { name: 'basePrice', label: 'Taban gecelik fiyat (₺)', type: 'money', hint: 'Sezon fiyatı olmayan geceler için' },
    { name: 'description', label: 'Açıklama', type: 'textarea', maxLength: 1000 },
    { name: 'isActive', label: 'Aktif (satışta)', type: 'checkbox' },
  ]

  return (
    <section className="stack">
      <div className="section-header">
        <h3>Oda tipleri</h3>
        <Button variant="secondary" onClick={() => editor.open(null)}>Yeni oda tipi</Button>
      </div>
      {editor.editing && (
        <RecordForm title={editor.editing.record ? `${editor.editing.record.name} düzenle` : 'Yeni oda tipi'} fields={fields}
          values={editor.editing.values} onChange={editor.setValues} saving={editor.saving} error={editor.error} onCancel={editor.close}
          onSubmit={() => editor.save((rec, v) => {
            const body = { hotelId, code: str(v, 'code'), name: str(v, 'name'), capacity: num(v, 'capacity'),
              description: str(v, 'description'), basePrice: str(v, 'basePrice').replace(',', '.'), isActive: bool(v, 'isActive') }
            return rec ? updateRoomType(rec.id, { ...body, version: rec.version }) : createRoomType(body)
          })} />
      )}
      {deleteError && <ErrorNotice error={deleteError} />}
      {state.data.length === 0 ? <EmptyState title="Bu otelde oda tipi yok" /> : (
        <div className="table-wrap">
          <table className="data-table">
            <thead><tr><th scope="col">Ad</th><th scope="col">Kod</th><th scope="col">Kapasite</th>
              <th scope="col" className="num">Taban fiyat</th><th scope="col">Durum</th><th scope="col"><span className="visually-hidden">İşlemler</span></th></tr></thead>
            <tbody>
              {state.data.map((t) => (
                <tr key={t.id}>
                  <td>{t.name}</td><td>{t.code}</td><td>{t.capacity}</td><td className="num">{formatMoney(t.basePrice)}</td>
                  <td><ActiveBadge active={t.isActive} /></td>
                  <td className="actions">
                    <Button variant="ghost" onClick={() => editor.open(t)}>Düzenle</Button>
                    <Button variant="ghost" onClick={() => setSeasonFor(t)}>Sezon fiyatları</Button>
                    {/* Silinen tipin sezon paneli açıksa kapatılır (artık var olmayan kaydı göstermesin). */}
                    <DeleteButton label={t.name} onDelete={() => deleteRoomType(t.id, t.version)} onError={setDeleteError}
                      onDeleted={() => { setDeleteError(null); if (seasonFor?.id === t.id) setSeasonFor(null); reload() }} />
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      {seasonFor && <SeasonPrices key={seasonFor.id} roomType={seasonFor} onClose={() => setSeasonFor(null)} />}
    </section>
  )
}

// Sezon fiyatları: [başlangıç, bitiş) aralığında taban fiyatın yerine geçer (fn_night_prices).
// Aynı oda tipinde iki AKTİF sezon çakışırsa tr_season_prices_validate (V004) reddeder -> hata mesajı.
function SeasonPrices({ roomType, onClose }: { roomType: AdminRoomType; onClose: () => void }) {
  const { state, reload } = useApi((signal) => fetchSeasonPrices(roomType.id, signal), [roomType.id])
  const editor = useRecordEditor<SeasonPrice>((p) => ({
    name: p?.name ?? '', startDate: p?.startDate ?? todayInIstanbul(), endDate: p?.endDate ?? '',
    nightlyPrice: p?.nightlyPrice ?? '', isActive: p?.isActive ?? true,
  }), reload)
  // Silme hatası: sezon bir rezervasyon gecesinde kullanıldıysa (reservation_nights FK) 409 IN_USE.
  const [deleteError, setDeleteError] = useState<ApiError | null>(null)
  const fields: FieldDef[] = [
    { name: 'name', label: 'Sezon adı', maxLength: 80, hint: 'ör. Yılbaşı 2026' },
    { name: 'startDate', label: 'Başlangıç', type: 'date' },
    { name: 'endDate', label: 'Bitiş (dahil değil)', type: 'date', hint: 'Bu gece sezon fiyatına dahil değildir' },
    { name: 'nightlyPrice', label: 'Gecelik fiyat (₺)', type: 'money' },
    { name: 'isActive', label: 'Aktif', type: 'checkbox' },
  ]

  return (
    <section className="card stack">
      <div className="section-header">
        <h3>{roomType.name}: sezon fiyatları</h3>
        <span className="inline-form">
          <Button variant="secondary" onClick={() => editor.open(null)}>Yeni sezon</Button>
          <Button variant="ghost" onClick={onClose}>Kapat</Button>
        </span>
      </div>
      {editor.editing && (
        <RecordForm title={editor.editing.record ? 'Sezonu düzenle' : 'Yeni sezon'} fields={fields} values={editor.editing.values}
          onChange={editor.setValues} saving={editor.saving} error={editor.error} onCancel={editor.close}
          onSubmit={() => editor.save((rec, v) => {
            const body = { roomTypeId: roomType.id, name: str(v, 'name'), startDate: str(v, 'startDate'), endDate: str(v, 'endDate'),
              nightlyPrice: str(v, 'nightlyPrice').replace(',', '.'), isActive: bool(v, 'isActive') }
            return rec ? updateSeasonPrice(rec.id, { ...body, version: rec.version }) : createSeasonPrice(body)
          })} />
      )}
      {deleteError && <ErrorNotice error={deleteError} />}
      {state.status === 'loading' && <LoadingState />}
      {state.status === 'error' && <ErrorNotice error={state.error} onRetry={reload} />}
      {state.status === 'success' && (state.data.length === 0
        ? <p className="muted">Sezon fiyatı yok; her gece taban fiyat ({formatMoney(roomType.basePrice)}) uygulanır.</p>
        : (
          <table className="data-table">
            <thead><tr><th scope="col">Sezon</th><th scope="col">Tarihler</th><th scope="col" className="num">Gecelik</th>
              <th scope="col">Durum</th><th scope="col"><span className="visually-hidden">İşlem</span></th></tr></thead>
            <tbody>
              {state.data.map((p) => (
                <tr key={p.id}>
                  <td>{p.name}</td><td>{formatDate(p.startDate)} – {formatDate(p.endDate)} (hariç)</td>
                  <td className="num">{formatMoney(p.nightlyPrice)}</td><td><ActiveBadge active={p.isActive} /></td>
                  <td className="actions">
                    <Button variant="ghost" onClick={() => editor.open(p)}>Düzenle</Button>
                    <DeleteButton label={p.name} onDelete={() => deleteSeasonPrice(p.id, p.version)} onError={setDeleteError}
                      onDeleted={() => { setDeleteError(null); reload() }} />
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        ))}
    </section>
  )
}

// -----------------------------------------------------------------------------
// Odalar (+ bakım aç/kapa)
// -----------------------------------------------------------------------------
function RoomsSection({ hotelId }: { hotelId: number }) {
  const rooms = useApi((signal) => fetchAdminRooms(hotelId, signal), [hotelId])
  const types = useApi((signal) => fetchAdminRoomTypes(hotelId, signal), [hotelId])
  const [busyId, setBusyId] = useState<number | null>(null)
  const [actionError, setActionError] = useState<ApiError | null>(null)
  const editor = useRecordEditor<AdminRoom>((r) => ({
    roomTypeId: String(r?.roomTypeId ?? (types.state.status === 'success' ? types.state.data[0]?.id ?? '' : '')),
    roomNumber: r?.roomNumber ?? '', floorNumber: String(r?.floorNumber ?? 1), openedOn: r?.openedOn ?? todayInIstanbul(),
    isActive: r?.isActive ?? true,
  }), rooms.reload)

  // Bakım: yalnız boş oda bakıma alınır, yalnız bakımdaki oda geri açılır (diğer durumlar trigger'ların).
  async function toggleMaintenance(room: AdminRoom) {
    setBusyId(room.id)
    setActionError(null)
    try {
      await setRoomMaintenance(room.id, room.status !== 'MAINTENANCE', room.version)
      rooms.reload()
    } catch (err) {
      setActionError(err instanceof ApiError ? err : new ApiError(0, 'UNKNOWN', 'Beklenmeyen bir hata oluştu.'))
    } finally {
      setBusyId(null)
    }
  }

  if (rooms.state.status === 'loading' || types.state.status === 'loading') return <LoadingState />
  if (rooms.state.status === 'error') return <ErrorNotice error={rooms.state.error} onRetry={rooms.reload} />
  if (types.state.status === 'error') return <ErrorNotice error={types.state.error} onRetry={types.reload} />

  const fields: FieldDef[] = [
    { name: 'roomTypeId', label: 'Oda tipi', type: 'select', options: types.state.data.map((t) => ({ value: String(t.id), label: t.name })) },
    { name: 'roomNumber', label: 'Oda numarası', maxLength: 10 }, { name: 'floorNumber', label: 'Kat', type: 'number' },
    // opened_on: doluluk raporunda kapasite bu tarihten itibaren sayılır (fn_report_period).
    { name: 'openedOn', label: 'Hizmete giriş tarihi', type: 'date', hint: 'Raporda kapasite bu tarihten sayılır' },
    { name: 'isActive', label: 'Aktif (satışta)', type: 'checkbox' },
  ]

  return (
    <section className="stack">
      <div className="section-header">
        <h3>Odalar ({rooms.state.data.length})</h3>
        <Button variant="secondary" onClick={() => editor.open(null)} disabled={types.state.data.length === 0}>Yeni oda</Button>
      </div>
      {editor.editing && (
        <RecordForm title={editor.editing.record ? `Oda ${editor.editing.record.roomNumber} düzenle` : 'Yeni oda'} fields={fields}
          values={editor.editing.values} onChange={editor.setValues} saving={editor.saving} error={editor.error} onCancel={editor.close}
          onSubmit={() => editor.save((rec, v) => {
            const body = { roomTypeId: num(v, 'roomTypeId'), roomNumber: str(v, 'roomNumber'), floorNumber: num(v, 'floorNumber'),
              openedOn: str(v, 'openedOn'), isActive: bool(v, 'isActive') }
            return rec ? updateRoom(rec.id, { ...body, version: rec.version }) : createRoom(body)
          })} />
      )}
      {actionError && <ErrorNotice error={actionError} />}
      {rooms.state.data.length === 0 ? <EmptyState title="Bu otelde oda yok" /> : (
        <div className="table-wrap">
          <table className="data-table">
            <thead><tr><th scope="col">Oda</th><th scope="col">Kat</th><th scope="col">Tip</th><th scope="col">Oda durumu</th>
              <th scope="col">Kayıt</th><th scope="col"><span className="visually-hidden">İşlemler</span></th></tr></thead>
            <tbody>
              {rooms.state.data.map((r) => (
                <tr key={r.id}>
                  <td>{r.roomNumber}</td><td>{r.floorNumber}</td><td>{r.roomTypeName}</td>
                  <td><span className={`room-chip room--${r.status.toLowerCase()}`}>{ROOM_STATUS_LABELS[r.status]}</span></td>
                  <td><ActiveBadge active={r.isActive} /></td>
                  <td className="actions">
                    <Button variant="ghost" onClick={() => editor.open(r)}>Düzenle</Button>
                    {(r.status === 'AVAILABLE' || r.status === 'MAINTENANCE') && (
                      <Button variant="ghost" loading={busyId === r.id} disabled={busyId !== null} onClick={() => toggleMaintenance(r)}>
                        {r.status === 'MAINTENANCE' ? 'Bakımı bitir' : 'Bakıma al'}
                      </Button>
                    )}
                    {/* Silme hatası da bakım hatasıyla aynı actionError alanında gösterilir. */}
                    <DeleteButton label={`Oda ${r.roomNumber}`} onDelete={() => deleteRoom(r.id, r.version)} onError={setActionError}
                      onDeleted={() => { setActionError(null); rooms.reload() }} />
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  )
}

// -----------------------------------------------------------------------------
// Ek hizmetler (fiyat değişikliği eski konaklamaları etkilemez: stay_services'e kopyalanır)
// -----------------------------------------------------------------------------
function ServicesSection({ hotelId }: { hotelId: number }) {
  const { state, reload } = useApi((signal) => fetchAdminExtraServices(hotelId, signal), [hotelId])
  const editor = useRecordEditor<AdminExtraService>((s) => ({
    code: s?.code ?? '', name: s?.name ?? '', unitPrice: s?.unitPrice ?? '', isActive: s?.isActive ?? true,
  }), reload)
  // Silme hatası: hizmet bir konaklamaya eklendiyse (stay_services FK) 409 IN_USE.
  const [deleteError, setDeleteError] = useState<ApiError | null>(null)
  const fields: FieldDef[] = [
    { name: 'code', label: 'Kod', maxLength: 30, hint: 'Büyük harf, rakam, _ (ör. SPA_60)', disabled: editor.editing?.record !== null },
    { name: 'name', label: 'Ad', maxLength: 80 }, { name: 'unitPrice', label: 'Birim fiyat (₺)', type: 'money' },
    { name: 'isActive', label: 'Aktif', type: 'checkbox' },
  ]

  if (state.status === 'loading') return <LoadingState />
  if (state.status === 'error') return <ErrorNotice error={state.error} onRetry={reload} />

  return (
    <section className="stack">
      <div className="section-header">
        <h3>Ek hizmetler</h3>
        <Button variant="secondary" onClick={() => editor.open(null)}>Yeni hizmet</Button>
      </div>
      {editor.editing && (
        <RecordForm title={editor.editing.record ? `${editor.editing.record.name} düzenle` : 'Yeni hizmet'} fields={fields}
          values={editor.editing.values} onChange={editor.setValues} saving={editor.saving} error={editor.error} onCancel={editor.close}
          onSubmit={() => editor.save((rec, v) => {
            const body = { hotelId, code: str(v, 'code').toUpperCase(), name: str(v, 'name'),
              unitPrice: str(v, 'unitPrice').replace(',', '.'), isActive: bool(v, 'isActive') }
            return rec ? updateExtraService(rec.id, { ...body, version: rec.version }) : createExtraService(body)
          })} />
      )}
      {deleteError && <ErrorNotice error={deleteError} />}
      {state.data.length === 0 ? <EmptyState title="Bu otelde ek hizmet yok" /> : (
        <div className="table-wrap">
          <table className="data-table">
            <thead><tr><th scope="col">Ad</th><th scope="col">Kod</th><th scope="col" className="num">Birim fiyat</th>
              <th scope="col">Durum</th><th scope="col"><span className="visually-hidden">İşlem</span></th></tr></thead>
            <tbody>
              {state.data.map((s) => (
                <tr key={s.id}>
                  <td>{s.name}</td><td>{s.code}</td><td className="num">{formatMoney(s.unitPrice)}</td>
                  <td><ActiveBadge active={s.isActive} /></td>
                  <td className="actions">
                    <Button variant="ghost" onClick={() => editor.open(s)}>Düzenle</Button>
                    <DeleteButton label={s.name} onDelete={() => deleteExtraService(s.id, s.version)} onError={setDeleteError}
                      onDeleted={() => { setDeleteError(null); reload() }} />
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  )
}
