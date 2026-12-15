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

// About two calendar months: this one and the last, for the watch's history page.
const DAYS = 62;

// Calendar day of a unix time in the relay's TZ, as days since 1970.
const dayNo = (ts: number) =>
  Date.parse(new Intl.DateTimeFormat("en-CA", { timeZone: process.env.TZ }).format(ts * 1000)) / 86400000;

// Percent of the weekly limit used per day, newest last; the last is the day of
// out.ts. Each poll adds the rise in d7 since the previous one. Once the old
// window has reset, all of the new d7 is new usage. A drop is never negative use.
function days(prev: Record<string, any> | null, out: Record<string, number>): number[] {
  const days: number[] = Array.isArray(prev?.days) ? prev.days.slice() : [0];
  if (prev) for (let n = Math.min(dayNo(out.ts) - dayNo(prev.ts), DAYS); n > 0; n--) days.push(0);
  if (prev?.d7 != null && out.d7 != null) {
    days[days.length - 1] += prev.r7 <= out.ts ? out.d7 : Math.max(0, out.d7 - prev.d7);
  }
  return days.slice(-DAYS);
}

export async function poll(key: string) {
  const out = await readLimits();
  out.ts = Math.floor(Date.now() / 1000);
  const prev = await store().getItem<Record<string, any>>(key);
  await store().setItem(key, { ...out, days: days(prev, out) });
}
