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
    if (line) onMessage(JSON.parse(line));
    index = buffer.indexOf("\n");
  }
});

function onMessage(message) {
  if (message.id && pending.has(message.id)) {
    pending.get(message.id)(message);
    pending.delete(message.id);
    return;
  }
  events.push(message);
}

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

const listed = await request({ type: "listSessions", dir: cwd, limit: 20, offset: 0 });
const sessionKey = "slice-fixture";
await request({
  type: "start",
  sessionKey,
  cwd,
  prompt: "What is the fixture token?",
  model: "haiku",
  effort: "low",
  cliPath,
});
const fixtureResult = await waitFor((event) => event.sessionKey === sessionKey && event.type === "result");

const permissionKey = "slice-permission";
await request({
  type: "start",
  sessionKey: permissionKey,
  cwd,
  prompt: "Run this exact shell command and then reply with its output only: python3 -c \"print('slice-permission')\"",
  model: "haiku",
  effort: "low",
  cliPath,
});
const permission = await waitFor((event) => event.sessionKey === permissionKey && event.type === "permission");
send({
  type: "permission",
  sessionKey: permissionKey,
  requestId: permission.requestId,
  decision: { behavior: "allow", updatedInput: permission.input },
});
const permissionResult = await waitFor((event) => event.sessionKey === permissionKey && event.type === "result");

send({ type: "close", sessionKey });
send({ type: "close", sessionKey: permissionKey });
helper.kill();

console.log(JSON.stringify({
  listedCount: (listed.sessions || []).length,
  fixtureLoaded: String(fixtureResult.text || "").includes("FIXTURE_OK"),
  fixturePreview: String(fixtureResult.text || "").slice(0, 80),
  permissionTool: permission.toolName,
  permissionPreview: String(permissionResult.text || "").slice(0, 80),
}, null, 2));
