# MP9: set-status maintenance for an online node, given a chosen time after an epoch change (epochs of 15 s here).
# usage: maP9.sh NODE "OFFSET..."   one round per offset
. /work/lib.sh
N=$1; hostv="HOST_$N"; H=${!hostv}
cid=$(cat /work/g1.t.cid); oid=$(head -1 /work/MP8.absent)
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$H:" | awk "{print \$4}"); echo "${r:-absent}"; }
hc() { neofs-cli control healthcheck --endpoint "$(ctl $N)" -c /rig/cli/$N.yml 2>&1 | head -1 | sed "s/Network status: //"; }
cmd() { neofs-cli control set-status --status $1 --endpoint "$(ctl $N)" -c /rig/cli/$N.yml >/dev/null 2>&1; }
tick() { e=$(epoch); while [ "$(epoch)" = "$e" ]; do sleep 0.1; done; }
now() { date -u +%T; }
# a HEAD of an object the node does not have, asked on the node itself: a node in maintenance answers 1027, any other 2049
ask() { r=$(timeout 20 neofs-cli object head -r "$(ep $N)" -c $CFG --cid "$cid" --oid "$oid" --ttl 1 2>&1); case "$r" in *maintenance*) echo refuses;; *"not found"*) echo serves;; *) echo "other";; esac; }
st3() { echo "$(nm)/$(hc)/$(ask)"; }
ensure_online() { for i in 1 2 3 4 5; do [ "$(st3)" = ONLINE/ONLINE/serves ] && return; tick; sleep 3; cmd maintenance; tick; tick; sleep 3; tick; sleep 3; cmd online; tick; tick; sleep 4; done; }
ensure_online
echo "$(now) MP9 $N start: version $(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -A12 "$H:" | awk "/Version:/{print \$2; exit}"); network map/node/requests: $(st3)"
for off in $2; do
	tick; t0=$(now); sleep "$off"; t1=$(now); cmd maintenance
	tick; t3=$(now); sleep 6; a=$(st3); tick; sleep 6; b=$(st3); tick; sleep 6; c=$(st3)
	echo "  $N: epoch change seen $t0, set-status maintenance sent $t1, next epoch change seen $t3; network map/node/requests on the node after 1, 2, 3 epoch changes: $a, $b, $c"
	ensure_online
done
echo "$(now) MP9 $N done: $(st3)"
