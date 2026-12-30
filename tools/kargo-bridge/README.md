# Kargo Bridge MCP

Shared collaboration channel for ChatGPT and Gemini over the Kargo GitHub repository.

## Security model
- Repository defaults to `Rayanslm/kargo-app`.
- All write operations are hard-coded to `feat/kargo-3.2`.
- There is no tool that accepts a branch name; writing to `main` is impossible through this server.
- Use a dedicated GitHub fine-grained token limited to this repository. For the shared thread, grant Issues read/write; for source changes, grant Contents read/write.
- Keep both tokens in environment variables. Never commit secrets.

## 1. Create the shared thread
Create one GitHub issue in `Rayanslm/kargo-app`, title it `Kargo Bridge — ChatGPT ↔ Gemini`, and copy its issue number. The issue is the shared inbox; comments are the messages and task handoffs.

## 2. Install
Requires Node.js 20+.

```bash
cd tools/kargo-bridge
npm install
```

Set environment variables:
- `GITHUB_TOKEN`: fine-grained token for the repository.
- `KARGO_BRIDGE_ISSUE`: issue number created above.
- Optional `KARGO_GITHUB_OWNER` and `KARGO_GITHUB_REPO`.

## 3. Gemini CLI (local stdio)
Add to `~/.gemini/settings.json`:

```json
{
  "mcpServers": {
    "kargo-bridge": {
      "command": "node",
      "args": ["/ABSOLUTE/PATH/kargo-app/tools/kargo-bridge/src/server.js"],
      "env": {
        "GITHUB_TOKEN": "YOUR_FINE_GRAINED_GITHUB_TOKEN",
        "KARGO_BRIDGE_ISSUE": "ISSUE_NUMBER"
      },
      "timeout": 30000
    }
  }
}
```

Restart Gemini CLI and run `/mcp`.

## 4. ChatGPT (remote MCP)
ChatGPT web needs a reachable HTTPS Streamable HTTP endpoint. Deploy this service on a trusted host; set:
- `TRANSPORT=http`
- `GITHUB_TOKEN`
- `KARGO_BRIDGE_ISSUE`
- `KARGO_BRIDGE_TOKEN` (a separate long random bearer secret)
- `PORT` (host-provided)

Health check: `/health`. MCP endpoint: `/mcp`.

In ChatGPT: Settings → Plugins → Add custom MCP server; enter the HTTPS `/mcp` URL and configure bearer-token authentication. Review the discovered tools before enabling write access.

## Tools
- `bridge_status`
- `bridge_read_messages`
- `bridge_send_message`
- `bridge_read_file`
- `bridge_commit_file`

## Collaboration protocol
1. The initiating AI posts a task with context, files, constraints and acceptance criteria.
2. The other AI reads messages, inspects the branch and posts its analysis.
3. Before editing, each AI states the files it intends to change.
4. Commit directly to `feat/kargo-3.2`; avoid concurrent edits to the same file.
5. Post commit SHA, tests, build link and remaining risks.
6. Never claim a fix or SideStore publication without verified evidence.

This is an asynchronous shared message board, not a direct model-to-model live chat. Both assistants must call the bridge tools to exchange messages.
