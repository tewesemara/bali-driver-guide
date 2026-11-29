# Bali Driver & Guide — Android 1.0.0 (development)

Single Capacitor Android application for Owner, Admin Owner, Mitra and Driver, sharing the existing Supabase backend. No new database or public frontend deployment is performed by this branch.

## Technical approach

- Capacitor **8.6.3**; Android package **com.kingdombali.driver**.
- The Android APK **bundles** the local BDG HTML, JS, worker, and third-party browser libraries. This is not a remote WebView pointing to Hostinger.
- The two pinned CDN browser libraries are downloaded at **build time** and must pass the exact existing SHA-384 Subresource Integrity checks from `index.html` before being embedded in `android-web/vendor/`. Builds fail closed on download or integrity errors.
- Android's built-in local Capacitor server uses `https://driver.kingdombali.com` as its origin (without `server.url`), matching the existing authenticated Edge Function CORS allowlist and avoiding changes to the live Supabase project. The application files still come from the installed APK. Do **not** silently change the hostname to localhost without updating and testing the backend allowlist.
- The PWA service worker registration is removed only from the Android copy, leaving the website unchanged.
- Remote Supabase services require internet. No records or authentication responses are cached for offline use.

## Building on a computer

Requires Node.js 22.21.1+, JDK 21 and an Android SDK compatible with Capacitor 8 (Android Studio 2025.2.1+).

```bash
npm install
npm run build:android-web
npm run test:android-assets
npx cap add android          # first time only
npx cap sync android
cd android
./gradlew assembleDebug
```

Generated APK: `android/app/build/outputs/apk/debug/app-debug.apk`. Keep the native `android/` project locally or regenerate from the pinned config and dependencies; generated builds and sensitive signing files are excluded from Git.

## Building using GitHub Actions

Open **Actions → BDG Android Debug APK** on the `feature/android-app` branch. This workflow also runs when Android scaffolding is committed to the branch. If successful, download artifact **Bali-Driver-Guide-v1.0.0-debug** (ZIP), extract `Bali-Driver-Guide-v1.0.0-debug.apk` and check its `SHA256SUMS.txt`.

An unsigned or debug-signed APK is for testing only; Google Play distribution requires a properly signed release and AAB. Never commit release keys.

## Authentication & Android-specific limits

The Android UI reuses the existing role-dependent website scripts; backend RLS and role checks remain authoritative. The default web auth session uses the local WebView origin. Password recovery and activation links currently open the Hostinger website rather than completing natively via Android App Links. A verified App Links setup requires the release signing certificate and Hostinger `/.well-known/assetlinks.json` plus real-device validation. Until then, complete email callbacks in the browser and log in again on Android; do not claim native recovery is tested.

WhatsApp external links, file selection/Excel import, keyboard/back navigation, and all four roles require real-device testing. Do not treat a successful Gradle build as proof these flows work.

The native launcher icon/splash currently use generated Capacitor defaults unless separately customized and verified. Android-specific icon artwork can be derived from `bdg-icon.svg` in a follow-up.

## Scope and safety

- The branch does not deploy the Hostinger website or alter Supabase production.
- No service-role secrets or signing keys are embedded.
- This APK is a test build; production readiness requires runtime verification, login and RLS checks with approved test accounts.
