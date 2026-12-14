import { definePlugin } from "nitro";

export default definePlugin(() => {
  // TZ is where the day starts for the daily history, e.g. Europe/Amsterdam.
  for (const name of ["TOKEN", "CLAUDE_CODE_OAUTH_TOKEN", "TZ"]) {
    if (!process.env[name]) throw new Error(`${name} env var is required`);
  }
  new Intl.DateTimeFormat("en", { timeZone: process.env.TZ }); // throws on an unknown zone
});
