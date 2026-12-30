import { getSessionMessages, listSessions } from "@anthropic-ai/claude-agent-sdk";
import { cardsFromContent, toolResultsFromContent } from "./cards.mjs";

export async function listProjectSessions({ dir, limit = 50, offset = 0 }) {
  const sessions = await listSessions({ dir, limit, offset });
  return sessions.map((session) => ({
    sessionId: session.sessionId,
    title: session.customTitle || session.summary || session.firstPrompt || "Untitled chat",
    cwd: session.cwd || dir,
    gitBranch: session.gitBranch || null,
    lastModified: session.lastModified,
  }));
}

export async function loadSessionMessages({ sessionId, dir, limit = 40, offset = 0 }) {
  const messages = await getSessionMessages(sessionId, { dir, limit, offset });
  return messages.map(renderMessage);
}

export async function loadLatestSessionMessages({ sessionId, dir, limit = 120 }) {
  const messages = await getSessionMessages(sessionId, { dir });
  const offset = Math.max(0, messages.length - limit);
  return {
    total: messages.length,
    offset,
    messages: messages.slice(offset).map(renderMessage),
  };
}

function renderMessage(message) {
  const content = message.message?.content;
  return {
    uuid: message.uuid,
    type: message.type,
    timestamp: message.timestamp ? Date.parse(message.timestamp) : null,
    text: textFromContent(content),
    cards: cardsFromContent(content),
    toolResults: toolResultsFromContent(content),
  };
}

function textFromContent(content) {
  if (typeof content === "string") return content;
  if (!Array.isArray(content)) return "";
  return content
    .filter((block) => block?.type === "text" && block.text)
    .map((block) => block.text)
    .join("\n");
}

