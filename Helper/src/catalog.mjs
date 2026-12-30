export async function readCatalog(session) {
  if (!session.query) throw new Error("Session is not ready.");
  const initialized = await session.query.initializationResult();
  const commands = await readCommands(session.query, initialized);
  const servers = await readServers(session.query);
  const tools = await readTools(session);
  const plugins = await readPlugins(session);
  return {
    commands: commands.map(mapCommand),
    tools,
    servers: servers.map(mapServer),
    plugins: plugins.map(mapPlugin),
  };
}

async function readCommands(query, initialized) {
  try {
    const live = await query.supportedCommands();
    if (Array.isArray(live) && live.length) return live;
  } catch {
    // The initialize payload still lists the commands this session accepted.
  }
  return Array.isArray(initialized.commands) ? initialized.commands : [];
}

async function readServers(query) {
  try {
    const servers = await query.mcpServerStatus();
    return Array.isArray(servers) ? servers : [];
  } catch {
    return [];
  }
}

async function readTools(session) {
  const tools = new Map();
  for (const name of session.initTools) addTool(tools, name, "");
  try {
    const usage = await withTimeout(session.query.getContextUsage({ detail: "summary" }), 4000);
    for (const tool of usage.systemTools || []) addTool(tools, tool?.name, "");
    for (const tool of usage.mcpTools || []) addTool(tools, tool?.name, tool?.serverName || "");
  } catch {
    // Builtin tools are also reported on the first turn's system init.
  }
  return [...tools.values()];
}

function addTool(tools, name, server) {
  if (!name) return;
  const parsed = parseToolName(String(name), server);
  const key = parsed.server ? `${parsed.server}.${parsed.name}` : parsed.name;
  if (tools.has(key)) return;
  tools.set(key, { name: parsed.name, description: "", server: parsed.server });
}

function parseToolName(name, server) {
  if (server) return { name, server };
  if (!name.startsWith("mcp__")) return { name, server: "" };
  const parts = name.split("__");
  return { name: parts.slice(2).join("__") || name, server: parts[1] || "" };
}

async function readPlugins(session) {
  if (session.initPlugins.length) return session.initPlugins;
  try {
    const reloaded = await session.query.reloadPlugins({ refuseIfBusy: true });
    if (reloaded?.held) return [];
    return Array.isArray(reloaded?.plugins) ? reloaded.plugins : [];
  } catch {
    return [];
  }
}

function mapCommand(command) {
  return {
    name: String(command?.name || ""),
    description: String(command?.description || ""),
    argumentHint: String(command?.argumentHint || ""),
    aliases: Array.isArray(command?.aliases) ? command.aliases.map(String) : [],
    builtin: Boolean(command?.builtin),
  };
}

function mapServer(server) {
  return {
    name: String(server?.name || ""),
    status: String(server?.status || ""),
    source: String(server?.source || ""),
    tools: Array.isArray(server?.tools)
      ? server.tools.map((tool) => ({
          name: String(tool?.name || ""),
          description: String(tool?.description || ""),
        }))
      : [],
  };
}

function mapPlugin(plugin) {
  return {
    name: String(plugin?.name || ""),
    version: plugin?.version ? String(plugin.version) : "",
  };
}

async function withTimeout(promise, ms) {
  let timer;
  try {
    return await Promise.race([
      promise,
      new Promise((_, reject) => {
        timer = setTimeout(() => reject(new Error("timed out")), ms);
      }),
    ]);
  } finally {
    clearTimeout(timer);
  }
}
