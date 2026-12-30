import { query } from "@anthropic-ai/claude-agent-sdk";

const LIST_TIMEOUT_MS = 15000;

export async function listModels({ cwd, cliPath }) {
  const session = query({
    prompt: emptyPrompt(),
    options: {
      cwd,
      pathToClaudeCodeExecutable: cliPath,
      env: { ...process.env },
      persistSession: false,
      tools: [],
      settingSources: ["user", "project", "local"],
      maxTurns: 1,
    },
  });
  try {
    const models = await withTimeout(session.supportedModels(), LIST_TIMEOUT_MS);
    return (Array.isArray(models) ? models : []).map(mapModel).filter((model) => model.value);
  } finally {
    try {
      await session.return?.();
    } catch {
      // The CLI may already have exited.
    }
  }
}

function mapModel(model) {
  return {
    value: String(model?.value || ""),
    resolvedModel: String(model?.resolvedModel || ""),
    displayName: String(model?.displayName || model?.value || ""),
    description: String(model?.description || ""),
    overflow: Boolean(model?.overflow),
  };
}

async function* emptyPrompt() {}

async function withTimeout(promise, ms) {
  let timer;
  try {
    return await Promise.race([
      promise,
      new Promise((_, reject) => {
        timer = setTimeout(() => reject(new Error("The model list timed out.")), ms);
      }),
    ]);
  } finally {
    clearTimeout(timer);
  }
}
