import { defineConfig } from "nitro";

export default defineConfig({
  serverDir: "./server",
  experimental: { tasks: true },
  scheduledTasks: { "*/10 * * * *": "poll" },
  // The Agent SDK starts a native Claude Code binary from a per-platform
  // package, which the bundler cannot see. Copy both packages in whole.
  traceDeps: ["@anthropic-ai/claude-agent-sdk*", "@anthropic-ai/claude-agent-sdk-*"],
  // One small JSON file per token. /data is a volume (Docker, Fly) or a mounted
  // bucket (Cloud Run). Any unstorage driver works here instead, e.g.
  // { driver: "s3", ... } or { driver: "redis", url: ... }.
  kv: { data: { driver: "fs", base: "/data" } },
  $development: { kv: { data: { driver: "fs", base: "./.data" } } },
});
