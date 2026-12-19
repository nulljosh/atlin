import 'leaflet/dist/leaflet.css'
import { useCallback, useEffect, useRef, useState } from 'react'
import { MapContainer, TileLayer, Marker, Popup, ZoomControl, Polygon, Polyline, useMap, useMapEvents } from 'react-leaflet'
import { useNavigate } from 'react-router-dom'
import L from 'leaflet'
import { listingFormatters, thumb } from '../lib/format'
import { visibleForZoom } from '../lib/mapPins'
import { useI18n } from '../i18n'
import './MapView.css'

function createPriceIcon(label, isFav) {
  const width = label.length * 9 + 20
  const bg = isFav ? '#1d1d1f' : '#0071e3'
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="32">
    <rect width="100%" height="24" rx="12" fill="${bg}"/>
    <text x="50%" y="16" fill="#fff" font-family="-apple-system,Helvetica,Arial,sans-serif" font-size="11" font-weight="600" text-anchor="middle">${label}</text>
    <polygon points="${width / 2 - 4},24 ${width / 2 + 4},24 ${width / 2},30" fill="${bg}"/>
  </svg>`
  return L.divIcon({ html: svg, className: 'price-marker', iconSize: [width, 32], iconAnchor: [width / 2, 30] })
}

function MapMarkers({ listings, favorites }) {
  const navigate = useNavigate()
  const { language, t } = useI18n()
  const map = useMap()
  const [zoom, setZoom] = useState(() => map.getZoom())
  useMapEvents({ zoomend: () => setZoom(map.getZoom()) })

  // Real feeds geocode a whole building to one point, so ten units stack into
  // one pin. Group them: the pin shows the count and the cheapest price.
  const groups = new Map()
  for (const l of listings) {
    const key = `${l.lat.toFixed(4)},${l.lng.toFixed(4)}`
    const g = groups.get(key)
    if (!g) groups.set(key, { ...l, count: 1 })
    else { g.count++; if (l.price < g.price) Object.assign(g, l, { count: g.count }) }
  }
  const label = g => {
    const p = listingFormatters(g, language, t).priceCompact
    return g.count > 1 ? `${g.count} · ${p}` : p
  }

  return visibleForZoom([...groups.values()], zoom, label).map(listing => {
    const fmt = listingFormatters(listing, language, t)
    return (
      <Marker
        key={listing.id}
        position={[listing.lat, listing.lng]}
        icon={createPriceIcon(label(listing), favorites.includes(listing.id))}
        title={[label(listing), listing.address].filter(Boolean).join(', ')}
        zIndexOffset={Math.round((90 - listing.lat) * 100)}
        riseOnHover
        eventHandlers={{ click: () => navigate(`/listing/${listing.id}`) }}
      >
        <Popup className="atlin-popup">
          <div className="popup-content">
            {listing.photo && <img src={thumb(listing.photo, 320)} alt="" onError={e => { e.currentTarget.style.display = "none" }} />}
            <div className="popup-info">
              <strong>{fmt.price}</strong>
              <span>{[`${listing.beds} ${t('bd')}`, `${listing.baths} ${t('ba')}`, fmt.area].filter(Boolean).join(' / ')}</span>
              <span className="popup-address">{listing.address}</span>
            </div>
          </div>
        </Popup>
      </Marker>
    )
  })
}

// Browsing to a new city has to move the map; Leaflet keeps its own view state.
// Once homes arrive, frame them rather than the place's centre point.
function RecenterOn({ place, listings }) {
  const map = useMap()
  const first = listings[0]?.id
  useEffect(() => {
    if (place.fromMap) return   // the person moved the map here; leave it where they put it
    if (!listings.length) map.setView([place.lat, place.lng], 12)
    // Keep the homes out from under the glass panel: left of it on desktop, above it on phones.
    else {
      const phone = window.innerWidth <= 700
      map.fitBounds(listings.map(l => [l.lat, l.lng]), {
        paddingTopLeft: phone ? [24, 130] : [Math.min(480, window.innerWidth / 2), 100],
        paddingBottomRight: phone ? [24, window.innerHeight * 0.64] : [48, 48],
        maxZoom: 14
      })
    }
  }, [place.id, place.fromMap, first, map])
  return null
}

// Reports moves the person made. fitBounds and setView also fire moveend, and those must not start a search.
function MapMoves({ byPerson, onMove }) {
  const map = useMap()
  useEffect(() => {
    const el = map.getContainer()
    const mark = () => { byPerson.current = true }
    el.addEventListener('pointerdown', mark)
    el.addEventListener('wheel', mark, { passive: true })
    return () => {
      el.removeEventListener('pointerdown', mark)
      el.removeEventListener('wheel', mark)
    }
  }, [map, byPerson])
  useMapEvents({
    moveend: () => {
      if (!byPerson.current) return
      byPerson.current = false
      const b = map.getBounds()
      onMove({ bounds: [[b.getSouth(), b.getWest()], [b.getNorth(), b.getEast()]], center: map.getCenter(), zoom: map.getZoom() })
    }
  })
  return null
}

// Draw-on-map search. While drawing, the map stops panning and a drag traces a
// loop; letting go closes it and hands the points up to filter the homes.
function DrawArea({ drawing, onDone }) {
  const map = useMap()
  const [trace, setTrace] = useState([])
  useEffect(() => {
    if (!drawing) return
    const el = map.getContainer()
    map.dragging.disable()
    map.touchZoom.disable()
    el.classList.add('drawing')
    let pts = null
    const at = e => { const p = map.mouseEventToLatLng(e); return [p.lat, p.lng] }
    const down = e => { pts = [at(e)]; setTrace(pts); el.setPointerCapture(e.pointerId) }
    const move = e => { if (pts) { pts = [...pts, at(e)]; setTrace(pts) } }
    const up = () => { if (!pts) return; onDone(pts.length > 2 ? pts : null); pts = null; setTrace([]) }
    el.addEventListener('pointerdown', down)
    el.addEventListener('pointermove', move)
    el.addEventListener('pointerup', up)
    return () => {
      el.removeEventListener('pointerdown', down)
      el.removeEventListener('pointermove', move)
      el.removeEventListener('pointerup', up)
      el.classList.remove('drawing')
      map.dragging.enable()
      map.touchZoom.enable()
    }
  }, [drawing, map, onDone])
  return trace.length > 1 ? <Polyline positions={trace} pathOptions={{ color: '#0071e3', weight: 3 }} /> : null
}

export default function MapView({ listings, frame = listings, favorites, place, area, onArea, onMove }) {
  const { t } = useI18n()
  const mapRef = useRef(null)
  const byPerson = useRef(false)
  const [noLocation, setNoLocation] = useState(false)
  const locate = () => navigator.geolocation?.getCurrentPosition(
    p => { setNoLocation(false); byPerson.current = true; mapRef.current?.flyTo([p.coords.latitude, p.coords.longitude], 13) },
    () => setNoLocation(true),
    { maximumAge: 60000, timeout: 10000 }
  )
  const [drawing, setDrawing] = useState(false)
  const finish = useCallback(pts => { setDrawing(false); if (pts) onArea(pts) }, [onArea])
  const [dark, setDark] = useState(() => window.matchMedia('(prefers-color-scheme: dark)').matches)
  useEffect(() => {
    const query = window.matchMedia('(prefers-color-scheme: dark)')
    const onChange = () => setDark(query.matches)
    query.addEventListener('change', onChange)
    return () => query.removeEventListener('change', onChange)
  }, [])

  return (
    <div className="map-container">
      <MapContainer
        ref={mapRef}
        center={[place.lat, place.lng]}
        zoom={12}
        scrollWheelZoom={true}
        zoomControl={false}
        style={{ width: '100%', height: '100%' }}
      >
        <TileLayer
          attribution='&copy; <a href="https://www.esri.com/">Esri</a> &copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>'
          url={`https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_${dark ? 'Dark' : 'Light'}_Gray_Base/MapServer/tile/{z}/{y}/{x}`}
        />
        {!dark && <TileLayer
          attribution='&copy; Esri'
          url="https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Light_Gray_Reference/MapServer/tile/{z}/{y}/{x}"
        />}
        <ZoomControl position="bottomright" />
        <RecenterOn place={place} listings={frame} />
        {onMove && <MapMoves byPerson={byPerson} onMove={onMove} />}
        {onArea && <DrawArea drawing={drawing} onDone={finish} />}
        {area && <Polygon positions={area} pathOptions={{ color: '#0071e3', weight: 2, fillOpacity: 0.08 }} />}
        <MapMarkers listings={listings} favorites={favorites} />
      </MapContainer>
      {onArea && (
        <button
          className={`map-draw${drawing ? ' active' : ''}`}
          aria-pressed={drawing}
          onClick={() => area ? onArea(null) : setDrawing(d => !d)}
        >
          {area ? t('clear_area') : drawing ? t('drawing_area') : t('draw_area')}
        </button>
      )}
      {onMove && (
        <button className="map-locate" onClick={locate} aria-label={t(noLocation ? 'location_unavailable' : 'current_location')} title={t(noLocation ? 'location_unavailable' : 'current_location')}>
          <svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M21.4 2.6 2.9 10.4c-1 .4-.9 1.9.2 2.1l7.6 1.7 1.7 7.6c.2 1.1 1.7 1.2 2.1.2l7.8-18.5c.4-.9-.5-1.8-1.4-1.4Z"/></svg>
        </button>
      )}
    </div>
  )
}
