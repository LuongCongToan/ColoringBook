#!/bin/sh
# Usage: t2i.sh <out.png> <width> <height> <prompt>
ACC=${CF_ACCOUNT:?set CF_ACCOUNT to the Cloudflare account id (npx wrangler whoami)}
TOKEN=$(grep oauth_token ~/Library/Preferences/.wrangler/config/default.toml | sed -E 's/.*= *"([^"]+)".*/\1/')
curl -s -X POST "https://api.cloudflare.com/client/v4/accounts/$ACC/ai/run/@cf/black-forest-labs/flux-2-klein-4b" \
  -H "Authorization: Bearer $TOKEN" \
  --form-string "prompt=$4" --form-string "width=$2" --form-string "height=$3" -o "$1.json"
python3 - "$1" <<'PY'
import json,sys,base64
p=sys.argv[1]; d=json.load(open(p+'.json'))
img=(d.get('result') or {}).get('image')
if img: open(p,'wb').write(base64.b64decode(img)); print('ok',p)
else: print('fail',json.dumps(d)[:300])
PY
