# Claude Chat (Flutter)

A minimal chat app that talks to Claude through the Anthropic Messages API.
One screen, streaming replies, conversation history — nothing else.

It exists as the demo project for an article about connecting **Claude Code** to a
running Flutter app with the **Dart and Flutter MCP server**: a small, real app
where the agent can find and fix layout bugs on its own.

## Run

You need Flutter (stable) and an Anthropic API key from
[console.anthropic.com](https://console.anthropic.com/).

```bash
cp secrets.example.json secrets.json   # then put your key into secrets.json
flutter pub get
flutter run -d macos --dart-define-from-file=secrets.json
```

`secrets.json` is in `.gitignore`, so the key never ends up in git.

Optional: choose a different model (default `claude-opus-5-5`) by adding
`"CLAUDE_MODEL": "claude-haiku-5-5"` to `secrets.json`.

## How it works

- `lib/claude_client.dart` — plain HTTP + Server-Sent Events. Dart has no
  official Anthropic SDK, so the client calls `POST /v1/messages` with
  `stream: true` and yields `text_delta` chunks as they arrive.
- `lib/chat_screen.dart` — message list, input bar, error banner.
- `test/claude_client_test.dart` — SSE parsing and error handling with a mock
  HTTP client (no network, no key).

## About the API key

The key is passed with `--dart-define` at run time and is **not** in the source
code. That is fine for a local demo, but anything compiled into an app can be
extracted from it. For an app you ship to other people, keep the key on a
server and let the app call your server instead.

## Note for external exFAT disks

macOS writes `._*` files on exFAT volumes, which breaks code signing of the
macOS build. If the project lives on such a disk, point `build/` to an internal
disk (`ln -s ~/some/internal/dir build`) and run `dot_clean -m .` when tests or
builds complain about `._` files.

## License

MIT
