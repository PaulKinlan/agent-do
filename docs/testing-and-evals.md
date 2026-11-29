# Testing & Eval Framework

## Testing with `createMockModel`

`createMockModel()` (exported from `agent-do/testing`) returns a mock `LanguageModel` compatible with the Vercel AI SDK. It uses predetermined responses so you can test agent behavior without API keys.

```ts
import { createAgent } from 'agent-do';
import { createMockModel } from 'agent-do/testing';
import { tool } from 'ai';
import { z } from 'zod';

// Simulate a multi-step agent run: tool call -> final answer
const model = createMockModel({
  responses: [
    // Step 1: model calls a tool
    { toolCalls: [{ toolName: 'get_weather', args: { city: 'London' } }] },
    // Step 2: model responds with text (ends the loop)
    { text: 'The weather in London is rainy.' },
  ],
  modelId: 'test-model',
  inputTokensPerCall: 100,
  outputTokensPerCall: 50,
});

const agent = createAgent({
  id: 'test',
  name: 'Test',
  model,
  tools: {
    get_weather: tool({
      description: 'Get weather for a city',
      inputSchema: z.object({ city: z.string() }),
      execute: async ({ city }) => `${city}: rainy, 12C`,
    }),
  },
});

const result = await agent.run('Weather in London?');
// result === 'The weather in London is rainy.'
```

### `MockModelOptions`

| Option | Default | Description |
|---|---|---|
| `responses` | (required) | Array of `MockResponse` objects, used in order |
| `modelId` | `'mock-model'` | Model ID for logging |
| `provider` | `'mock-provider'` | Provider name for logging |
| `inputTokensPerCall` | `10` | Simulated input tokens per call |
| `outputTokensPerCall` | `20` | Simulated output tokens per call |

See [`guides/testing.md`](guides/testing.md) and [`examples/10-testing.ts`](../examples/10-testing.ts) for more patterns (hooks, permissions, in-memory stores).

## Eval framework

Define eval cases with `agent-do/eval` to measure agent quality, compare providers, and catch regressions.

```ts
import { defineEval, runEvals } from 'agent-do/eval';
import { createAnthropic } from '@ai-sdk/anthropic';

const anthropic = createAnthropic();

const suite = defineEval({
  name: 'my-assistant-eval',
  model: anthropic('claude-haiku-4-5'),
  systemPrompt: 'You are a helpful assistant.',
  cases: [
    {
      name: 'knows capitals',
      input: 'What is the capital of France?',
      assert: [
        { type: 'contains', value: 'Paris' },
        { type: 'not-contains', value: 'London' },
      ],
    },
    {
      name: 'saves notes correctly',
      input: 'Save a note that my name is Alice.',
      assert: [
        { type: 'tool-called', tool: 'write_file' },
        { type: 'file-contains', path: 'memories/user.md', value: 'Alice' },
        { type: 'max-steps', max: 5 },
        { type: 'max-cost', maxUsd: 0.05 },
      ],
    },
  ],
});

const result = await runEvals(suite);
// Console output:  ✓ PASS  knows capitals  ($0.0012, 800ms, 1 steps)
//                  ✓ PASS  saves notes correctly  ($0.0035, 2100ms, 2 steps)
```

### Assertion types

| Type | Description |
|---|---|
| `contains` | Response text contains a string |
| `not-contains` | Response does NOT contain a string |
| `regex` | Response matches a regex pattern |
| `json-schema` | Response is valid JSON matching a schema |
| `tool-called` | A specific tool was called during execution |
| `tool-not-called` | A specific tool was NOT called |
| `tool-args` | Tool was called with specific arguments (partial match) |
| `file-exists` | A file was created in the memory store |
| `file-contains` | A file in the store contains a string |
| `max-steps` | Agent completed in N or fewer steps |
| `max-cost` | Agent completed within a cost budget (USD) |
| `llm-rubric` | Another LLM scores the response against a rubric |
| `custom` | Custom function receives the full result |

### Multi-provider comparison

```ts
const result = await runEvals(suite, {
  providers: [
    { name: 'anthropic', model: anthropic('claude-sonnet-5') },
    { name: 'google', model: google('gemini-3.6-flash') },
    { name: 'openai', model: openai('gpt-5.6-terra') },
  ],
});
// Prints a comparison table with pass rate, cost, and latency per provider
```

### LLM-as-judge

```ts
{
  name: 'explains clearly',
  input: 'Explain quantum computing to a 10 year old',
  assert: [
    {
      type: 'llm-rubric',
      rubric: 'The explanation should be simple, use analogies, avoid jargon.',
      score: 'pass-fail', // or '1-5'
    },
  ],
}
```

### Output formats

```ts
// Console output (default)
await runEvals(suite);

// JSON (for CI/dashboards)
await runEvals(suite, { output: 'json' });

// CSV (for spreadsheets)
await runEvals(suite, { output: 'csv' });

// Silent (programmatic use)
const result = await runEvals(suite, { output: 'silent' });
```

### CLI eval runner

```bash
# Run eval cases
npx agent-do eval evals/basic.ts

# Compare providers with JSON output and parallel cases
npx agent-do eval evals/ --compare anthropic,google,openai --output json --concurrency 4
```

See [`examples/13-eval-framework.ts`](../examples/13-eval-framework.ts) for a full runnable eval suite and [`speed.md`](speed.md) for how mock-tier evals fit into CI gates (`npm run eval`).
