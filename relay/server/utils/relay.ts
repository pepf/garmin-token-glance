import crypto from "node:crypto";
import { useKV } from "nitro/kv";

const sha = (s: string) => crypto.createHash("sha256").update(s).digest();

// Returns the storage key for a valid bearer token, or null. Header only: host
// access logs often record full URLs, so a query param would persist the token.
export function authKey(authorization: string | null): string | null {
  const hash = sha((authorization || "").replace(/^Bearer /i, "").toLowerCase());
  if (!crypto.timingSafeEqual(hash, sha(process.env.TOKEN!))) return null;
  // Keyed by token hash so adding users later only changes the check above.
  // Lands at <data dir>/usage/<hash>.json.
  return `usage:${hash.toString("hex")}.json`;
}

export const store = () => useKV("data");

// One minimal headless Claude Code turn; the subscription limits ride along on
// its rate_limit_event. utilization is a fraction (0.03 = 3%).
async function readLimits() {
  const { query } = await import("@anthropic-ai/claude-agent-sdk");
  let windows: any;
  for await (const m of query({
    prompt: "ok",
    options: {
      model: "haiku",
      systemPrompt: "Reply ok.",
      tools: [],
      settingSources: [],
      strictMcpConfig: true,
      persistSession: false,
      maxTurns: 1,
      // Claude Code writes its config under HOME; /tmp is writable on every host.
      env: { ...process.env, HOME: "/tmp" },
    },
  })) {
    // unifiedWindows is not in the SDK's published types.
    if (m.type === "rate_limit_event") windows = (m as any).rate_limit_info.unifiedWindows;
  }
  const out: Record<string, number> = {};
  if (windows?.five_hour?.utilization != null) {
    out.h5 = Math.round(windows.five_hour.utilization * 100);
    out.r5 = windows.five_hour.resetsAt;
  }
  if (windows?.seven_day?.utilization != null) {
    out.d7 = Math.round(windows.seven_day.utilization * 100);
    out.r7 = windows.seven_day.resetsAt;
  }
  if (Object.keys(out).length === 0) throw new Error("no rate_limit_event windows in Claude output");
  return out;
}

export async function poll(key: string) {
  const out = await readLimits();
  out.ts = Math.floor(Date.now() / 1000);
  await store().setItem(key, out);
}
