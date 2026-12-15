# REA-02: Flutter Owner App Architecture, Concurrent Token Refresh & Polygon Map Editor

## 1. What Was Investigated
1. State management and HTTP client token-refresh concurrency in Flutter (`flutter_riverpod` + `dio` `QueuedInterceptor` vs `provider`/`bloc`/`http`).
2. Interactive polygon boundary drawing and vertex editing in Flutter (`flutter_map` + OpenStreetMap vs `google_maps_flutter`).
3. Printable QR code preview and export on Android.

## 2. Why It Was Investigated
The Owner Android App handles simultaneous dashboard/order/menu API calls behind short-lived JWTs (`30 min`), requires a touch-friendly polygon drawing tool so the owner can define delivery zones without a desktop browser, and must work without hardcoded Google Maps billing keys.

## 3. Sources & Tools Used
- Technical comparison of `flutter_map` (`flutter_map_polygon_editor` / native Dart `CustomPainter` + `GestureDetector`) vs `google_maps_flutter`, and `dio` `QueuedInterceptor` + `Completer` single-flight refresh patterns via `search_web`.
- Local inspection of [pubspec.yaml](file:///c:/Flutter/resturant/owner-app/pubspec.yaml) and [build.gradle.kts](file:///c:/Flutter/resturant/owner-app/android/app/build.gradle.kts).

## 4. What Was Discovered
1. **Concurrent 401 Refresh Race Condition:** On dashboard launch or app resume, multiple parallel API calls (`GET /owner/orders`, `GET /owner/reports/dashboard`, `GET /owner/restaurant`) fail with `401` simultaneously if the access token expired. Without synchronization, each request fires a separate `/auth/refresh` call, causing race conditions. Using Dio's `QueuedInterceptor` paired with a `Completer<bool>` single-flight lock and a separate plain `Dio` instance ensures exactly **one** refresh request runs while queued callers await and replay cleanly.
2. **Polygon Vertex Editing (`flutter_map` vs `google_maps_flutter`):**
   - `google_maps_flutter` renders native platform views (`MapView`) and treats polygons as static `Set<Polygon>` structures without built-in vertex editing; dragging vertices requires managing native `Marker` callbacks over platform channels, causing frame jank and requiring Google Cloud billing + `AndroidManifest.xml` API keys.
   - `flutter_map` renders in pure Dart/Flutter canvas (`CustomPainter`), supports direct `onTap` vertex placement, draggable `Marker` vertex handles, mid-point insertion, and undo/clear with zero platform-channel lag, zero billing lock-in, and configurable tile URLs matching `customer-web`'s `map_config`!
3. **Existing `owner-app` Configuration Findings:** `pubspec.yaml` currently uses Dart SDK `^3.12.2` and default `resturant` naming (`com.example.resturant`); `build.gradle.kts` uses `JavaVersion.VERSION_17`.

## 5. What Could Not Be Verified
- Actual frame rate of `flutter_map` polygon dragging on a physical low-end Android device or emulator (no AVD created yet).

## 6. Alternatives Considered
| Component | Option A | Option B | Chosen & Rationale |
|---|---|---|---|
| **State Management** | `flutter_riverpod` | `flutter_bloc` / `provider` | **`flutter_riverpod`** — compile-safe async providers (`AsyncNotifier`), easy test overrides, clean WebSocket/Dio integration without boilerplate |
| **Networking** | `dio` (`QueuedInterceptor`) | `http` | **`dio`** — native interceptor queue, multipart file upload (`POST /owner/uploads/image`), timeouts, cancellation |
| **Token Storage** | `flutter_secure_storage` | `shared_preferences` | **`flutter_secure_storage`** — Android Keystore-backed encrypted storage for access/refresh JWTs |
| **Delivery Map Editor** | `flutter_map` + `latlong2` | `google_maps_flutter` | **`flutter_map`** — configurable tile provider (OSM default, no hardcoded API keys), smooth Dart vertex drag/edit |

## 7. Technical Findings
- Our backend already stores delivery boundaries as WGS84 `GEOMETRY(Polygon, 4326)` and exchanges RFC 7946 GeoJSON `[longitude, latitude]` rings (`POST/PATCH /api/v1/owner/delivery-zones`), while Flutter's `latlong2` uses `LatLng(latitude, longitude)`. Mapping explicitly at the DTO boundary prevents `(lat, lng)` vs `(lng, lat)` axis-inversion bugs!

## 8. Recommended Implementation (Phase 4 & 5)
- Structure `owner-app/lib/` by feature (`auth`, `dashboard`, `orders`, `menu`, `tables`, `delivery`, `reports`, `settings`) with a shared `core/network/` layer (`plainDioProvider`, `authDioProvider`, `AuthQueuedInterceptor` with `Completer` lock, `TokenStorage`).
- Build an intuitive touch polygon editor using `flutter_map` + `latlong2`: tap map to add boundary points, drag existing vertex handles to adjust, undo last point, clear, preview closed polygon, validate `>= 3` points, and submit GeoJSON `[lng, lat]` closed rings directly to `/api/v1/owner/delivery-zones` (where Shapely + PostGIS re-validate geometry).

## 9. Testing & Benchmark Results
- `flutter doctor` confirmed Flutter `3.44.8` / Dart `3.12.2` and Android SDK `36.0.0` are ready for `flutter test` and APK builds once Phase 4 dependencies are added.
