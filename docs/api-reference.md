# agent-do API Reference

Complete API reference for the `agent-do` package — a provider-agnostic autonomous agent loop built on the Vercel AI SDK.

> **Generated TypeDoc API:** Run `npm run docs` to build full TypeScript API documentation into `docs/api/` (gitignored).

## Package entry points

| Import path | Purpose |
|---|---|
| `agent-do` | Main Node entry: `createAgent`, loops, tools, stores, sandboxes, skills, policies, routines, MCP, orchestrator, usage, scheduled tasks |
| `agent-do/testing` | `createMockModel` (`MockModelOptions`, `MockResponse`) |
| `agent-do/eval` | `defineEval`, `runEvals`, `evaluateAssertion` and eval result/assertion types |
| `agent-do/prompts` | `buildSystemPrompt`, `interpolate`, `builtinTemplates`, `builtinSections`, `roleSections` |
| `agent-do/stores` | `MemoryStore`, `FileEntry`, `SearchOptions` |
| `agent-do/stores/in-memory` | `InMemoryMemoryStore` (standalone subpath without pulling filesystem/node deps) |
| `agent-do/stores/filesystem` | `FilesystemMemoryStore` |
| `agent-do/browser` | Browser-safe portable subset (`runAgentLoop`, `streamAgentLoop`, `buildOnStepEnd`, routines, `matchesCron`, `validateScheduledTasks`, `mountRemoteMcpServers`) |

## Main exports (`agent-do`)

| Export | Type | Description |
|---|---|---|
| `createAgent` | `(config: AgentConfig) => Agent` | Create an agent with `run()`, `runWithResult()`, `stream()`, and `abort()` |
| `runAgentLoop` | `(config, task, context?, history?) => Promise<RunResult>` | Run the loop directly (lower-level) |
| `streamAgentLoop` | `(config, task, context?, history?) => AsyncGenerator<ProgressEvent>` | Stream the loop directly (lower-level) |
| `createWorkspaceTools` | `(workingDir, opts?) => ToolSet` | Project file tools (`read_file`, `write_file`, `edit_file`, `list_directory`, `delete_file`, `grep_file`, `find_files`) + deny list |
| `createMemoryTools` | `(store: MemoryStore, agentId, opts?) => ToolSet` | Agent private scratchpad (`memory_read`, `memory_write`, `memory_list`, `memory_delete`, `memory_search`) |
| `createShellTool` | `(sandbox: SandboxApi, opts?) => ToolSet` | Single shell tool (default name `bash`) wired to a required `SandboxApi` ([`sandbox.md`](sandbox.md)) |
| `SandboxBackedMemoryStore` | class | Adapt a `SandboxApi` into a `MemoryStore` |
| `createHostSandbox` | `(opts?) => SandboxApi` | Direct passthrough to host — **not a security boundary**. Forwards allowlisted env (`inheritEnv: true` opts out) |
| `createJustBashSandbox` | `(opts?) => Promise<SandboxApi>` | Wrap a [vercel-labs/just-bash](https://github.com/vercel-labs/just-bash) `Sandbox` |
| `wrapJustBashSandbox` | `(instance) => SandboxApi` | Wrap an externally-constructed just-bash instance |
| `createSkillTools` | `(store: SkillStore, opts?) => ToolSet` | Create skill management tools |
| `buildSkillsPrompt` | `(skills: Skill[], opts?) => string` | Build a system prompt section from skills |
| `buildSkillUsageInstruction` | `() => string` | Build usage guidance for skill tools |
| `parseSkillMd` | `(content, id?) => Skill` | Parse a `SKILL.md` with YAML frontmatter |
| `resolveSkillsMode` | `(skills, mode?, threshold?) => 'full' \| 'manifest'` | Resolve eager vs lazy skill prompt injection mode |
| `InMemorySkillStore` | class | In-memory reference implementation of `SkillStore` |
| `createPolicy` / `parsePolicyMd` / `buildPoliciesPrompt` | functions | Create, parse, and render operator-authored `Policy` modules |
| `InMemoryPolicyStore` | class | In-memory reference implementation of `PolicyStore` |
| `parseRoutineMd` / `interpolateRoutine` / `createRoutineTools` | functions | Parse `ROUTINE.md`, fill `{{arg}}` placeholders, and build routine tools |
| `InMemoryRoutineStore` / `FilesystemRoutineStore` | classes | Routine storage backends |
| `mountMcpServers` / `namespacedToolName` / `MCP_TOOL_PREFIX` | function / const | Mount stdio/HTTP/SSE MCP servers with `mcp__<server>__<tool>` namespacing |
| `InMemoryMemoryStore` | class | In-memory store (testing/prototyping) |
| `FilesystemMemoryStore` | class | Node.js filesystem store (persistent, path-traversal safe, optional locking) |
| `acquireFileLock` / `withFileLock` | functions | Opt-in cross-process sidecar file locking (`O_CREAT\|O_EXCL`) |
| `matchesCron` / `validateScheduledTasks` | functions | 5-field cron matcher and task-config validator |
| `readStatus` / `writeStatus` / `recordRun` / `runScheduledTask` | functions | Lock-protected scheduled task execution and durable status tracking |
| `createOrchestrator` | `(config: OrchestratorConfig) => Orchestrator` | Create a multi-agent orchestrator (master + workers + shared budget) |
| `normaliseToolResult` / `isToolResult` | functions | Coerce/check structured `ToolResult` values |
| `wrapForModel` | `(body, opts) => WrappedContent` | Frame text in `<tool_output>`, redact injection markers, cap bytes |
| `sanitiseUntrustedText` | `(body) => SanitisedUntrustedText` | Redact injection markers and escape boundary tags without adding a frame |
| `parseSlashCommand` / `unknownSlashCommandMessage` / `validateSlashCommands` | functions | Deterministic `/<name>` slash-command routing helpers |
| `evaluatePermission` | `(toolName, args, config) => Promise<boolean>` | Evaluate a permission check |
| `UsageTracker` | class | Track usage and costs within or across runs |
| `estimateCost` | `(model, input, output, pricing?) => number` | Estimate cost in USD |
| `DEFAULT_PRICING` | `PricingTable` | Built-in pricing for 50+ models |
| `resetPricingWarnings` | `() => void` | Reset the warned-unknown-model cache |

## Core

### `createAgent(config: AgentConfig): Agent`

Create an Agent instance from configuration. Returns an agent with `run()` and `stream()` methods that drive the autonomous agent loop.

**Parameters:**

| Parameter | Type | Description |
|-----------|------|-------------|
| `config` | `AgentConfig` | Full agent configuration (see AgentConfig below) |

**Returns:** `Agent`

---

### `runAgentLoop(config: AgentConfig, task: string, context?: string, history?: ConversationMessage[]): Promise<RunResult>`

Run the agent loop directly and return the final result. This is the lower-level API that `Agent.run()` wraps.

**Parameters:**

| Parameter | Type | Description |
|-----------|------|-------------|
| `config` | `AgentConfig` | Agent configuration |
| `task` | `string` | The task/prompt to execute |
| `context` | `string` | Optional additional context appended to system prompt |
| `history` | `ConversationMessage[]` | Optional prior conversation turns |

**Returns:** `Promise<RunResult>`

---

### `streamAgentLoop(config: AgentConfig, task: string, context?: string, history?: ConversationMessage[]): AsyncGenerator<ProgressEvent>`

Stream the agent loop, yielding progress events as the agent works. This is the lower-level API that `Agent.stream()` wraps.

**Parameters:**

| Parameter | Type | Description |
|-----------|------|-------------|
| `config` | `AgentConfig` | Agent configuration |
| `task` | `string` | The task/prompt to execute |
| `context` | `string` | Optional additional context appended to system prompt |
| `history` | `ConversationMessage[]` | Optional prior conversation turns |

**Returns:** `AsyncGenerator<ProgressEvent>`

---

## Types

### `AgentConfig`

Full configuration for creating an agent.

| Field | Type | Default | Description |
|-------|------|---------|-------------|
| `id` | `string` | required | Unique agent identifier |
| `name` | `string` | required | Human-readable agent name |
| `model` | `LanguageModel` | required | Vercel AI SDK language model instance |
| `systemPrompt` | `string` | `undefined` | Raw system prompt (e.g. `CLAUDE.md` content) |
| `tools` | `ToolSet` | `undefined` | Vercel AI SDK tools available to the agent |
| `mcpServers` | `McpServerConfig[]` | `undefined` | External MCP servers mounted for each run (`mcp__<server>__<tool>`) |
| `skills` | `SkillStore` | `undefined` | Skill store for dynamic skill loading |
| `allowSkillInstall` | `boolean` | `false` | Expose privileged `install_skill` tool to the model |
| `skillsMode` | `'full' \| 'manifest' \| 'auto'` | `'auto'` | How installed skills inject into the system prompt |
| `skillsManifestThreshold` | `number` | `32768` | Byte threshold flipping `'auto'` mode from `'full'` to `'manifest'` |
| `routines` | `RoutineStore` | `undefined` | Named routine procedures (`list_routines`, `run_routine`) |
| `allowRoutineSave` | `boolean` | `false` | Expose privileged `save_routine` tool to the model |
| `policies` | `Policy[]` | `undefined` | Operator-authored typed system-prompt modules (`<policy>…</policy>`) |
| `scheduledTasks` | `ScheduledTask[]` | `undefined` | Declarative cron-driven runs validated at `createAgent()` time |
| `slashCommands` | `Record<string, Agent>` | `undefined` | Deterministic pre-model `/<name>` sub-agent dispatch map |
| `maxIterations` | `number` | `20` | Maximum outer loop iterations |
| `innerStepLimit` | `number` | `5` | Maximum tool calls per single `streamText` call |
| `hooks` | `AgentHooks` | `undefined` | Lifecycle hooks (see `AgentHooks`) |
| `permissions` | `PermissionConfig` | `undefined` | Permission configuration for tool calls |
| `usage` | `object` | `undefined` | Usage tracking and spending limits |
| `usage.enabled` | `boolean` | `true` | Whether to track usage |
| `usage.pricing` | `PricingTable` | `DEFAULT_PRICING` | Custom pricing table |
| `usage.tracker` | `UsageTracker` | `undefined` | Inject a caller-owned tracker to share one budget across agents |
| `usage.limits.perRun` | `number` | `undefined` | Max cost in USD per run |
| `usage.limits.perDay` | `number` | `undefined` | Max cost in USD per day |
| `usage.hardLimitMultiplier` | `number` | `1.25` | Mid-step hard abort multiplier (`perRun × hardLimitMultiplier`) |
| `usage.onLimitExceeded` | `(event) => Promise<boolean>` | `undefined` | Callback when a limit is exceeded. Return `true` to continue anyway. |
| `toolLimits` | `{ maxToolCalls?: number; maxToolCallsPerIteration?: number }` | `undefined` | Per-run and per-iteration tool call caps |
| `signal` | `AbortSignal` | `undefined` | Abort signal for cancellation |
| `emitFullResult` | `boolean` | `false` | Include raw `toolResult` on `tool-result` progress events |
| `historyKeepWindow` | `number` | `1` | Recent outer iterations whose `<tool_output>` bodies stay verbatim (`Infinity` keeps all) |
| `providerOptions` | `ProviderOptions` | `undefined` | Provider-specific options forwarded to every `streamText` call |
| `debug` | `DebugConfig` | `undefined` | Structured debug/observability event configuration |

---

### `Agent`

Agent instance returned by `createAgent()`.

| Property/Method | Type | Description |
|-----------------|------|-------------|
| `id` | `readonly string` | Agent identifier |
| `name` | `readonly string` | Agent name |
| `run(task, context?, history?)` | `(task: string, context?: string, history?: ConversationMessage[]) => Promise<string>` | Run the agent to completion, return final text |
| `runWithResult(task, context?, history?)` | `(task: string, context?: string, history?: ConversationMessage[]) => Promise<RunResult>` | Run the agent and return full `RunResult` (text + usage ledger) |
| `stream(task, context?, history?)` | `(task: string, context?: string, history?: ConversationMessage[]) => AsyncIterable<ProgressEvent>` | Stream progress events as the agent works |
| `abort()` | `() => void` | Abort the current run |

---

### `ProgressEvent`

Events emitted during agent execution (via `stream()`).

| Field | Type | Description |
|-------|------|-------------|
| `type` | `'thinking' \| 'tool-call' \| 'tool-result' \| 'text' \| 'step-complete' \| 'done' \| 'error' \| 'debug'` | Event type |
| `content` | `string` | Text content or status message |
| `toolName` | `string?` | Tool name (for `tool-call`/`tool-result`) |
| `toolArgs` | `unknown?` | Tool arguments (for `tool-call`) |
| `toolResult` | `unknown?` | Full raw tool result (only when `emitFullResult: true`) |
| `summary` | `string?` | Human-readable summary on `tool-result` events |
| `data` | `Record<string, unknown>?` | Structured metadata on `tool-result` events |
| `blocked` | `boolean?` | `true` when `tool-result` represents a blocked/denied operation |
| `providerExecuted` | `boolean?` | `true` when executed server-side by the model provider |
| `debug` | `DebugEvent?` | Structured debug payload (only when `type === 'debug'`) |
| `step` | `number?` | Current step number |
| `totalSteps` | `number?` | Total steps configured |

---

### `RunResult`

Result returned by `runAgentLoop()`.

| Field | Type | Description |
|-------|------|-------------|
| `text` | `string` | Final text output from the agent |
| `usage` | `RunUsage` | Token and cost usage summary |
| `steps` | `number` | Number of steps taken |
| `aborted` | `boolean` | Whether the run was aborted |

---

### `RunUsage`

Usage summary for a single run.

| Field | Type | Description |
|-------|------|-------------|
| `totalInputTokens` | `number` | Total input tokens consumed |
| `totalOutputTokens` | `number` | Total output tokens consumed |
| `totalCost` | `number` | Total estimated cost in USD |
| `steps` | `number` | Number of steps recorded |
| `records` | `UsageRecord[]` | Per-step usage records |

---

### `UsageRecord`

Per-step usage record.

| Field | Type | Description |
|-------|------|-------------|
| `timestamp` | `string` | ISO timestamp |
| `step` | `number` | Step number |
| `inputTokens` | `number` | Input tokens for this step |
| `outputTokens` | `number` | Output tokens for this step |
| `estimatedCost` | `number` | Estimated cost in USD |
| `model` | `string` | Model ID used |

---

## Hooks

### `AgentHooks`

Lifecycle hooks fired during agent execution. All hooks are optional.

| Hook | Signature | Description |
|------|-----------|-------------|
| `onPreToolUse` | `(event: PreToolUseEvent) => Promise<HookDecision \| void>` | Called before each tool execution. Return a decision to allow, deny, or modify. |
| `onPostToolUse` | `(event: PostToolUseEvent) => Promise<void>` | Called after each tool execution. |
| `onStepStart` | `(event: StepStartEvent) => Promise<HookDecision \| void>` | Called at the start of each iteration. Return `{ decision: 'stop' }` to halt. |
| `onStepComplete` | `(event: StepCompleteEvent) => Promise<void>` | Called after each iteration completes. |
| `onComplete` | `(event: CompleteEvent) => Promise<void>` | Called when the agent finishes (success or abort). |
| `onUsage` | `(record: UsageRecord) => Promise<void>` | Called after each step's usage is recorded. |

---

### `PreToolUseEvent`

| Field | Type | Description |
|-------|------|-------------|
| `toolName` | `string` | Name of the tool being called |
| `args` | `unknown` | Tool arguments |
| `step` | `number` | Current step number |

### `PostToolUseEvent`

| Field | Type | Description |
|-------|------|-------------|
| `toolName` | `string` | Name of the tool that was called |
| `args` | `unknown` | Tool arguments |
| `result` | `unknown` | Tool result |
| `step` | `number` | Current step number |
| `durationMs` | `number` | Execution time in milliseconds |

### `StepStartEvent`

| Field | Type | Description |
|-------|------|-------------|
| `step` | `number` | Current step number |
| `totalSteps` | `number` | Total steps configured |
| `tokensSoFar` | `number` | Total tokens consumed so far |
| `costSoFar` | `number` | Total cost in USD so far |

### `StepCompleteEvent`

| Field | Type | Description |
|-------|------|-------------|
| `step` | `number` | Step that just completed |
| `hasToolCalls` | `boolean` | Whether this step included tool calls |
| `text` | `string` | Text output from this step |

### `CompleteEvent`

| Field | Type | Description |
|-------|------|-------------|
| `result` | `string` | Final text result |
| `totalSteps` | `number` | Total steps taken |
| `usage` | `RunUsage` | Full usage summary |
| `aborted` | `boolean` | Whether the run was aborted |

### `HookDecision`

Returned by `onPreToolUse` and `onStepStart` to control execution flow.

| Field | Type | Description |
|-------|------|-------------|
| `decision` | `'allow' \| 'deny' \| 'ask' \| 'stop' \| 'continue'` | The decision |
| `reason` | `string?` | Optional reason for the decision |
| `modifiedArgs` | `unknown?` | Modified tool arguments (onPreToolUse only) |

---

## Permissions

### `evaluatePermission(toolName: string, args: unknown, config: PermissionConfig): Promise<boolean>`

Evaluate whether a tool call is permitted based on the permission configuration.

**Pipeline:**
1. If mode is `'accept-all'`, return `true` (unless per-tool override is `'never'`)
2. If mode is `'deny-all'`, return `false` (unless per-tool override is `'always'`)
3. Check per-tool overrides: `'always'` returns `true`, `'never'` returns `false`
4. If `'ask'` or no override: calls `onPermissionRequest`. The callback is **required** for mode `'ask'`: a
   config without it is rejected at construction by `validatePermissionConfig`, because falling open would
   silently allow every tool.

---

### `PermissionConfig`

| Field | Type | Description |
|-------|------|-------------|
| `mode` | `'accept-all' \| 'deny-all' \| 'ask'` | Global permission mode |
| `tools` | `Record<string, PermissionLevel>?` | Per-tool overrides |
| `onPermissionRequest` | `(request: { toolName: string; args: unknown }) => Promise<boolean>` | Callback for `'ask'` mode |

### `PermissionLevel`

`'always' | 'ask' | 'never'`

### `PermissionMode`

`'accept-all' | 'deny-all' | 'ask'`

### Provider-executed tools (no local `execute`)

Tools executed server-side by the provider (Anthropic `bash`/`textEditor`/`computer`, OpenAI
`applyPatch`, Google `codeExecution`, …) have no local `execute` function, and the AI SDK never routes
provider-executed calls through local code — so no per-call interception is possible. Their permission
gate is therefore applied at **registration** (in `buildTools`): a tool the policy cannot allow without
asking is omitted from the tool set entirely, so the provider is never offered it (a `console.warn`
names the omission).

- mode `'accept-all'`, or a per-tool `'always'` override → registered
- mode `'deny-all'`, a `'never'` override, or mode `'ask'` without an `'always'` override → not registered

For registered provider-executed tools the loop closes the observability gap: their calls are counted
into the `toolLimits` counters from the model stream, the run-level `maxToolCalls` cap is enforced
post-hoc (once the observed total exceeds the cap the run stops — the provider-side cost of the
current step is already spent), `onPostToolUse` fires for their results (with `providerExecuted: true`;
`durationMs` is `0`), and `tool-result` progress events carry `providerExecuted: true` plus a bounded
summary — the payload itself only appears behind `emitFullResult: true`, and provider-side errors
surface as bounded `tool-result` events (`PROVIDER ERROR`, text clipped at 200 chars).
`onPreToolUse` is deliberately **not** fired for them: its deny/stop decisions would be unenforceable
after server-side execution.

The per-iteration cap is enforced per call by the wrapper for local tools only — a local call is
never denied because provider calls happened in the same response (agent-do-7kf). The provider side
of `maxToolCallsPerIteration` is enforced post-hoc: a model response whose provider calls alone
exceed the cap stops the run after that step.

---

## Skills

### `createSkillTools(store: SkillStore): ToolSet`

Create Vercel AI SDK tools for skill management. Returns tools: `search_skills`, `install_skill`, `list_skills`, `remove_skill`.

---

### `buildSkillsPrompt(skills: Skill[]): string`

Build a system prompt section from a list of skills. Returns a formatted string to inject into the system prompt.

---

### `parseSkillMd(content: string, id?: string): Skill`

Parse a SKILL.md file with YAML frontmatter into a Skill object.

**Expected format:**
```
---
name: My Skill
description: Does things
author: Someone
version: 1.0.0
---

Skill content here...
```

---

### `InMemorySkillStore`

In-memory reference implementation of the `SkillStore` interface.

**Methods:**

| Method | Signature | Description |
|--------|-----------|-------------|
| `list` | `() => Promise<Skill[]>` | List all installed skills |
| `get` | `(skillId: string) => Promise<Skill \| undefined>` | Get a skill by ID |
| `install` | `(skill: Skill) => Promise<void>` | Install a skill |
| `remove` | `(skillId: string) => Promise<void>` | Remove a skill by ID |
| `search` | `(query: string) => Promise<Array<{ id, name, description, url? }>>` | Search skills by name, description, or content |

---

### `Skill`

| Field | Type | Description |
|-------|------|-------------|
| `id` | `string` | Unique skill identifier |
| `name` | `string` | Human-readable name |
| `description` | `string` | What the skill does |
| `content` | `string` | The skill instructions/content |
| `author` | `string?` | Skill author |
| `version` | `string?` | Skill version |

### `SkillStore`

Interface for skill storage backends.

| Method | Signature |
|--------|-----------|
| `list` | `() => Promise<Skill[]>` |
| `get` | `(skillId: string) => Promise<Skill \| undefined>` |
| `install` | `(skill: Skill) => Promise<void>` |
| `remove` | `(skillId: string) => Promise<void>` |
| `search` | `(query: string) => Promise<Array<{ id, name, description, url? }>>` |

---

## Tools

Three consumer-facing tool factories. See [`docs/sandbox.md`](sandbox.md) for how each interacts with a sandbox.

### `createWorkspaceTools(workingDir: string, opts?: WorkspaceToolsOptions): ToolSet`

Project files rooted at `workingDir`, with a sensible deny-list (`.env`, `.ssh/**`, `.git/objects/**`, etc.) at the tool layer.

**Options:**
- `readOnly` — block all writes
- `onBeforeWrite(canonicalPath, op)` — gate per-write
- `exclude` — extra deny-list patterns
- `includeSensitive` — opt out of built-in sensitive-file defaults
- `sandbox?: SandboxApi` — when set, the internal store becomes `SandboxBackedMemoryStore` instead of `FilesystemMemoryStore`

**Returns tools:** `read_file`, `write_file`, `edit_file`, `list_directory`, `delete_file`, `grep_file`, `find_files`.

### `createMemoryTools(store: MemoryStore, agentId: string, opts?: MemoryToolsOptions): ToolSet`

The agent's private scratchpad, backed by any `MemoryStore`. Pass an `InMemoryMemoryStore`, `FilesystemMemoryStore`, or `SandboxBackedMemoryStore` depending on where you want the data to live.

**Returns tools:** `memory_read`, `memory_write`, `memory_list`, `memory_delete`, `memory_search`.

### `createShellTool(sandbox: SandboxApi, opts?: CreateShellToolOptions): ToolSet`

A single shell-exec tool wired to a `SandboxApi`. The sandbox is required: pass an isolating connector, or `createHostSandbox()` explicitly to run on the host (**not** isolation). Calling it with no sandbox throws rather than silently using the host. Model-visible stdout/stderr is framed in `<tool_output>` markers and passed through the same injection-marker redaction as the file and memory tools. The host sandbox forwards an allowlisted environment rather than the parent's (`inheritEnv: true` opts out) — see [sandbox.md](sandbox.md#environment-policy-host-connector).

A model-supplied `cwd` is confined to the workspace root: it is joined onto `workspaceRoot` (default `cwd`, else the connector's own default), and a call whose directory resolves outside it — by `..`, by an absolute path, or by following a symlink the connector can attest — is refused as a blocked `ToolResult` instead of running. An **absolute** `cwd` requires an **absolute** `workspaceRoot`; against a relative root the two cannot be compared, so it is refused rather than trusted (a relative hand-off to the connector cannot distinguish `/etc` from `etc`). A connector that cannot attest the path is refused rather than trusted, because otherwise a symlink is the way out. Pass `allowCwdEscape: true` for a shell that is deliberately not workspace-scoped; the tool's own default `cwd` is always the operator's choice and is not confined.

**Options:**
- `name` — override the model-facing tool name (default `bash`)
- `cwd`, `defaultTimeoutMs`, `maxTimeoutMs`, `maxOutputBytes`
- `workspaceRoot` — root the model's per-call `cwd` is confined to (default: `cwd`, else `'.'`)
- `allowCwdEscape` — declared opt-out from that confinement (**not** isolation)

**Returns one tool** named after `opts.name` (default `bash`).

### Custom tool return values are content-guarded

Every tool the loop executes is normalised into a `ToolResult`. A tool that returns anything other than a
`ToolResult` — the common case for a caller-registered tool, e.g. a web scraper returning page text — has its
value put through the same guards the built-in tools apply before it reaches the model: framed in
`<tool_output tool="…" source="tool-return">` boundary tags, `ignore previous instructions`-style markers
replaced with `[redacted prompt-injection marker]`, forged `</tool_output>` tags escaped so content cannot close
its own frame, and capped at 256 KB. `userSummary` keeps the tool's raw text so operator logs stay diagnostic,
and `data` carries `{ guarded: true, truncated, totalBytes, redactedMarkerCount, neutralisedDelimiterCount }`.

A tool that has already sanitised its own output returns a `ToolResult` and is passed through untouched — that is
the escape hatch. To apply the same guards inside your own tool, use the exported helpers:

### `wrapForModel(body: string, opts: WrapOptions): WrappedContent`

Frame `body` in `<tool_output>` boundary tags, redact injection markers, escape forged boundary tags and cap it.
`opts` is `{ tool, path? | command? | source?, maxBytes? }`; at least one origin is required so a marker always
names where the content came from. Returns `{ content, truncated, includedBytes, totalBytes, redactedMarkerCount,
neutralisedDelimiterCount }` — `content` is what goes in `modelContent`, the rest in `data`.

### `sanitiseUntrustedText(body: string): SanitisedUntrustedText`

The same two transforms without the frame, for a payload you cannot wrap without breaking its schema (a
provider-shaped or structured result). Returns `{ text, redactedMarkerCount, neutralisedDelimiterCount }`.

---

## Usage Tracking

### `UsageTracker`

Tracks token usage and cost across steps within a single agent run.

**Constructor:**

```typescript
new UsageTracker(options?: {
  pricing?: PricingTable;
  perRunLimit?: number;
  perDayLimit?: number;
  onLimitExceeded?: (event: { type: string; spent: number; limit: number }) => Promise<boolean>;
})
```

**Methods:**

| Method | Signature | Description |
|--------|-----------|-------------|
| `record` | `(step: number, model: string, inputTokens: number, outputTokens: number) => UsageRecord` | Record usage for a step |
| `getSummary` | `() => RunUsage` | Get the current usage summary |
| `checkLimits` | `() => Promise<boolean>` | Check spending limits. Returns `true` if OK to continue. |

---

### `estimateCost(model: string, inputTokens: number, outputTokens: number, pricing?: PricingTable): number`

Estimate cost in USD for a given model and token counts. Uses `DEFAULT_PRICING` if no custom pricing table is provided. Automatically normalizes OpenRouter-style model IDs (strips provider prefix).

---

### `DEFAULT_PRICING`

Built-in pricing table with prices per 1M tokens in USD. Covers Anthropic, OpenAI, Google Gemini, Mistral, Groq, Perplexity, and local models.

**Type:** `PricingTable` (which is `Record<string, { input: number; output: number }>`)

---

## Testing

Exported from `agent-do/testing`.

### `createMockModel(options: MockModelOptions): MockLanguageModelV4`

Create a mock `LanguageModel` that returns predetermined responses. Works with both `streamText()` and `generateText()` from the Vercel AI SDK.

**Parameters:**

### `MockModelOptions`

| Field | Type | Default | Description |
|-------|------|---------|-------------|
| `responses` | `MockResponse[]` | required | Predetermined responses. `responses[0]` for call 1, etc. |
| `modelId` | `string` | `'mock-model'` | Model ID for logging |
| `provider` | `string` | `'mock-provider'` | Provider name for logging |
| `inputTokensPerCall` | `number` | `10` | Simulated input tokens per call |
| `outputTokensPerCall` | `number` | `20` | Simulated output tokens per call |

### `MockResponse`

| Field | Type | Description |
|-------|------|-------------|
| `text` | `string?` | Text response |
| `toolCalls` | `Array<{ toolName: string; args: Record<string, unknown>; providerExecuted?: boolean }>?` | Tool calls to simulate |
| `providerToolResults` | `Array<{ toolName: string; result: unknown; isError?: boolean }>?` | Simulated server-side results for `providerExecuted` calls |

---

## Policies, Routines, Slash Commands, MCP, Orchestration & Scheduling

### Policies

| Export | Description |
|---|---|
| `createPolicy(input: PolicyInput): Policy` | Create a typed `Policy` from `{ id, type, content }` or `{ id, type, source }` |
| `parsePolicyMd(content: string, id?: string): Policy` | Parse a `POLICY.md` document with YAML frontmatter |
| `buildPoliciesPrompt(policies: Policy[]): string` | Render `## Policies` with `<policy>` wrappers |
| `InMemoryPolicyStore` | In-memory `PolicyStore` (`install`, `list`, `get`, `remove`) |

### Routines

| Export | Description |
|---|---|
| `parseRoutineMd(content: string, id?: string): Routine` | Parse a `ROUTINE.md` document with YAML frontmatter |
| `interpolateRoutine(routine: Routine, inputs: Record<string, string>): string` | Fill `{{arg}}` placeholders |
| `createRoutineTools(store: RoutineStore, opts?: CreateRoutineToolsOptions): ToolSet` | Create `list_routines` / `run_routine` (and `save_routine` if opted in) |
| `InMemoryRoutineStore` / `FilesystemRoutineStore` | In-memory and persistent filesystem `RoutineStore` backends |

### Slash commands

| Export | Description |
|---|---|
| `parseSlashCommand(input: string)` | Returns `{ name, rest } \| null` for `/<name>` task inputs |
| `unknownSlashCommandMessage(name: string, commands: Record<string, Agent>): string` | Format the available-commands listing |
| `validateSlashCommands(commands: Record<string, Agent>): string \| null` | Validate command keys and single-hop sub-agent rules |

### Multi-agent orchestration

| Export | Description |
|---|---|
| `createOrchestrator(config: OrchestratorConfig): Orchestrator` | Create a master + worker orchestrator (`delegate_task`, `list_agents`, `get_agent_status`, shared `UsageTracker` when master sets `usage.limits`) |
| `SubAgentUsage` | Sub-agent spend (`inputTokens`, `outputTokens`, `estimatedCost`, `steps`) surfaced on `delegate_task` `data.workerUsage` |

### MCP (Model Context Protocol)

| Export | Description |
|---|---|
| `mountMcpServers(servers: McpServerConfig[]): Promise<MountedMcpServers>` | Mount stdio / HTTP / SSE MCP servers and return namespaced tools plus `close()` |
| `namespacedToolName(server: string, tool: string): string` | Build `mcp__<server>__<tool>` identifier |
| `MCP_TOOL_PREFIX` | `'mcp__'` prefix constant |

### Scheduled tasks

| Export | Description |
|---|---|
| `matchesCron(expr: string, date: Date): boolean` | Evaluate 5-field numeric cron expressions |
| `validateScheduledTasks(config: ScheduledTasksConfig): string \| null` | Validate task IDs, cron expressions, and payloads |
| `runScheduledTask(taskId, options)` | Execute a task under the `#15` file lock and record status |
| `readStatus` / `writeStatus` / `recordRun` | Read/write `<memoryDir>/scheduler-status.json` |

---

## Eval exports (`agent-do/eval`)

| Export | Type | Description |
|---|---|---|
| `defineEval` | `(config: EvalSuiteConfig) => EvalSuiteConfig` | Define an eval suite (type-safe helper) |
| `runEvals` | `(suite, options?) => Promise<EvalResult>` | Run an eval suite and return results |
| `evaluateAssertion` | `(assertion, result, judgeModel?) => Promise<AssertionResult>` | Evaluate a single assertion |
| `EvalSuiteConfig` | type | Eval suite definition (name, model, cases) |
| `EvalCase` | type | Single eval test case (input, assertions) |
| `Assertion` | type | Union of all 13 assertion types |
| `EvalResult` | type | Full eval result with provider breakdowns |
| `CaseResult` | type | Result of a single eval case |

---

## Prompt exports (`agent-do/prompts`)

| Export | Type | Description |
|---|---|---|
| `buildSystemPrompt` | `(options: BuildSystemPromptOptions) => string` | Compose a system prompt from templates, sections, and variables |
| `interpolate` | `(template: string, variables: Record<string, string>) => string` | Simple `{{variable}}` replacement |
| `builtinTemplates` | object | Preconfigured templates: `assistant`, `coder`, `researcher`, `reviewer`, `writer`, `planner` |
| `builtinSections` | object | Reusable sections: `identity`, `memoryManagement`, `fileTools`, `efficiency`, etc. |
| `roleSections` | object | Role-specific sections: `codingApproach`, `researchApproach`, `reviewApproach`, `writingApproach`, `planningApproach` |

---

## Store exports (`agent-do/stores`) & file locking

| Export | Import path | Description |
|---|---|---|
| `MemoryStore` / `FileEntry` / `SearchOptions` | `agent-do/stores` | Storage interfaces |
| `InMemoryMemoryStore` | `agent-do`, `agent-do/stores/in-memory` | In-memory store for testing/prototyping (data lost on exit) |
| `FilesystemMemoryStore` | `agent-do`, `agent-do/stores/filesystem` | Node.js filesystem store (persistent, path-traversal safe, optional locking) |
| `SandboxBackedMemoryStore` | `agent-do` | Adapts a `SandboxApi` connector into a `MemoryStore` |
| `acquireFileLock` / `withFileLock` | `agent-do` | Cross-process sidecar file locking (`FileLockOptions`, `LockHandle`, `LockAdapter`) |

---

## Browser entry (`agent-do/browser`)

Portable subset free of `node:` built-ins:

- `runAgentLoop`, `streamAgentLoop`, `buildOnStepEnd`
- `createRoutineTools`, `InMemoryRoutineStore`, `interpolateRoutine`, `parseRoutineMd`
- `matchesCron`, `validateScheduledTasks`
- `mountRemoteMcpServers` (HTTP/SSE only; refuses `stdio`), `MCP_TOOL_PREFIX`, `namespacedToolName`

---

## Key types summary

| Type | Description |
|---|---|
| `AgentConfig` | Full agent configuration (model, tools, hooks, permissions, usage, policies, routines, slashCommands, debug) |
| `Agent` | Agent instance with `id`, `name`, `run()`, `runWithResult()`, `stream()`, `abort()` |
| `ProgressEvent` | Event emitted during streaming |
| `DebugConfig` / `DebugEvent` | Structured observability config and per-channel event union |
| `RunResult` | Result of `runWithResult()` / `runAgentLoop()` with text, usage, steps, aborted flag |
| `AgentHooks` | Lifecycle hook callbacks |
| `PermissionConfig` | Permission mode, per-tool overrides, callback |
| `Skill` / `SkillStore` | Skill definition and storage interface |
| `Policy` / `PolicyStore` | Operator-authored policy module and storage interface |
| `Routine` / `RoutineStore` | Named routine definition and storage interface |
| `RunUsage` / `UsageRecord` | Usage summary and per-step records |
| `SubAgentUsage` | Sub-agent spend surfaced on a `delegate_task` tool result |
| `HookDecision` | Return value from hooks to control execution |
| `PricingTable` | Model pricing lookup (per 1M tokens) |
| `ProviderOptions` | Provider-specific options map forwarded to model calls |
| `MemoryStore` / `FileEntry` | Storage interface and file/directory entry |
| `SandboxApi` | Pluggable sandbox contract (Flue-shaped) — see [`sandbox.md`](sandbox.md) |
| `FileStat` / `ExecOptions` / `ExecResult` | Shapes returned by `SandboxApi` methods |
| `ConversationMessage` | User/assistant message for conversation history |
| `Orchestrator` / `OrchestratorConfig` | Multi-agent orchestration types |
| `BuildSystemPromptOptions` / `SectionFn` / `PromptTemplate` | Prompt builder types (`agent-do/prompts`) |
