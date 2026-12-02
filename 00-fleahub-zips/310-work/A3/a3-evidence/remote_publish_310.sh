set -euo pipefail
sed -i 's/\r$//' /tmp/ovh_backup_and_publish_310.sh
rm -rf /tmp/ovh_stage_310
mkdir -p /tmp/ovh_stage_310
tar -xzf /tmp/ovh_stage_310.tgz -C /tmp/ovh_stage_310
bash /tmp/ovh_backup_and_publish_310.sh 310-C1 /tmp/ovh_stage_310 | tee /tmp/ovh_publish_310.log
if [ -f /tmp/ovh_stage_310/index.html ]; then sudo cp /tmp/ovh_stage_310/index.html /var/www/fleaber-pt/current/index.html; echo APEX_INDEX_COPIED; fi
if [ -f /tmp/ovh_stage_310/hub.html ]; then sudo cp /tmp/ovh_stage_310/hub.html /var/www/fleaber-pt/current/hub.html || true; fi
if [ -f /tmp/ovh_stage_310/version.json ]; then sudo cp /tmp/ovh_stage_310/version.json /var/www/fleaber-pt/current/version.json || true; fi
if [ -d /tmp/ovh_stage_310/.well-known ]; then sudo mkdir -p /var/www/fleaber-pt/current/.well-known; sudo cp -r /tmp/ovh_stage_310/.well-known/. /var/www/fleaber-pt/current/.well-known/; fi
if [ -f /tmp/ovh_stage_310/Caddyfile.production.example ]; then sudo cp /tmp/ovh_stage_310/Caddyfile.production.example /etc/caddy/Caddyfile; sudo caddy validate --config /etc/caddy/Caddyfile; sudo systemctl reload caddy; echo CADDY_RELOADED; fi
echo '--- probes ---'
curl -fsS https://fleaber.pt/fleahub/version.json; echo
curl -sS -o /dev/null -w "apex:%{http_code}\n" https://fleaber.pt/ || true