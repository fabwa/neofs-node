#!/usr/bin/env bash
# A. Routine shard maintenance: one shard of one node is read-only for about a
# minute while objects are deleted, then read-write again.
. /work/lib.sh
NODES="s01 s02 s03 s04"
cid=$(cat /work/g1.t.cid); N=${1:-80}
log "A: put $N objects via s02 into $cid"
put_n "$cid" "$N" s02 /work/A2.oids
state "$cid" /work/A2.oids A2-0
SH=$(shard_ids s01 | head -1)
log "A: shards of s01: $(shard_ids s01 | tr '\n' ' '); set shard $SH of s01 read-only"
set_mode s01 "$SH" read-only
neofs-cli control shards list --endpoint "$(ctl s01)" -c /rig/cli/s01.yml 2>&1 | grep -E "^Shard|Mode" | tr '\n' ' '; echo
E0=$(epoch)
log "A: delete all $N via s02"
del_n "$cid" /work/A2.oids s02 /work/A2.del
log "A: set shard $SH of s01 read-write again"
set_mode s01 "$SH" read-write
neofs-cli control shards list --endpoint "$(ctl s01)" -c /rig/cli/s01.yml 2>&1 | grep -E "^Shard|Mode" | tr '\n' ' '; echo
state "$cid" /work/A2.oids A2-1.objects
awk '$2!="ERR"{print $2}' /work/A2.del > /work/A2.tombs
state "$cid" /work/A2.tombs A2-1.tombstones
log "A: what a client sees right after (objects)"; client_view "$cid" /work/A2.oids
wait_epoch $((E0+3))
state "$cid" /work/A2.oids A2-2.objects.mid-life
state "$cid" /work/A2.tombs A2-2.tombstones.mid-life
wait_epoch $((E0+7))
state "$cid" /work/A2.oids A2-3.objects.after-expiry
state "$cid" /work/A2.tombs A2-3.tombstones.after-expiry
wait_epoch $((E0+10))
state "$cid" /work/A2.oids A2-4.objects.settled
log "A: what a client sees at the end (objects)"; client_view "$cid" /work/A2.oids
log "A: done"
