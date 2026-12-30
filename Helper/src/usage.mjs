import { query, readUsageStats } from "@anthropic-ai/claude-agent-sdk";
import { execFile } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { promisify } from "node:util";

const execFileAsync = promisify(execFile);
const PLAN_TIMEOUT_MS = 15000;
const STATS_TIMEOUT_MS = 20000;
const CLI_TIMEOUT_MS = 20000;

export async function readUsageReport({ cliPath }) {
  const [plan, stats] = await Promise.allSettled([
    readPlanUsage(cliPath),
    readLocalUsageStats(),
  ]);
  return {
    plan: plan.status === "fulfilled" ? plan.value : null,
    stats: stats.status === "fulfilled" ? stats.value : null,
    planError: plan.status === "rejected" ? errorMessage(plan.reason, "Plan limits could not be loaded.") : null,
    statsError: stats.status === "rejected" ? errorMessage(stats.reason, "Local usage history could not be loaded.") : null,
  };
}

async function readPlanUsage(cliPath) {
  try {
    return await readPlanUsageFromSDK(cliPath);
  } catch (sdkError) {
    try {
      return await readPlanUsageFromCLI(cliPath);
    } catch {
      throw sdkError;
    }
  }
}

async function readPlanUsageFromSDK(cliPath) {
  if (!cliPath) throw new Error("Claude Code CLI path is missing.");
  const cwd = fs.mkdtempSync(path.join(os.tmpdir(), "xcombiner-usage-"));
  const session = query({
    prompt: emptyPrompt(),
    options: {
      cwd,
      pathToClaudeCodeExecutable: cliPath,
      env: { ...process.env },
      persistSession: false,
      settingSources: [],
      permissionMode: "dontAsk",
      tools: [],
    },
  });
  try {
    await withTimeout(session.initializationResult(), PLAN_TIMEOUT_MS);
    const readUsage = session.usage_EXPERIMENTAL_MAY_CHANGE_DO_NOT_RELY_ON_THIS_API_YET;
    if (typeof readUsage !== "function") {
      throw new Error("This Claude Code version does not expose structured usage.");
    }
    const usage = await withTimeout(readUsage.call(session, { skipBehaviors: true }), PLAN_TIMEOUT_MS);
    return mapPlanUsage(usage);
  } finally {
    try {
      await session.return?.();
    } catch {
      // The CLI may already have exited.
    }
    fs.rmSync(cwd, { recursive: true, force: true });
  }
}

async function* emptyPrompt() {}

async function readPlanUsageFromCLI(cliPath) {
  if (!cliPath) throw new Error("Claude Code CLI path is missing.");
  const { stdout } = await execFileAsync(cliPath, ["-p", "/usage", "--output-format", "json"], {
    timeout: CLI_TIMEOUT_MS,
    maxBuffer: 1024 * 1024,
  });
  const payload = JSON.parse(stdout);
  return mapPlanUsageFromText(String(payload.result || ""));
}

async function readLocalUsageStats() {
  const stats = await withTimeout(readUsageStats({ recent: true }), STATS_TIMEOUT_MS);
  return mapUsageStats(stats);
}

function mapPlanUsage(usage) {
  const limits = usage?.rate_limits || {};
  return {
    available: Boolean(usage?.rate_limits_available),
    subscriptionType: usage?.subscription_type || null,
    windows: planWindows(limits),
    extraUsage: mapExtraUsage(limits.extra_usage),
  };
}

function planWindows(limits) {
  const windows = [];
  addWindow(windows, "five_hour", "5-hour window", limits.five_hour);
  addWindow(windows, "seven_day", "This week", limits.seven_day);
  addWindow(windows, "seven_day_opus", "Opus this week", limits.seven_day_opus);
  addWindow(windows, "seven_day_sonnet", "Sonnet this week", limits.seven_day_sonnet);
  addWindow(windows, "seven_day_oauth_apps", "OAuth apps this week", limits.seven_day_oauth_apps);
  for (const row of limits.model_scoped || []) {
    addWindow(windows, `model:${row.display_name || "model"}`, row.display_name || "Model", row);
  }
  return windows;
}

function addWindow(windows, id, label, row) {
  if (!row || row.utilization == null) return;
  windows.push({
    id,
    label,
    utilization: Number(row.utilization),
    resetsAt: row.resets_at || null,
  });
}

function mapExtraUsage(extra) {
  if (!extra?.is_enabled) return null;
  return {
    monthlyLimit: extra.monthly_limit ?? null,
    usedCredits: extra.used_credits ?? null,
    utilization: extra.utilization ?? null,
    currency: extra.currency || null,
  };
}

function mapPlanUsageFromText(text) {
  const windows = [];
  addTextWindow(windows, "five_hour", "5-hour window", /Current session:\s+(\d+(?:\.\d+)?)%\s+used/i, text);
  addTextWindow(windows, "seven_day", "This week", /Current week \(all models\):\s+(\d+(?:\.\d+)?)%\s+used/i, text);
  if (!windows.length) throw new Error("Plan limits were not found in the Claude usage report.");
  return {
    available: true,
    subscriptionType: null,
    windows,
    extraUsage: null,
  };
}

function addTextWindow(windows, id, label, pattern, text) {
  const match = text.match(pattern);
  if (!match) return;
  windows.push({
    id,
    label,
    utilization: Number(match[1]),
    resetsAt: null,
  });
}

function mapUsageStats(stats) {
  return {
    totalSessions: Number(stats?.totalSessions || 0),
    totalMessages: Number(stats?.totalMessages || 0),
    activeDays: Number(stats?.activeDays || 0),
    days: usageDays(stats),
  };
}

function usageDays(stats) {
  const recentDays = stats?.recent?.days;
  if (Array.isArray(recentDays) && recentDays.length) {
    return recentDays.map(mapRecentDay);
  }
  return (stats?.dailyModelTokens || []).slice(-30).map(mapDailyTokenDay);
}

function mapRecentDay(day) {
  const models = Object.entries(day?.usageByModel || {}).map(([name, tokens]) => ({
    name,
    tokens: tokenTotal(tokens),
  }));
  return { date: String(day?.date || ""), models };
}

function mapDailyTokenDay(day) {
  const models = Object.entries(day?.tokensByModel || {}).map(([name, tokens]) => ({
    name,
    tokens: Number(tokens || 0),
  }));
  return { date: String(day?.date || ""), models };
}

function tokenTotal(tokens) {
  return Number(tokens?.inputTokens || 0)
    + Number(tokens?.outputTokens || 0)
    + Number(tokens?.cacheReadInputTokens || 0)
    + Number(tokens?.cacheCreationInputTokens || 0);
}

function errorMessage(error, fallback) {
  return error instanceof Error && error.message ? error.message : fallback;
}

async function withTimeout(promise, ms) {
  let timer;
  try {
    return await Promise.race([
      promise,
      new Promise((_, reject) => {
        timer = setTimeout(() => reject(new Error("Usage request timed out.")), ms);
      }),
    ]);
  } finally {
    clearTimeout(timer);
  }
}
