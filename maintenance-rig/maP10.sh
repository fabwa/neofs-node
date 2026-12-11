# MP10: two set-status commands within one epoch: does the node end in the state of the last one?  usage: maP10.sh NODE
. /work/lib.sh
N=$1; hostv="HOST_$N"; H=${!hostv}
cid=$(cat /work/g1.t.cid); oid=$(head -1 /work/MP8.absent)
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$H:" | awk "{print \$4}"); echo "${r:-absent}"; }
hc() { neofs-cli control healthcheck --endpoint "$(ctl $N)" -c /rig/cli/$N.yml 2>&1 | head -1 | sed "s/Network status: //"; }
cmd() { neofs-cli control set-status --status $1 --endpoint "$(ctl $N)" -c /rig/cli/$N.yml >/dev/null 2>&1; }
tick() { e=$(epoch); while [ "$(epoch)" = "$e" ]; do sleep 0.1; done; }
ask() { r=$(timeout 20 neofs-cli object head -r "$(ep $N)" -c $CFG --cid "$cid" --oid "$oid" --ttl 1 2>&1); case "$r" in *maintenance*) echo refuses;; *"not found"*) echo serves;; *) echo "other";; esac; }
st3() { echo "$(nm)/$(hc)/$(ask)"; }
ensure_online() { for i in 1 2 3 4 5; do [ "$(st3)" = ONLINE/ONLINE/serves ] && return; tick; sleep 3; cmd maintenance; tick; tick; sleep 3; tick; sleep 3; cmd online; tick; tick; sleep 4; done; }
obs() { tick; sleep 6; a=$(st3); tick; sleep 6; b=$(st3); tick; sleep 6; echo "$a, $b, $(st3)"; }
ensure_online
echo "$(date -u +%T) MP10 $N start: version $(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -A12 "$H:" | awk "/Version:/{print \$2; exit}"); network map/node/requests: $(st3)"
for r in 1 2; do
	tick; sleep 2; cmd maintenance; tick; tick; sleep 2; pre=$(st3)
	tick; sleep 3; cmd online; sleep 3; cmd maintenance
	echo "  $N: in maintenance ($pre); online, 3 s later maintenance again; after 1, 2, 3 epoch changes: $(obs)"
	ensure_online
	tick; sleep 3; cmd maintenance; sleep 3; cmd online
	echo "  $N: online; maintenance, 3 s later online again; after 1, 2, 3 epoch changes: $(obs)"
	ensure_online
done
echo "$(date -u +%T) MP10 $N done: $(st3)"
