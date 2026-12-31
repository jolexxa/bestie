# 🥺 Bestie

![made_in_minnesota_badge] [![License: MPL 2.0][license_badge]][license_link] ![prs_welcome_badge]

Bestie is a native terminal coding agent harness that gives you total visibility into what it's doing. Bestie can't sneak anything past you.

> [!TIP]
> ✨🦾💖 _Now with unlimited, free AI!_
>
> The new `bestie_server` operates llama.cpp at a low level to provide token-precise bookkeeping for multiple streams of inference, enabling you to use subagents that compact over time, all without fear of KV cache overruns.

<https://github.com/user-attachments/assets/11e6ffce-0eb2-46d5-a97b-fa9d3fbb1ef9>

Bestie supports Windows x64, Apple Silicon, and Linux x64.

🦾 Bestie is for people who want total power over robots.

...and **Bestie is brand new and should be considered to be in alpha still.** 🤓

You can help! Try it out, file some issues, write some code, or send me an angry letter!

![Bestie Screenshot Card](./docs/bestie_card.png)

## 💖 Highlights

- 🥹 For users:
  - [x] 🔍 details pane with inputs/outputs for every action visible
  - [x] 📦 cross-platform sandbox
    - [x] 🔒 wide read access, limited writes to directory
    - [x] 🌐 configurable network access levels
  - [x] 🎨 command palette
  - [x] 💾 session save and load
  - [x] 🔌 providers:
    - [x] 🎆 fireworks.ai
    - [x] 🛣️ openrouter.ai
    - [x] 🏠 OpenAI-compatible servers and hosted presets
    - [x] 🦙 local GGUF models with optional vision projectors
  - [x] 🖥️ terminal emulator / multiplexer (for your convenience)
  - [x] ⏪ rewind conversation
- 🤖 For robots:
  - [x] 🔌 ACP agent over stdio with local and hosted models
  - [x] 🧰 MCP client for tools supplied by the ACP host
  - [x] ⏳ background jobs
  - [x] 🐚 agentic terminal shells
  - [x] 👥 subagents
  - [x] 🗜️ compaction (automatic and at-will)
  - [x] 🏖️ sandbox-able bash environment provided for every OS
  - [x] 🧵 parallel tool execution / thread pools
  - [x] 🪝 pull-based paradigm for long outputs and shell processes
  - [x] 🌍 Internet access with [curl-impersonate](https://github.com/lwthiker/curl-impersonate) to reduce likelihood of getting captcha'd
- ✨ Just-cuz:
  - [x] 🎭 themes
  - [x] 🐮 mascot characters
  - [x] 🧮 ASCII math renderer (yup!)
  - [x] 🎛️ visual options menu (in case you're tired of staring at json)
  - [x] 📜 terminal and markdown text reflowing w/ scroll position preservation
  - [x] 🖱️ mouse support

## 🛣️ Roadmap

- [ ] skills
- [ ] agents.md
- [ ] localization
- [ ] inline skill references / text field improvements
- [ ] plans and todo's

^ I need time to make sure these get done well.

## 📦 Install from Binary

```sh
curl -fsSL https://raw.githubusercontent.com/jolexxa/bestie/main/install.sh | bash
```

This downloads the latest release for your platform and installs it to `~/.local/bin/`.

> [!NOTE]
> Windows users should have developer mode turned on. They will also need to approve a one-time elevation prompt on the first run and wait a few minutes for the one-time sandbox initialization to complete (it takes a bit to provision wide-read access on Windows). On better operating systems, the first startup is instantaneous after any OS-notarization verifications complete (looking at you, Apple).
>
> Lastly, Windows users will be subjected to a (typically shorter) additional sandbox setup per-directory the first time bestie runs in that directory, with wait time depending on the contents. If you don't like this, please use a better (unix) operating system. Our sandbox approach was chosen for its simplicity and compatibility with Windows 10, in addition to only requiring administrator elevation on the very first run of the app.

## Command line

Run `bestie` or `bestie chat` to open chat. Use `bestie --help` to list
commands and `bestie help acp` for ACP options.

## Voice calls

Select a chat model, then open **Ctrl+P → Call VOICE**. The first call
offers the English speech pack (about 775 MB) or a text-only conversation.
Bestie reuses a verified recognizer from an earlier install when available,
reducing the download to about 76 MB. **Download voice models** shows progress,
sources and terms. You can pause, resume or remove the pack there.
Interrupted downloads wait for you to resume them. Each file has one
download owner across Bestie windows, including GGUF downloads.

After installation, choose **Call VOICE** again. Recognition and synthesis
run locally on the CPU using the default microphone and speakers. Audio
stays on this computer. The selected chat model receives transcribed text
and any conversation excerpts VOICE reads. Hosted models receive that text
over the network.

Use **Ctrl+P → Choose voice** to search 42 English voices by name or
region. Tilly (UK) is the default. Bestie saves your choice and uses it
for the next spoken reply. All voices are included in the speech pack.

VOICE has its own conversation. It can read the primary agent's progress,
send it a request and watch for updates. Switch chats without ending the
call. **F8** toggles the microphone. If echo cancellation is unavailable,
**F8** opens the microphone for one utterance or mutes it early. The dot
beside **Listening** becomes a level meter when you speak. **F9** hangs up.
Stopping playback leaves the written reply in the conversation.

Run `bestie voice-self-test` to check the voice libraries without opening
the microphone or speakers. If the speech pack is installed, the check also
synthesizes and transcribes speech. On a clean install, the check verifies
the setup screen and leaves the models uninstalled. Use
`bestie voice-self-test --install-test-pack` to download them explicitly.

## 🦙 Local Models

Bestie can run GGUF models on your own machine. Bring your own, or download them from Hugging Face through the command palette.

Bestie finds models in two places:

- `~/.bestie/models/` is where Bestie saves models you download and manage through it.
- `models.paths` lists any other folders to search, such as an LM Studio or Hugging Face cache.

Bestie recognizes prompt profiles for Qwen, gpt-oss, Gemma 4, GLM-4, and Muse Glimmer 1.5. If detection fails, choose a profile in **Installed models** to try the model. Loading, reasoning, and tool calls depend on compatibility.

You can download a GGUF projector alongside a model or separately. In **Installed models**, press `i` on a model and open **Projector** to review automatic matches, select an installed file, or disable pairing. Switching models never downloads a projector.

Models run using `bestie_server`, a small llama.cpp server that ships beside `bestie`. Only one Bestie process can own the local server at a time. Close the interactive app before starting a local ACP agent.

### Show a local model an image

Select a vision model with a compatible projector. Mention a file path in chat or in an ACP prompt, for example `Use view_image to inspect ./screenshots/settings.png. Which option is selected?` The agent reads the file through the workspace sandbox when enabled.

Bestie keeps a snapshot with the conversation so the model can still see the image if the original changes. Hosted and text-only models see a text placeholder. Bestie keeps the pixels local. **Clear all conversations** in the command palette deletes other conversations and their snapshots while keeping the current conversation.

### Give a tool the GPU

For a short GPU-intensive task, ask the agent to run a foreground command with `bash` and `gpu` set to `"exclusive"`. An MCP server can request the same behavior by putting `"_meta": {"gpu": "exclusive"}` on the tool definition.

Bestie waits for active inference to finish, saves the model state in RAM and unloads the local model and projector. Exclusive tools run one at a time. After the queue drains, Bestie restores the model and all local agents together. The timeline shows the reload.

Keep GPU work in the foreground and release resources before returning a tool result. Bestie cannot control unrelated processes or detached children. If it loses confirmation that the tool finished, check the job before restarting the built-in server. Retrying a tool could repeat its effects.

## 🔌 Using Bestie from an ACP client

Configure your editor or other ACP v1 client to launch one of these commands over stdio. Bestie uses the saved model by default. A `--model` override lasts for the process and leaves your settings unchanged.

```sh
bestie acp
bestie acp --model 'local:<installed-model-id>'
```

The client sends an absolute `cwd` and a list of stdio MCP servers in `session/new` or `session/load`. Use an empty list for Bestie's usual tools alone. Bestie runs the supplied commands as your user, so only configure servers you trust. Their tools appear alongside the built-ins. Bestie sends sandbox write requests to the client, and new approvals expire with the session.

Each process handles one session and one prompt at a time. To check recovery, ask Bestie to rename a test note, save the session ID, then close stdin. Restart with the same model and load that ID with the server list. The client should see the original tool call during replay, and the notes server should see just one rename. Bestie closes its MCP processes on exit. The local server stays up until its last active request or session ends.

## ⚙️ Configuration

Press `Ctrl+O` to open the options menu inside Bestie.

Everything you change is saved to `~/.bestie/bestie.json`. You can edit that file by hand, too—just make sure Bestie is closed first.

Every field is optional. The [schema](./bestie.schema.json) lists every field with a description and its default.

```json
{
  "$schema": "https://raw.githubusercontent.com/jolexxa/bestie/main/bestie.schema.json",
  "provider": {
    "model": "openrouter:openai/gpt-4o-mini",
    "openrouter": { "apiKey": "your-api-key" }
  },
  "models": { "paths": ["/Users/me/.lmstudio/models"] },
  "app": { "sandboxNetworkTier": "local" }
}
```

Models are named `provider:model`. Open **Providers** in the options menu to configure OpenRouter or Fireworks, add an OpenAI-compatible endpoint, or open Local model management. **Choose model** opens the existing model picker with that provider selected; it does not change your usual model-picker filter.

Generic endpoints have only two editable fields: the absolute base URL and an optional API key. Choose **Custom endpoint**, **NeuralWatt**, **Charm Hyper**, **Synthetic**, or **OpenCode**, edit the fields, and explicitly **Save**. Hosted presets supply the OpenAI-compatible base URL; you only need to paste an API key. Multiple endpoints can coexist. For example:

```json
{
  "provider": {
    "model": "synthetic:syn:large:text",
    "endpoints": {
      "synthetic": {
        "displayName": "Synthetic",
        "baseUrl": "https://api.synthetic.new/v1",
        "apiKey": "your-synthetic-api-key",
        "contextWindow": 32768
      },
      "local-server": {
        "displayName": "Local server",
        "baseUrl": "http://localhost:8080/v1",
        "contextWindow": 32768
      }
    }
  }
}
```

The object key in `provider.endpoints` is the stable provider ID used in `provider:model`. Endpoint names and context windows remain in the JSON for compatibility but are not editable in the Providers screen. Legacy `provider.custom` settings are imported into this map on startup.

## 😭 On Creating Coding Agents

I would have never attempted to create a coding agent if I had known how difficult it was.

In addition to complex terminal UI demands (text selection, markdown renderers, terminal multiplexing), there are many other systems, like provider management, tool execution, sandboxing, conversation compaction, external API's, and configuration systems with complex disk management, network, memory, and state management constraints.

On top of all that, Bestie supports Windows, macOS, and Linux, meaning that it has to be structured in such a way that each abstraction has specific implementations for platform-aware code (of which there is a lot). The way in which pseudo-terminals, system information, clipboards, dynamic library resolution, process spawning, and sandboxes are handled varies wildly across each operating system. Finding the right shape requires a mind-numbing amount of refactors.

Finally, Bestie contains a large amount of tool scripts for resolving external native libraries and supporting executables, generating acknowledgements, providing third party notices, and the like.

All of these features and specializations mean that Bestie has a massive surface area spanning numerous technical and academic domains. There's truly something here for everyone!

## 🎯 Why Dart?

Bestie is written in [Dart](https://dart.dev/): an "approachable, portable, and productive language for high-quality apps on any platform." Dart applications are natively compiled, allowing them to start rapidly while still benefiting from the ergonomics of a built-in runtime and garbage collector.

Dart [runs well](https://filiph.net/flutter-performance/030-is-dart-fast-enough.html), is [type-safe](https://dart.dev/language/type-system), and is [mathematically sound in its handling of nullability](https://dart.dev/null-safety). As a bonus, written code tends to be enjoyably succinct, due to how the `_` is used as a prefix for private symbols, and the [formatting is automatic and universally agreed upon](https://github.com/dart-lang/dart_style).

Dart's biggest strength, however, comes from its co-evolution with Flutter. Flutter is Google's answer to cross-platform app development, competing with the likes of frameworks such as React Native. Dart's garbage collector has been tuned for use in a frame-painting event-loop, specifically Flutter's, meaning that FPS jank is essentially non-existent. This positions Dart as incredible choice for front-end development.

Dart is uniquely suited to integrate with native libraries, due to its incredible [FFI generator](https://pub.dev/packages/ffigen) that materializes C header files into Dart bindings. Bestie makes use of this generator extensively to handle the quirks of all the major desktop operating systems.

There's also a [wonderfully rich ecosystem](https://pub.dev/), [community](https://discord.com/invite/Qt6DgfAWWx), and set of [best practices](https://engineering.verygood.ventures/) that have been established.

Bestie makes extensive use of Dart isolates. Isolates are Dart's remarkably easy to use and opinionated threading model. By using isolates, apps are able to orchestrate fairly sophisticated concurrency without needing to worry about heaps, locks, or other lower-level concerns.

Essentially, Dart's biggest strengths are that it is type-safe, works out of the box, is highly opinionated (meaning that there's usually only one way to do something), needs no transpilers, is friendly to rapid iteration (due to providing both a just-in-time \[JIT\] compiler used in development and an ahead-of-time \[AOT\] compiler for release builds), interops smoothly and natively on every platform, and compiles to a native executable.

## 🎬 Credits

Bestie is standing on the shoulders of giants, so to speak, and could not exist without many wonderful open source libraries. Please see the [credits](./CREDITS.md) for the full list.

Original Bestie packages are licensed under the Mozilla Public License 2.0. Other vendored or ported packages retain their permissible license near their source code.

---

[license_badge]: https://img.shields.io/badge/License-MPL_2.0-brightgreen.svg
[license_link]: https://opensource.org/licenses/MPL-2.0
[made_in_minnesota_badge]: https://raw.githubusercontent.com/jolexxa/bestie/refs/heads/main/docs/minnesota.svg
[prs_welcome_badge]: https://img.shields.io/badge/PRs-welcome-brightgreen.svg
