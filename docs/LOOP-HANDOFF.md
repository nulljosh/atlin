# Atlin loop handoff (2026-12-28, evening)

## What the loop is

The App Store push for Atlin (ex-Brick, ex-Roost): homes to rent or buy on a map, in the US and Canada. No /loop is live. Joshua stopped it. This file is the resume state for the next session.

## Where things stand

- 1.0.0 (build 9) is live on iPhone and Mac (checked 2026-12-22).
- v3.1.0 is on GitHub. README and CLAUDE.md are refreshed.
- Listings: Zillow covers US and Canadian rent and sale. Craigslist covers rent and sale. REW is dropped because it refuses automated requests. RentCast and HousingFeed were dropped earlier for 403s. The listing cache is on key v7; the price history key stays on h/v6.
- Draw-an-area search is removed from Mac, iPhone and web. Do not describe it as a feature.
- Mac app and website share a bottom nav (Home, Saved, Profile) that opens whole pages. The list hides with a button. Search floats on the map, with Rent and Buy beside it. The Mac app asks for location on every launch and opens on the visitor's neighbourhood. The website has a real Saved page that keeps homes from any town.
- These were checked with Xcode previews and local browser screenshots only. Nobody has clicked through the Mac app or seen the iPhone app on a device.
- The web build with this layout was being deployed at handoff and was not verified. Check https://atlin.jaybulb.com/browse for the bottom nav before calling it live.
- Build 100 (1.1.0, Atlin Pro) is built and not submitted. Settle the build number with Joshua before archiving.
- Store text says rent or buy. It has not been sent to Apple.

## Next, in order

1. Joshua looks at the Mac app.
2. Joshua sees the iPhone app on a device.
3. Ship 1.1.0 (build 100) only on Joshua's explicit yes. Nothing goes to Apple without it.
4. Real-device test of Sign in with Apple and native Google sign-in on a signed build.
5. The v5 and v10 items in roadmap.md.

## Restart prompt

```
Continue the Atlin push in ~/Documents/Code/atlin. Read docs/LOOP-HANDOFF.md and roadmap.md first. Confirm the web build is live at atlin.jaybulb.com/browse (bottom nav, Saved page). Check the 1.0.0 review state with `asc versions list --app 6824157219`. Take the top open item in roadmap.md v5, fix it, QA, deploy, commit, push, and update this handoff. Do not archive, upload or submit to Apple without Joshua's yes. Keep replies to a TLDR.
```
