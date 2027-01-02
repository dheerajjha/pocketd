# Pocketd for Android

Ask about your day, manage reminders, or check your calendar, sleep and activity without a model download. For general chat, choose a brain on Today. Pocketd runs `.litertlm` models locally with [LiteRT-LM 0.21.0](https://github.com/google-ai-edge/LiteRT-LM/blob/main/docs/api/kotlin/getting_started.md). The four curated downloads come from [litert-community](https://huggingface.co/litert-community). The meter compares estimated working memory with Pocketd’s budget; the download shows the file size. An installed model also answers OpenAI and Ollama clients. The arc on Today shows the rhythm of requests and replies without displaying their contents.

## Build and run

Use JDK 25, the Android SDK with platform **37.2** and platform-tools, and an arm64 or x86-64 device running Android 8 or later. Set `JAVA_HOME` and `ANDROID_HOME`. From `android/` in this checkout:

```sh
./gradlew :app:assembleDebug :app:testDebugUnitTest :app:lintDebug :app:assembleRelease -Pqa
```

The checked-in wrapper supplies Gradle. `:app:testDebugUnitTest` includes real HTTP listeners, Robolectric, Room, and PocketdKit's multilingual test cases. No model is needed for the tests. Install `app/build/outputs/apk/release/app-release.apk` with `adb install -r` and open Pocketd. This minified QA build disables reporting and uses a development signature unless you supplied an upload key. The debug APK uses `dev.pocketd.app.debug`, logs usage events locally and accepts the developer extras in `DebugLaunch.kt`. Release is `dev.pocketd.app` and ignores those extras.

## Serve a model

Turn on the server on Today. Android 17 asks about nearby devices (`ACCESS_LOCAL_NETWORK`); without access only apps on this phone can connect. On the same **trusted Wi-Fi**, open the displayed HTTP address for browser chat or `/setup` for client settings. Scan the QR code or type its six digits. Each code works once and expires after ten minutes or five misses. Keep authentication on: HTTP is unencrypted. Replacing the key disconnects previously paired clients. The foreground notification can stop the service. The phone can answer with its screen off; sustained use costs battery and heats it up. Check `/health` for availability. Low battery or high heat can pause generation with `503` and `Retry-After`.

For an offline emulator, install the debug APK. On the host, fetch the pinned SmolLM2 weights from `ModelCatalog.kt` (373,719,040 bytes), then transfer them into Pocketd’s private storage:

```sh
p=dev.pocketd.app.debug
f=SmolLM2_360M_instruct.litertlm
curl -fLO "https://huggingface.co/litert-community/SmolLM2-360M-Instruct/resolve/327625a06971d1333da38549f7680e30ced80a6e/$f"
adb push "$f" /data/local/tmp/pocketd-small.litertlm
adb shell run-as "$p" mkdir -p no_backup/models
adb shell "cat /data/local/tmp/pocketd-small.litertlm | run-as $p sh -c 'cat > no_backup/models/smollm2-360m.litertlm'"
adb shell rm /data/local/tmp/pocketd-small.litertlm
adb shell am start -S -n "$p/dev.pocketd.app.MainActivity" --ez pro true --ez intro false --es adopt smollm2-360m
adb forward tcp:11434 tcp:11434
```

Start the server, then open `http://127.0.0.1:11434/setup` and pair. With the resulting key in `KEY`, stream both formats:

```sh
body='{"model":"smollm2-360m","messages":[{"role":"user","content":"Say hello."}],"stream":true}'
curl -N -H "Authorization: Bearer $KEY" -H 'Content-Type: application/json' -d "$body" http://127.0.0.1:11434/v1/chat/completions
curl -N -H "X-API-Key: $KEY" -H 'Content-Type: application/json' -d "$body" http://127.0.0.1:11434/api/chat
adb forward --remove tcp:11434
```

## Platform differences and release

- Android uses Calendar Provider, Health Connect and Pocketd's own reminders, with alarms and WorkManager for routines. Home widgets, launcher shortcuts, a Quick Settings tile and the share sheet open the app. Shared text starts a separate editable draft. Mic input requires the on-device recognizer. Android has no Apple system or cloud model. The app supports English plus 33 languages. A model's language quality varies; outside English, the brief always uses localized templates.
- Pocketd Pro is a one-time Play purchase for serving, extra downloads, model search and advanced routines. Android has no legacy entitlement. Setup skips the offer until a fresh Play check confirms the account is free. Existing owners retain access offline. Configure the non-consumable `dev.pocketd.app.pro`, test purchase/restore/refund with license testers, and supply untracked `keystore.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`) before building `:app:bundleRelease` without `-Pqa`.
- Before distribution, review the Android privacy policy and Play Data Safety, Health Connect, alarm and foreground-service declarations. Normal releases use the repository's Mixpanel configuration with a switch in **You → Privacy**. Check translations with native readers and verify Wi-Fi discovery, heat, standby, offline voice, vision and health on physical devices. No Pocketd backend is required.
