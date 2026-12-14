## Check the relay

```bash
source ~/.claude/token-glance/env
curl -s -o /dev/null -w '%{http_code}\n' "$RELAY_URL/usage"                                    # 401
curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer $TOKEN" "$RELAY_URL/usage"  # 204 (no data yet)
curl -s -X POST -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer $TOKEN" "$RELAY_URL/poll"  # 204, a few seconds
curl -s -H "Authorization: Bearer $TOKEN" "$RELAY_URL/usage"                                   # {"h5":..,"r5":..,...,"days":[..]}
```

The second line may already return data if the relay polled on its own. A
500 from `/poll` means the Claude call failed; the relay's logs say why.

Expected: `RELAY_URL` is in the env file and all four checks pass. Continue
with step 3 of [instructions.md](instructions.md).
