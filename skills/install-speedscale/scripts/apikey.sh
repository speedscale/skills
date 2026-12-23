#!/bin/sh
# apikey.sh - use the Speedscale API key for the current context without
# showing it. The key is never printed and never put on a command line, where
# other local processes could read it.
#   --secret   apply the speedscale namespace and its speedscale-apikey
#              Secret (key and app URL), through kubectl standard input
#   --app-url  print the context's Speedscale host (app.speedscale.com for
#              most tenants), for SPEEDSCALE_APP_URL / appUrl
# Order: $SPEEDSCALE_API_KEY, then ~/.speedscale/config.json, then config.yaml.
# Optional: SPEEDSCALE_CONTEXT=<name> selects a context other than current.
# Exit 1 with a message on stderr when nothing can be found.

case "${1:-}" in
  --secret) field=apikey ;;
  --app-url) field=appurl ;;
  *) echo "usage: apikey.sh --secret | --app-url" >&2; exit 2 ;;
esac

home="${SPEEDSCALE_HOME:-$HOME/.speedscale}"
want="${SPEEDSCALE_CONTEXT:-}"

if [ "$field" = appurl ] && [ -n "${SPEEDSCALE_APP_URL:-}" ]; then
  key=$SPEEDSCALE_APP_URL
elif [ "$field" = apikey ] && [ -n "${SPEEDSCALE_API_KEY:-}" ]; then
  key=$SPEEDSCALE_API_KEY
elif [ -f "$home/config.json" ]; then
  cfg="$home/config.json"
  if command -v python3 >/dev/null 2>&1; then
    key=$(python3 - "$cfg" "$want" "$field" <<'PY'
import json, sys
cfg = json.load(open(sys.argv[1]))
name = sys.argv[2] or cfg.get("current-context", "")
ctx = next((c for c in cfg.get("contexts", []) if c.get("name") == name), None)
if ctx is None:
    sys.exit(1)
if sys.argv[3] == "appurl":
    print(ctx.get("app-url") or "app.speedscale.com", end="")
    sys.exit(0)
tenant = next((t for t in cfg.get("tenants", []) if t.get("name") == ctx.get("tenant")), None)
if not tenant or not tenant.get("apikey"):
    sys.exit(1)
print(tenant["apikey"], end="")
PY
)
  elif command -v jq >/dev/null 2>&1; then
    key=$(jq -r --arg want "$want" --arg field "$field" '
      (if $want == "" then .["current-context"] else $want end) as $n
      | (.contexts[] | select(.name == $n)) as $c
      | if $field == "appurl" then ($c["app-url"] // "app.speedscale.com")
        else (.tenants[] | select(.name == $c.tenant) | .apikey // empty) end' "$cfg" | head -n1)
  else
    echo "apikey.sh: need python3 or jq to read $cfg" >&2; exit 1
  fi
elif [ -f "$home/config.yaml" ]; then
  cfg="$home/config.yaml"
  # Minimal YAML walk: find the current context's tenant, then that tenant's apikey.
  key=$(awk -v want="$want" -v field="$field" '
    /^current-context:/ && want=="" { want=$2; gsub(/"/,"",want) }
    /^contexts:/ { sec="ctx"; next } /^tenants:/ { sec="ten"; next } /^[a-z]/ { sec="" }
    sec=="ctx" && /^- name:/ { cname=$3; gsub(/"/,"",cname) }
    sec=="ctx" && /^  app-url:/ && cname==want && field=="appurl" { u=$2; gsub(/"/,"",u); printf "%s", (u==""?"app.speedscale.com":u); exit }
    sec=="ctx" && /^  tenant:/ && cname==want { tenant=$2; gsub(/"/,"",tenant) }
    sec=="ten" && /^- / { tname=""; tkey="" }
    sec=="ten" && /name:/ { v=$NF; gsub(/"/,"",v); if ($1=="name:" || $2=="name:") tname=v }
    field=="apikey" && sec=="ten" && /^  apikey:/ { tkey=$2; gsub(/"/,"",tkey); if (tname==tenant && tkey!="") { printf "%s", tkey; exit } }
  ' "$cfg")
  [ "$field" = appurl ] && [ -z "$key" ] && key=app.speedscale.com
elif [ "$field" = appurl ]; then
  # A key from the environment has no context; the CLIs then use this host.
  key=app.speedscale.com
else
  echo "apikey.sh: no Speedscale config in $home; run 'speedctl init' first or export SPEEDSCALE_API_KEY" >&2; exit 1
fi

if [ -z "$key" ]; then echo "apikey.sh: no $field found for context '${want:-current}' in $cfg" >&2; exit 1; fi
if [ "$field" = appurl ]; then printf '%s' "$key"; exit 0; fi

url=$(sh "$0" --app-url) || exit 1
key=$(printf '%s' "$key" | base64 | tr -d '\n')
url=$(printf '%s' "$url" | base64 | tr -d '\n')
if [ -z "$key" ] || [ -z "$url" ]; then echo "apikey.sh: base64 is required" >&2; exit 1; fi
kubectl apply -f - <<EOF
apiVersion: v1
kind: Namespace
metadata:
  name: speedscale
---
apiVersion: v1
kind: Secret
metadata:
  name: speedscale-apikey
  namespace: speedscale
data:
  SPEEDSCALE_API_KEY: $key
  SPEEDSCALE_APP_URL: $url
EOF
