import { defineHandler } from "nitro";
import { authKey, poll } from "../utils/relay";

// For an external scheduler, on hosts that scale to zero.
export default defineHandler(async (event) => {
  const key = authKey(event.req.headers.get("authorization"));
  if (!key) return new Response(null, { status: 401 });
  await poll(key);
  return new Response(null, { status: 204 });
});
