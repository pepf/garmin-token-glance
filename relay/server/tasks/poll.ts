import { defineTask } from "nitro/task";
import { authKey, poll } from "../utils/relay";

// Runs every 10 minutes inside the server (see nitro.config.ts). Hosts that
// scale to zero set BUILTIN_CRON=off and call POST /poll from outside instead.
export default defineTask({
  meta: { description: "Read the Claude limits and store them" },
  async run() {
    if (process.env.BUILTIN_CRON === "off") return { result: "skipped" };
    await poll(authKey(`Bearer ${process.env.TOKEN}`)!);
    return { result: "ok" };
  },
});
