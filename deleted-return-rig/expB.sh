#!/usr/bin/env bash
# B. Short outage: a node is down for well under a minute while objects are
# deleted. Its peers' policers have to bring it the tombstones before they
# expire; how long that takes depends on how many objects the peers hold.
. /work/lib.sh
NODES="s05 s06 s07 s08"
cid=$(cat /work/g2.t.cid); N=${1:-100}; TAG=${2:-B}
log "$TAG: objects per node in the ballast container: (see policer metrics below)"
log "$TAG: put $N objects via s06 into $cid"
put_n "$cid" "$N" s06 /work/$TAG.oids
state "$cid" /work/$TAG.oids $TAG-0
E0=$(epoch)
log "$TAG: stop s05"
dk s05 stop -t 20 nb-s05 >/dev/null; T0=$(date +%s)
log "$TAG: delete all $N via s06"
del_n "$cid" /work/$TAG.oids s06 /work/$TAG.del
awk '$2!="ERR"{print $2}' /work/$TAG.del > /work/$TAG.tombs
log "$TAG: start s05 (down for $(( $(date +%s) - T0 )) s)"
dk s05 start nb-s05 >/dev/null
# wait until it answers
for i in $(seq 1 60); do neofs-cli control healthcheck --endpoint "$(ctl s05)" -c /rig/cli/s05.yml 2>/dev/null | grep -q "Health status: READY" && break; sleep 2; done
log "$TAG: s05 is ready"
T1=$(date +%s)
# Follow s05: how many of the deleted objects it still serves, how many tombstones it has got.
while :; do
	state "$cid" /work/$TAG.oids $TAG-obj >/dev/null
	state "$cid" /work/$TAG.tombs $TAG-tomb >/dev/null
	log "$TAG: +$(( $(date +%s) - T1 ))s  s05 still has $(count_at $TAG-obj 1 H) of its objects, has $(count_at $TAG-tomb 1 H) tombstones of $(wc -l < /work/$TAG.tombs); objects readable anywhere: $(grep -c H /work/state.$TAG-obj)"
	[ "$(epoch)" -ge $((E0+9)) ] && break
	sleep 20
done
state "$cid" /work/$TAG.oids $TAG-final.objects
state "$cid" /work/$TAG.tombs $TAG-final.tombstones
log "$TAG: what a client sees at the end"; client_view "$cid" /work/$TAG.oids
log "$TAG: done"
