# atlin (ex-Brick, ex-Roost, ex-Hemma)
Worldwide rentals, homes for sale in Canada and the US. Repo: https://github.com/nulljosh/atlin

## Rules

- Mobile-first layout, horizontal filter chips on small screens
- One accent: blue `#0071e3` (dark mode `#2997ff`), never red, from `brand/tokens.css`, white and true-black surfaces, system greys. Never brown, beige, purple, teal or red. Tokens live in `src/tokens.css`; edit that file, do not add a second theme.
- System font only (`-apple-system`, SF Pro, Helvetica), no webfonts, no serif faces
- 8 point grid (4, 8, 12, 16, 24, 32, 48), side margin 20, controls 48 tall capsules, radii cards 28 and grouped 20
- Map markers stay as price pill SVGs
- The list follows the map. Only a move the person made may search: `fitBounds` fires `moveend` too (`MapMoves`). Panning adds a city with `fromMap`, which skips the refit
- No emojis
- Name is Atlin (ex-Brick). Unchangeable leftovers: bundle ID `com.nulljosh.brick`, Pages project `roost`
- Icon: a folded map with a pin, `Atlin.icon` (Icon Composer), regenerate with the brand skill

## Run

```bash
cp .env.example .env   # optional: VITE_API_URL
npm install && npm run dev
npm run build
npm test
```

The service worker fetches the page network-first (vite.config.js), so a deploy shows on
the next load. Hashed assets stay precached for offline use.


Mac QA without an Apple account in Xcode: set `CODE_SIGNING_ALLOWED: "NO"` in `project.yml`, `xcodegen generate`, run, then restore. Sign-in does not work in that build.

## Atlin Pro (Apple apps, from 1.1.0)

`ios/Sources/AppPro.swift` is the same file in every app; `AtlinPro.swift` has this app's words, the notes, the comparison and the price change. Everything starts on the Saved screen. Keep `ios/UITests/Atlin.storekit` the same as App Store Connect. Money: `docs/MONEY.md`.

## The loop

Current resume state: `docs/LOOP-HANDOFF.md`. This is the App Store push for Atlin iOS.

## Deploy

Cloudflare Pages project `roost` (infra name only: Pages projects cannot be renamed and the listing secrets live on it) (atlin.jaybulb.com), direct upload:

```bash
npm run build && npx wrangler pages deploy dist --project-name=roost --branch=main
```

Listing sources: Craigslist (no key, nearest area, photo posts only, covers rent and sale), and Zillow (US and Canada, rent and sale, off unless `ZILLOW` is on). RentCast and HousingFeed (Apify) were dropped 2026-11-01, REW 2026-12-28: each answered 403. Zillow is scraped, so it can be blocked the same way. Keys are Pages
secrets, never in the bundle: `npx wrangler pages secret put <NAME> --project-name=roost`.
Photo filters (ad cards, shared logos) live in `src/lib/format.js` and are mirrored in
`ios/Sources/Store.swift`.

## Key Files

- src/main.jsx: App bootstrap and Vite entry
- src/App.jsx: Routing and protected routes
- src/context/AuthContext.jsx: jaybulb-api auth (Cloudflare D1): session, profile, email/password. Client in src/lib/spark.js
- src/context/PlaceContext.jsx: Current place, sale/rent mode, locale
- src/context/FavoritesContext.jsx: Favorites with localStorage sync
- src/context/FiltersContext.jsx: Price, beds, type, sort filters
- src/lib/market.js: Per-country currency, units, price levels
- src/components/Nav.jsx: the top bar (mark, search) and `Tabs`, the bottom nav (Home, Saved, Profile), same three as the apps
- src/lib/savedHomes.js, src/pages/Saved.jsx: saved homes from any town. The account keeps ids, so this browser keeps a copy of each home
- src/pages/Listings.jsx: starts on the visitor's neighbourhood once a visit (`placeAt` zoom 14), and the list hides (`atlin-panel`)
- src/components/MapView.jsx: Leaflet map with price pill markers
- src/lib/geo.js: Nominatim place search + Overpass streets (mirrors, 30d cache)
- src/lib/mapPins.js: Which pins survive at a given zoom
- functions/api/ask.js: AI mode. Plain words to filters via Workers AI (`[ai]` in wrangler.toml), rules parser fallback
- src/lib/ask.js, src/lib/deals.js: the rules parser and the deal score (percent under the median for the same bedroom count)
- src/components/AskBar.jsx: the ask bar on /browse. Browse is public; no sign-in needed
- src/lib/tools.js, functions/api/deals.js, functions/mcp.js: `/api/deals` and `/mcp` (search_deals, ask_atlin), shared tools
- src/lib/modes.js: the one-tap deal modes, mirrored in ios/Sources/Store.swift (DealMode)
- functions/api/listings.js: Live listings proxy (Craigslist, Zillow), merged, deduped, 24h KV cache. Bump the `v7/` cache key when the row shape or coverage changes; leave the `h/v6/` price history key alone
- src/data/listings.js: Per-place seeded listing generation (MLS/IDX shape)
- src/pages/: Landing, Login, Register, ForgotPassword, Listings, ListingDetail, Settings
- ios/Sources/Auth.swift: native sign-in against jaybulb-api (Sign in with Apple, email and password, delete account, saved homes synced as the same id list the web keeps). Refresh token in the Keychain
- ios/Sources/Locator.swift: asks for location on every launch and starts on the neighbourhood you are in, listings asked for by its town (`-noLocate YES` skips it, for tests)
- Mac UI check without Screen Recording permission: add a temporary `#Preview` around `BrowseView` and render it with the Xcode MCP (`RenderPreview`, interactive, ~12 s delay). Map tiles and the hidden title bar do not show there
- Photo-less listings show a grey street map thumbnail (web `staticMap` in src/lib/format.js, native `Photo(at:)`). Listings with photos rank first on both
- src/components/GoogleButton.jsx: Google sign-in on Login and Register (Google Identity Services, id token to jaybulb-api). Origin atlin.jaybulb.com is on the jaybulb-signin web client. Web Apple (Services ID com.heyitsmejosh.websignin) is live. Native Google: OAuth code + PKCE in ASWebAuthenticationSession, iOS client 337798947774-5r4r…apps.googleusercontent.com (also used on Mac), audience added in jaybulb-api. Not yet tested on a signed build
- Price drops: `functions/api/listings.js` keeps `h/<key>` in KV (id to price, 60 days); a home seen cheaper a day later gets `priceWas`, shown as "Dropped $X" on web and native
- Email alerts: Settings (web) and Account (native) toggle `user_metadata.alerts`. jaybulb-api `src/atlin-alerts.js` emails new deals from saved searches; `POST /functions/atlin-alerts` guarded by `x-alerts-secret`, fired daily by `.github/workflows/alerts.yml` (secret `ALERTS_SECRET`). The account has no free cron slots, so no Worker cron
