# Providers, Tools, Stores & Output Guards

## Installation

```bash
npm install agent-do
```

Requires **Node.js 22 or newer** — the floor set by AI SDK 7.

Peer dependency: `ai` (Vercel AI SDK v7+).

The CLI ships with `@ai-sdk/anthropic`, `@ai-sdk/google`, and `@ai-sdk/openai` bundled so `npx agent-do` works out of the box. These are declared as optional peers for library consumers — if you only use one provider, npm won't complain about the others being missing, but the CLI covers them all.

## Providers

### Using a different provider

The CLI knows about `anthropic`, `google`, `openai`, `ollama`, and `zai`. For any other provider (Mistral, Groq, Cohere, OpenRouter, Bedrock, xAI, etc.), install the SDK and use `agent-do` as a library:

```bash
npm install agent-do @ai-sdk/mistral
```

```ts
import { createAgent } from 'agent-do';
import { createMistral } from '@ai-sdk/mistral';

const agent = createAgent({
  id: 'my-agent',
  name: 'My Agent',
  model: createMistral()('mistral-large-latest'),
});
await agent.run('your task');
```

Any Vercel AI SDK `LanguageModel` works — see [sdk.vercel.ai/providers](https://sdk.vercel.ai/providers) for the full list.

### Z.ai (GLM)

The CLI supports Z.ai (Zhipu AI's GLM models) out of the box via its OpenAI-compatible endpoint — no extra install:

```bash
export ZAI_API_KEY=...           # get one at https://z.ai/
npx agent-do --provider zai --model glm-4.6 "Explain CRDTs"
```

`zai` reuses the bundled `@ai-sdk/openai` against `https://api.z.ai/api/paas/v4`, so it adds no dependency. To target the GLM Coding Plan endpoint instead, set `ZAI_BASE_URL=https://api.z.ai/api/coding/paas/v4`.

As a library, the same thing with any OpenAI-compatible client:

```ts
import { createAgent } from 'agent-do';
import { createOpenAI } from '@ai-sdk/openai';

const zai = createOpenAI({
  baseURL: 'https://api.z.ai/api/paas/v4',
  apiKey: process.env.ZAI_API_KEY!,
  name: 'zai',
});

const agent = createAgent({ id: 'zai-agent', name: 'Z.ai Agent', model: zai('glm-4.6') });
await agent.run('your task');
```

See [`examples/19-zai.ts`](../examples/19-zai.ts) for a runnable example.

## Provider-native tools and options

Provider packages (`@ai-sdk/google`, `@ai-sdk/anthropic`, `@ai-sdk/openai`) ship server-side tools — Google search-with-grounding, Anthropic web search, OpenAI web search, code execution, URL context, etc. — and provider-specific call options like Google's `useSearchGrounding`, Anthropic's `thinking`, or OpenAI's `reasoningEffort`. Both are exposed on the CLI:

```bash
# Google search grounding via the provider tool
npx agent-do "what won the F1 race last weekend?" \
  --provider google \
  --provider-tool googleSearch

# Plus provider options on the model call itself
npx agent-do "summarize https://example.com" \
  --provider google \
  --provider-tool urlContext \
  --provider-options '{"google":{"useSearchGrounding":true}}'

# Anthropic web search (alias `webSearch` resolves to the latest dated tool)
npx agent-do "find recent papers on diffusion models" \
  --provider anthropic --provider-tool webSearch

# OpenAI web search
npx agent-do "latest research on graph neural networks" \
  --provider openai --provider-tool webSearch
```

`--provider-tool` is repeatable and can take comma-separated values (`--provider-tool googleSearch,urlContext`). A small alias table maps short names to the latest dated versions: `webSearch → webSearch_20260209`, `bash → bash_20250124`, etc.

**Permissions:** provider-executed tools run on the provider's servers, so they are gated when the run is built rather than per call. Under the default permission mode they are only enabled when you allow them explicitly — `--allow googleSearch` (bare names expand to the registered `google__googleSearch`-style keys) or `--accept-all`. A provider tool the policy cannot allow is left out of the run entirely, with a warning naming it.

The CLI only accepts tools that work with empty config — currently `googleSearch`, `urlContext`, `codeExecution`, `webSearch`, `webFetch`, `bash`, `textEditor`, `computer`, `memory`, `webSearchPreview`, `codeInterpreter`, `imageGeneration`, `applyPatch`. Tools that need per-tool args (`fileSearch` → `vectorStoreIds`, `mcp` → server URL, `customTool` → name/description, …) must be configured from a script export so you can pass real args. Trying to enable one from the CLI fails fast with a copy-pasteable script-mode snippet.

The same fields are first-class on saved agents and `AgentConfig`:

```bash
npx agent-do create researcher \
  --provider google --model gemini-3.6-flash \
  --system 'Research topics' \
  --provider-tool googleSearch --provider-tool urlContext \
  --provider-options '{"google":{"useSearchGrounding":true}}'

npx agent-do run researcher "summarize the latest Mars helicopter mission"
```

In a script (Format 2), set them on the exported `AgentConfig`:

```ts
import { google } from '@ai-sdk/google';

export default {
  id: 'researcher',
  name: 'researcher',
  model: google('gemini-3.6-flash'),
  tools: {
    google_search: google.tools.googleSearch({}),
    url_context: google.tools.urlContext({}),
  },
  providerOptions: { google: { useSearchGrounding: true } },
};
```

## Custom tools

Define tools using the Vercel AI SDK's `tool()` function:

```ts
import { createAgent } from 'agent-do';
import { createMockModel } from 'agent-do/testing';
import { tool } from 'ai';
import { z } from 'zod';

const agent = createAgent({
  id: 'math',
  name: 'Math Agent',
  model: createMockModel({
    responses: [
      { toolCalls: [{ toolName: 'add', args: { a: 2, b: 3 } }] },
      { text: 'The sum of 2 and 3 is 5.' },
    ],
  }),
  tools: {
    add: tool({
      description: 'Add two numbers',
      inputSchema: z.object({
        a: z.number(),
        b: z.number(),
      }),
      execute: async ({ a, b }) => `${a + b}`,
    }),
  },
});

const result = await agent.run('What is 2 + 3?');
```

The agent loops automatically: it calls tools, feeds results back to the model, and continues until the model responds with text only (no tool calls) or hits `maxIterations` (default: `20`).

### History hygiene

Between iterations, the loop replaces older `<tool_output>...</tool_output>` blocks in the conversation history with self-closing `redacted="stale"` markers. This keeps the model's view of what happened (which tool ran, on what path) but drops the body, so injected content from a poisoned file can't keep influencing the model on every subsequent step. It also keeps token spend bounded as iterations accumulate.

Tune the window with `AgentConfig.historyKeepWindow` (default `1` — only the most recent iteration's tool outputs flow in full to the next call). Set to `Infinity` to restore the historical "everything-stays-in-context" behaviour.

## Tool factories

Three consumer-facing factories cover the common cases. See [`docs/sandbox.md`](sandbox.md) for how each interacts with a sandbox.

### Workspace tools

`createWorkspaceTools(workingDir, opts?)` gives the agent file tools (`read_file`, `write_file`, `edit_file`, `list_directory`, `delete_file`, `grep_file`, `find_files`) rooted at `workingDir`, with a deny-list (`.env`, `.ssh/**`, …) applied at the tool layer. Pass `{ sandbox }` to swap the internal store for a `SandboxBackedMemoryStore` and route every file op through the sandbox.

```ts
import { createAgent, createWorkspaceTools } from 'agent-do';

const agent = createAgent({
  id: 'coder',
  name: 'Coder',
  model,
  tools: createWorkspaceTools(process.cwd(), { readOnly: true }),
});
```

### Memory tools

`createMemoryTools(store, agentId, opts?)` gives the agent a private scratchpad (`memory_read`, `memory_write`, `memory_list`, `memory_delete`, `memory_search`) backed by any `MemoryStore`.

```ts
import {
  createAgent,
  createMemoryTools,
  InMemoryMemoryStore,
} from 'agent-do';

const store = new InMemoryMemoryStore();
const agent = createAgent({
  id: 'writer',
  name: 'Writer',
  model,
  tools: createMemoryTools(store, 'writer'),
});
```

### Shell tool

`createShellTool(sandbox, opts?)` gives the agent a single shell tool (default name `bash`) wired to a `SandboxApi`. The sandbox is required: pass `createJustBashSandbox()` (or any other connector) for isolation, or `createHostSandbox()` explicitly to run commands directly on the host — host execution is never enabled implicitly. Model-visible output comes back inside `<tool_output>` markers with injection-marker redaction, like the file and memory tools. The host sandbox forwards only an allowlisted environment (`PATH`, `HOME`, locale, …) to commands — not the parent's provider keys; see [sandbox.md](sandbox.md#environment-policy-host-connector).

```ts
import { createAgent, createShellTool, createJustBashSandbox } from 'agent-do';

const sandbox = await createJustBashSandbox();
const agent = createAgent({
  id: 'runner',
  name: 'Runner',
  model,
  tools: createShellTool(sandbox),
});
```

## Sensitive-file deny list

Workspace tools ship with a gitignore-style deny list that blocks access to credential material by default:

- **Reads blocked:** `.env*`, `*.pem`, `*.key`, `id_rsa*`, `id_ed25519*`, `.ssh/**`, `.aws/**`, `.gcloud/**`, `.kube/**`, `.git/objects/**`, `.git/hooks/**`.
- **Writes blocked** (above plus): `.git/**`, `node_modules/**`, and execution-surface config a toolchain or agent host would execute — `.github/workflows/**`, `.github/actions/**`, `.vscode/**`, `.devcontainer/**`, `.devcontainer.json`, `.claude/**`, `.cursor/**`, `.husky/**`, `.mcp.json` (all matched at any depth, so monorepo subfolders are covered). Writing these would let an agent grant itself persistence: workflows run with repo secrets, editor tasks and devcontainer lifecycle commands run on the next build, husky scripts run on the next commit, agent hooks and MCP server definitions launch arbitrary commands. Reads of them stay allowed; to opt out (e.g. you legitimately want the agent to edit CI workflows), pass `--include-sensitive`.

Reads of `node_modules/**` and `.git/HEAD` are allowed — the agent can inspect dependencies and branch state but cannot silently rewrite git hooks or clobber installed modules.

Layer your own policy on top:

- `--exclude 'secrets/**,*.cred'` — per-invocation patterns. These come from you, so a negation in them is an explicit override: `--exclude '!.env'` re-opens `.env`, the same intent as `--include-sensitive`. A `.agent-doignore` shipped inside the workspace cannot do that (next bullet) — the difference is who supplied the rule, not the syntax.
- `.agent-doignore` at the workspace root — project-scoped, gitignore-style file. It can ADD restrictions; it cannot lift the built-in defaults or your `--exclude` patterns, because the workspace can arrive with a cloned repository and a file in it must not be able to talk the agent into reading `.env`. A `!` line relaxes only the file's own patterns.
- `--include-sensitive` — opt out of the built-in defaults when you explicitly want the old fully-open behaviour. This is a flag on your command line, not a file a repository can supply. `.agent-doignore` and `--exclude` still apply.

Blocked operations surface in `--verbose` logs as `[blocked]` entries with the matched rule; the model sees only that it was blocked (not the rule name) to avoid letting it probe the policy.

> **Note:** The deny list is a **path policy**, not a security boundary — hard links and `createShellTool` bypass it. See [`docs/security.md`](security.md) for details.

## Tool result layering: model vs user vs programmatic

Every built-in tool returns a structured `ToolResult` with three views:

- **`modelContent`** — the string the LLM sees. File contents are wrapped in `<tool_output tool="…" path="…">…</tool_output>` markers, capped at 256 KB (`maxReadBytes`), and common prompt-injection markers (`ignore previous instructions`, `<system>` tags) are replaced with a visible `[redacted prompt-injection marker]`.
- **`userSummary`** — a one-liner for operator logs. Includes real paths, byte counts, line counts, match counts, block reasons, errno codes.
- **`data`** — structured fields (`path`, `bytes`, `lines`, `truncated`, `redactedMarkerCount`, `matchCount`, `hiddenByDenyList`, `rule`, …) for programmatic consumers.

In `--verbose` CLI mode you see the `userSummary` + a compact `data` line on stderr. Full raw tool output is withheld by default so secrets and large file contents don't leak into CI logs; pass `--show-content` to include it.

Library consumers who need the full raw payload on `tool-result` progress events pass `emitFullResult: true` in `AgentConfig`:

```ts
const agent = createAgent({ /* ... */, emitFullResult: true });
for await (const event of agent.stream('review the code')) {
  if (event.type === 'tool-result') {
    console.log(event.summary);    // always present
    console.log(event.data);       // structured, always present
    console.log(event.toolResult); // only when emitFullResult: true
  }
}
```

Custom tools can return a `ToolResult` directly for full control:

```ts
import { tool } from 'ai';
import { z } from 'zod';
import type { ToolResult } from 'agent-do';

const myTool = tool({
  description: 'Do a thing',
  inputSchema: z.object({ path: z.string() }),
  execute: async ({ path }): Promise<ToolResult> => ({
    modelContent: 'Short sanitised view for the model',
    userSummary: `[my_tool] ${path} — did a thing`,
    data: { path, widgetCount: 42 },
  }),
});
```

String returns still work. They are **content-guarded for the model**: the loop frames them in `<tool_output tool="…" source="tool-return">` boundary tags, replaces `ignore previous instructions`-style markers, escapes forged `</tool_output>` tags, and caps them at 256 KB — the same treatment the built-in tools' output gets. Your raw string is still what operators see in `userSummary`, and `data` carries the guard counters (`guarded`, `truncated`, `redactedMarkerCount`, `neutralisedDelimiterCount`).

Returning a `ToolResult` yourself is the escape hatch: it is passed through untouched, so a tool that has already sanitised its own output does not get re-framed. The frame/redaction helpers are exported if you want them inside your own `ToolResult` — `wrapForModel(body, { tool, source })` for text and `sanitiseUntrustedText(body)` when you cannot add a frame without breaking a payload's shape ([`docs/api-reference.md`](api-reference.md#custom-tool-return-values-are-content-guarded)).

## MemoryStore

The `MemoryStore` interface abstracts file storage for agents. Three implementations are included:

- **`InMemoryMemoryStore`** — for testing and prototyping (data lost on exit)
- **`FilesystemMemoryStore`** — persists to the local filesystem (survives restarts)
- **`SandboxBackedMemoryStore`** — adapts a `SandboxApi` connector into a `MemoryStore` (see [`docs/sandbox.md`](sandbox.md))

```ts
import { FilesystemMemoryStore, createMemoryTools, createAgent } from 'agent-do';

const store = new FilesystemMemoryStore('./agent-data');
const agent = createAgent({
  id: 'my-agent',
  name: 'My Agent',
  model: model as any,
  tools: createMemoryTools(store, 'my-agent'),
});
// Files persist at ./agent-data/my-agent/
```

### Security: FilesystemMemoryStore

> **Warning:** `FilesystemMemoryStore` gives the agent read/write access to the specified directory. The agent decides what files to create and modify. Use `readOnly: true` to restrict to read-only access, or `onBeforeWrite` to approve each write operation.

```ts
// Read-only mode — agent can read but not create/modify/delete
const readOnlyStore = new FilesystemMemoryStore('./data', { readOnly: true });
```

```ts
// Write confirmation — approve each operation (sync or async)
const guardedStore = new FilesystemMemoryStore('./data', {
  onBeforeWrite: (agentId, canonicalPath, operation) => {
    console.log(`Agent ${agentId} wants to ${operation}: ${canonicalPath}`);
    // Return true to allow, false to block
    // The path is canonicalized — ../traversal is resolved before this callback
    return true;
  },
});
```

### Concurrent access (locking, #15)

By default `write()` is a naive overwrite — fine for single-process use, but **concurrent runs lose data**: two processes that read-modify-write the same file clobber each other. Set the opt-in `lock` option to serialise mutating ops across processes:

```ts
// Orchestrator workers, overlapping run() calls, or cron-driven runs (#79)
// — all safely serialised on a per-file basis.
const store = new FilesystemMemoryStore('./data', {
  lock: {
    staleMs: 60_000,                              // reclaim locks older than 1 min
    retry: { count: 20, minDelayMs: 25, maxDelayMs: 1000 },
  },
});
```

The lock is a **zero-dependency sidecar file** (`O_CREAT|O_EXCL` + mtime stale reclaim + retry/backoff), visible to every process sharing the same `baseDir` — so it protects across orchestrator workers and fresh cron-spawned processes, not just within one Node process. Lock files live in `<baseDir>/.locks/<agentId>/` and are invisible to the agent's own `list()` / `search()` / `read()`. Writes also become **atomic** (temp-file + `rename`), so unlocked readers never see a half-flushed file.

POSIX locks are **advisory**: a process that writes without the `lock` option (say, an editor, or a store instance created without it) can still clobber a locked file. `undefined` preserves today's behaviour byte-for-byte.

Need stronger guarantees on a network filesystem? Plug in a battle-tested lock without `agent-do` taking a dependency:

```ts
import properLockfile from 'proper-lockfile'; // your dep, not agent-do's

const store = new FilesystemMemoryStore('./data', {
  lock: {
    adapter: {
      async acquire(lockFile, opts) {
        // wrap proper-lockfile here; return { async release() {…} }
      },
    },
  },
});
```

`acquireFileLock`, `withFileLock`, and the `FileLockOptions` / `LockAdapter` / `LockHandle` types are exported for direct use. For genuinely-concurrent **merge** semantics (multiple writers whose edits should combine rather than serialise), a lazily-imported CRDT-backed store (`agent-do/stores/crdt`, Yjs) is planned as a Tier-2 follow-up.

### MemoryStore interface & custom implementations

```ts
interface MemoryStore {
  read(agentId: string, path: string): Promise<string>;
  write(agentId: string, path: string, content: string): Promise<void>;
  append(agentId: string, path: string, content: string): Promise<void>;
  delete(agentId: string, path: string): Promise<void>;
  list(agentId: string, path?: string): Promise<FileEntry[]>;
  mkdir(agentId: string, path: string): Promise<void>;
  exists(agentId: string, path: string): Promise<boolean>;
  search(agentId: string, pattern: string, path?: string): Promise<Array<{ path: string; line: string }>>;
}
```

See [`examples/08-custom-memory-store.ts`](../examples/08-custom-memory-store.ts) for complete patterns for:
- **Node.js filesystem** (`fs`)
- **AWS S3** (`@aws-sdk/client-s3`)
- **Google Firestore** (`@google-cloud/firestore`)
- **SQLite** (`better-sqlite3`)
