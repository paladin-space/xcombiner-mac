import { query } from "@anthropic-ai/claude-agent-sdk";
import { randomUUID } from "node:crypto";

export class LiveSession {
  constructor({ key, options, emit }) {
    this.key = key;
    this.options = options;
    this.emit = emit;
    this.queue = new MessageQueue();
    this.pending = new Map();
    this.query = null;
    this.sessionId = options.resume || null;
    this.closed = false;
  }

  start() {
    this.query = query({
      prompt: this.queue.iterate(),
      options: {
        cwd: this.options.cwd,
        resume: this.options.resume,
        forkSession: Boolean(this.options.fork),
        model: this.options.model,
        effort: this.options.effort,
        permissionMode: this.options.permissionMode || "default",
        pathToClaudeCodeExecutable: this.options.cliPath,
        systemPrompt: { type: "preset", preset: "claude_code" },
        tools: { type: "preset", preset: "claude_code" },
        settingSources: ["user", "project", "local"],
        includePartialMessages: true,
        canUseTool: (toolName, input, extras) => this.askHost(toolName, input, extras),
      },
    });
    this.pump();
  }

  send(text) {
    this.queue.push(text);
  }

  answer(requestId, decision) {
    const pending = this.pending.get(requestId);
    if (!pending) return;
    this.pending.delete(requestId);
    pending.resolve(decision);
  }

  async interrupt() {
    if (this.query?.interrupt) await this.query.interrupt();
  }

  async close() {
    this.closed = true;
    this.queue.close();
    for (const pending of this.pending.values()) {
      pending.resolve({ behavior: "deny", message: "Session closed." });
    }
    this.pending.clear();
    try {
      await this.query?.return?.();
    } catch {
      // The CLI may already have exited.
    }
  }

  askHost(toolName, input, extras) {
    const requestId = randomUUID();
    this.emit({
      type: "permission",
      sessionKey: this.key,
      requestId,
      toolName,
      input,
      suggestions: extras?.suggestions || [],
    });
    return new Promise((resolve) => {
      this.pending.set(requestId, { resolve });
    });
  }

  async pump() {
    try {
      for await (const event of this.query) {
        if (this.closed) break;
        this.sessionId = event.session_id || this.sessionId;
        this.emit(mapEvent(this.key, event));
      }
    } catch (error) {
      this.emit({
        type: "error",
        sessionKey: this.key,
        message: error instanceof Error ? error.message : String(error),
      });
    } finally {
      this.emit({ type: "sessionClosed", sessionKey: this.key, sessionId: this.sessionId });
    }
  }
}

function mapEvent(sessionKey, event) {
  if (event.type === "stream_event") {
    const delta = event.event?.delta;
    return {
      type: "stream",
      sessionKey,
      sessionId: event.session_id,
      text: delta?.text || "",
      eventType: event.event?.type || "stream_event",
    };
  }
  if (event.type === "assistant") {
    return {
      type: "assistant",
      sessionKey,
      sessionId: event.session_id,
      text: textFromAssistant(event),
      cards: cardsFromAssistant(event),
    };
  }
  if (event.type === "result") {
    return {
      type: "result",
      sessionKey,
      sessionId: event.session_id,
      subtype: event.subtype,
      text: String(event.result || ""),
    };
  }
  return {
    type: "event",
    sessionKey,
    sessionId: event.session_id,
    eventType: event.type,
    subtype: event.subtype || null,
  };
}

function textFromAssistant(event) {
  const content = event.message?.content;
  if (!Array.isArray(content)) return "";
  return content.filter((block) => block.type === "text").map((block) => block.text).join("\n");
}

function cardsFromAssistant(event) {
  const content = event.message?.content;
  if (!Array.isArray(content)) return [];
  return content
    .filter((block) => block.type === "tool_use")
    .map((block) => ({
      kind: block.name === "Edit" || block.name === "Write" ? "edit" : "tool",
      title: block.name,
      detail: block.input?.command || block.input?.file_path || "",
    }));
}

class MessageQueue {
  constructor() {
    this.items = [];
    this.waiters = [];
    this.closed = false;
  }

  push(text) {
    const message = {
      type: "user",
      message: { role: "user", content: text },
      parent_tool_use_id: null,
    };
    if (this.waiters.length) this.waiters.shift()({ value: message, done: false });
    else this.items.push(message);
  }

  close() {
    this.closed = true;
    while (this.waiters.length) this.waiters.shift()({ value: undefined, done: true });
  }

  async *iterate() {
    while (true) {
      if (this.items.length) {
        yield this.items.shift();
        continue;
      }
      if (this.closed) return;
      const next = await new Promise((resolve) => this.waiters.push(resolve));
      if (next.done) return;
      yield next.value;
    }
  }
}
