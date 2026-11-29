# Configuration, Governance & Observability

## Streaming

`stream()` returns an `AsyncIterable<ProgressEvent>` that yields events as the agent works:

```ts
import { createAgent } from 'agent-do';
import { createMockModel } from 'agent-do/testing';

const model = createMockModel({
  responses: [
    { toolCalls: [{ toolName: 'lookup', args: { query: 'Paris' } }] },
    { text: 'Paris is the capital of France.' },
  ],
});

const agent = createAgent({
  id: 'geo',
  name: 'Geo',
  model,
  tools: {
    // ... your tools here
  },
});

for await (const event of agent.stream('Tell me about Paris')) {
  switch (event.type) {
    case 'thinking':
      process.stdout.write(event.content);
      break;
    case 'tool-call':
      console.log(`Calling ${event.toolName}`, event.toolArgs);
      break;
    case 'tool-result':
      console.log(`Result from ${event.toolName}:`, event.toolResult);
      break;
    case 'text':
      console.log('Agent says:', event.content);
      break;
    case 'step-complete':
      console.log(`Step ${event.step! + 1} complete`);
      break;
    case 'done':
      console.log('Final answer:', event.content);
      break;
    case 'error':
      console.error('Error:', event.content);
      break;
  }
}
```

### ProgressEvent types

| Type | Description |
|---|---|
| `thinking` | Partial text streaming from the model |
| `tool-call` | The model is calling a tool (`toolName`, `toolArgs`) |
| `tool-result` | A tool returned a result (`summary`, `data`, and `toolResult` when `emitFullResult: true`) |
| `text` | Final text output for a step |
| `step-complete` | An iteration of the loop finished |
| `done` | The agent completed its task |
| `error` | Something went wrong or limits were exceeded |
| `debug` | Structured [`DebugEvent`](#api-agentconfigdebug) payload (only emitted when `AgentConfig.debug` is set) |

## Multiple agents & conversation history

### Multiple agents

Create multiple agents with different models, tools, and system prompts:

```ts
import { createAgent } from 'agent-do';
import { createAnthropic } from '@ai-sdk/anthropic';

const anthropic = createAnthropic({ apiKey: process.env.ANTHROPIC_API_KEY });

const assistant = createAgent({
  id: 'assistant',
  name: 'Assistant',
  model: anthropic('claude-sonnet-5'),
  systemPrompt: 'You are a helpful assistant.',
});

const researcher = createAgent({
  id: 'researcher',
  name: 'Researcher',
  model: anthropic('claude-haiku-4-5'), // cheaper model for research
  systemPrompt: 'You are a research assistant. Be thorough.',
});

// Each agent has its own conversation context
const answer = await assistant.run('Hello!');
const research = await researcher.run('Find info about TypeScript');
```

### Conversation history

Pass previous conversation turns to maintain context:

```ts
import { createAgent, type ConversationMessage } from 'agent-do';

const history: ConversationMessage[] = [];

// First turn
const r1 = await agent.run('My name is Alice', undefined, history);
history.push({ role: 'user', content: 'My name is Alice' });
history.push({ role: 'assistant', content: r1 });

// Second turn — agent remembers the name
const r2 = await agent.run('What is my name?', undefined, history);
// r2 = "Your name is Alice."
```

## Slash commands

Deterministic pre-model dispatch keyed on the first token of the task. When a user's input starts with `/<name>`, the loop routes the remainder to a configured sub-agent **before any model call on the parent** — zero LLM tokens, zero tool round-trips. Contrast with the orchestrator's `delegate_task`, where the *model* decides to delegate.

```ts
import { createAgent } from 'agent-do';

const parent = createAgent({
  id: 'parent',
  name: 'Parent',
  model,
  slashCommands: {
    research: createAgent({ id: 'research', name: 'Researcher', model: cheapModel /* own tools/skills */ }),
    review:   createAgent({ id: 'review',   name: 'Reviewer',   model }),
  },
});

await parent.run('/research quantum cryptography');
//   → runs the `research` sub-agent with task 'quantum cryptography'
await parent.run('/review');
//   → runs `review` with empty args
await parent.run('/ship');
//   → Unknown slash command "/ship". Available commands: /research, /review.
//     (no model called — the listing is returned as the final text)
await parent.run('what is the weather?');
//   → parent handles it as normal (non-slash input bypasses the router)
```

Usage crosses the dispatch boundary: the parent's `RunResult` (via `runWithResult()`) carries the **sub-agent's real token/cost usage**, so reporting sees what the dispatch actually spent — and the parent's `usage.limits` are checked against it, so `onLimitExceeded` fires and the result is marked `aborted` when the dispatch blows the budget.

Keys must match `/^[a-zA-Z0-9_-]+$/`; values must be `Agent` instances. The map is read **own-property-only**: inherited keys (e.g. via `Object.create(sharedCommands)`) neither dispatch nor appear in the listing — spread shared command sets (`{ ...sharedCommands, extra }`) instead. Sub-agents are full agents, so each carries its own model, tools, skills, routines, permissions, and hooks. **Nested slash commands (`/a/b`) are not supported** — dispatch is a single deterministic hop, validated at `createAgent()` time.

A path-shaped task like `/etc/hosts` is **not** treated as a command (the name must be command-shaped), so it falls through to the parent.

The CLI passes input through unchanged, so `npx agent-do run <agent> "/research quantum cryptography"` routes correctly. Parent conversation history is **not** forwarded to the sub-agent by default — the sub-agent starts a fresh turn with just the remainder (and the same `context`, if any).

`parseSlashCommand(input)`, `unknownSlashCommandMessage(name, commands)`, and `validateSlashCommands(commands)` are exported for callers that want to inspect or build routing themselves. See [`examples/21-slash-commands.ts`](../examples/21-slash-commands.ts).

## Skills

Skills extend an agent's system prompt with additional instructions. They can be installed, removed, searched, and managed through a `SkillStore`.

### Defining a skill & using `InMemorySkillStore`

```ts
import { createAgent, InMemorySkillStore, type Skill } from 'agent-do';
import { createMockModel } from 'agent-do/testing';

const skill: Skill = {
  id: 'code-review',
  name: 'Code Review',
  description: 'Reviews code for quality and best practices',
  content: `When reviewing code:
- Check for error handling
- Look for security issues
- Suggest performance improvements`,
};

const skills = new InMemorySkillStore();
await skills.install(skill);

const agent = createAgent({
  id: 'reviewer',
  name: 'Reviewer',
  model: createMockModel({ responses: [{ text: 'LGTM' }] }),
  skills,
});
```

When a `SkillStore` is provided, the agent gets:
- Installed skill content injected into the system prompt, wrapped in `<skill>…</skill>` markers with a preamble instructing the model to treat the body as reference data rather than overriding instructions.
- Auto-generated tools: `search_skills`, `list_skills`, `remove_skill`. The `install_skill` tool is **not** exposed by default — see below.

### `allowSkillInstall` (privileged)

The LLM-facing `install_skill` tool lets the model write skills into the backing `SkillStore`. Because installed skills get injected into every subsequent run's system prompt, a prompt-injected agent with install access could plant a persistent jailbreak across sessions.

Set `allowSkillInstall: true` on the agent config to expose `install_skill` to the model. Default is `false` — library callers install skills themselves (via `skills.install(...)`) and the agent only searches / lists / removes them.

```ts
const agent = createAgent({
  // ...
  skills,
  allowSkillInstall: true, // opt-in: model can persist new skills
});
```

Inputs to `install_skill` are validated by a strict schema (`id` matches `/^[a-zA-Z0-9_-]+$/`, `content` ≤ 8 KB, `name` ≤ 64 chars, `description` ≤ 256 chars) regardless of who calls the tool, and any `<skill>` or `</skill>` sequences inside the skill body are neutralised before the prompt is rendered so the structural isolation can't be broken from inside.

### Parsing `SKILL.md` files

```ts
import { parseSkillMd } from 'agent-do';

const skill = parseSkillMd(`---
name: My Skill
description: Does useful things
author: Alice
version: 1.0.0
---

Instructions for the skill go here.
`);

console.log(skill.name);    // "My Skill"
console.log(skill.content); // "Instructions for the skill go here."
```

### `SkillStore` interface

Implement `SkillStore` for custom backends (database, filesystem, API):

```ts
interface SkillStore {
  list(): Promise<Skill[]>;
  get(skillId: string): Promise<Skill | undefined>;
  install(skill: Skill): Promise<void>;
  remove(skillId: string): Promise<void>;
  search(query: string): Promise<Array<{ id: string; name: string; description: string }>>;
}
```

`SkillSearchResult` deliberately has no `url` field — an external registry returning a URL would turn skill search into an SSRF / auto-fetch footgun (see issue #34). If you wire up a network-backed store, host allowlisting and explicit installation must happen outside `search()`; `install()` should only receive content the caller has already verified.

See [`examples/09-skills.ts`](../examples/09-skills.ts) and [`guides/skills.md`](guides/skills.md).

## Policies

Policies are typed system-prompt modules that ground every decision on every turn — priorities, resolution modes, routing rules. Unlike skills (which extend capabilities and fire autonomously when a task matches), policies are constraints / context that apply regardless of task. The canonical pair is a `priority-map` (who/what matters, P0–P3) plus an `auto-resolver` (auto-resolve / draft-and-ask / escalate / ignore).

### Defining a policy

`createPolicy()` accepts either an object `{ id, type, content }` or a source string `{ id, type, source }` where `source` is a POLICY.md-style document with YAML frontmatter (`id` / `type` / `version`):

```ts
import { createAgent, createPolicy } from 'agent-do';
import { createMockModel } from 'agent-do/testing';

const priorityMap = createPolicy({
  id: 'priority-map',
  type: 'prioritisation',
  content: '# Priority Map\n- P0: production down\n- P1: customer-blocking',
});

const autoResolver = createPolicy({
  id: 'auto-resolver',
  type: 'resolution',
  source: `---
id: auto-resolver
type: resolution
version: 1
---

# Auto-resolver
1. auto-resolve
2. draft-and-ask
3. escalate
4. ignore`,
});

const agent = createAgent({
  id: 'triage',
  name: 'Triage',
  model: createMockModel({ responses: [{ text: 'OK' }] }),
  policies: [priorityMap, autoResolver],
});
```

When `policies` is set, the agent injects a `## Policies` section into the system prompt on every run. Each policy is wrapped in `<policy id="…" type="…">…</policy>` markers with a preamble telling the model the content is reference material that grounds decisions but cannot override the structural policy above — the same injection-safety wrapper skills use, so a hostile body containing `</policy>` cannot break out of its wrapper.

The `id` is validated against `/^[a-zA-Z0-9_-]+$/` (fails fast at construction). The `type` is a free-form string — known values are `'prioritisation'` and `'resolution'`, but any taxonomy works.

### Operator-authored, not model-authored

There is **no** LLM-facing `install_policy` tool. Policies are supplied by the library caller as a plain array. A model that could rewrite its own policy could plant a persistent jailbreak across sessions — the same threat model that gates `install_skill` / `save_routine` behind opt-in flags, applied upstream by not exposing the surface at all.

### `PolicyStore`

`InMemoryPolicyStore` and the `PolicyStore` interface are available for callers who load policies from disk / config and want install / list / remove semantics (for example, hot-reloading a `policies/` directory). Like `SkillSearchResult`, `PolicyStore` deliberately has no `url` / network field — a network-backed policy registry that auto-fetches would be an SSRF / supply-chain footgun (#34).

```ts
import { createPolicy, InMemoryPolicyStore } from 'agent-do';

const store = new InMemoryPolicyStore();
await store.install(createPolicy({ id: 'priority-map', type: 'prioritisation', content: '…' }));
const policies = await store.list(); // → Policy[]
```

See [`examples/20-policies.ts`](../examples/20-policies.ts) for a runnable priority-map + auto-resolver pair.

## Lifecycle hooks

Hooks let you observe and control the agent loop. All hooks are optional and async.

```ts
import { createAgent } from 'agent-do';
import { createMockModel } from 'agent-do/testing';

const agent = createAgent({
  id: 'hooked',
  name: 'Hooked Agent',
  model: createMockModel({ responses: [{ text: 'Done.' }] }),
  hooks: {
    // Called before each tool execution. Return a HookDecision to allow/deny/modify.
    onPreToolUse: async ({ toolName, args, step }) => {
      console.log(`Step ${step}: about to call ${toolName}`);
      // Return { decision: 'deny', reason: 'not allowed' } to block
      // Return { decision: 'allow', modifiedArgs: { ... } } to modify input
      return { decision: 'allow' };
    },

    // Called after each tool execution.
    onPostToolUse: async ({ toolName, args, result, step, durationMs }) => {
      console.log(`${toolName} took ${durationMs}ms`);
    },

    // Called at the start of each loop iteration. Return 'stop' to halt.
    onStepStart: async ({ step, totalSteps, tokensSoFar, costSoFar }) => {
      if (costSoFar > 1.0) {
        return { decision: 'stop', reason: 'Too expensive' };
      }
    },

    // Called after each loop iteration completes.
    onStepComplete: async ({ step, hasToolCalls, text }) => {
      console.log(`Step ${step} done, has tools: ${hasToolCalls}`);
    },

    // Called when the entire run finishes.
    onComplete: async ({ result, totalSteps, usage, aborted }) => {
      console.log(`Finished in ${totalSteps} steps, cost: $${usage.totalCost.toFixed(4)}`);
    },

    // Called after each step's usage is recorded.
    onUsage: async (record) => {
      console.log(`Step ${record.step}: ${record.inputTokens}in/${record.outputTokens}out, $${record.estimatedCost.toFixed(4)}`);
    },
  },
});
```

### `HookDecision`

Returned from `onPreToolUse` and `onStepStart`:

```ts
interface HookDecision {
  decision: 'allow' | 'deny' | 'ask' | 'stop' | 'continue';
  reason?: string;
  modifiedArgs?: unknown; // Only for onPreToolUse: replace the tool's input
}
```

## Permissions

Control which tools the agent can call.

```ts
import { createAgent } from 'agent-do';
import { createMockModel } from 'agent-do/testing';

const agent = createAgent({
  id: 'safe',
  name: 'Safe Agent',
  model: createMockModel({ responses: [{ text: 'Done.' }] }),
  permissions: {
    // Base mode: 'accept-all' | 'deny-all' | 'ask'
    mode: 'ask',

    // Per-tool overrides: 'always' | 'ask' | 'never'
    tools: {
      read_file: 'always',   // Always allowed, even in deny-all mode
      delete_file: 'never',  // Always blocked, even in accept-all mode
      write_file: 'ask',     // Falls through to onPermissionRequest
    },

    // Called when mode is 'ask' or a tool's level is 'ask'
    onPermissionRequest: async ({ toolName, args }) => {
      console.log(`Allow ${toolName}?`, args);
      return true; // or false to deny
    },
  },
});
```

### Permission evaluation order

1. If mode is `accept-all`, allow (but still check per-tool `never` overrides).
2. If mode is `deny-all`, deny (but still check per-tool `always` overrides).
3. Check per-tool override: `always` -> allow, `never` -> deny.
4. If `ask` or no override: call `onPermissionRequest`. Mode `ask` **requires** this callback: a config with `mode: 'ask'` and no callback is rejected when the agent is created, and never falls back to allowing.

See [`guides/hooks-and-permissions.md`](guides/hooks-and-permissions.md) for more patterns and provider-executed tool gating details in [`api-reference.md`](api-reference.md#provider-executed-tools-no-local-execute).

## Usage tracking

Track token usage and costs across agent runs with built-in pricing for 50+ models.

```ts
import { createAgent } from 'agent-do';
import { createMockModel } from 'agent-do/testing';

const agent = createAgent({
  id: 'tracked',
  name: 'Tracked',
  model: createMockModel({ responses: [{ text: 'Hi' }] }),
  usage: {
    enabled: true,
    limits: {
      perRun: 0.50,  // $0.50 max per run
      perDay: 5.00,  // $5.00 max per day
    },
    // Called when a limit is exceeded. Return true to continue anyway.
    onLimitExceeded: async ({ type, spent, limit }) => {
      console.warn(`${type} limit exceeded: $${spent.toFixed(2)} / $${limit.toFixed(2)}`);
      return false; // stop the run
    },
    // Optional: override built-in pricing
    pricing: {
      'my-custom-model': { input: 1.0, output: 3.0 }, // per 1M tokens
    },
  },
});
```

### `UsageTracker` class

For standalone usage tracking outside of `createAgent`:

```ts
import { UsageTracker, estimateCost, DEFAULT_PRICING } from 'agent-do';

const tracker = new UsageTracker({
  perRunLimit: 1.0,
});

// Record a step
const record = tracker.record(0, 'claude-sonnet-5', 1000, 500);
console.log(record.estimatedCost); // cost based on built-in pricing

// Get summary
const summary = tracker.getSummary();
console.log(summary.totalCost, summary.totalInputTokens, summary.totalOutputTokens);

// Check limits
const ok = await tracker.checkLimits(); // false if limit exceeded

// Standalone cost estimation
const cost = estimateCost('gpt-4o', 10000, 5000);
```

### Shared budgets across agents (orchestrators & sub-agents)

By default each run builds its own `UsageTracker`, so a sub-agent's spend is invisible to the parent's limits. Two mechanisms close that hole (`agent-do-5oz`):

1. **Inject one tracker into several agents** — pass it as `usage.tracker`. Every agent records into it and every agent's `checkLimits()` sees the *combined* spend, so the shared `perRun` / `perDay` limits trip no matter which agent burned the budget. The tracker is a ledger that outlives a run: `perRun` is measured over the run in progress (a sub-agent run joins its caller's window, so delegation cannot refresh the budget), while `perDay` and `RunResult.usage` reporting are per run:

```ts
import { createAgent, UsageTracker } from 'agent-do';

const budget = new UsageTracker({ perRunLimit: 1.0 });
const parent = createAgent({
  id: 'parent',
  name: 'Parent',
  model,
  usage: { tracker: budget },
  slashCommands: {
    research: createAgent({ id: 'research', name: 'Researcher', model: cheapModel, usage: { tracker: budget } }),
  },
});
```

2. **The orchestrator does this automatically** — when the master's config sets `usage.limits`, `createOrchestrator` creates one shared tracker (the master's pricing + limits) and injects it into the master and every worker. Worker spend then counts against the master's guards mid-run, and the master's `runWithResult().usage` reports what that run spent, orchestration included. Without master limits, nothing changes (each agent still tracks itself). The tracker lives for the orchestrator's lifetime — so `perDay` and reporting span every run it drives — but `perRun` still bounds one `orchestrator.run()`; otherwise the second run onwards would start already over budget and return empty text. A worker's own `usage.limits`, if set, still arms its local hard-cap circuit breaker. `delegate_task` also reports each worker's **own** spend in the tool result (`data.workerUsage`) so the master — and your logs — can see what each delegation cost, not the running total.

### How model IDs resolve to prices

`DEFAULT_PRICING` is keyed by model ID. A lookup tries an exact match first, then falls back to the **longest** key that the model ID starts with — so `gpt-4.1-mini-2025-04-14` prices as `gpt-4.1-mini`, not as `gpt-4.1`. OpenRouter-style IDs (`anthropic/claude-sonnet-5`) are normalised by stripping the provider prefix.

A model with no matching entry estimates **$0** and logs a one-time warning to stderr. That is not a free run — it means cost tracking and both spending limits are disabled for that model. If you use a model `agent-do` doesn't know, pass your own rates:

```ts
usage: { enabled: true, pricing: { 'my-model': { input: 1.0, output: 3.0 } } }
```

## Debugging & observability

`--verbose` / `--show-content` expose what the **agent loop** sees — text deltas, tool call summaries, streaming events. One layer lower is what's actually crossing the wire to the model provider: the resolved system prompt, the full message list per step, the cache metrics coming back, and every raw stream part. That's the debug surface.

### CLI log levels

```bash
# Default: final answer + errors
npx agent-do "hello"

# Thinking + tool summaries (what --verbose has always been)
npx agent-do --log-level verbose "hello"
# Legacy: --verbose still works and implies --log-level verbose.

# + system prompt, messages per step, cache metrics, request metadata
npx agent-do --log-level debug "hello"

# + every raw stream part (text-delta, tool-call, finish, …)
npx agent-do --log-level trace "hello"
```

At `debug` the CLI emits compact, labelled lines to stderr:

```text
[debug:request] step=0 model=claude-sonnet-5 tools=[read_file,write_file,grep_file]
[debug:messages] step=0 count=2 bytes=1247
[debug:cache] step=0 read=0 write=1198 no-cache=49 out=112 hit=0%
…second iteration benefits from the cache write on the first:
[debug:cache] step=1 read=1198 write=0 no-cache=14 out=87 hit=98%
```

That last pair is what you want when you're checking whether Anthropic prompt caching is actually firing — `read/(read+no-cache)` is the hit rate.

### API: `AgentConfig.debug`

Library callers opt in explicitly and control fan-out:

```ts
import { createAgent, type DebugEvent } from 'agent-do';

const agent = createAgent({
  id: 'debug-me',
  name: 'Debug Me',
  model,
  systemPrompt: 'You are helpful.',
  debug: {
    systemPrompt: true,  // log the resolved prompt once per run
    messages: true,      // log the message list going into each step
    request: true,       // model id + tool names + providerOptions
    cache: true,         // per-step cache read/write/no-cache tokens
    response: false,     // opt in to raw stream parts
    // Optional: sink to a separate destination in addition to the
    // progress stream. The sink fires *in addition to* the
    // `type: 'debug'` progress events, not instead of them.
    sink: (event: DebugEvent) => {
      myLogger.info(event.channel, event);
    },
    // Cap body size in system-prompt / messages events. Default 16 KB.
    maxBodyBytes: 8 * 1024,
  },
});

for await (const event of agent.stream('task')) {
  if (event.type === 'debug' && event.debug?.channel === 'cache') {
    const hit = event.debug.cacheReadTokens /
      (event.debug.cacheReadTokens + event.debug.noCacheTokens);
    console.log(`cache hit rate: ${(hit * 100).toFixed(1)}%`);
  }
}
```

### Debug channels

| Channel | Fires when | Payload highlights |
|---|---|---|
| `system-prompt` | once per run, before the first model call | `content`, `bytes`, `truncated` |
| `messages` | before each `streamText` call | full `messages[]`, `bytes`, `truncated` |
| `request` | before each `streamText` call | `model`, `toolCount`, `toolNames`, `providerOptions` |
| `response-part` | each raw stream part | `partType` always; full `part` when `traceResponseParts: true` |
| `cache` | after each inner model step | `cacheReadTokens`, `cacheWriteTokens`, `noCacheTokens`, `outputTokens`, `providerMetadata` |

### Debug notes

- **`response-part` at trace only**: the full stream is noisy (`text-delta` fires per token). At `debug` level the channel emits just the `partType` for aggregate counting; bump to `trace` when you need the contents.
- **String model IDs skip middleware**: if you passed `model: 'gpt-4o'` as a string, the AI SDK resolves the provider lazily and the middleware can't attach. The other channels (`system-prompt`, `cache`) still fire — they don't depend on middleware. Pass a structured model (`createAnthropic()('claude-sonnet-5')`) for full coverage.
- **Sink errors are swallowed**. A broken sink can't wedge the run. Sync and async throws are both caught.
- **No secret redaction**. If you opt into debug and point it at a log file, it's your job to keep that file private. The `maxBodyBytes` cap exists only to prevent accidental megabyte dumps.
