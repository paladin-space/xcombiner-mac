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

function waitForNew(predicate, timeoutMs = 120000) {
  const seen = events.length;
  const started = Date.now();
  return new Promise((resolve, reject) => {
    const timer = setInterval(() => {
      const match = events.slice(seen).find(predicate);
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

async function startChat(sessionKey, prompt, extra = {}) {
  events.length = 0;
  await request({
    type: "start",
    sessionKey,
    cwd,
    prompt,
    model: "haiku",
    effort: "low",
    cliPath,
    ...extra,
  });
}

async function allowPermissionsUntilResult(sessionKey) {
  const started = Date.now();
  while (Date.now() - started < 120000) {
    const permission = events.find((event) => event.sessionKey === sessionKey && event.type === "permission" && !event.answered);
    if (permission) {
      permission.answered = true;
      send({
        type: "permission",
        sessionKey,
        requestId: permission.requestId,
        decision: { behavior: "allow", updatedInput: permission.input },
      });
    }
    const result = events.find((event) => event.sessionKey === sessionKey && event.type === "result");
    if (result) return result;
    await new Promise((resolve) => setTimeout(resolve, 50));
  }
  throw new Error("timeout");
}

await startChat("m3-token", "What is the fixture token?");
const tokenResult = await waitFor((event) => event.sessionKey === "m3-token" && event.type === "result");
const tokenSessionId = tokenResult.sessionId;
send({ type: "close", sessionKey: "m3-token" });

await startChat(
  "m3-history",
  "Run this exact shell command and then reply with its output only: python3 -c \"print('history-card')\"",
);
const historyPermission = await waitFor((event) => event.sessionKey === "m3-history" && event.type === "permission");
send({
  type: "permission",
  sessionKey: "m3-history",
  requestId: historyPermission.requestId,
  decision: { behavior: "allow", updatedInput: historyPermission.input },
});
const historyResult = await waitFor((event) => event.sessionKey === "m3-history" && event.type === "result");
const history = await request({
  type: "getSessionMessages",
  sessionId: historyResult.sessionId,
  dir: cwd,
  limit: 40,
  offset: 0,
});
const historyCards = (history.messages || []).flatMap((message) => message.cards || []);
send({ type: "close", sessionKey: "m3-history" });

await startChat("m3-interrupt", "Write a 400 word essay about rivers. Do not use tools.");
await waitFor((event) => event.sessionKey === "m3-interrupt" && (event.type === "stream" || event.type === "assistant"));
await request({ type: "interrupt", sessionKey: "m3-interrupt" });
const interruptResult = await waitFor((event) => event.sessionKey === "m3-interrupt" && (event.type === "result" || event.type === "sessionClosed" || event.type === "error"), 60000).catch(() => null);
send({ type: "close", sessionKey: "m3-interrupt" });

await startChat("m3-question", "Which color should I pick? Ask me with AskUserQuestion. Allow more than one color.");
const question = await waitFor((event) => event.sessionKey === "m3-question" && event.type === "permission");
send({
  type: "permission",
  sessionKey: "m3-question",
  requestId: question.requestId,
  decision: {
    behavior: "allow",
    updatedInput: {
      ...question.input,
      answers: { [(question.input?.questions || [])[0]?.question || "Which color should I pick?"]: "Red, Blue" },
    },
  },
});
const questionResult = await allowPermissionsUntilResult("m3-question");
send({ type: "close", sessionKey: "m3-question" });

await startChat("m3-plan", "Make a short plan to print the fixture token. Do not run tools until I approve.", { permissionMode: "plan" });
const plan = await waitFor((event) => event.sessionKey === "m3-plan" && event.type === "permission", 180000);
send({
  type: "permission",
  sessionKey: "m3-plan",
  requestId: plan.requestId,
  decision: { behavior: "allow", updatedInput: plan.input },
});
const planResult = await allowPermissionsUntilResult("m3-plan");
send({ type: "close", sessionKey: "m3-plan" });

await startChat("m3-resume-src", "Reply with the word RESUME_SRC and nothing else.");
const resumeSrc = await waitFor((event) => event.sessionKey === "m3-resume-src" && event.type === "result");
send({ type: "close", sessionKey: "m3-resume-src" });
await waitForNew((event) => event.sessionKey === "m3-resume-src" && event.type === "sessionClosed", 15000).catch(() => null);

await startChat("m3-resume", "Reply with the word RESUME_OK and nothing else.", { resume: resumeSrc.sessionId });
const resumeResult = await waitFor((event) => event.sessionKey === "m3-resume" && event.type === "result");
send({ type: "close", sessionKey: "m3-resume" });

await startChat("m3-fork", "Reply with the word FORK_OK and nothing else.", { resume: resumeSrc.sessionId, fork: true });
const forkResult = await waitFor((event) => event.sessionKey === "m3-fork" && event.type === "result");
send({ type: "close", sessionKey: "m3-fork" });

const agents = spawn(cliPath, ["agents", "--json"], { stdio: ["ignore", "pipe", "pipe"] });
const agentsJSON = await new Promise((resolve, reject) => {
  let out = "";
  agents.stdout.on("data", (chunk) => { out += chunk; });
  agents.on("exit", (code) => (code === 0 ? resolve(out) : reject(new Error("agents failed"))));
});
const agentRows = JSON.parse(agentsJSON || "[]");
const tokenStillExternal = agentRows.some((row) => row.sessionId === tokenSessionId);

helper.kill();
console.log(JSON.stringify({
  tokenOk: String(tokenResult.text || "").includes("FIXTURE_OK"),
  historyHasCards: historyCards.length > 0,
  historyCardKinds: [...new Set(historyCards.map((card) => card.kind))],
  interrupted: Boolean(interruptResult),
  questionTool: question.toolName,
  questionPreview: String(questionResult.text || "").slice(0, 80),
  planTool: plan.toolName,
  planPreview: String(planResult.text || "").slice(0, 80),
  resumedSameSession: resumeResult.sessionId === resumeSrc.sessionId,
  resumePreview: String(resumeResult.text || "").slice(0, 80),
  forkedNewSession: Boolean(forkResult.sessionId) && forkResult.sessionId !== resumeSrc.sessionId,
  forkPreview: String(forkResult.text || "").slice(0, 80),
  closedSessionNotExternal: !tokenStillExternal,
}, null, 2));
