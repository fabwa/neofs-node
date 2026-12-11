# MP7: set-status online after maintenance, given a chosen time after an epoch change (epochs of 15 s here).
# usage: maP7.sh NODE "OFFSET..."   one round per offset (seconds after the epoch change was seen)
. /work/lib.sh
N=$1
hostv="HOST_$N"; H=${!hostv}
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$H:" | awk "{print \$4}"); echo "${r:-absent}"; }
hc() { neofs-cli control healthcheck --endpoint "$(ctl $N)" -c /rig/cli/$N.yml 2>&1 | head -1 | sed "s/Network status: //"; }
cmd() { neofs-cli control set-status --status $1 --endpoint "$(ctl $N)" -c /rig/cli/$N.yml >/dev/null 2>&1; }
tick() { e=$(epoch); while [ "$(epoch)" = "$e" ]; do sleep 0.1; done; }
now() { date -u +%T.%N | cut -c1-12; }
ensure_online() { for i in 1 2 3 4 5; do [ "$(nm)" = ONLINE ] && [ "$(hc)" = ONLINE ] && return; tick; sleep 3; cmd online; tick; tick; sleep 4; done; }
ensure_online
echo "$(now) MP7 $N start: version $(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -A12 "$H:" | awk "/Version:/{print \$2; exit}"); network map says $(nm); node says $(hc)"
for off in $2; do
	tick; sleep 2; cmd maintenance; tick; tick; sleep 2; pre="$(nm)/$(hc)"
	tick; t0=$(now); sleep "$off"; t1=$(now); cmd online; t2=$(now)
	tick; t3=$(now); sleep 6; a="$(nm)/$(hc)"; tick; sleep 6; b="$(nm)/$(hc)"; tick; sleep 6; c="$(nm)/$(hc)"
	echo "  $N: epoch change seen $t0, set-status online sent $t1 (returned $t2), next epoch change seen $t3; network map/node before: $pre; after 1, 2, 3 epoch changes: $a, $b, $c"
	ensure_online
done
echo "$(now) MP7 $N done: network map says $(nm); node says $(hc)"
