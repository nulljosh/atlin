import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { filterListings } from '../lib/filterListings'
import { useFilters } from '../context/FiltersContext'
import { useFavorites } from '../context/FavoritesContext'
import { usePlace } from '../context/PlaceContext'
import { useI18n } from '../i18n'
import FilterBar from '../components/FilterBar'
import MapView from '../components/MapView'
import ListingCard from '../components/ListingCard'
import AskBar from '../components/AskBar'
import { scoreDeals } from '../lib/deals'
import { insideBounds, neighbourhood } from '../lib/mapPins'
import { placeAt } from '../lib/geo'
import { useSavedHomes } from '../lib/savedHomes'
import './Listings.css'

export default function Listings() {
  const { filters } = useFilters()
  const { favorites, favoriteSet } = useFavorites()
  const { place, setPlace, mode, listings, isLive, fetching, streetsUnavailable } = usePlace()
  const { t, language } = useI18n()

  const [askCount, setAskCount] = useState(0)
  useSavedHomes()  // keeps a copy of each saved home, so Saved can show it from any town
  const [panel, setPanel] = useState(() => localStorage.getItem('atlin-panel') !== 'hidden')
  const togglePanel = () => { localStorage.setItem('atlin-panel', panel ? 'hidden' : 'shown'); setPanel(!panel) }
  // iPhone Safari runs out of memory drawing every card at once (and the landing
  // page runs this view a second time in its iframe). Draw a page, add on demand.
  const embed = document.documentElement.classList.contains('embed')
  const [shown, setShown] = useState(embed ? 8 : 24)
  const scored = useMemo(() => scoreDeals(listings), [listings])
  const filtered = useMemo(
    () => filterListings(scored, filters, favoriteSet),
    [scored, filters, favoriteSet]
  )
  // The list follows the map. A refit from a search or a filter shows everything again.
  const [view, setView] = useState(null)
  useEffect(() => { if (!place.fromMap) setView(null) }, [place.id, place.fromMap, filtered])
  const focus = useMemo(() => neighbourhood(place), [place.id])
  const shownHomes = useMemo(() => {
    if (view) return filtered.filter(l => insideBounds(l, view))
    // A neighbourhood starts with its own homes; one with next to none shows the town's.
    // Pins are rough, so count the streets just outside its box too.
    const [[s, w], [n, e]] = focus || [[0, 0], [0, 0]], h = (n - s) / 4, r = (e - w) / 4
    const near = focus ? filtered.filter(l => insideBounds(l, [[s - h, w - r], [n + h, e + r]])) : []
    return near.length >= 3 ? near : filtered
  }, [filtered, view, focus])

  // Start on the neighbourhood the person is in, once a visit. Someone who already picked a town
  // is not asked, and picking one while the fix is on its way wins.
  const current = useRef(place.id)
  current.current = place.id
  useEffect(() => {
    if (embed || !navigator.geolocation || sessionStorage.getItem('atlin-located')) return
    const from = place.id
    const start = async () => {
      const state = await navigator.permissions?.query({ name: 'geolocation' }).then(p => p.state).catch(() => 'prompt')
      if (state === 'denied' || (state !== 'granted' && localStorage.getItem('atlin-place'))) return
      sessionStorage.setItem('atlin-located', '1')
      navigator.geolocation.getCurrentPosition(async p => {
        const here = await placeAt(p.coords.latitude, p.coords.longitude, language, undefined, 14).catch(() => null)
        if (here && current.current === from) setPlace(here)
      }, () => {}, { maximumAge: 600000, timeout: 10000 })
    }
    start()
  }, [])

  // Panning out of the place loads the city under the map. Nominatim allows one request a second, hence the wait.
  const lookup = useRef(null)
  useEffect(() => () => lookup.current?.abort(), [])
  const onMove = useCallback(({ bounds, center, zoom }) => {
    setView(bounds)
    lookup.current?.abort()
    if (zoom < 10 || !place.bbox) return
    const [s, w, n, e] = place.bbox
    if (center.lat > s && center.lat < n && center.lng > w && center.lng < e) return
    const controller = lookup.current = new AbortController()
    setTimeout(() => {
      if (controller.signal.aborted) return
      placeAt(center.lat, center.lng, language, controller.signal)
        .then(next => { if (next && next.id !== place.id) setPlace({ ...next, fromMap: true }) })
        .catch(() => {})
    }, 1000)
  }, [place.id, place.bbox, language, setPlace])

  return (
    <main className="page browse">
      {/* The map is the backdrop; everything else floats over it on glass. */}
      <MapView listings={shownHomes} frame={filtered} favorites={favorites} place={place} focus={focus} panel={panel} onMove={onMove} />
      <button className={`panel-toggle${panel ? ' open' : ''}`} aria-expanded={panel} aria-controls="browse-panel" onClick={togglePanel}
        aria-label={t(panel ? 'panel_hide' : 'panel_show')} title={t(panel ? 'panel_hide' : 'panel_show')}>
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true"><rect x="3" y="4" width="18" height="16" rx="3" /><path d="M9 4v16" /></svg>
      </button>
      <div id="browse-panel" className={`browse-panel${panel ? '' : ' closed'}`}>
      <h1 className="browse-title">{t(mode === 'sale' ? 'title_sale' : 'title_rent', { place: place.name })}</h1>
      <AskBar resultCount={shownHomes.length} onAnswer={() => setAskCount(n => n + 1)} />
      <FilterBar resultCount={shownHomes.length} />
      {fetching && <p className="listings-notice listings-fetching" role="status">{t('fetching_listings', { place: place.name })}</p>}
      {!fetching && !isLive && <p className="listings-notice">{t('sample_listings')}</p>}
      {!isLive && streetsUnavailable && <p className="listings-notice">{t('approx_locations')}</p>}
      <div className="listings-grid" key={askCount}>
        {shownHomes.slice(0, shown).map((listing, i) => (
          <ListingCard key={listing.id} listing={listing} index={i} />
        ))}
        {!embed && shownHomes.length > shown && (
          <button className="btn btn-ghost listings-more" onClick={() => setShown(n => n + 24)}>Show more</button>
        )}
        {fetching && Array.from({ length: 8 }, (_, i) => <div key={i} className="listing-card card skeleton" aria-hidden="true" />)}
        {!fetching && shownHomes.length === 0 && (
          <div className="listings-empty fade-up">
            <h3>{t('no_results')}</h3>
            <p>{t('adjust_filters')}</p>
          </div>
        )}
      </div>
      </div>
    </main>
  )
}
