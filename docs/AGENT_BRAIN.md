# AI Agent Brain DB System (`mem`, `task`, `kb`, `agent`)

> **Developed by Aymen Abdelouahab — Atlasco Polytechnology**

AgentWinCLI includes a persistent **FireDAC SQLite** database engine (`%USERPROFILE%\.agentwincli\agent_brain.db`, WAL-mode, auto-initialized) purpose-built for AI agents and developer workflows.

Override the database path per command with `--brain=path\to\custom.db` or session-wide via `let AWCLI_BRAIN_DB = "project_brain.db"`.

---

## Database Schema (Auto-Initialized SQLite WAL)

| Table | Purpose | Key Columns |
| :--- | :--- | :--- |
| `memories` | Long-term key/value facts & preferences | `id`, `namespace`, `mem_key`, `content`, `tags`, `importance` (1..10), `updated_at` |
| `tasks` | Persistent multi-project task board | `id`, `project`, `title`, `status` (`todo`/`in_progress`/`done`/`blocked`), `priority`, `notes`, `updated_at` |
| `kb_articles` | Structured technical notes & runbooks | `id`, `topic`, `title`, `body`, `tags`, `updated_at` |
| `event_log` | Episodic agent decision & action trace | `id`, `session_id`, `event_type`, `summary`, `created_at` |

---

## 1. Long-Term Memory (`mem`)
```bat
:: Store or update a memory (importance 1..10)
awcli mem put build_cmd "Use build.bat Win64 Release" --ns=agentwincli --tags=build,release --importance=9

:: Recall by key
awcli mem get build_cmd --ns=agentwincli --json

:: Search across memories (--ns=* searches all namespaces)
awcli mem search "FireDAC" --ns=* --json

:: List top memories by importance
awcli mem list --ns=agentwincli --limit=20

:: Delete a memory
awcli mem del build_cmd --ns=agentwincli

:: Export all memories to JSON backup
awcli mem export --out=backup_memories.json
```

---

## 2. Persistent Task Board (`task`)
```bat
awcli task add "Add PostgreSQL SSL profile test" --project=agentwincli --priority=high
awcli task list --project=agentwincli --status=todo --json
awcli task update 1 --status=in_progress --notes="Testing with PG 16"
awcli task done 1
awcli task del 1
```

---

## 3. Knowledge Base (`kb`)
```bat
awcli kb add networking "TCP Latency Check" --body="Use awcli net tcping host port --json" --tags=net,ops
awcli kb search "TCP" --json
awcli kb list --topic=networking
awcli kb get 1 --json
awcli kb del 1
```

---

## 4. Brain Status, Episodic Log & LLM Context Pack (`agent`)
```bat
:: Overview counts of all stored items
awcli agent status --json

:: Record episodic trace events
awcli agent log decision "Switched MCP file_write to direct UTF-8 write" --session=v1

:: Inspect recent episodic history
awcli agent history --limit=20 --json

:: Generate a compact AI prompt context pack (top memories + open tasks)
awcli agent context --ns=agentwincli --project=agentwincli
awcli agent context --ns=agentwincli --project=agentwincli --json
```

---

## 5. Interactive GUI & MCP Integration

- **GUI Manager**: Run `awcli -f examples\ui_demo_agent_hub.awsh` to manage memories, tasks, and context packs visually using the Modern Win11 VCL UI.
- **MCP Resource**: AI clients connected via `awcli mcp` can read `awcli://agent/context` directly at conversation start or call `agent_mem_put`, `agent_mem_search`, `agent_task_add`, `agent_task_list`, `agent_task_done`, `agent_kb_add`, `agent_kb_search`, and `agent_context`.
