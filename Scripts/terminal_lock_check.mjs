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
      } else {
        events.push(message);
      }
    }
    index = buffer.indexOf("\n");
  }
});

function request(payload) {
  const id = crypto.randomUUID();
  helper.stdin.write(`${JSON.stringify({ ...payload, id })}\n`);
  return new Promise((resolve) => pending.set(id, resolve));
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

function agentsJSON(cliPath) {
  const agents = spawn(cliPath, ["agents", "--json"], { stdio: ["ignore", "pipe", "pipe"] });
  return new Promise((resolve, reject) => {
    let out = "";
    agents.stdout.on("data", (chunk) => { out += chunk; });
    agents.on("exit", (code) => (code === 0 ? resolve(JSON.parse(out || "[]")) : reject(new Error("agents failed"))));
  });
}

const cliPath = `${process.env.HOME}/.local/bin/claude`;
const cwd = path.join(root, "Fixtures/SliceProject");
await waitFor((event) => event.type === "ready", 10000);

const sessionKey = "lock-check";
await request({
  type: "start",
  sessionKey,
  cwd,
  prompt: "Run this exact shell command and then reply with its output only: python3 -c \"print('lock-check')\"",
  model: "haiku",
  effort: "low",
  cliPath,
});
const permission = await waitFor((event) => event.sessionKey === sessionKey && event.type === "permission");
const sessionId = permission.sessionId || events.find((event) => event.sessionKey === sessionKey && event.sessionId)?.sessionId;
const waitingAgents = await agentsJSON(cliPath);
const waitingMatch = waitingAgents.find((row) => row.sessionId === sessionId) || null;

helper.stdin.write(`${JSON.stringify({
  type: "permission",
  sessionKey,
  requestId: permission.requestId,
  decision: { behavior: "deny", message: "lock check cleanup" },
})}\n`);
await waitFor((event) => event.sessionKey === sessionKey && event.type === "result").catch(() => null);
helper.stdin.write(`${JSON.stringify({ type: "close", sessionKey })}\n`);
await new Promise((resolve) => setTimeout(resolve, 1500));
const afterAgents = await agentsJSON(cliPath);
const afterMatch = afterAgents.find((row) => row.sessionId === sessionId) || null;
helper.kill();

console.log(JSON.stringify({
  sawSessionId: Boolean(sessionId),
  listedWhileWaiting: Boolean(waitingMatch),
  waitingKind: waitingMatch?.kind || null,
  waitingStatus: waitingMatch?.status || waitingMatch?.state || null,
  waitingFor: waitingMatch?.waitingFor || null,
  listedAfterClose: Boolean(afterMatch),
  resumeBlockedWhileWaiting: Boolean(waitingMatch),
}, null, 2));
