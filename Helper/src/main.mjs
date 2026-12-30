import { listProjectSessions, loadSessionMessages, loadLatestSessionMessages } from "./history.mjs";
import { listModels } from "./models.mjs";
import { readLines, writeMessage } from "./protocol.mjs";
import { LiveSession } from "./session.mjs";
import { summarizeChat } from "./summarize.mjs";
import { readUsageReport } from "./usage.mjs";

enrichPath();

const sessions = new Map();

writeMessage({
  type: "ready",
  sdkVersion: "0.3.357",
  pid: process.pid,
});

readLines(async (line) => {
  let request;
  try {
    request = JSON.parse(line);
  } catch {
    writeMessage({ type: "error", message: "Helper received invalid JSON." });
    return;
  }
  try {
    await dispatch(request);
  } catch (error) {
    writeMessage({
      type: "error",
      id: request.id || null,
      message: error instanceof Error ? error.message : String(error),
    });
  }
});

async function dispatch(request) {
  switch (request.type) {
    case "listSessions":
      writeMessage({
        type: "sessions",
        id: request.id,
        sessions: await listProjectSessions(request),
      });
      return;
    case "getSessionMessages":
      writeMessage({
        type: "messages",
        id: request.id,
        messages: await loadSessionMessages(request),
      });
      return;
    case "getLatestSessionMessages":
      writeMessage({
        type: "latestMessages",
        id: request.id,
        ...(await loadLatestSessionMessages(request)),
      });
      return;
    case "summarize":
      writeMessage({
        type: "summary",
        id: request.id,
        text: await summarizeChat(request),
      });
      return;
    case "getUsage":
      writeMessage({
        type: "usage",
        id: request.id,
        ...(await readUsageReport(request)),
      });
      return;
    case "listModels":
      writeMessage({
        type: "models",
        id: request.id,
        models: await listModels(request),
      });
      return;
    case "start":
      startSession(request);
      return;
    case "send":
      sessions.get(request.sessionKey)?.send(request.text);
      return;
    case "permission":
      sessions.get(request.sessionKey)?.answer(request.requestId, request.decision);
      return;
    case "interrupt":
      await sessions.get(request.sessionKey)?.interrupt();
      writeMessage({ type: "interrupted", id: request.id || null, sessionKey: request.sessionKey });
      return;
    case "capabilities":
      await writeCapabilities(request);
      return;
    case "close":
      await closeSession(request.sessionKey);
      return;
    default:
      writeMessage({ type: "error", id: request.id || null, message: `Unknown request ${request.type}` });
  }
}

function enrichPath() {
  const home = process.env.HOME || "";
  const extras = [home ? `${home}/.local/bin` : "", "/usr/local/bin", "/opt/homebrew/bin"].filter(Boolean);
  const directories = (process.env.PATH || "").split(":").filter(Boolean);
  for (const directory of extras) {
    if (!directories.includes(directory)) directories.unshift(directory);
  }
  process.env.PATH = directories.join(":");
}

function startSession(request) {
  const session = new LiveSession({
    key: request.sessionKey,
    options: request,
    emit: writeMessage,
  });
  sessions.set(request.sessionKey, session);
  session.start();
  if (request.prompt) session.send(request.prompt);
  writeMessage({ type: "started", id: request.id, sessionKey: request.sessionKey });
}

async function writeCapabilities(request) {
  const session = sessions.get(request.sessionKey);
  if (!session) {
    writeMessage({ type: "error", id: request.id || null, message: "Session is not live." });
    return;
  }
  writeMessage({
    type: "capabilities",
    id: request.id,
    sessionKey: request.sessionKey,
    ...(await withTimeout(session.capabilities(), 15000)),
  });
}

async function withTimeout(promise, ms) {
  let timer;
  try {
    return await Promise.race([
      promise,
      new Promise((_, reject) => {
        timer = setTimeout(() => reject(new Error("The session catalog timed out.")), ms);
      }),
    ]);
  } finally {
    clearTimeout(timer);
  }
}

async function closeSession(sessionKey) {
  const session = sessions.get(sessionKey);
  if (!session) return;
  sessions.delete(sessionKey);
  await session.close();
}

process.on("SIGTERM", async () => {
  for (const key of [...sessions.keys()]) await closeSession(key);
  process.exit(0);
});
