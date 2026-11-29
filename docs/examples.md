# Examples & Demos

## Examples

The [`examples/`](../examples/) directory contains focused, single-feature runnable examples:

| # | File | Description |
|---|---|---|
| 1 | [`01-basic-agent.ts`](../examples/01-basic-agent.ts) | Simplest possible agent |
| 2 | [`02-agent-with-tools.ts`](../examples/02-agent-with-tools.ts) | Custom tools (weather, calculator) |
| 3 | [`03-agent-with-memory.ts`](../examples/03-agent-with-memory.ts) | File tools with `InMemoryMemoryStore` |
| 4 | [`04-lifecycle-hooks.ts`](../examples/04-lifecycle-hooks.ts) | Hooks for monitoring and control |
| 5 | [`05-multi-provider.ts`](../examples/05-multi-provider.ts) | Anthropic, Google, OpenAI, Ollama |
| 6 | [`06-conversation-history.ts`](../examples/06-conversation-history.ts) | Multi-turn conversations |
| 7 | [`07-multi-agent-orchestration.ts`](../examples/07-multi-agent-orchestration.ts) | Master + worker agents |
| 8 | [`08-custom-memory-store.ts`](../examples/08-custom-memory-store.ts) | Patterns for S3, Firestore, SQLite, filesystem |
| 9 | [`09-skills.ts`](../examples/09-skills.ts) | Skills system |
| 10 | [`10-testing.ts`](../examples/10-testing.ts) | Testing with `createMockModel` |
| 11 | [`11-filesystem-store.ts`](../examples/11-filesystem-store.ts) | Persistent filesystem storage — explore the created files |
| 12 | [`12-prompt-builder.ts`](../examples/12-prompt-builder.ts) | Composable system prompts from templates + sections + variables |
| 13 | [`13-eval-framework.ts`](../examples/13-eval-framework.ts) | Eval framework — define cases, assert quality, compare providers |
| 14 | [`14-mcp.ts`](../examples/14-mcp.ts) | Mount external MCP servers and expose their tools to the agent |
| 15 | [`15-routines.ts`](../examples/15-routines.ts) | Saved routines — reusable named procedures with `{{arg}}` interpolation |
| 16 | [`16-sandbox-bash.ts`](../examples/16-sandbox-bash.ts) | Pluggable sandbox + `bash` tool (host connector) |
| 17 | [`17-sandbox-with-memory.ts`](../examples/17-sandbox-with-memory.ts) | Sandbox alongside `InMemoryMemoryStore` (different substrates) |
| 18 | [`18-sandbox-with-filesystem.ts`](../examples/18-sandbox-with-filesystem.ts) | Sandbox alongside `FilesystemMemoryStore` (soft policy + sandboxed bash, plus a strong-isolation pattern) |
| 19 | [`19-zai.ts`](../examples/19-zai.ts) | Z.ai (GLM) via the bundled OpenAI-compatible provider — no extra install |
| 20 | [`20-policies.ts`](../examples/20-policies.ts) | Typed system-prompt modules — priority-map + auto-resolver policy pair |
| 21 | [`21-slash-commands.ts`](../examples/21-slash-commands.ts) | Slash-command router — deterministic `/<name>` dispatch to sub-agents |
| 22 | [`22-shellm.shellm`](../examples/22-shellm.shellm) | Shellm — a prompt file you `chmod +x` and run directly (shebang + frontmatter) |
| 23 | [`23-concurrent-store.ts`](../examples/23-concurrent-store.ts) | Concurrent `MemoryStore` access — opt-in cross-process file locking (#15) |
| 24 | [`scheduled-tasks/tasks.json`](../examples/scheduled-tasks/tasks.json) | Scheduled tasks — cron-driven agent runs with lock-file concurrency (#79) |

Run any TypeScript example with:

```bash
npx tsx examples/01-basic-agent.ts
```

## Demos

The [`demos/`](../demos/) directory contains end-to-end applications configured as npm workspaces (sharing the single root install and lockfile). See [`demos/README.md`](../demos/README.md) for provider environment variables (`ANTHROPIC_API_KEY`, `GOOGLE_GENERATIVE_AI_API_KEY`, `OPENAI_API_KEY`, `DEMO_PROVIDER`, `DEMO_MASTER_MODEL`, `DEMO_WORKER_MODEL`).

| Demo | Directory | Description |
|---|---|---|
| Interactive CLI Assistant | [`demos/assistant/`](../demos/assistant/) | Persistent `FilesystemMemoryStore`, streaming, hooks, and session usage tracking |
| Multi-Agent Research Pipeline | [`demos/research-team/`](../demos/research-team/) | Master, Researcher, and Writer orchestrator saving reports to `.data/reports/` |
| Automated Code Reviewer | [`demos/code-reviewer/`](../demos/code-reviewer/) | Read-only workspace code review (`createWorkspaceTools(dir, { readOnly: true })`) |
| Chief of Staff | [`demos/chief-of-staff/`](../demos/chief-of-staff/) | Policy-as-markdown (`priority-map.md`, `auto-resolver.md`) and specialist role handoffs |
| Engineering Team | [`demos/engineering-team/`](../demos/engineering-team/) | Five-phase sprint pipeline (Think → Plan → Review → Test → Ship) |

```bash
npm install                             # once at repo root (covers all demos)
npm start -w agent-do-demo-assistant    # run a demo workspace
npm run demos:smoke                     # credential-free smoke check run by CI
```
