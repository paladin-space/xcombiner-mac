import { getSessionMessages, listSessions } from "@anthropic-ai/claude-agent-sdk";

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

function renderMessage(message) {
  const blocks = Array.isArray(message.message?.content) ? message.message.content : [];
  return {
    uuid: message.uuid,
    type: message.type,
    timestamp: message.timestamp || null,
    text: textFromContent(message.message?.content),
    cards: blocks.flatMap(cardFromBlock),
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

function cardFromBlock(block) {
  if (!block || typeof block !== "object") return [];
  if (block.type === "tool_use") {
    return [{
      kind: block.name === "Edit" || block.name === "Write" ? "edit" : "tool",
      title: block.name || "Tool",
      detail: summarizeInput(block.input),
    }];
  }
  if (block.type === "tool_result") {
    return [{
      kind: "result",
      title: "Result",
      detail: summarizeResult(block.content),
    }];
  }
  return [];
}

function summarizeInput(input) {
  if (!input || typeof input !== "object") return "";
  if (input.command) return String(input.command);
  if (input.file_path) return String(input.file_path);
  if (input.path) return String(input.path);
  return Object.keys(input).slice(0, 4).join(", ");
}

function summarizeResult(content) {
  if (typeof content === "string") return content.slice(0, 240);
  if (Array.isArray(content)) {
    return content
      .map((item) => (typeof item === "string" ? item : item?.text || ""))
      .join(" ")
      .slice(0, 240);
  }
  return "";
}
