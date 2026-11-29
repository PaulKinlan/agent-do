# CLI, Shellm Scripts & Scheduled Tasks

Run `agent-do` directly from the command line (`npx agent-do`), execute plain-text `.shellm` prompt files, or drive overlap-safe cron jobs with `agent-do scheduled-tasks`.

> **⚠️ Blast-radius reminder:** File tools (`--cwd`, default current directory) are **enabled by default** and are **not sandboxed** within `--cwd`. Use `--read-only` to block writes/edits/deletes, or `--no-tools` to disable all file access including reads. See [security.md](security.md) for the full boundary model.

## Quick usage

```bash
# One-shot task
npx agent-do "What is TypeScript?"

# Pipe content as context
cat README.md | npx agent-do "Summarize this"

# Pipe + prompt merged
echo "function add(a, b) { return a + b }" | npx agent-do "Review this code"

# Interactive chat REPL
npx agent-do

# Choose provider and model
npx agent-do --provider google --model gemini-3.6-flash "Hello"

# Create a reusable agent
npx agent-do create code-reviewer --provider anthropic --system "Review code for bugs"

# Run a saved agent by name
npx agent-do run code-reviewer "Review this function"

# List saved agents
npx agent-do list

# Run a custom agent script (.js/.mjs/.cjs/.ts files); --script is required
npx agent-do run ./my-agent.ts --script "Do something"

# Run eval cases
npx agent-do eval evals/basic.ts

# Compare providers
npx agent-do eval evals/ --compare anthropic,google,openai --output json
```

## Subcommands & CLI options

```text
npx agent-do [options] [prompt]          One-shot or interactive
npx agent-do create <name> [options]     Create a reusable agent config
npx agent-do list                        List saved agents
npx agent-do run <name|file> [task]      Run a saved agent OR a script file
npx agent-do eval <file|dir> [options]   Run evals
npx agent-do scheduled-tasks <verb>      Cron-driven runs (run|list|status|install|start)
```

| Flag | Description | Default |
|---|---|---|
| `--provider <name>` | `anthropic` \| `google` \| `openai` \| `ollama` \| `zai` | `anthropic` |
| `--model <id>` | Model ID (`claude-sonnet-5`, `gemini-3.6-flash`, `gpt-5.6-terra`, `llama3.2`, `glm-4.6`) | Provider default |
| `--system <prompt>` | System prompt | `"You are a helpful assistant."` |
| `--cwd <dir>`, `--working-dir <dir>` | Working directory for workspace tools | Current directory |
| `--memory <dir>` | Memory directory for `--with-memory` (and default parent for `scheduled-tasks.json`) | `.agent-do` |
| `--with-memory` | Enable memory tools (private agent scratchpad) | `false` |
| `--read-only` | Block all writes (workspace + memory) | `false` |
| `--exclude <globs>` | Extra deny-list patterns (comma-separated, gitignore-style; repeatable) | `[]` |
| `--include-sensitive` | Bypass built-in sensitive-file deny list (`.env`, `.ssh`, etc.) | `false` |
| `--max-iterations <n>` | Max outer loop iterations | `20` |
| `--no-tools` | Disable all file tools | `false` |
| `--allow <tools>` | Comma-separated tool names bypassing confirmation prompts (e.g. `write_file,googleSearch`) | `[]` |
| `--accept-all` | Accept every tool call without prompting (instead of TTY confirmation / non-TTY fail-closed) | `false` |
| `--verbose` | Show per-step thinking + tool summaries (stderr) | `false` |
| `--show-content` | With `--verbose`: also include each tool's full result | `false` |
| `--log-level <level>` | `silent` \| `info` \| `verbose` \| `debug` \| `trace` (overrides `--verbose` / `--show-content`) | `info` |
| `--script` | Required for `run <path>` to import local JS/TS files | `false` |
| `-y, --yes` | Skip interactive prompts (`--script` confirmation and tool permissions; does **not** imply `--trust-agent-config`) | `false` |
| `--trust-agent-config` | Accept instructions from an unvetted saved agent config or `.shellm` `system:` frontmatter and record its hash | `false` |
| `--provider-tool <name>` | Enable a provider-native tool (repeatable or comma-separated) | `[]` |
| `--provider-options <json>` | Provider-specific options forwarded to every model call, e.g. `'{"google":{"useSearchGrounding":true}}'` | `undefined` |
| `--json` | JSON output | `false` |
| `--output <fmt>` | `console` \| `json` \| `csv` (`eval` only) | `console` |
| `--compare <providers>` | Compare providers, comma-separated (`eval` only) | `undefined` |
| `--concurrency <n>` | Parallel eval cases (`eval` only) | `1` |
| `--tasks <path>` | Tasks registry file (`scheduled-tasks` only) | `<memoryDir>/scheduled-tasks.json` |
| `-h, --help` | Show CLI help | `false` |

### Environment variables

| Variable | Purpose |
|---|---|
| `ANTHROPIC_API_KEY` | API key for `--provider anthropic` |
| `GOOGLE_GENERATIVE_AI_API_KEY` | API key for `--provider google` |
| `OPENAI_API_KEY` | API key for `--provider openai` |
| `OLLAMA_BASE_URL` | Override Ollama OpenAI-compatible endpoint (default `http://127.0.0.1:11434/v1`) |
| `ZAI_API_KEY` | API key for `--provider zai` |
| `ZAI_BASE_URL` | Override Z.ai endpoint (default `https://api.z.ai/api/paas/v4`, or `https://api.z.ai/api/coding/paas/v4` for GLM Coding Plan) |
| `AGENT_DO_TRUST_STORE` | Override saved-agent provenance trust store path (default `~/.agent-do/trusted-agents.json`) |

## Piping

Piped stdin is merged with the command-line prompt:

| stdin | prompt | result |
|---|---|---|
| no | `"Hello"` | Task: `"Hello"` |
| `"context"` | no | Task: `"context"` |
| `"context"` | `"Summarize"` | Task: `"Summarize\n\n---\n\ncontext"` |
| no | no | Interactive mode |

## Tools: workspace vs memory (and startup warnings)

agent-do splits file access into two distinct concepts so the agent knows whether it's touching your project or its own notes:

- **Workspace tools** (`read_file`, `write_file`, `list_directory`, `grep_file`, `find_files`, `edit_file`, `delete_file`) are enabled by default and rooted at `--cwd` (defaults to the current directory). This is what most CLI users want — the agent reads and modifies real project files.
- **Memory tools** (`memory_read`, `memory_write`, `memory_list`, `memory_delete`, `memory_search`) are opt-in via `--with-memory`. They give the agent a private, per-agent scratchpad under `--memory` (default `.agent-do/`). Use memory when you want the agent to remember notes or plans across runs without scribbling on the project.

Both respect `--read-only`. To disable all file access, use `--no-tools`.

The CLI prints a one-line warning to stderr on every run that has file tools enabled, so the blast radius is visible up front. The warning text adapts to the resolved configuration (read-only vs full read/write), and a saved agent's `noTools` / `readOnly` settings win over CLI flags so you don't get a misleading "no tools" warning when a saved config silently re-enables them.

For the built-in sensitive-file deny list, `.agent-doignore`, and `ToolResult` output layering, see [providers-and-tools.md](providers-and-tools.md#sensitive-file-deny-list) and [security.md](security.md).

## Saved agents and provenance

`agent-do create <name>` writes `.agent-do/agents/<name>.json`, and `agent-do run <name>` finds it by walking **up** from the working directory (closest ancestor wins, like `.git`). That lookup means a config can reach you from somewhere other than yourself: a cloned repository, a checked-out branch, an extracted tarball, a shared workspace. Its `systemPrompt` becomes the agent's system prompt — the highest-trust position in the model's context, with the agent's tools attached.

So provenance is recorded rather than assumed. `create` records the SHA-256 of the bytes it wrote in `~/.agent-do/trusted-agents.json` (override the path with `AGENT_DO_TRUST_STORE`). `run` promotes a config's `systemPrompt` only while the file still hashes to a recorded value; a config that was never recorded, or one that changed after it was recorded, is refused **before** any model call, tool construction, or memory write:

```text
[agent-do] Saved agent config /repo/.agent-do/agents/reviewer.json has not been trusted on this machine.
[agent-do] This file was not created by `agent-do create` on this machine, or its content changed after it
           was recorded, so its systemPrompt is not promoted to the trusted system tier. Re-create it with
           `agent-do create`, or re-run with --trust-agent-config to accept this exact content.
```

`agent-do list` marks such configs `(untrusted config)`, so a planted agent is visible before anyone runs it. `--trust-agent-config` accepts the current content and remembers it, which is what a shared project config needs once. `-y`/`--yes` does **not** imply it: skipping a prompt is a statement about interactivity, not about whose instructions you are willing to adopt.

Two edges worth knowing:

- **It is a hash, not a signature.** The record says "this machine's operator sanctioned this content", which is the property that decides whether the text belongs in the system tier. It does not claim the content is safe: `--trust-agent-config` will accept a hostile config, just as `--script` will run a hostile script. Both are explicit decisions instead of a directory lookup nobody saw.
- **If the store cannot be written** (a read-only home, say), the run you just authorised still proceeds, with a warning saying the decision could not be remembered. Failing to remember a decision never fails the run.

## Script mode: `run <path> --script`

`agent-do run <arg>` resolves saved-agent names by default. To run a local JavaScript or TypeScript file as an agent, pass `--script` explicitly:

```bash
npx agent-do run ./my-agent.ts --script "Do something"
```

Importing an arbitrary JS/TS file runs its top-level code with your user privileges — the same trust model as running any local script. The `--script` flag is a deliberate speed bump so that:

- A missed saved-agent lookup (typo, stale name) fails with a clear error instead of silently `import()`-ing a stray file that happens to match the name.
- Social-engineering vectors like "download this helper script, then run `agent-do run helper.js`" require an explicit opt-in.

When `--script` is passed:

- The path must point inside `--cwd` (symlinks and `..` escapes are rejected after canonicalisation).
- Only `.js`/`.mjs`/`.cjs`/`.ts`/`.mts`/`.cts` extensions are allowed.
- The file must be a regular file (no directories, no special files).
- A banner prints the path, size, and SHA-256 prefix, then asks `Continue? [y/N]`. Pass `-y`/`--yes` to skip the prompt (required in non-TTY contexts — CI, piped input — since there's nowhere to type the answer).

## Shellm scripts

A **shellm** file is a plain-text prompt you run like a shell script — "shell" + "LLM". Drop a prompt (optionally with a shebang and YAML frontmatter) into a file, make it executable, and run it directly:

```bash
cat > weekly-summary.shellm <<'EOF'
#!/usr/bin/env agent-do
Summarize the git log from the last week and list any breaking changes.
EOF

chmod +x weekly-summary.shellm
./weekly-summary.shellm
```

The kernel turns the shebang into `agent-do /abs/path/weekly-summary.shellm`, so the file path arrives as the CLI's first positional. Prompt mode detects it and uses the file body as the prompt — zero boilerplate, no imports, no config objects.

### Opt-in detection

A positional is treated as a shellm file only when it **opts in** via one of:

- a **`.shellm` extension** (`agent-do ./analyze.shellm`), **or**
- an **`agent-do` shebang** on the file's first line (`#!/usr/bin/env agent-do`).

This dual gate keeps `agent-do readme.md` meaning "the literal prompt `readme.md`" instead of silently reading the file. Both signals work alone — a `.shellm` file needs no shebang, and a shebanged file with any extension works too.

### Frontmatter config

Optional YAML frontmatter sets the run config:

```bash
cat > review.shellm <<'EOF'
#!/usr/bin/env agent-do
---
provider: google
model: gemini-3.6-flash
system: You are a code reviewer. Be terse.
---
Review the staged git diff for bugs.
EOF

./review.shellm
```

Frontmatter values override the CLI defaults for `provider`, `model`, and `system`. Flags like `--read-only`, `--verbose`, and `--no-tools` still apply (they have no frontmatter twin).

`system:` lands in the instruction tier, so it is the one frontmatter key that is gated (a `.shellm` file can arrive with a cloned repository): the first run of a given file content needs `--trust-agent-config`, which records the file's hash, and later runs of the same content are silent. The prompt **body** is not gated — that is the task, not instructions. Editing the file re-opens the question. See [Saved agents and provenance](#saved-agents-and-provenance) above for the store and its failure modes.

### Shellm piping

Stdin is merged with the file prompt exactly as in `echo ctx | agent-do "prompt"` — the file is the instruction, piped data is the context:

```bash
cat data.csv | ./analyze.shellm                   # analyze the piped CSV
git diff --staged | ./review.shellm > review.md   # in a pipeline
```

### Shellm trust model

A shellm file is **data** (a prompt), not **code** — parsing it never `import()`s anything, so it's strictly safer than `agent-do run x.ts --script`. But its contents reach the model, and with the default workspace tools the agent can read/write/edit files in `--cwd`. **Don't run shellm files from sources you don't trust** — the same rule as shell scripts. `--read-only` and `--no-tools` narrow the blast radius.

See [`examples/22-shellm.shellm`](../examples/22-shellm.shellm) for a runnable sample with frontmatter.

## Scheduled tasks

Many useful agents don't run on-demand — they run on a schedule: inbox sweep every 15 min, daily brief at 8am, weekly digest on Sunday. `agent-do scheduled-tasks` turns a cron entry into a safe, overlap-proof agent run. The production wiring is **system cron**: `install` emits the crontab lines, and the system cron invokes `run <id>` on schedule.

### Define tasks

Tasks live in a JSON file (`<memoryDir>/scheduled-tasks.json` by default, overridable with `--tasks <path>`):

```json
[
  {
    "id": "inbox-triage",
    "cron": "*/15 8-21 * * *",
    "payload": "Read inbox.md and move anything actionable into tasks.md. If there's nothing new, reply with just OK.",
    "description": "inbox sweep every 15 min during work hours"
  },
  {
    "id": "daily-brief",
    "cron": "0 8 * * 1-5",
    "payload": "Summarise this week's tracker.md into a three-line daily brief.",
    "description": "weekday 8am brief"
  }
]
```

`cron` is standard 5-field (minute hour dom month dow; `0` and `7` both Sunday). The portable numeric subset is supported — `*/n`, ranges, comma lists, and Vixie dom/dow OR-semantics. Month/weekday names and `L`/`W`/`#` are not (support varies by platform cron).

### Scheduled-tasks CLI

```bash
npx agent-do scheduled-tasks list                          # show configured tasks
npx agent-do scheduled-tasks status                        # last-run times + outcomes
npx agent-do scheduled-tasks install                       # emit crontab lines to stdout
npx agent-do scheduled-tasks run inbox-triage              # run one task now (lock-protected)
npx agent-do scheduled-tasks start                         # foreground loop (dev/test)
```

`install` prints one crontab line per task that calls `agent-do scheduled-tasks run <id>`. Append the output to your crontab (`crontab -e`) or a systemd timer — the system cron does the timing, agent-do does the safe execution:

```text
*/15 8-21 * * * /usr/bin/env agent-do scheduled-tasks run inbox-triage --tasks "/abs/tasks.json" --memory "/abs/.data"
```

### Overlap safety

Every `run` acquires the [cross-process file lock](providers-and-tools.md#concurrent-access-locking-15) before executing, so **overlapping firings skip** (cron fired before the previous run finished, or two hosts share the same `--memory` dir). A run killed mid-execution leaves a lock that the next firing reclaims after `staleMs` (default 15 min) — exactly the cross-process guarantee a scheduler needs and an in-process mutex can't provide. Last-run times, outcomes, and run counts are recorded in `<memoryDir>/scheduler-status.json`.

### Scheduled-tasks library API

```ts
import { createAgent, matchesCron, runScheduledTask } from 'agent-do';

const agent = createAgent({
  /* ... */
  scheduledTasks: [
    { id: 'sweep', cron: '*/15 * * * *', payload: 'triage inbox' },
  ],
});

// Drive a run yourself (the lock + status recording are reusable):
await runScheduledTask('sweep', {
  memoryDir: './.data',
  statusFile: './.data/scheduler-status.json',
  payload: 'triage inbox',
  run: (text) => agent.run(text),
});

matchesCron('*/15 * * * *', new Date()); // → boolean, for your own scheduler
```

`sessionTarget: 'main'` (persistent conversation) and `wakeMode: 'systemEvent'` (structured wake event) are accepted in the schema but **reserved in v1** — every run is isolated, and the payload is treated as the task text. They're noted follow-ups once agent-do ships a history store and an event channel.

See [`examples/scheduled-tasks/tasks.json`](../examples/scheduled-tasks/tasks.json) for a runnable task file.
