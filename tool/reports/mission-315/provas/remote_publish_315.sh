set -euo pipefail
sed -i 's/\r$//' /tmp/ovh_backup_and_publish_315.sh
rm -rf /tmp/ovh_stage_315
mkdir -p /tmp/ovh_stage_315
tar -xzf /tmp/ovh_stage_315.tgz -C /tmp/ovh_stage_315
for d in stripe-success stripe-cancel fleahub/stripe-success fleahub/stripe-cancel; do
  test -f /tmp/ovh_stage_315/$d/index.html || { echo "FAIL missing stage bridge $d"; exit 3; }
done
bash /tmp/ovh_backup_and_publish_315.sh 315-C1-E01 /tmp/ovh_stage_315 | tee /tmp/ovh_publish_315.log
if [ -f /tmp/ovh_stage_315/index.html ]; then
  sudo cp /tmp/ovh_stage_315/index.html /var/www/fleaber-pt/current/index.html
  echo APEX_INDEX_COPIED
fi
if [ -f /tmp/ovh_stage_315/hub.html ]; then
  sudo cp /tmp/ovh_stage_315/hub.html /var/www/fleaber-pt/current/hub.html || true
fi
if [ -f /tmp/ovh_stage_315/version.json ]; then
  sudo cp /tmp/ovh_stage_315/version.json /var/www/fleaber-pt/current/version.json || true
fi
if [ -d /tmp/ovh_stage_315/.well-known ]; then
  sudo mkdir -p /var/www/fleaber-pt/current/.well-known
  sudo cp -r /tmp/ovh_stage_315/.well-known/. /var/www/fleaber-pt/current/.well-known/
fi
echo CADDY_PRESERVED_NO_RELOAD
echo '--- probes ---'
curl -fsS https://fleaber.pt/fleahub/version.json; echo
curl -fsS https://fleaber.pt/fleahub/FLEABER_BUILD_STAMP.txt; echo
curl -sS -o /dev/null -w "apex:%{http_code}\n" https://fleaber.pt/ || true
for u in \
  https://fleaber.pt/stripe-success \
  https://fleaber.pt/stripe-cancel \
  https://fleaber.pt/fleahub/stripe-success \
  https://fleaber.pt/fleahub/stripe-cancel
do
  code=$(curl -sS -o /dev/null -w "%{http_code}" "$u" || true)
  echo "BRIDGE $u -> $code"
  test "$code" = "200" || { echo "STRIPE_BRIDGE_SMOKE_FAIL $u"; exit 4; }
done
echo STRIPE_BRIDGE_SMOKE_PASS
sudo grep -q 'DE-312-13 fleahub stripe bridge' /etc/caddy/Caddyfile
sudo grep -q 'DE-312-13 / C1-298: apex stripe bridges' /etc/caddy/Caddyfile
echo CADDY_STRIPE_HANDLES_STILL_PRESENT