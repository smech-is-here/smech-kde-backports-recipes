#!/bin/bash
# Run on the server with the files of this folder in ~/recipes-hook-src.
set -euo pipefail
d=/srv/recipes-hook
sudo mkdir -p $d/data
sudo install -d -m 700 $d/key
sudo cp ~/recipes-hook-src/{hook.py,upload.sh,Dockerfile,compose.yml} $d/
if ! sudo test -f $d/hook.env; then
    printf 'WEBHOOK_SECRET=%s\n' "$(openssl rand -hex 32)" | sudo install -m 600 /dev/stdin $d/hook.env
fi
cd $d
sudo docker compose up -d --build --quiet-pull >/tmp/hook-build.log 2>&1 || { tail -20 /tmp/hook-build.log; exit 1; }

c=/etc/caddy/Caddyfile
if ! grep -q "/hooks/recipes" $c; then
    sudo cp $c $c.bak-before-recipes-hook
    sudo sed -i '/^git\.smechlabs\.org {/a\	handle /hooks/recipes {\n\t\treverse_proxy 127.0.0.1:8924\n\t}' $c
    sudo caddy validate --config $c --adapter caddyfile >/dev/null 2>&1 || { sudo cp $c.bak-before-recipes-hook $c; echo "Caddyfile invalid, restored"; exit 1; }
    sudo systemctl reload caddy
fi
sleep 8
sudo docker compose logs --no-log-prefix | tail -4
