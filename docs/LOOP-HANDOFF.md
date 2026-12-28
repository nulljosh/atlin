# Atlin loop handoff (2026-10-31, evening)

## What the loop is

The App Store push for Atlin (ex-Brick, ex-Roost). It watches the review queue, keeps the store listings in step with the web app, and answers Apple only with Joshua's yes. A /loop is live in dynamic mode for this push.

## Where things stand

- 2026-10-31: the landing hero backdrop is blurred and faded so the copy reads, and the H1 is the call to action Start anywhere, linking to listings. Live at atlin.jaybulb.com.
- Build 9 (iOS and Mac 1.0.0) cleared review. App Store Connect shows 1.0.0 live on iPhone and on Mac (checked 2026-12-22). It adds Sign in with Apple, email sign-in, account deletion, synced saves, the location prompt, the blue folded-map icon and the privacy label.
- Build 10 is built and compiles on iOS and Mac: native Google sign-in, profile, saved searches, Size filter, price drops, the alerts toggle, pin culling and the Mac fixes. Build 9 has cleared, so build 10 is next. It is not submitted yet. project.yml is already at 1.1.0 (build 100), so the old plan to bump it to 10 is stale. Settle the build number with Joshua before archiving. Mac Return-to-search works in a running app (Langley to Vancouver, 119 homes). Native Google sign-in has not been tested in a running app.
- Walk score on every home (web live, native in build 10): Overpass counts within 800 m, capped and weighted in src/lib/walk.js, mirrored in ios/Sources/Walk.swift. Overpass refuses Cloudflare Workers (521), so the browser and the apps ask it directly; osm.ch is skipped because it only holds Switzerland. Seen in the running Mac app (Vancouver listing: 100, Very walkable, 30 transit stops, 6 schools).
- Web has draw-on-map search: a Draw capsule at the top right of the map, trace a loop, only homes inside it stay (count, pins and cards). Clear area undoes it; a new place clears it. iOS and Mac have it too (same Draw capsule, same ray-casting check in Store.swift), QA'd in a running Mac app, ships in build 10.
- Web at atlin.jaybulb.com has Google and Apple sign-in, price drops, the Size filter, daily saved-search email alerts (toggle in Settings; sender in jaybulb-api, run by a GitHub Action), and translations in all 27 languages with the auth pages localized.
- The iOS and Mac Account sheets have the email-alerts toggle. Store screenshots for iPhone and Mac are refreshed, and the web promo video (27 seconds) is live.
- The docs (ARCHITECTURE, API, README, WHITEPAPER) were rewritten today.
- Demo account atlin-demo@jaybulb.com is created and confirmed. Auth emails through authmail are Atlin blue.
- The keychain slot is now com.nulljosh.atlin.session, and debug builds use their own .debug slot, so a re-signed test build never asks for the login password.
- Native account QA on Mac against a local jaybulb-api (`npx wrangler dev --local`, launch the debug build with `-apiBase http://127.0.0.1:8787`, throwaway creds in the gitignored .env): email sign-in, restore on relaunch, delete account (row gone, signed out) and Forgot password (recover 200, notice shown) all pass. Apple and Google cannot be tested locally.
- Sign-in sheet: Apple and Google are matching 48 point capsules with their marks (our own Apple button runs ASAuthorizationController), and Forgot password is in the native sheet. Ships in build 10.
- Price history: functions/api/listings.js keeps a [day, price] series per home in `h/<key>` (one point per change, last 12) and sends `priceHistory` once a price has moved. Web shows a step line and rows (QA'd light and dark with injected data); native PriceHistory.swift (Swift Charts) compiles for build 10 but has not been seen in a running app. Real histories build up as the daily cache refreshes.
- Listing sources: Zillow (US rent and sale) and REW.ca (BC and Alberta rentals) are on in production. RentCast and HousingFeed still return 403, so US sale is Zillow and Craigslist only.
- Zillow (US, rent and sale) and REW.ca (BC and Alberta rentals) are wired in functions/api/listings.js and both are on in production (Pages vars ZILLOW and REW set to "on", since 2026-10-18). Both are free. Zillow reads the JSON its own search page asks for (async-create-search-page-state) straight from the Function: Austin gives 493 rentals and 503 sales in under a second; building pins carry their cheapest plan. REW reads two area pages a town and geocodes addresses through Photon, cached in KV (Vancouver: 40 cards, about 34 placed once the cache fills). Apify is at its monthly hard limit (HousingFeed paused) and Joshua said no to paying more. Probe: `/api/listings?...&zillowProbe=$ZILLOW_PROBE`, add `&source=rew` for REW (key in .env, sha256 in code).
- Open houses come with Zillow (US sale pins): `openHouse` text plus `openHouses` times; web shows them on the card and the listing page, native in the card and detail (build 10). They appear once ZILLOW is on.
- Baths filter (Any, 1+, 1.5+, 2+, 3+) on web (live) and native (build 10); homes with no bath count drop out once a minimum is set.
- Light-mode Mac store shots (1440x900) are in screenshots/mac: 1-browse (Vancouver, Baths filter and Draw) and 2-detail (walk score). Upload them with build 10's version; 1.0.0 is locked while in review.
- Bundle ID stays com.nulljosh.brick and the Pages project stays roost. Those cannot be renamed.

- 2026-12-28: Zillow is on for Canada too (rent and sale; rows filtered by province, lots dropped). REW was removed: it answered 403 and had gone silently to zero rows. The cache key is now v7; price history stays under h/v6. Where an older line here mentions REW, it no longer applies. Committed but NOT deployed: auto mode blocked the Pages deploy. Deploy, then check Calgary sale counts.

## Next, in order

1. Build 9 is live, so nothing to watch there. Ship build 10 (iOS and Mac) once Joshua says yes: archive, upload and submit. Do not send anything to Apple without his yes.
2. Real-device test of Sign in with Apple on a signed build.
3. Native Google sign-in: confirm the iOS OAuth client exists, test it in a running app, then ship build 10.
5. Open issues: #13, #15, #16, #17, #18, #19, #23 and #25. Do not run the roadmap-to-issues sync until its duplicates are sorted, since it would reopen mirrors under new titles.

## Restart prompt

```
Continue the Atlin push in ~/Documents/Code/atlin until the next major version. Read docs/LOOP-HANDOFF.md first. Check review for build 9 with `asc versions list --app 6824157219` (just the appStoreState fields). If approved, bump CURRENT_PROJECT_VERSION to 10 in project.yml, archive, upload and submit iOS and Mac. If rejected, read the reason in Resolution Center and wait for Joshua's yes before replying. Otherwise fix one gap from the roadmap (native QA in a running app, open houses, school and walk scores, draw-on-map), QA, deploy, commit, push, update the handoff. Keep replies to a TLDR.
```
