import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { StreamableHTTPServerTransport } from "@modelcontextprotocol/sdk/server/streamableHttp.js";
import express from "express";
import { z } from "zod";

const OWNER = process.env.KARGO_GITHUB_OWNER || "Rayanslm";
const REPO = process.env.KARGO_GITHUB_REPO || "kargo-app";
const BRANCH = "feat/kargo-3.2"; // Hard security boundary: never configurable to main.
const ISSUE = Number(process.env.KARGO_BRIDGE_ISSUE || 0);
const TOKEN = process.env.GITHUB_TOKEN;
const HTTP_TOKEN = process.env.KARGO_BRIDGE_TOKEN;
const API = "https://api.github.com";

if (!TOKEN) throw new Error("GITHUB_TOKEN is required.");
if (process.env.TRANSPORT === "http" && !HTTP_TOKEN) throw new Error("KARGO_BRIDGE_TOKEN is required for HTTP transport.");

async function gh(path, options = {}) {
  const response = await fetch(API + path, {
    ...options,
    headers: {
      "Accept": "application/vnd.github+json",
      "Authorization": `Bearer ${TOKEN}`,
      "X-GitHub-Api-Version": "2022-11-28",
      ...(options.body ? { "Content-Type": "application/json" } : {}),
      ...options.headers
    }
  });
  const body = await response.text();
  if (!response.ok) throw new Error(`GitHub API ${response.status}: ${body.slice(0, 1200)}`);
  return body ? JSON.parse(body) : {};
}
function apiPath(path) { return `/repos/${OWNER}/${REPO}${path}`; }
function ensurePath(path) {
  if (!path || path.startsWith("/") || path.split("/").includes("..")) throw new Error("Invalid repository-relative path.");
}
function server() {
  const mcp = new McpServer({ name: "kargo-bridge", version: "0.1.0" });

  mcp.registerTool("bridge_status", {
    description: "Show Kargo Bridge configuration and the only writable branch.",
    inputSchema: {}
  }, async () => ({ content: [{ type: "text", text: JSON.stringify({ repository: `${OWNER}/${REPO}`, writableBranch: BRANCH, mainWritable: false, issueConfigured: ISSUE > 0 }) }] }));

  mcp.registerTool("bridge_read_messages", {
    description: "Read the shared ChatGPT/Gemini message thread stored in the configured GitHub issue.",
    inputSchema: { limit: z.number().int().min(1).max(100).default(50) }
  }, async ({ limit }) => {
    if (!ISSUE) throw new Error("Set KARGO_BRIDGE_ISSUE to the shared issue number.");
    const comments = await gh(apiPath(`/issues/${ISSUE}/comments?per_page=${limit}`));
    return { content: [{ type: "text", text: comments.map(c => `[${c.created_at}] ${c.user.login}:\n${c.body}`).join("\n\n---\n\n") || "No messages yet." }] };
  });

  mcp.registerTool("bridge_send_message", {
    description: "Post a message or task update for the other AI in the shared Kargo Bridge thread.",
    inputSchema: {
      agent: z.enum(["ChatGPT", "Gemini", "Human"]),
      kind: z.enum(["message", "task", "result", "review"]).default("message"),
      text: z.string().min(1).max(12000)
    }
  }, async ({ agent, kind, text }) => {
    if (!ISSUE) throw new Error("Set KARGO_BRIDGE_ISSUE to the shared issue number.");
    const result = await gh(apiPath(`/issues/${ISSUE}/comments`), {
      method: "POST",
      body: JSON.stringify({ body: `**[${kind.toUpperCase()} · ${agent}]**\n\n${text}` })
    });
    return { content: [{ type: "text", text: `Message shared. Comment #${result.id}.` }] };
  });

  mcp.registerTool("bridge_read_file", {
    description: "Read a text file from Kargo's feat/kargo-3.2 branch.",
    inputSchema: { path: z.string().min(1) }
  }, async ({ path }) => {
    ensurePath(path);
    const file = await gh(apiPath(`/contents/${encodeURIComponent(path).replaceAll("%2F","/")}?ref=${encodeURIComponent(BRANCH)}`));
    if (file.encoding !== "base64") throw new Error("File is not returned as base64 text.");
    return { content: [{ type: "text", text: Buffer.from(file.content, "base64").toString("utf8") }] };
  });

  mcp.registerTool("bridge_commit_file", {
    description: "Create or update one text file directly on feat/kargo-3.2. Writes to main are impossible. Use a concise commit message.",
    inputSchema: {
      path: z.string().min(1),
      content: z.string().max(500000),
      message: z.string().min(5).max(120)
    }
  }, async ({ path, content, message }) => {
    ensurePath(path);
    const encoded = encodeURIComponent(path).replaceAll("%2F", "/");
    let sha;
    try {
      const current = await gh(apiPath(`/contents/${encoded}?ref=${encodeURIComponent(BRANCH)}`));
      sha = current.sha;
    } catch (error) {
      if (!String(error.message).includes("404")) throw error;
    }
    const result = await gh(apiPath(`/contents/${encoded}`), {
      method: "PUT",
      body: JSON.stringify({
        message: `[Kargo Bridge] ${message}`,
        content: Buffer.from(content, "utf8").toString("base64"),
        branch: BRANCH,
        ...(sha ? { sha } : {})
      })
    });
    return { content: [{ type: "text", text: JSON.stringify({ commit: result.commit.sha, branch: BRANCH, path }) }] };
  });

  return mcp;
}

if (process.env.TRANSPORT === "http") {
  const app = express();
  app.use(express.json({ limit: "1mb" }));
  app.post("/mcp", async (req, res) => {
    const auth = req.headers.authorization || "";
    if (auth !== `Bearer ${HTTP_TOKEN}`) return res.status(401).json({ error: "Unauthorized" });
    const mcp = server();
    const transport = new StreamableHTTPServerTransport({ sessionIdGenerator: undefined });
    res.on("close", () => { transport.close(); mcp.close(); });
    await mcp.connect(transport);
    await transport.handleRequest(req, res, req.body);
  });
  app.get("/health", (_req, res) => res.json({ ok: true, service: "kargo-bridge", branch: BRANCH }));
  const port = Number(process.env.PORT || 8787);
  const host = process.env.HOST || "127.0.0.1";
  app.listen(port, host, () => console.log(`Kargo Bridge listening on ${host}:${port}`));
} else {
  const mcp = server();
  await mcp.connect(new StdioServerTransport());
}
