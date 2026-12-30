import { query } from "@anthropic-ai/claude-agent-sdk";

const SUMMARY_TIMEOUT_MS = 120_000;

export async function summarizeChat({ prompt, systemPrompt, cwd, model, effort, cliPath }) {
  const session = query({
    prompt,
    options: {
      cwd,
      model: model || "haiku",
      effort: effort || "low",
      permissionMode: "dontAsk",
      pathToClaudeCodeExecutable: cliPath,
      env: { ...process.env },
      systemPrompt,
      tools: [],
      maxTurns: 1,
      persistSession: false,
      settingSources: [],
      skills: [],
      canUseTool: async () => ({ behavior: "deny", message: "The summary agent cannot use tools." }),
    },
  });

  try {
    return await withTimeout(collectResult(session), SUMMARY_TIMEOUT_MS);
  } finally {
    try {
      await session.return?.();
    } catch {
      // The CLI may already have exited.
    }
  }
}

async function collectResult(session) {
  for await (const event of session) {
    if (event.type === "result") {
      const text = String(event.result || "").trim();
      if (!text) throw new Error("The summary agent returned an empty result.");
      return text;
    }
  }
  throw new Error("The summary agent stopped before finishing.");
}

async function withTimeout(promise, ms) {
  let timer;
  try {
    return await Promise.race([
      promise,
      new Promise((_, reject) => {
        timer = setTimeout(() => reject(new Error("The summary timed out.")), ms);
      }),
    ]);
  } finally {
    clearTimeout(timer);
  }
}
