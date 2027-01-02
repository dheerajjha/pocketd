# Pocketd for Mac

Run a downloaded model on an Apple silicon Mac and use it from chat, a browser, or an Ollama or OpenAI client. The menu bar stays available after the window closes. The arc lights up on an incoming question; each returning light follows a burst of streamed output. It uses delivery times, without showing anyone’s words. Reduce Motion keeps the arc still.

## Build and run

Use Xcode 27 (selected by `xcode-select`), XcodeGen, and macOS 14 or later. The first build fetches Swift packages. From the repository root:

```sh
make -C PocketdMac run       # generate, build Debug, open Pocketd
make -C PocketdMac test      # build the app and run the hostless Mac tests
swift test                   # shared PocketdKit tests
make -C PocketdMac release   # compile Release without distribution signing
```

`make -C PocketdMac build` builds without launching. Set `DD` and `SPM` to override the derived-data and package directories. The Makefile passes `-skipMacroValidation` for the pinned LocalLLMClient macro. `project.yml` is the project source; the generated Xcode project stays out of Git. Both builds are sandboxed with the hardened runtime. Debug uses local signing, `dev.pocketd.app.debug`, a separate container and a log-only analytics sink. Run the generated scheme in Xcode to use the shared local StoreKit product. For an offline Pro preview, use `-pocketd.proOverride on` in Debug.

## First minute

Choose a brain in setup. Calendar, Reminders and a morning notification are optional. With Apple Intelligence ready on macOS 26+, chat needs no download. For the **server**, get a model in Brains (⌘2). The memory estimate includes the context cache and any image projector. Server (⌘1, ⌥⌘S to switch) starts on this Mac alone, normally at `http://127.0.0.1:11434`. Copy its key and address; OpenAI clients use `/v1`, Ollama clients use the root. For other devices, select the local network and open the displayed address in a browser. Enter the one-use code there. Use a trusted network: HTTP is unencrypted. Requests (⌘3) shows up to 200 entries in memory. A client cannot use the Apple models, read your day, or change it.

**Local proof:** the Debug executable accepts `-serve /private/tmp/pocketd-demo -port 11534 -brain smollm2-360m -ask "Hello"`. This downloads the small catalogue model into that folder, starts loopback only, and prints a temporary key. Set `KEY` in a second shell to that value. Stop the executable with Control-C when done.

```sh
for route in api/chat v1/chat/completions; do
  curl -NsS "http://127.0.0.1:11534/$route" -H "Authorization: Bearer $KEY" \
    -H 'Content-Type: application/json' \
    -d '{"model":"smollm2-360m","stream":true,"messages":[{"role":"user","content":"Why are leaves green?"}]}'
done
```

For reproducible UI checks, launch Debug with `-snapshot /private/tmp/pocketd-shots` (optionally `-only server,brains,chat -dark`). Add `-walk /private/tmp/pocketd-demo/Models -pocketd.proOverride off -pocketd.proOffer unavailable` **instead of `-only`** to exercise the real controls with that SmolLM2 download. The walk uses disposable preferences, a local StoreKit stand-in and no calendar access. It checks the live arc, native chat, draft restoration and model shutdown. The `/private/tmp` sandbox exception is Debug-only.

## Desktop differences and release

⌘N starts a chat; ⌘4–6 open Chat, Today and Routines. Drag photos into a compatible chat. Use ⌘, for settings and ⌥⌘D for Desk mode on Server. On-device dictation requires a supported locale. The Mac keeps running in the menu bar, so a routine can run while the window is closed. It catches up after sleep or relaunch. HealthKit, widgets, Watch and phone controls are omitted. Private Cloud Compute requires explicit selection, macOS 27, authorized signing, availability and quota. Personal data relevant to the chosen request may then go to Apple. Release usage reporting is on by default and can be turned off in Privacy.

Before shipping, add the Mac platform to the existing App Store record (`dev.pocketd.app`), verify the shared non-consumable and restore/early-supporter paths, and provision the managed cloud entitlement. Use a fresh build number. Verify the signed build on hardware for permissions, notifications, local speech, login, Shortcuts, network discovery and cloud readiness. Check App Intent metadata in every language, review localized copy and confirm the privacy label matches the shipped manifest.
