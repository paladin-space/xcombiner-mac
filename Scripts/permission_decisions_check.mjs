#!/usr/bin/env node
import { spawn } from "node:child_process";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const helper = spawn(process.execPath, [path.join(root, "Helper/src/main.mjs")], {
  cwd: path.join(root, "Helper"),
  stdio: ["pipe", "pipe", "pipe"],
});

const pending = new Map();
let buffer = "";
const events = [];
helper.stdout.setEncoding("utf8");
helper.stdout.on("data", (chunk) => {
  buffer += chunk;
  let index = buffer.indexOf("\n");
  while (index >= 0) {
    const line = buffer.slice(0, index).trim();
    buffer = buffer.slice(index + 1);
    if (line) {
      const message = JSON.parse(line);
      if (message.id && pending.has(message.id)) {
        pending.get(message.id)(message);
        pending.delete(message.id);
      } else events.push(message);
    }
    index = buffer.indexOf("\n");
  }
});

function request(payload) {
  const id = crypto.randomUUID();
  helper.stdin.write(`${JSON.stringify({ ...payload, id })}\n`);
  return new Promise((resolve) => pending.set(id, resolve));
}
function send(payload) {
  helper.stdin.write(`${JSON.stringify(payload)}\n`);
}
function waitFor(predicate, timeoutMs = 120000) {
  const started = Date.now();
  return new Promise((resolve, reject) => {
    const timer = setInterval(() => {
      const match = events.find(predicate);
      if (match) {
        clearInterval(timer);
        resolve(match);
      } else if (Date.now() - started > timeoutMs) {
        clearInterval(timer);
        reject(new Error("timeout"));
      }
    }, 50);
  });
}

const cliPath = `${process.env.HOME}/.local/bin/claude`;
const cwd = path.join(root, "Fixtures/SliceProject");
await waitFor((event) => event.type === "ready", 10000);

async function runDecision(sessionKey, decisionFactory) {
  events.length = 0;
  await request({
    type: "start",
    sessionKey,
    cwd,
    prompt: "Run this exact shell command and then reply with its output only: python3 -c \"print('decision-check')\"",
    model: "haiku",
    effort: "low",
    cliPath,
  });
  const permission = await waitFor((event) => event.sessionKey === sessionKey && event.type === "permission");
  send({
    type: "permission",
    sessionKey,
    requestId: permission.requestId,
    decision: decisionFactory(permission),
  });
  const result = await waitFor((event) => event.sessionKey === sessionKey && event.type === "result");
  send({ type: "close", sessionKey });
  return {
    tool: permission.toolName,
    suggestionCount: (permission.suggestions || []).length,
    resultPreview: String(result.text || "").slice(0, 100),
    denied: /denied|permission/i.test(String(result.text || "")),
  };
}

const deny = await runDecision("deny-check", () => ({ behavior: "deny", message: "The user denied this action." }));
const always = await runDecision("always-check", (permission) => ({
  behavior: "allow",
  updatedInput: permission.input,
  updatedPermissions: permission.suggestions?.length
    ? permission.suggestions
    : [{ type: "addRules", rules: [{ toolName: "Bash", ruleContent: "python3:*" }], behavior: "allow", destination: "session" }],
}));

helper.kill();
console.log(JSON.stringify({ deny, always }, null, 2));
