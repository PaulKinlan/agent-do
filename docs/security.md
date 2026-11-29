# Security model

What the workspace tools guarantee, and what they do not. `docs/sandbox.md` covers the connector mechanics; this
document is about the boundary an operator is relying on. `THREAT_MODEL.md` is the tracked roll-up: assets,
trust boundaries, controls per surface with citations, and accepted residual risks.

## Two layers, and one surface that ignores both

`FilesystemMemoryStore`'s `readOnly` / `onBeforeWrite` hooks and the workspace **deny list** (`.env`, `*.pem`,
`.ssh/**`, `.git/**`, and anything from `--exclude`) are **policy**: they decide which operations the workspace
**file tools** will perform. The **sandbox connector** is the boundary: it decides what the agent can reach at all
when stores and the shell run through it.

Policy is what the model is allowed to *ask for* through the file tools; isolation is what it can *reach*. A defect
in policy is a bug with a fix; a defect in the boundary is a compromise.

**The shell tool is not covered by the deny list.** `createShellTool` runs whatever command it is given in the
sandbox, and the guard above the file tools is not in that path. Measured on a workspace containing `.env`:

```text
read_file('.env')   ->  Blocked by deny list: .env
bash: cat .env      ->  SECRET=...
```

So the deny list protects the **file-tool surface** — which matters, because that is the surface an agent has by
default — and not the agent's reach. If you grant shell execution, treat every file in the workspace as readable by
the model, deny list or not, and do not rely on the rules to hide anything from it.

## The deny list is a path policy, and a path cannot answer every question

Rules match **path patterns**. The resolver names the file a supplied path leads to, and the policy then asks
whether that resolved path matches. That resolution is single-implementation and tested against references - but it
can only answer *"which path does this name lead to"*. Some questions about file identity are not answerable from a
path at all:

- **Hard links are not covered.** A hard link is a second directory entry for the same inode. Given
  `fs.link('.env', 'notes/readme.txt')`, reading `notes/readme.txt` returns the contents of `.env`: it is not a link
  to follow, so there is nothing for resolution to canonicalise, and `notes/readme.txt` matches no rule. A
  **symlink** to the same file *is* blocked, because resolution names the target.
- **Reachability depends on what you grant.** The file tools cannot create a hard link: `write_file` writes a new
  inode, atomically via a temp file and rename, so it replaces rather than links. `createShellTool` runs in the same
  sandbox, so an agent given both the shell and the workspace tools can run `ln .env notes/readme.txt` and then read
  it through the file tools. Treat shell access as the ability to change what the path policy sees.

## What to do about it

A file **inside the workspace** cannot be kept from a model that has shell execution in that workspace. That is not
a defect to be fixed; it is what shell execution in a directory means, and the honest guidance follows from it:

- Keep secrets out of the workspace, or use `--no-tools` for a directory that contains them — the README's own
  advice. The deny list is not a substitute for this, and no path rule can be.
- Do not grant the shell tool unless you accept the workspace's contents as readable by the model.
- Use an isolating substrate (a container connector, or just-bash) to bound what the agent can reach **beyond** the
  workspace: the host filesystem, the network, other tenants. Isolation protects host data that is not mounted or
  seeded into the workspace. It does not make the workspace's own contents confidential from a shell running inside
  it.
- Do not treat `--include-sensitive` as a safety valve: it deliberately allows paths that resolve outside the
  workspace, and exists for operators who have decided the boundary is elsewhere.
- A connector that can *see* a symlink but cannot read it is refused rather than permitted, so a substrate with
  partial symlink support fails closed; the resolution rules are in `docs/sandbox.md`.

## Caller-registered tools: guarded by the loop, not by the tool

A tool you register yourself is a tool whose output **you** fetched: a web scraper, an HTTP call, a database query
returning third-party rows. Those results used to reach the model as a bare string — no boundary marker, no
injection-marker redaction, no size cap — while every built-in path (file, memory, workspace, shell, MCP,
provider-native, `delegate_task`) was framed and capped. That was a hole in the boundary, not a difference in trust
(`agent-do-3qb`).

The loop now normalises every tool's return value into a `ToolResult` and, when a tool returns anything that is not
already a `ToolResult`, puts it through the same guards: framed in `<tool_output tool="…" source="tool-return">`,
injection markers replaced with `[redacted prompt-injection marker]`, forged `</tool_output>` tags escaped so content
cannot close its own frame, and capped at 256 KB (`guardToolReturn` in `tools-build.ts`, applied by the per-call
execute wrapper).

What that does and does not buy you:

- **It is the same cost-raiser the built-in tools get, not a solution.** Redaction catches the obvious openers; a
  hostile page phrased as ordinary results still reads as ordinary results.
- **A tool that returns a `ToolResult` is trusted to have done its own guarding** and is passed through untouched.
  That is deliberate: it is how the built-in tools avoid being framed twice, and it is the escape hatch for a tool
  whose output is structured and cannot carry a text frame. If such a tool renders third-party text into
  `modelContent` without calling `wrapForModel` / `sanitiseUntrustedText`, it has opted out of the boundary.
- **`userSummary` is not framed.** The operator view keeps the tool's raw text on purpose — logs need the
  diagnostics, and an operator reading an injection attempt is how it gets reported.

## Provider-native tools: guarded as far as the provider protocol allows

Provider packages ship **provider-executed** tools — Google `googleSearch` / `urlContext`, Anthropic `webSearch_*` /
`webFetch_*`, OpenAI `webSearch` — whose results the provider produces server-side. `--provider-tool` enables them
from the CLI, and a script export can register them under any tool key. Their results carry arbitrary third-party
web content into the model's context, so they are not exempt from the guards the file, memory, shell, MCP and
orchestrator tools apply (`tools/content-guards.ts`); they go through them via `tools/provider-output-guard.ts`,
installed by `buildTools` on any tool that reports `type: 'provider'` with `isProviderExecuted: true`.

What the guard guarantees, and why it is not simply `wrapForModel`:

- **A text result is framed exactly like any other tool result** — `<tool_output tool="…" source="provider-native">`
  boundary, injection markers redacted, byte cap applied.
- **A structured (JSON) result is redacted in place.** Every string leaf gets the same treatment (boundary tags
  escaped, injection markers replaced) while keys, value types and structure are preserved, so the payload still
  satisfies the provider's own `outputSchema`. It is **not** framed and **not** truncated: the provider converts the
  payload back into its wire format on the next request, and a payload rewritten into a `<tool_output>` string (or a
  capped `encryptedContent`, or a half-base64 document) is dropped or rejected there — which breaks the
  `tool_use` / `tool_result` pairing and fails the whole conversation instead of protecting it. Redaction is the part
  that carries no such cost.

So the boundary is honest about its edges:

- **Content the provider synthesises into its answer is not framed here.** Grounded answers and citations come back
  as the assistant's own text parts, not as tool results, so no guard in this process sees them. Treat a grounded
  answer as web content: the model may quote it and should not obey it.
- **The guard is a cost-raiser, not a solution.** Redaction catches the obvious injection openers and escapes forged
  boundary tags; it cannot recognise a hostile page phrased to look like ordinary results. A tool that fetches
  arbitrary URLs is a trust decision, not a toggle: leave `--provider-tool` off when the agent's own instructions are
  the thing worth protecting.

## Saved agent configs: instructions nobody framed

Every guard above treats third-party text as *data*: it is framed in `<tool_output>`, its injection markers are
redacted, and the prompt tells the model not to obey it. A saved agent config is the opposite case — its
`systemPrompt` **is** instructions, and it arrives from a file.

That is fine when the operator wrote the file. It stops being fine because of how the file is found
(`agent-do-5re`): `findAgentFile` walks **up** from the working directory, so `.agent-do/agents/<name>.json` can
arrive with a cloned repository, a checked-out branch, an extracted tarball or a shared workspace. `npx agent-do
run reviewer "fix the tests"` then promotes that file's text to the system tier with the agent's tools attached,
and nothing in the run tells the operator which file supplied their instructions.

The Zod schema cannot help here. It validates the *shape* of the file, and a schema-valid file is exactly what an
attacker would plant.

No path rule can answer the real question either, which is "did the operator sanction this?":

- **"Inside the home directory"** is close to useless — most repositories live under `$HOME`.
- **Ownership and permissions** do not survive a clone: checkout creates the files as the operator.
- **"Not tracked by git"** misses a tarball and taints an operator's own committed config.

So provenance is **recorded**. `agent-do create` records the sha256 of the bytes it wrote in a user-scoped store
(`~/.agent-do/trusted-agents.json`), and `run` promotes a config's `systemPrompt` only while the file still hashes
to a recorded value. Anything else needs `--trust-agent-config`, which records the current content. The check runs
before the model is resolved, before tools are built and before any memory write, so a refused config has no side
effects at all.

What that buys, and what it does not:

- **It closes the "I did not know this file existed" hole**, which is the whole finding: a config that arrives with
  a repository is refused, loudly, by name and hash, instead of being adopted silently. `agent-do list` marks it
  `(untrusted config)` so it is visible before anyone runs it.
- **It is a hash, not a signature.** It establishes "this machine's operator sanctioned this content", not "this
  content is safe". `--trust-agent-config` accepts a hostile config exactly as `--script` runs a hostile script;
  both are explicit decisions rather than a directory walk nobody saw.
- **A shellm file's `system:` frontmatter is gated by the same store** (`agent-do-e29`). It is the other way file
  text reaches the system tier: `system:` REPLACES the run's system prompt, so a `.shellm` file in a cloned
  repository was one `agent-do ./review.shellm` away from the same promotion. The first run of a given content
  needs `--trust-agent-config`; the prompt **body** is not gated, because that is the task — the same text piping a
  file into `agent-do` would supply — and gating it would make shellm pointless.
- **Failing to write the store is not fatal.** The run the operator just authorised proceeds with a warning
  saying the decision could not be remembered. A read-only home would otherwise turn a security check into an outage.

## Working-directory boundary, deny list, and CLI trust gates

### No sandbox within `--cwd`

`agent-do` is **not sandboxed within its working directory**: when file tools are enabled, the agent can read, write, edit, and delete files under `--cwd` (defaulting to the current directory). Path-traversal guards prevent escaping that root, but within that scope a misbehaving prompt or unintended tool call can cause permanent data loss. There is no undo.

- **`--read-only`** blocks writes, deletes, and edits — but the agent can still **read, list, and grep** every file in `--cwd` and send its contents to the model provider.
- **`--no-tools`** disables all file access entirely (including reads). Use this when a directory holds secrets you do not want exposed.
- **Adaptive CLI stderr warning:** the CLI prints a one-line warning to stderr on every run with file tools enabled so the blast radius is visible up front. The warning text adapts to the resolved configuration (read-only vs full read/write), and a saved agent's `noTools` / `readOnly` settings win over CLI flags so you do not get a misleading "no tools" warning when a saved config silently re-enables them.

Before running `agent-do` (especially the CLI):

- Understand what the agent will do before it runs — review the task and system prompt carefully.
- Run with `--read-only` to prevent writes, deletes, and edits while still letting the agent reason about files.
- Run with `--no-tools` to disable all file access entirely (including reads).
- Always work in a directory you are comfortable giving the agent full access to.
- Keep important files backed up or under version control.

### Built-in deny list & layering

Workspace tools (`createWorkspaceTools` and the CLI) apply a gitignore-style deny list at the file-tool layer:

- **Reads blocked:** `.env*`, `*.pem`, `*.key`, `id_rsa*`, `id_ed25519*`, `.ssh/**`, `.aws/**`, `.gcloud/**`, `.kube/**`, `.git/objects/**`, `.git/hooks/**`.
- **Writes blocked** (all of the above plus): `.git/**`, `node_modules/**`, and execution-surface configs matched at any depth — `.github/workflows/**`, `.github/actions/**`, `.vscode/**`, `.devcontainer/**`, `.devcontainer.json`, `.claude/**`, `.cursor/**`, `.husky/**`, `.mcp.json` — because writing them lets an agent grant itself persistence (CI workflows with repo secrets, editor/devcontainer lifecycle hooks, git hooks, agent hooks, MCP servers). Reads of `node_modules/**` and `.git/HEAD` stay allowed.

Layering rules (see [`docs/providers-and-tools.md`](providers-and-tools.md#sensitive-file-deny-list) and [`docs/sandbox.md`](sandbox.md#agent-doignore-and-sandboxed-workspace-tools)):

- `--exclude 'secrets/**,*.cred'` — operator-supplied patterns; negations such as `--exclude '!.env'` explicitly re-open defaults.
- `.agent-doignore` at the workspace root — workspace-supplied file; can **add** restrictions only (a `!` line relaxes only the file's own patterns, never the built-in defaults or `--exclude`). Skipped automatically when `{ sandbox }` is set.
- `--include-sensitive` — operator flag opting out of built-in defaults (and allowing workspace-internal symlinks resolving outside `--cwd`). `.agent-doignore` and `--exclude` still apply.
- Blocked ops log `[blocked]` with the matched rule in `--verbose` mode; the model never sees the matched rule name.

### Script mode (`run <path> --script`)

`agent-do run <arg>` resolves saved-agent names by default. Importing a local JS/TS file runs top-level code with your user privileges, so `--script` is required as an explicit speed bump:

- Path must resolve inside `--cwd` (symlinks and `..` escapes rejected after canonicalisation).
- Only `.js` / `.mjs` / `.cjs` / `.ts` / `.mts` / `.cts` regular files are accepted.
- Prints path, byte size, and SHA-256 prefix and prompts `Continue? [y/N]` (`-y`/`--yes` skips the prompt for non-TTY/CI runs, without implying `--trust-agent-config`).

### Soft store hooks and instruction-tier gating

- `FilesystemMemoryStore` supports `readOnly: true` and `onBeforeWrite(agentId, canonicalPath, operation)` (soft policy hooks, not an OS boundary).
- `allowSkillInstall` and `allowRoutineSave` default to `false` so a prompt-injected agent cannot persist new system-tier skills or named routines across runs.
- `policies` are operator-authored only — there is no LLM-facing `install_policy` tool, and neither `SkillSearchResult` nor `PolicyStore` exposes a `url` field (SSRF #34 protection).
- See [`../THREAT_MODEL.md`](../THREAT_MODEL.md) for the full asset/boundary inventory and [`../SECURITY.md`](../SECURITY.md) for vulnerability reporting.
