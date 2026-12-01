#!/usr/bin/env bash
# F. Drive replacement as documented: the shard is set read-only (evacuation
# requires it), objects are deleted meanwhile, then the shard is evacuated.
. /work/lib.sh
NODES="s01 s02 s03 s04"
cid=$(cat /work/g1.t.cid); N=${1:-40}
neofs-cli control shards evacuate --help 2>&1 | grep -E "^\s+--" | head -8
log "F: put $N objects via s02"
put_n "$cid" "$N" s02 /work/F.oids
SH=$(shard_ids s01 | head -1)
log "F: set shard $SH of s01 read-only"
set_mode s01 "$SH" read-only
log "F: delete all $N via s02"
del_n "$cid" /work/F.oids s02 /work/F.del
state "$cid" /work/F.oids F-1.objects
log "F: evacuate the shard"
neofs-cli control shards evacuate --id "$SH" --endpoint "$(ctl s01)" -c /rig/cli/s01.yml 2>&1 | tail -3 | cut -c1-400
log "F: evacuate the shard, ignoring errors"
neofs-cli control shards evacuate --id "$SH" --no-errors --endpoint "$(ctl s01)" -c /rig/cli/s01.yml 2>&1 | tail -3 | cut -c1-400
state "$cid" /work/F.oids F-2.objects.after-evacuate
log "F: set the shard read-write again"
set_mode s01 "$SH" read-write
log "F: done"
