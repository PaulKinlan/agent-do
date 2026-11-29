# agent-do

Provider-agnostic autonomous agent loop for JavaScript, built on the [Vercel AI SDK](https://sdk.vercel.ai/). Drives any `LanguageModel` through streaming or non-streaming tool-use iterations until a task completes. Requires **Node.js 22+** and `ai` v7+.

## ⚠️ No sandbox

**`agent-do` is not sandboxed within its working directory: when file tools are enabled, the agent can read, write, edit, and delete files under `--cwd` (default: current directory).** Path-traversal guards prevent escaping that root, not permanent data loss inside it.

- **`--read-only`** blocks writes, deletes, and edits — but the agent can still **read, list, and grep** every file in `--cwd` and send its contents to the model provider.
- **`--no-tools`** disables all file access entirely (including reads). Use this when a directory holds secrets you do not want exposed.
- **Deny list is a path policy, not a boundary:** default rules block sensitive reads (`.env*`, `*.pem`, `*.key`, `.ssh/**`, `.git/objects/**`) and persistence writes (`.git/**`, `.github/workflows/**`, `.vscode/**`, `.claude/**`, `.husky/**`, `.mcp.json`), but hard links are not matched and `createShellTool` does not consult the deny list at all.
- **Adaptive startup warning:** the CLI prints a one-line warning to stderr whenever file tools are enabled (a saved agent's `noTools` / `readOnly` settings override CLI flags so warnings always reflect resolved state).

Before using `agent-do` (especially the CLI):

- Review the task and system prompt before the agent runs.
- Prefer `--read-only` when the agent only needs to inspect files, or `--no-tools` when no file access is needed.
- Work in a directory you are comfortable giving the agent access to, and keep important files backed up or under version control.

**There is no undo.** See [`docs/security.md`](docs/security.md), [`docs/sandbox.md`](docs/sandbox.md), and [`THREAT_MODEL.md`](THREAT_MODEL.md) for the full boundary model.

## Quick Start

### Install

```bash
npm install agent-do
```

The CLI ships with `@ai-sdk/anthropic`, `@ai-sdk/google`, and `@ai-sdk/openai` bundled (declared as optional peers for library consumers) and supports `ollama` and `zai` out of the box. Any Vercel AI SDK `LanguageModel` (Mistral, Groq, Cohere, OpenRouter, Bedrock, xAI, etc.) works via the library API.

### Library

```ts
import { createAgent } from 'agent-do';
import { createMockModel } from 'agent-do/testing';

const agent = createAgent({
  id: 'geography',
  name: 'Geography Agent',
  model: createMockModel({
    responses: [{ text: 'The capital of France is Paris.' }],
  }),
});

const result = await agent.run('What is the capital of France?');
console.log(result); // "The capital of France is Paris."
```

Stream step events with `for await (const event of agent.stream(task))` or inspect token/cost usage with `await agent.runWithResult(task)`.

### CLI

```bash
# One-shot prompt, piped context, or interactive chat REPL
npx agent-do "What is TypeScript?"
git diff --staged | npx agent-do --read-only "Review this diff"
npx agent-do

# Choose provider (anthropic | google | openai | ollama | zai) and provider-native tools
npx agent-do --provider zai --model glm-4.6 "Explain CRDTs"
npx agent-do --provider google --model gemini-3.6-flash \
  --provider-tool googleSearch --allow googleSearch "Latest WebGPU news"

# Save & run reusable agents, local scripts (--script required), shellm prompts, evals, or cron jobs
npx agent-do create reviewer --provider anthropic --system "Review code for bugs"
npx agent-do run reviewer "Check src/index.ts"
npx agent-do run ./my-agent.ts --script "Do something"
npx agent-do ./examples/22-shellm.shellm
npx agent-do eval evals/ --compare anthropic,google,openai --output json
npx agent-do scheduled-tasks list
```

## Development

```bash
npm install            # installs library + all 5 demos/* npm workspaces
npm run typecheck      # tsc --noEmit
npm test               # vitest unit and integration suite (mock models, no API keys)
npm run build          # compile TypeScript to dist/
npm run eval           # mock-tier eval suite (no credentials)
npm run docs           # generate TypeDoc Markdown into gitignored docs/api/
npm run demos:smoke    # credential-free smoke check across all 5 demos
npm run changeset      # record a release note in .changeset/
```

## Architecture

```mermaid
flowchart LR
  Input["Task, Prompt, or /slash-command"] --> Router{"Matches /command?"}
  Router -- "Yes (0 parent tokens)" --> SubAgent["Sub-Agent (Own Model and Tools)"]
  Router -- "No" --> Prompt["System Prompt (Skills and Policies)"]
  Prompt --> Loop["Agent Loop (runAgentLoop / streamAgentLoop)"]
  Loop --> Model["Vercel AI SDK LanguageModel"]
  Model -- "Text only" --> Output["Final Output (RunResult / ProgressEvent Stream)"]
  Model -- "Tool calls" --> Gate["Permissions and onPreToolUse Hook"]
  Gate -- "Allowed" --> Tools["Tools (Workspace / Memory / Shell / MCP / Provider)"]
  Tools --> Guard["Content Guards (Boundary Frame + 256 KB Cap)"]
  Guard -- "Next iteration" --> Loop
  Tools -. "Optional isolation" .-> Sandbox["SandboxApi (just-bash / Host / Custom)"]
```

## Package Entry Points & Layout

```text
agent-do                      Main Node entry: createAgent, loops, tools, stores, sandboxes, skills, policies, routines, MCP, orchestrator, usage
agent-do/testing              createMockModel() deterministic LanguageModel test double
agent-do/eval                 defineEval(), runEvals(), evaluateAssertion() with 13 assertion types & multi-provider comparison
agent-do/prompts              buildSystemPrompt(), interpolate(), builtinTemplates, builtinSections, roleSections
agent-do/stores               MemoryStore, FileEntry, SearchOptions interfaces
agent-do/stores/in-memory     InMemoryMemoryStore (standalone subpath)
agent-do/stores/filesystem    FilesystemMemoryStore (standalone subpath)
agent-do/browser              Browser-safe portable loop, routines, cron validation, and mountRemoteMcpServers (no node: deps)

src/                          Core TypeScript library and `agent-do` CLI
docs/                         Reference manuals and topic guides (`npm run docs` emits TypeDoc into gitignored `docs/api/`)
examples/                     24 single-feature scripts (`npx tsx examples/01-basic-agent.ts`)
demos/                        5 end-to-end npm workspace apps (`npm start -w agent-do-demo-assistant`)
evals/                        Credential-free mock evals (`npm run eval`) and opt-in live evals
```

## Features

- **Provider-agnostic loop** — works with any Vercel AI SDK `LanguageModel` (`anthropic`, `google`, `openai`, `ollama`, `zai`, Mistral, Groq, Bedrock, etc.) via `run()`, `runWithResult()`, or `stream()`.
- **Built-in tool factories & pluggable sandboxes** — `createWorkspaceTools`, `createMemoryTools`, and `createShellTool` backed by `InMemoryMemoryStore`, `FilesystemMemoryStore` (with optional `#15` cross-process file locking), or `SandboxBackedMemoryStore` (`just-bash`, host, or custom `SandboxApi`).
- **Prompt-injection & boundary guards** — `<tool_output>` boundary framing, injection-marker redaction, 256 KB read caps, history staleness redaction (`historyKeepWindow`), deny-list canonicalisation, and SHA-256 provenance trust gating (`~/.agent-do/trusted-agents.json`) for saved agents and `.shellm` `system:` headers.
- **Composable behavior & routing** — `SkillStore` (`SKILL.md`, opt-in `allowSkillInstall`), operator-authored `Policy` modules (`POLICY.md`), named `Routine` macros (`ROUTINE.md`), deterministic pre-model `/slashCommands`, `mountMcpServers()`, and `createOrchestrator()`.
- **Lifecycle, budgets & observability** — `AgentHooks`, `accept-all` / `deny-all` / `ask` permissions, cost estimation for 50+ models with shared `UsageTracker` budgets, and `--log-level` / `AgentConfig.debug` cache & stream telemetry.
- **Automation, testing & evals** — executable `.shellm` prompt scripts, lock-protected `scheduled-tasks` cron runner, `createMockModel()` (`agent-do/testing`), and `defineEval()` / `runEvals()` (`agent-do/eval`).

## Documentation

| Document | Covers |
|---|---|
| [`docs/cli.md`](docs/cli.md) | CLI subcommands & all flags, env vars, piping, saved-agent provenance, `--script` mode, `.shellm` scripts, and `scheduled-tasks` cron runner |
| [`docs/providers-and-tools.md`](docs/providers-and-tools.md) | Installation, providers & Z.ai (GLM), provider-native tools & options, custom tools, history hygiene, tool factories, deny list & `.agent-doignore`, `ToolResult` layering, and `MemoryStore` / file locking |
| [`docs/configuration.md`](docs/configuration.md) | Streaming, multiple agents, conversation history, `/slashCommands`, skills, policies, hooks, permissions, usage limits & shared budgets, and debug observability |
| [`docs/api-reference.md`](docs/api-reference.md) | Package entry points, full exports & types, and TypeDoc build (`npm run docs` → `docs/api/`) |
| [`docs/testing-and-evals.md`](docs/testing-and-evals.md) | `createMockModel()`, 13 eval assertion types, multi-provider comparison, LLM-as-judge, and output formats |
| [`docs/security.md`](docs/security.md) | Policy vs boundary model, shell & hard-link limits, content guards, saved-agent trust store, deny-list rules, and CLI trust gates |
| [`docs/sandbox.md`](docs/sandbox.md) | Pluggable `SandboxApi` contract, `just-bash` & host connectors, network/environment policies, and path canonicalisation |
| [`docs/supply-chain.md`](docs/supply-chain.md) | Direct dependencies, lockfile regeneration rules, transitive audit notes, and release verification |
| [`docs/releasing.md`](docs/releasing.md) | Changesets workflow, pre-1.0 bump rules, and manual `npm run release` process |
| [`docs/speed.md`](docs/speed.md) | Test tiers, `tools/suite-map.tsv`, and CI gate budgets |
| [`docs/examples.md`](docs/examples.md) | Complete index of all 24 [`examples/`](examples/) and 5 [`demos/`](demos/) workspaces |

**Guides & Project Policy:**

- Guides: [Getting Started](docs/guides/getting-started.md) · [Tools](docs/guides/tools.md) · [Hooks & Permissions](docs/guides/hooks-and-permissions.md) · [Skills](docs/guides/skills.md) · [Testing](docs/guides/testing.md)
- Security & Releases: [`THREAT_MODEL.md`](THREAT_MODEL.md) · [`SECURITY.md`](SECURITY.md) · [`CHANGELOG.md`](CHANGELOG.md)
- Runnable samples: [`examples/`](examples/) (`npx tsx examples/01-basic-agent.ts`) · [`demos/`](demos/) (`npm start -w agent-do-demo-assistant`)

## License

Apache 2.0 — see [`LICENSE`](LICENSE).
