# AutoCare Bangladesh Android app

This Android project packages the existing AutoCare Bangladesh website as an Android WebView app. It reuses the website's existing customer guest ordering/tracking, garage booking, seller/garage applications, dashboards and admin/staff sign-in flows; those workflows remain implemented by the website and its Supabase backend.

## Production URL
The current start URL is configured in `app/src/main/java/com/autocarebangladesh/app/MainActivity.kt`:
`https://auto-care-bangladesh.vercel.app/`

Before building, verify this is the live production domain and change `homeUrl` if the Vercel project uses a different domain.

## Build
1. Open the `android/` folder in Android Studio (JDK 17).
2. Allow Gradle sync.
3. Build > Build Bundle(s) / APK(s) > Build APK(s).

## Important
- This is the first Android wrapper scaffold, not a signed release APK.
- No Supabase service-role key is included in the app. Backend secrets stay server-side.
- Website content and server-side workflows can update without publishing a new APK. Native Android code, permissions, branding assets and app-level features require a new APK release.
- Test login, guest order, booking, tracking, image uploads, external links and back navigation on real Android devices before release.
- Configure a verified production domain, app icon, signing key, privacy policy and Play Console listing before publishing.
