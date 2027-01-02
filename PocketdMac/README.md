# Pocketd for Mac

Run a downloaded model on an Apple silicon Mac and use it from chat, a browser, or an Ollama or OpenAI client. The menu bar stays available after the window closes. A question lights the arc; bursts of streamed output light the way back. The lights use delivery times. The window shows the current client and recent addresses that received an answer in the last five minutes. It never puts the words on the arc or in the request log. Reduce Motion keeps the arc still. The server switch has a short chime (Settings → General) and trackpad feedback on supported Macs.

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

Choose a brain in setup. **Ask Pocketd** goes straight from the optional connections step to chat after the intro offer. With Apple Intelligence ready on macOS 26+, chat needs no download. Calendar, Reminders and a morning notification are optional. For the **Pro server**, get a model in Brains (⌘2). ⌘F filters the local catalogue. Hugging Face has a separate search field. The gauge estimates memory from file sizes (≈), including any image projector. Once the model header is available it accounts for the context cache. Download buttons show the file size. Transfers run in the Mac app, continue with the window closed, and pause on Quit. Resume picks up where the server permits.

Server (⌘1, ⌥⌘S to switch) starts on this Mac alone, normally at `http://127.0.0.1:11434`. Copy its key and address. Right-click the address for OpenAI (`/v1`) or Ollama (root). To pair another device, select the local network, open the address in a browser and enter the one-use code. Use a trusted network: HTTP is unencrypted. ⌥⌘P gets a new code; ⌥⌘B opens web chat. Click a recent request for its details in Requests (⌘3, up to 200 entries in memory). Clients cannot use Apple models or access your day.

**Local proof:** the Debug executable accepts `-serve /private/tmp/pocketd-demo -port 11534 -brain smollm2-360m -ask "Hello"`. This downloads the small catalogue model into that folder, starts loopback only, and prints a temporary key. Set `KEY` in a second shell to that value. Stop the executable with Control-C when done.

```sh
for route in api/chat v1/chat/completions; do
  curl -NsS "http://127.0.0.1:11534/$route" -H "Authorization: Bearer $KEY" \
    -H 'Content-Type: application/json' \
    -d '{"model":"smollm2-360m","stream":true,"messages":[{"role":"user","content":"Why are leaves green?"}]}'
done
```

For UI checks, launch Debug with `-snapshot /private/tmp/pocketd-shots` (optionally `-only server-room,brains-library,chat-long -large -dark`). For the live walkthrough, use `-snapshot /private/tmp/pocketd-walk -walk /private/tmp/pocketd-demo/Models -pocketd.proOverride off -pocketd.proOffer unavailable -extended`. It exercises the real controls with SmolLM2, disposable preferences and a local store fixture. It captures the switch and stream, checks ten chats, Undo, draft recovery and shutdown. The `/private/tmp` sandbox exception is Debug-only.

## Desktop differences and release

⌘N starts a chat; ⌘4–6 open Chat, Today and Routines. Drag photos into a compatible chat. ⌘+, ⌘− and ⌘0 adjust chat text. Use ⌘, for settings and ⌥⌘D for Desk mode. Undo for a single deleted chat (15 seconds) or a cleared request log (12 seconds) lives in memory. Bulk erasure is permanent. Routines run with the window closed and catch up after sleep. HealthKit, widgets and Watch controls are omitted. Dictation needs a supported locale. Private Cloud Compute requires explicit selection, macOS 27, authorized signing, availability and quota. Relevant personal data may then go to Apple. Release usage reporting defaults to on; change it in Privacy.

Before shipping, add the Mac platform to the existing App Store record (`dev.pocketd.app`), verify the shared non-consumable and restore/early-supporter paths, and provision the managed cloud entitlement. Use a fresh build number. Verify the signed build on hardware for permissions, notifications, local speech, login, Shortcuts, network discovery and cloud readiness. Check App Intent metadata in every language, review localized copy and confirm the privacy label matches the shipped manifest.
