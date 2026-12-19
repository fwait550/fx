# fx stable fork

> **This fork runs tools without approval prompts.** A model can run shell commands and read or change files anywhere your OS account has access. Use a separate account or sandbox for untrusted projects. Project MCP servers still need explicit approval.

fx is a minimal coding agent CLI that still comes with batteries included. It's one native binary written in Zig, so there is no runtime to install, and it runs the same on your laptop, in CI, or inside an agent sandbox. Its output is closer to a Unix shell than an IDE, because the conversation prints into your terminal's scrollback instead of filling the screen.

fx is meant to be embedded and extended. Scripts call it with `fx ask`, editors connect over the Agent Client Protocol (ACP), and JavaScript apps run the same agent core through [libfx](sdk/README.md) with their own tools. Skills, MCP servers, and your project's `AGENTS.md` add to what the agent knows and can do.

## Terminal controls

| Key or command | Behavior |
| --- | --- |
| `Ctrl+T` | Show or hide thinking text the provider streams in the live conversation. Some providers send only a progress signal. |
| `Shift+Tab` | Cycle through the current model's effort levels and the default. An active turn keeps its original level. Menus keep their own navigation. |
| `/tree` | Choose a prompt to edit in a new branch, continue after a reply, or reopen a related branch. Each branch has its own session ID. |
| `/resume` | Browse saved sessions by folder. `[current]` marks the open session. Press Backspace with an empty search or Delete, then Enter to delete a closed session. Esc cancels. |
| `/reload` | Reopen the conversation with fresh configuration and terminal state. Wait for replies, drafts, and background commands to clear. Repeat the command to cancel a pending reload. |
| `/reload shell` | Read shell startup files again on the next command. |

## Features

- **Small and fast**: CI fails a pull request if any benchmarked command, such as `fx help` or `fx status --json`, takes longer than 2 ms on Linux ([benchmarks](benchmarks/)). Stable releases for Apple silicon must also fit under a fixed size limit.
- **Built-in tools**: fx finds, reads, and edits files, runs shell commands, searches the web and reads URLs, and delegates work to subagents. A development server or file watcher can keep running while it works ([tools](https://fx.sh/docs/capabilities/tools)).
- **Model choice**: sign in to Vercel AI Gateway, use a Google AI Ultra plan or a Gemini API key, use a ChatGPT or Grok subscription, or connect an OpenAI-compatible Chat Completions endpoint such as Ollama or OpenRouter ([custom model connections](https://fx.sh/docs/configure-fx/custom-model-connections)).
- **Inline output**: you can scroll, search, and copy the conversation like any other command's output, and tmux bindings and copy mode keep working. Terminals that support the [Program Status Protocol](https://www.superlogical.com/rex/docs/build/program-status) can also show when fx is busy or waiting for you.
- **Your own shell**: commands run in your login shell, with your aliases, functions, and `PATH`. fx runs your startup files once and reuses the result until one of them changes, so a slow `.zshrc` doesn't slow down every command. Commands also receive `AI_AGENT=fx` in their environment, so development tools can detect fx.
- **Sessions**: fx saves your conversations under `~/.fx/sessions/`, and `fx -c` picks up where you left off in a project. Text you typed in the input box and did not send is saved a moment after you stop typing, so it comes back after a crash, a restart, or a closed window. When a conversation fills the model's context, fx compacts older turns but keeps their full text on disk, where the agent can look it up ([sessions](https://fx.sh/docs/using-fx/sessions)).

## Install

Download your platform's archive and checksum from [this fork's releases](https://github.com/fwait550/fx/releases/latest). Verify the checksum and extract the archive. For example, on Linux x86_64, run the following in the download directory.

```bash
sha256sum -c fx-linux-x86_64.tar.gz.sha256
tar -xzf fx-linux-x86_64.tar.gz
FX_AUTO_UPGRADE=0 ./fx --version
```

The macOS builds lack Apple Developer ID signing and notarization. Set `FX_AUTO_UPGRADE=0` when running this fork to keep the upstream updater from replacing it. The upstream installer and `fx upgrade` install upstream builds.

## Quick start

Sign in with one of these:

```bash
fx login                    # choose a provider
fx login vercel             # Vercel AI Gateway
fx login vercel --api-key   # AI Gateway API key
fx login google             # Google AI Ultra plan
fx login google --api-key   # Gemini API key
fx login codex              # ChatGPT subscription
fx login grok               # Grok subscription
```

Then open a project and start fx:

```bash
cd your-project
fx
```

Type what you want done and press Enter. `/help` lists the slash commands. If something doesn't work, run `fx doctor --all` to check your setup, or name one part, such as `fx doctor mcp`.

To send one request without the interactive shell, use `fx ask`. Add `--json` when a script needs to read the result:

```bash
fx ask "explain the changes in this repository"
fx ask --json "summarize the failing tests" | jq -r .final_output
```

## Embed and extend

| Surface | Use it for |
| --- | --- |
| <code>fx&nbsp;ask</code> | One request from a script or CI job. `--json` returns structured output, and `--resume` continues a saved session. |
| <code>fx&nbsp;acp</code> | Editors and other [Agent Client Protocol](https://fx.sh/docs/using-fx/acp) clients, over stdio. |
| [libfx](https://www.npmjs.com/package/libfx) | The agent core as a JavaScript library, built as a native Node.js addon and as WebAssembly. `createFxAgent()` runs an agent with your own tools, MCP clients, and skills, and `createFxTerminal()` embeds the fx terminal. |

The [libfx README](sdk/README.md) and the [libfx docs](https://fx.sh/docs/lib) cover the API. The WebAssembly build is experimental.

The CLI also picks up these extensions:

- **Skills**: fx loads skills from `.fx/skills` and `~/.fx/skills`, and from `.agents/skills` and `~/.agents/skills`, the shared folders of the [Agent Skills](https://agentskills.io) standard. fx does not read other tools' folders, such as `.claude/skills`. The model sees each skill's name and description and reads the full instructions only when it needs them, so installed skills take little room in the context ([skills](https://fx.sh/docs/capabilities/skills)).
- **MCP servers**: `/mcp add slack` sets up Slack, and `fx mcp` manages servers from your terminal. A server's tool schemas load when the model looks for them ([MCP](https://fx.sh/docs/capabilities/mcp)).
- **Project instructions**: fx follows the `AGENTS.md` in your project, nested `AGENTS.md` files for the directories they cover, and `~/.fx/AGENTS.md` for your own instructions across projects ([project instructions](https://fx.sh/docs/configure-fx/project-instructions)).

## Examples

[`examples/`](examples) has small libfx apps you can run with an AI Gateway API key:

- [`node-chat`](examples/node-chat): a terminal chat with streamed replies.
- [`browser-agent`](examples/browser-agent): the agent in WebAssembly behind a plain HTML form.
- [`nextjs-agent`](examples/nextjs-agent): a Next.js App Router form with a streaming route handler.
- [`nuxt-agent`](examples/nuxt-agent): the same idea in Nuxt, with a Nitro route.

## Documentation

The [upstream manual](https://fx.sh/docs) describes the original release. Use `fx --help` and `/help` for the commands in this fork.

## For coding agents

To learn fx, read the manual as Markdown. [fx.sh/llms.txt](https://fx.sh/llms.txt) indexes every page, [fx.sh/llms-full.txt](https://fx.sh/llms-full.txt) puts the whole manual in one file, and adding `.md` to any docs URL returns that page as Markdown. For the flags of the installed version, run `fx <command> --help`.

To run fx from your own tools, use `fx ask`. It takes the prompt as arguments or on stdin, writes its result to stdout and progress and diagnostics to stderr, and exits with a nonzero status when the request fails. With `--json`, the final answer is in `final_output`.

To inspect a user's setup, run `fx status --json` for configuration and runtime information, or `fx doctor --all --json` for health checks. Neither changes the setup.

To change fx itself, read [AGENTS.md](AGENTS.md) first, then build and verify the change as described in [Contributing](#contributing).

## Contributing

You need [Zig 0.17.1](https://ziglang.org/download/) to build fx:

```bash
git clone --branch stable https://github.com/fwait550/fx.git
cd fx
zig build
./zig-out/bin/fx
```

Test your changes with the freshly built `./zig-out/bin/fx`, because a bare `fx` may be an older copy on your `PATH`.

Google AI Ultra plan sign-in uses fx's own Google OAuth client. Forks and redistributions of fx must register their own Google OAuth client and must not reuse fx's. Google gives a new client plan sign-in only after it approves that client. A Gemini API key works with any build. [CONTRIBUTING.md](CONTRIBUTING.md#set-up-a-checkout) shows where the client goes.

`zig build test` runs the unit tests, which sit next to the code they cover. The end-to-end tests in [`tests/e2e/`](tests/e2e) drive the built binary through tmux and need [Bun](https://bun.sh).

The source is laid out like this:

```text
fx/
├── src/
│   ├── main.zig     entry point that wires everything together
│   ├── core/        agent loop, sessions, config, permissions, MCP, skills
│   ├── builtins/    built-in tool specs, providers, and the system prompt
│   ├── tools/       built-in tools: files, shell, web, skills, subagents
│   ├── ui/          terminal rendering and input
│   ├── gateway/     model provider transport
│   ├── mcp/         MCP engine
│   └── acp/         Agent Client Protocol server
├── sdk/             libfx, the JavaScript library
├── tests/           end-to-end tests and model evals
└── benchmarks/      startup, memory, and latency benchmarks
```

Read [CONTRIBUTING.md](CONTRIBUTING.md) before you open a pull request. It covers verification, CI, and PR labels. If a coding agent is helping you, point it at [For coding agents](#for-coding-agents).

## Security

Report vulnerabilities through the [contact page](https://fx.sh/contact) instead of a public issue.

## License

[Apache-2.0](LICENSE). Third-party licenses and attributions are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Credits

Interface sounds by [cuelume](https://github.com/Danilaa1/cuelume).
