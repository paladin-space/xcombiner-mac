import { listProjectSessions, loadSessionMessages } from "./history.mjs";
import { readLines, writeMessage } from "./protocol.mjs";
import { LiveSession } from "./session.mjs";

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
    case "close":
      await closeSession(request.sessionKey);
      return;
    default:
      writeMessage({ type: "error", id: request.id || null, message: `Unknown request ${request.type}` });
  }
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
