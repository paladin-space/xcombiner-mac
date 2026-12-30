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

const cliPath = `${process.env.HOME}/.local/bin/claude`;
const cwd = path.join(root, "Fixtures/SliceProject");
await waitFor((event) => event.type === "ready", 10000);

const keys = ["m4-a", "m4-b"];
await Promise.all(keys.map((sessionKey) => request({
  type: "start",
  sessionKey,
  cwd,
  prompt: "What is the fixture token?",
  model: "haiku",
  effort: "low",
  cliPath,
})));

const results = await Promise.all(keys.map((sessionKey) => waitFor((event) => event.sessionKey === sessionKey && event.type === "result")));
for (const sessionKey of keys) {
  helper.stdin.write(`${JSON.stringify({ type: "close", sessionKey })}\n`);
}
helper.kill();

console.log(JSON.stringify({
  concurrentResults: results.length,
  isolatedKeys: new Set(results.map((result) => result.sessionKey)).size === 2,
  bothFixtureOk: results.every((result) => String(result.text || "").includes("FIXTURE_OK")),
  distinctSessions: new Set(results.map((result) => result.sessionId)).size === 2,
}, null, 2));
