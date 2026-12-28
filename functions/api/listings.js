import { marketFor } from '../../src/lib/market.js'

// Live listings proxy. Keys live in Pages env vars, never in the bundle.
// Each provider is skipped when its key is missing or it does not cover the
// place, so the client falls back to sample homes only when this returns none.
// ponytail: one entry per provider in PROVIDERS; idealista
// (Spain/Italy/Portugal) is approval-gated, Repliers/SimplyRETS need a broker.

// Rentals turn over in days, and the feeds rate-limit us, so a day of cache is the right trade.
const TTL = 24 * 3600
const SQM = 10.7639

// Feeds rarely say what kind of home it is, but a unit number in front of the
// street number ("319 20769 Fraser Hwy") or a suite word means an apartment.
const unitLike = /\b(suite|bsmt|basement|unit|apt|apartment|#)|^\s*[a-z]?\d+[a-z]?\s+\d{3,}/i
const typeOf = (s, address = '') => (unitLike.test(address) && !/town|row/i.test(s) ? 'condo' : typeOfRaw(s))
const typeOfRaw = s => (/condo|apart|flat|studio|unit/i.test(s) ? 'condo' : /town|terrace|row/i.test(s) ? 'townhouse' : 'house')
const num = n => (Number.isFinite(+n) ? +n : 0)
const days = d => (d ? Math.max(0, Math.round((Date.now() - Date.parse(d)) / 864e5)) : 30)

function shape(place, mode, x) {
  const m = marketFor(place.country)
  return {
    mode, currency: m.currency, imperial: m.imperial, countryCode: m.countryCode,
    photo: null, photos: [], year: null, refNumber: '',
    ...x
  }
}

// Zillow (US and Canada, rent and sale) from the JSON its own search page asks for. Joshua chose to carry it
// knowing Zillow's terms forbid scraping; it stays off until env.ZILLOW is "on".
const PROVINCES = new Set(['AB', 'BC', 'MB', 'NB', 'NL', 'NS', 'NT', 'NU', 'ON', 'PE', 'QC', 'SK', 'YT'])
const ZILLOW_UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36'

export async function zillowRaw(env, p) {
  if (p.country !== 'US' && p.country !== 'CA') return []
  const d = 0.08
  const rent = p.mode === 'rent'
  const filterState = rent
    ? { isForRent: { value: true }, isForSaleByAgent: { value: false }, isForSaleByOwner: { value: false }, isNewConstruction: { value: false }, isComingSoon: { value: false }, isAuction: { value: false }, isForSaleForeclosure: { value: false } }
    : {}
  const searchQueryState = { isMapVisible: true, isListVisible: true, filterState, mapBounds: { north: p.lat + d, south: p.lat - d, east: p.lng + d * 1.4, west: p.lng - d * 1.4 } }
  const res = await fetch('https://www.zillow.com/async-create-search-page-state', {
    method: 'PUT',
    headers: { 'content-type': 'application/json', accept: '*/*', 'accept-language': 'en-US,en;q=0.9', origin: 'https://www.zillow.com', referer: `https://www.zillow.com/homes/for_${rent ? 'rent' : 'sale'}/`, 'user-agent': ZILLOW_UA },
    body: JSON.stringify({ searchQueryState, wants: { cat1: ['mapResults'] }, requestId: 2 }),
    signal: AbortSignal.timeout(12000)
  })
  if (!res.ok) throw new Error(`zillow ${res.status}`)
  return (await res.json()).cat1?.searchResults?.mapResults || []
}

const money = v => num(String(v ?? '').replace(/[^\d.]/g, ''))
const bigPhoto = u => u?.replace(/-p_e\.jpg$/, '-cc_ft_768.jpg') || null

// One row per home, or one per floor plan for an apartment building (its units carry beds and a from-price).
export function zillowRows(p, r) {
  const h = r.hdpData?.homeInfo || {}
  const lat = r.latLong?.latitude ?? h.latitude, lng = r.latLong?.longitude ?? h.longitude
  if (!lat || !lng) return []
  // A row is priced in its own country's money, and the map box crosses borders (Windsor, Detroit);
  // Zillow also pins the odd Puerto Rico home on Vancouver. Keep only the country searched.
  if (r.addressState && PROVINCES.has(r.addressState) !== (p.country === 'CA')) return []
  if (h.homeType === 'LOT') return []
  const address = h.streetAddress || r.addressStreet || (r.address || '').split(',')[0]
  // "Apply now" promos carry a price, beds and an area, but there is no home behind the card.
  if (/^apply now\b/i.test(address)) return []
  const photo = bigPhoto(r.imgSrc)
  const link = r.detailUrl ? (r.detailUrl.startsWith('http') ? r.detailUrl : `https://www.zillow.com${r.detailUrl}`) : null
  const base = id => shape(p, p.mode, {
    id: `zw-${id}`.replace(/[^\w-]/g, '_'), source: 'Zillow', url: link,
    address, neighborhood: h.city || r.addressCity || p.city, city: h.city || r.addressCity || p.city,
    lat, lng, photo, photos: photo ? [photo] : [],
    listedDaysAgo: Number.isFinite(h.daysOnZillow) ? h.daysOnZillow : 30
  })
  if (r.units?.length) {
    return r.units.map(u => ({ ...base(`${r.zpid || r.buildingId}-${u.beds}`), price: money(u.price), beds: num(u.beds), baths: 0, sqft: 0, type: 'condo' }))
      .filter(x => x.price > 0)
  }
  const price = num(h.price) || money(r.price)
  if (!price) return []
  // A building pin ("Lirica, $2,206+/mo") carries its cheapest plan as min beds, baths and size.
  const building = r.isBuilding || (!r.hdpData && /\/apartments\//.test(r.detailUrl || ''))
  // Open houses: Zillow's own local wording ("Sat. 11am-3pm") plus the times, so a cached day can hide past ones.
  const shows = (h.open_house_info?.open_house_showing || []).map(x => [x.open_house_start, x.open_house_end]).filter(([, end]) => end > Date.now()).slice(0, 3)
  return [{
    ...base(r.zpid || r.plid || r.lotId), price,
    ...(shows.length && { openHouse: h.openHouse || String(r.flexFieldText || '').replace(/^Open: /, ''), openHouses: shows }),
    // A building's from-price and minArea can describe different floor plans, so they cannot set its price per area.
    beds: num(r.beds ?? h.bedrooms ?? r.minBeds), baths: num(r.baths ?? h.bathrooms ?? r.minBaths), sqft: num(r.area ?? h.livingArea),
    type: building ? 'condo' : typeOf(h.homeType || r.statusText || '', address)
  }]
}

async function zillow(env, p) {
  if (env.ZILLOW !== 'on') return []
  // ponytail: the first 150 rows; the map culls pins anyway.
  return (await zillowRaw(env, p)).flatMap(r => zillowRows(p, r)).slice(0, 150)
}

const promo = /promo|graphic|banner|free[-_ ]?rent|move[-_ ]?in|logo|flyer|incentive|\.png(\?|$)/i

function km(a, b) {
  const r = Math.PI / 180
  const x = (b.lng - a.lng) * r * Math.cos(((a.lat + b.lat) / 2) * r)
  const y = (b.lat - a.lat) * r
  return Math.hypot(x, y) * 6371
}

// Craigslist: private landlords with real photos, every country it serves.
// Read through the same JSON search craigslist.org's own pages use, nearest
// area to the place, photo posts only. Rows are positional; tag 4 is images,
// 5 is [beds, sqft], 6 the slug, 13 the uuid; the title is the last plain string.
// ponytail: unofficial endpoint, no key. If it changes shape this provider
// returns [] and the others carry on.
const CL_UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36'
async function craigslist(env, p) {
  const areas = await (await fetch('https://reference.craigslist.org/Areas', { cf: { cacheTtl: 86400, cacheEverything: true }, signal: AbortSignal.timeout(8000) })).json()
  const near = areas.map(a => ({ a, d: km(p, { lat: a.Latitude, lng: a.Longitude }) })).sort((x, y) => x.d - y.d)[0]
  if (!near || near.d > 150) return []
  const q = new URLSearchParams({ batch: `${near.a.AreaID}-0-360-0-0`, cc: 'US', lang: 'en', searchPath: p.mode === 'rent' ? 'apa' : 'rea', hasPic: '1' })
  const res = await fetch(`https://sapi.craigslist.org/web/v8/postings/search/full?${q}`, { headers: { 'User-Agent': CL_UA }, signal: AbortSignal.timeout(12000) })
  if (!res.ok) throw new Error(`craigslist ${res.status}`)
  const { decode, items } = (await res.json()).data
  return items.map(item => {
    const [idOff, dateOff, , price, geo] = item
    const title = item.slice(5).filter(x => typeof x === 'string').pop() || ''
    let uuid, slug, images = [], beds = 0, sqft = 0
    for (const f of item.slice(6)) {
      if (!Array.isArray(f)) continue
      if (f[0] === 4) images = f.slice(1)
      if (f[0] === 5) { beds = num(f[1]); sqft = num(f[2]) }
      if (f[0] === 6) slug = f[1]
      if (f[0] === 13) uuid = f[1]
    }
    const [idx, lat, lng] = typeof geo === 'string' ? geo.split('~') : []
    const where = (decode.locationDescriptions?.[Number(String(idx).split(':')[1])] || near.a.ShortDescription).replace(/^city of /i, '').replace(/\b\w/g, c => c.toUpperCase())
    const photos = images.map(t => `https://images.craigslist.org/${t.replace(/^\d+:/, '')}_1200x900.jpg`)
    return shape(p, p.mode, {
      id: `cl-${decode.minPostingId + idOff}`,
      source: 'Craigslist',
      url: uuid && slug ? `https://www.craigslist.org/view/d/${slug}/${uuid}` : null,
      address: title, neighborhood: where, city: p.city || where,
      price, beds, baths: 0, sqft,
      type: typeOfRaw(title),
      lat: +lat, lng: +lng,
      photo: photos[0] || null, photos,
      listedDaysAgo: Math.max(0, Math.round((Date.now() / 1000 - (decode.minPostedDate + dateOff)) / 86400))
    })
  })
    // Under 300 a month is a parking spot or a weekly room; under 50k is not a home for sale.
    .filter(l => l.price >= (p.mode === 'rent' ? 300 : 50000) && Number.isFinite(l.lat) && Number.isFinite(l.lng) && km(p, l) <= 40)
    .sort((a, b) => km(p, a) - km(p, b))
    .slice(0, 120)
}

// ponytail: RentCast and HousingFeed (Apify) were dropped 2026-11-01, both answered 403 with no paid plan; Craigslist covers rent and sale
const PROVIDERS = [craigslist, zillow]

// Shared by /api/listings, /api/deals and /mcp, so the three can never disagree.
export async function fetchListings(env, p) {
  const where = `${p.country}/${p.city}/${p.area}/${p.lat.toFixed(1)}/${p.lng.toFixed(1)}/${p.mode}`.toLowerCase()
  const key = `v7/${where}`
  // Price history keeps its own name, so a cache bump never forgets what homes used to cost.
  const past = `h/v6/${where}`
  const hit = await env.ATLIN_CACHE?.get(key)
  if (hit) return { body: JSON.parse(hit), ttl: TTL }

  const sources = {}
  const out = (await Promise.all(PROVIDERS.map(async fn => {
    try {
      const rows = await fn(env, p)
      if (rows.length) sources[rows[0].source] = rows.length
      return rows
    } catch (e) {
      sources[fn.name] = `error: ${e.message}`
      return []
    }
  }))).flat()

  // Lets the native app hide Buy until a sale feed is switched on.
  const modes = ['rent', 'sale']
  // One unit re-posted by several sources shows up once.
  const seen = new Set()
  const unique = out.filter(l => {
    const k = [l.address, l.price, l.beds, l.sqft].join('|').toLowerCase()
    return !seen.has(k) && seen.add(k)
  })
  // Price drops and history: remember each home's prices per place, one point per change.
  const hist = (await env.ATLIN_CACHE?.get(past, 'json')) || {}
  const next = {}
  const day = Math.floor(Date.now() / 864e5)
  for (const l of unique) {
    const t = trackPrice(hist[l.id], l.price, day)
    if (t.priceWas) l.priceWas = t.priceWas
    if (t.history) l.priceHistory = t.history
    next[l.id] = t.entry
  }
  if (unique.length) await env.ATLIN_CACHE?.put(past, JSON.stringify(next), { expirationTtl: 60 * 864e2 })
  const body = { listings: unique, sources, modes }
  // Errors and empty answers are not cached for long, so a feed hiccup heals itself.
  if (unique.length) await env.ATLIN_CACHE?.put(key, JSON.stringify(body), { expirationTtl: TTL })
  return { body, ttl: unique.length ? TTL : 300 }
}

// prev is the KV entry [lastPrice, dropFrom, series], series as [day, price] pairs (days since 1970).
// The listing gets priceWas when it fell, and priceHistory once it has changed price at least once.
// ponytail: the last 12 changes; entries written before the series existed start one from what they remember.
export function trackPrice(prev, price, day) {
  const [was, drop, series] = prev || []
  const priceWas = was && price < was ? was : was && price === was && drop ? drop : 0
  const seed = was && was !== price ? was : drop
  let s = series || (seed ? [[day - 1, seed]] : [])
  if (!s.length || s[s.length - 1][1] !== price) s = [...s, [day, price]].slice(-12)
  return { entry: [price, priceWas, s], priceWas, history: s.length > 1 ? s : null }
}

export const placeParams = q => ({
  lat: +q.get('lat'), lng: +q.get('lng'),
  country: (q.get('country') || '').toUpperCase(),
  city: q.get('city') || '',
  area: q.get('area') || '',
  mode: q.get('mode') === 'rent' ? 'rent' : 'sale',
  radius: Math.min(+q.get('radius') || 15, 50)
})

const sha256 = async s => [...new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s)))].map(b => b.toString(16).padStart(2, '0')).join('')

export async function onRequestGet({ request, env }) {
  const p = placeParams(new URL(request.url).searchParams)
  if (!Number.isFinite(p.lat) || !Number.isFinite(p.lng)) return Response.json({ error: 'lat and lng required' }, { status: 400 })
  // Setup only: the key whose sha256 matches runs one Zillow search uncached and shows what came back.
  const probe = new URL(request.url).searchParams.get('zillowProbe')
  if (probe && await sha256(probe) === '27ed71adc5426382b3235fd98661c9a874f64574d1adec1123c8444671e69c52') {
    const t = Date.now()
    try {
      const raw = await zillowRaw(env, p)
      const rows = raw.flatMap(r => zillowRows(p, r))
      return Response.json({ ms: Date.now() - t, count: raw.length, rows: rows.length, first: rows[0] })
    } catch (e) {
      return Response.json({ ms: Date.now() - t, error: e.message })
    }
  }
  const { body, ttl } = await fetchListings(env, p)
  return Response.json(body, { headers: { 'cache-control': `public, max-age=${ttl}` } })
}
