#!/usr/bin/env bash
# E. Erasure coding: EC 2/1 on four nodes. One shard on each of two nodes is
# read-only for about half a minute while objects are deleted.
. /work/lib.sh
NODES="s01 s02 s03 s04"
N=${1:-80}
if [ ! -s /work/g1.ec.cid ]; then
	cid=$(mk_container "EC 2/1 IN X CBF 1 SELECT 4 FROM F AS X FILTER BenchNode EQ s01 OR BenchNode EQ s02 OR BenchNode EQ s03 OR BenchNode EQ s04 AS F")
	[ -n "$cid" ] || { neofs-cli container create -r "$(ep s01)" -c $CFG --policy "EC 2/1 IN X CBF 1 SELECT 4 FROM F AS X FILTER BenchNode EQ s01 OR BenchNode EQ s02 OR BenchNode EQ s03 OR BenchNode EQ s04 AS F" --basic-acl public-read-write --await 2>&1 | tail -3; exit 1; }
	echo "$cid" > /work/g1.ec.cid
fi
cid=$(cat /work/g1.ec.cid)
log "E: put $N objects via s02 into EC container $cid"
put_n "$cid" "$N" s02 /work/E.oids 4096
# For an EC object a node answers a HEAD of the parent from any part it holds.
state "$cid" /work/E.oids E-0
SH3=$(shard_ids s03 | head -1); SH4=$(shard_ids s04 | head -1)
log "E: set shard $SH3 of s03 and shard $SH4 of s04 read-only"
set_mode s03 "$SH3" read-only; set_mode s04 "$SH4" read-only
E0=$(epoch)
log "E: delete all $N via s02"
del_n "$cid" /work/E.oids s02 /work/E.del
log "E: set both shards read-write again"
set_mode s03 "$SH3" read-write; set_mode s04 "$SH4" read-write
awk '$2!="ERR"{print $2}' /work/E.del > /work/E.tombs
state "$cid" /work/E.oids E-1.objects
state "$cid" /work/E.tombs E-1.tombstones
log "E: what a client sees right after"; client_view "$cid" /work/E.oids
wait_epoch $((E0+3))
state "$cid" /work/E.oids E-2.objects.mid-life
wait_epoch $((E0+7))
state "$cid" /work/E.oids E-3.objects.after-expiry
wait_epoch $((E0+11))
state "$cid" /work/E.oids E-4.objects.settled
log "E: what a client sees at the end (HEAD)"; client_view "$cid" /work/E.oids
# full GET of every object through s02
ok=0; bad=0
while read -r id; do
	if timeout 30 neofs-cli object get -r "$(ep s02)" -c $CFG --cid "$cid" --oid "$id" --file /work/E.get.tmp --no-progress >/dev/null 2>&1; then ok=$((ok+1)); else bad=$((bad+1)); fi
done < /work/E.oids
log "E: full GET through s02 at the end: readable=$ok not-readable=$bad of $N"
log "E: done"
