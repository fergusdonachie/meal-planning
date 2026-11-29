# The Weekly Table — Mac app

A small native macOS wrapper (Swift + WebKit, ~400 KB) around the deployed app at
`https://fd-meal-planner.vercel.app`. Sign-in, household sync and the server API work as on the web;
app updates on Vercel show up without rebuilding.

## Build / install

```bash
macos/build.sh --install
```

Produces `macos/build/The Weekly Table.app` (universal: Apple silicon + Intel) and
`macos/build/TheWeeklyTable-1.0.0.dmg`, and with `--install` copies the app to `~/Applications`.
Needs Xcode command-line tools. Override the start page with `WEEKLY_TABLE_URL=... ` at launch.

## Signing in

Emailed sign-in links open in your default browser, which doesn't share cookies with the app. Instead:
right-click the link in the email → **Copy Link**, then switch to the app — it picks the link up
automatically (or use **The Weekly Table → Sign In with Copied Link**, ⇧⌘L). You stay signed in for 90 days.

## Other Macs

The app is ad-hoc signed, not notarised. On another Mac, open the DMG, drag the app to Applications,
then the first time right-click → **Open** (or System Settings → Privacy & Security → Open Anyway).

## Behaviour

- Supermarket and other external links open in your default browser.
- ⌘1 This Week · ⌘R Reload · ⌘[ / ⌘] Back/Forward · ⌘+ / ⌘− zoom · ⇧⌘O open current page in browser.
- Window size/position is remembered.
