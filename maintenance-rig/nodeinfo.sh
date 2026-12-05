. /work/lib.sh
for n in s01 s05; do echo "$n: nodeinfo says: $(neofs-cli netmap nodeinfo -r "$(ep $n)" -c $CFG 2>&1 | grep -i "state" | head -1 | tr -s " ") | healthcheck says: $(neofs-cli control healthcheck --endpoint "$(ctl $n)" -c /rig/cli/$n.yml 2>&1 | head -1)"; done
