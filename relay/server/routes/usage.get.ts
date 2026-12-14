import { defineHandler } from "nitro";
import { authKey, store } from "../utils/relay";

export default defineHandler(async (event) => {
  const key = authKey(event.req.headers.get("authorization"));
  if (!key) return new Response(null, { status: 401 });
  const body = await store().getItem(key);
  if (body == null) return new Response(null, { status: 204 }); // nothing polled yet
  return Response.json(body, { headers: { "Cache-Control": "no-store" } });
});
