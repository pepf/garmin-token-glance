import { definePlugin } from "nitro";

export default definePlugin(() => {
  for (const name of ["TOKEN", "CLAUDE_CODE_OAUTH_TOKEN"]) {
    if (!process.env[name]) throw new Error(`${name} env var is required`);
  }
});
