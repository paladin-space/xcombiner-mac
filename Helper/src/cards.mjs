export function cardsFromContent(content) {
  const blocks = Array.isArray(content) ? content : [];
  return blocks.flatMap(cardFromBlock);
}

export function toolResultsFromContent(content) {
  const blocks = Array.isArray(content) ? content : [];
  return blocks.flatMap((block) => {
    if (!block || block.type !== "tool_result") return [];
    return [{
      toolUseId: block.tool_use_id || "",
      output: stringifyToolOutput(block.content),
      isError: Boolean(block.is_error),
    }];
  });
}

function cardFromBlock(block) {
  if (!block || typeof block !== "object" || block.type !== "tool_use") return [];
  const input = block.input && typeof block.input === "object" ? block.input : {};
  const edit = isEditTool(block.name);
  return [{
    kind: edit ? "edit" : "tool",
    title: block.name || "Tool",
    detail: summarizeInput(block.name, input),
    toolUseId: block.id || null,
    input: JSON.stringify(input),
    output: "",
    isError: false,
    filePath: input.file_path || input.path || null,
    additions: edit ? editAdditions(input) : null,
    deletions: edit ? editDeletions(input) : null,
  }];
}

function isEditTool(name) {
  return name === "Edit" || name === "Write" || name === "MultiEdit";
}

function summarizeInput(name, input) {
  if (name === "Bash") return String(input.description || input.command || "");
  if (input.file_path) return String(input.file_path);
  if (input.path) return String(input.path);
  if (input.command) return String(input.command);
  if (input.description) return String(input.description);
  return Object.keys(input).slice(0, 4).join(", ");
}

function editAdditions(input) {
  if (Array.isArray(input.edits)) {
    return input.edits.reduce((sum, edit) => sum + lineCount(edit?.new_string), 0);
  }
  return lineCount(input.new_string ?? input.content);
}

function editDeletions(input) {
  if (Array.isArray(input.edits)) {
    return input.edits.reduce((sum, edit) => sum + lineCount(edit?.old_string), 0);
  }
  return lineCount(input.old_string);
}

function lineCount(value) {
  if (value == null || value === "") return 0;
  return String(value).split("\n").length;
}

function stringifyToolOutput(content) {
  if (typeof content === "string") return content;
  if (!Array.isArray(content)) return content == null ? "" : JSON.stringify(content, null, 2);
  return content
    .map((block) => {
      if (typeof block === "string") return block;
      if (block?.type === "text") return block.text || "";
      return JSON.stringify(block);
    })
    .filter(Boolean)
    .join("\n");
}
