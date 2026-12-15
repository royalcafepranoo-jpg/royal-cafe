# REA-01: Reliable Android Owner Order Alerts (FCM, Notification Channels, Doze & OEM Survival)

## 1. What Was Investigated
How commercial Android partner apps guarantee timely, audible new-order alerts when the app is foregrounded, backgrounded, screen-locked (Doze mode), or running on OEM-modified Android builds common in India (Xiaomi MIUI/HyperOS, Realme, Oppo ColorOS, Vivo, Samsung One UI).

## 2. Why It Was Investigated
For a single-restaurant owner app, a missed or delayed `PENDING` order directly causes lost revenue and unhappy customers. Relying solely on default FCM push notifications fails under Android 8+ notification channel rules, Android 13+ runtime permission rules, Doze deferral, and OEM background killers.

## 3. Sources & Tools Used
- Official Android & Firebase Cloud Messaging architecture documentation and Flutter plugin patterns (`firebase_messaging`, `flutter_local_notifications`) retrieved via `search_web`.
- Static inspection of existing Android project config: [build.gradle.kts](file:///c:/Flutter/resturant/owner-app/android/app/build.gradle.kts) and [AndroidManifest.xml](file:///c:/Flutter/resturant/owner-app/android/app/src/main/AndroidManifest.xml).

## 4. What Was Discovered
1. **Android 8+ Notification Channels Are Immutable Once Created:** Priority (`Importance.max`), custom sound (`RawResourceAndroidNotificationSound`), and vibration patterns are bound permanently to the `channel_id` at first creation. Changing sound files later requires bumping the `channel_id` (e.g., `new_orders_v1` -> `new_orders_v2`).
2. **Custom Alert Audio Rules:** Audio files in `android/app/src/main/res/raw/` must use lowercase/underscore names without extension in Dart/FCM payloads (`"sound": "order_alert"`), and release builds require `res/raw/keep.xml` so R8/ProGuard resource shrinking does not strip the sound asset.
3. **Foreground FCM Suppression:** When the Flutter app is in the foreground, Android does not auto-render FCM `notification` payloads in the system tray. `FirebaseMessaging.onMessage` must explicitly invoke `flutter_local_notifications` (and/or play an in-app alert loop) so the owner still hears/sees new orders.
4. **Doze Mode & High-Priority Quota:** FCM HTTP v1 `"android": {"priority": "HIGH"}` wakes Doze devices, but Google Play Services deprioritizes apps that send silent high-priority messages without showing visible user-facing notifications. Every high-priority FCM order push must map directly to a visible high-importance alert.
5. **OEM Background Killers & Force-Stop Boundary:** Even high-priority FCM cannot wake an app that the user explicitly force-stopped or that an aggressive OEM battery saver quarantined. Therefore, **push can never be the sole source of truth**.

## 5. What Could Not Be Verified
- Live FCM delivery latency and custom ringtone playback on a physical Xiaomi/Samsung/Pixel handset or Google Play emulator (no Android AVD or Firebase project credentials are provisioned yet).

## 6. Alternatives Considered
| Approach | Strengths | Weaknesses | Verdict |
|---|---|---|---|
| **FCM-only notifications** | Minimal backend state | Drops alerts on OEM killers / force-stop / offline gaps | Rejected |
| **Polling-only (`Timer.periodic` every 15s)** | Simple to implement | Drains battery; misses alerts when backgrounded/killed | Rejected |
| **Persistent Android Foreground Service (`sticky` notification)** | Highest survival on OEM ROMs | Permanent status-bar clutter; stricter Play Store foreground-service policy review | Optional toggle later |
| **Hybrid: WebSocket + FCM `HIGH` + Notification Ledger + Pull-on-Resume** | Instant live UI when open; wakes Doze when closed; zero lost orders after offline/kill | Slightly more client/server state (`notifications` table + ack) | **Recommended** |

## 7. Technical Findings (Current `owner-app` Gaps)
Inspecting `owner-app/android/` revealed the starter project currently lacks:
- `POST_NOTIFICATIONS` (Android 13+ runtime permission), `VIBRATE`, `WAKE_LOCK`, `INTERNET`, and `RECEIVE_BOOT_COMPLETED` permissions in `AndroidManifest.xml`.
- `com.google.firebase.messaging.default_notification_channel_id` metadata.
- Core library desugaring (`isCoreLibraryDesugaringEnabled = true`) in `build.gradle.kts`, which `flutter_local_notifications` requires on modern Android toolchains.

## 8. Recommended Implementation (Phase 4 & 5)
1. **4-Layer Order Alert Pipeline:**
   - **Layer 1 (Live Open App):** Authenticated WebSocket `/api/v1/ws/owner/orders` triggers immediate UI refresh + local alert sound/vibration.
   - **Layer 2 (Background/Locked Wake):** Backend FCM dispatcher sends HTTP v1 `HIGH` priority payload targeting `channel_id: "new_orders_v1"` with custom `order_alert` sound and records status in PostgreSQL `notifications`.
   - **Layer 3 (Retry & Ack):** Owner app calls `POST /api/v1/owner/notifications/{id}/ack` on receipt; backend retries unacknowledged `PENDING`/`FAILED` notifications with bounded backoff while order stays `PENDING`.
   - **Layer 4 (Pull Reconciliation):** On app launch, `AppLifecycleState.resumed`, network reconnect, or WebSocket reconnect, the app immediately fetches `GET /api/v1/owner/orders?status=PENDING` so zero orders are lost even if the device was offline or battery-restricted.
2. **In-App Battery Optimization Guidance:** Surface a subtle settings banner checking battery-restriction status and guiding the owner on OEM devices to allow unrestricted background alerts.

## 9. Testing & Benchmark Results
- Verified `flutter doctor` on this host: `Flutter 3.44.8`, `Android SDK 36.0.0` healthy (`No issues found`), `No emulators available` (AVD creation required before emulator tests).
