# The Weekly Table — Mac app

A small native macOS wrapper (Swift + WebKit, ~400 KB) around the deployed app at
`https://fd-meal-planner.vercel.app`. Sign-in, household sync and the server API work as on the web;
app updates on Vercel show up without rebuilding.

## Build / install

```bash
macos/build.sh --install
```

Produces `macos/build/The Weekly Table.app` (universal: Apple silicon + Intel) and
`macos/build/TheWeeklyTable-<version>.dmg`, and with `--install` copies the app to `~/Applications`.
Needs Xcode command-line tools. Override the start page with `WEEKLY_TABLE_URL=... ` at launch.

## Signing in

1. In the app, enter your email and request a sign-in link.
2. Click the link in the email. It opens in your browser.
3. On the browser page, click **Open in The Weekly Table for Mac** (shown on Macs only) and allow
   the browser to open the app. The app finishes sign-in by itself. You stay signed in for 90 days.

The browser page doesn't use up the one-time link, so the app can still use it. The app registers a
`weeklytable://` link type for this hand-off. Fallback: right-click the email link → **Copy Link**, then
switch to the app (or **The Weekly Table → Sign In with Copied Link**, ⇧⌘L).

## Other Macs

The app is ad-hoc signed, not notarised. Copy the DMG over (AirDrop, iCloud Drive), open it and drag
the app to Applications. The first open is blocked: go to System Settings → Privacy & Security →
**Open Anyway**. If macOS says the app is damaged, run
`xattr -dr com.apple.quarantine "/Applications/The Weekly Table.app"` once.

Site changes deployed to Vercel appear in the app without reinstalling. Only changes in `macos/`
need a rebuild and a fresh copy of the DMG.

## Shop Groceries (Morrisons, Tesco, Sainsbury's)

The shopping companion is built in, so no Chrome extension is needed in the app.

1. Open the planner's Shopping list, choose your supermarket, tick what you already have, then
   **Shop <store> in this app**. The Shop window opens on that store, with your list on the left.
2. Sign in to the supermarket in the right-hand pane once; the app remembers it.
3. Shop one ingredient at a time: search, choose a product, **Add 1 pack**, then **Added it — next item**.
   Checkout and payment are always yours.

Switch store any time with the **Supermarket** picker at the top of the panel; your list and ticks stay.
Also available from **View → Shop Groceries** (⇧⌘M). Supermarket links in the planner open in this window.

How it works: the Shop window loads the extension's own `panel.html`/`panel.js`/`product-reader.js`
(copied from `extension/` at build time) and `chrome-shim.js` supplies the few Chrome APIs they use.
Each store has a page reader in `extension/product-reader.js`; site redesigns may need selector updates there.
Tesco and Sainsbury's **Add 1 pack** reads the basket counter that appears after the first add; check the
basket the first time you use it.

## Behaviour

- Other supermarkets and external links open in Chrome (or Edge) if installed, so the Chrome extension
  is there too; otherwise the default browser.
- ⌘1 This Week · ⌘R Reload · ⌘[ / ⌘] Back/Forward · ⌘+ / ⌘− zoom · ⇧⌘O open current page in browser.
- Window size/position is remembered.
