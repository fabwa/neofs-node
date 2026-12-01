#!/usr/bin/env bash
# C. Maintenance: a node is in maintenance mode for about two minutes while
# objects are deleted, then online again.
. /work/lib.sh
NODES="s01 s02 s03 s04"
cid=$(cat /work/g1.t.cid); N=${1:-60}
log "C: put $N objects via s02 into $cid"
put_n "$cid" "$N" s02 /work/C.oids
state "$cid" /work/C.oids C-0
log "C: set s03 to maintenance"
neofs-cli control set-status --status maintenance --endpoint "$(ctl s03)" -c /rig/cli/s03.yml 2>&1 | tail -2
E0=$(epoch); wait_epoch $((E0+1)); sleep 5
neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -E "^Node|BenchNode" | paste - - | awk '{print $NF, $4}' | sort | tr '\n' ' '; echo
E0=$(epoch)
log "C: delete all $N via s02"
del_n "$cid" /work/C.oids s02 /work/C.del
awk '$2!="ERR"{print $2}' /work/C.del > /work/C.tombs
state "$cid" /work/C.oids C-1.objects.in-maintenance
state "$cid" /work/C.tombs C-1.tombstones.in-maintenance
sleep 60
log "C: set s03 online again"
neofs-cli control set-status --status online --endpoint "$(ctl s03)" -c /rig/cli/s03.yml 2>&1 | tail -2
wait_epoch $((E0+3))
state "$cid" /work/C.oids C-2.objects.mid-life
state "$cid" /work/C.tombs C-2.tombstones.mid-life
wait_epoch $((E0+7))
state "$cid" /work/C.oids C-3.objects.after-expiry
wait_epoch $((E0+10))
state "$cid" /work/C.oids C-4.objects.settled
log "C: what a client sees at the end"; client_view "$cid" /work/C.oids
log "C: done"
