#!/usr/bin/env bash
# B2. As B (a node is down for half a minute while objects are deleted), on
# nodes that hold many objects, with the test objects in eight containers.
. /work/lib.sh
TAG=B2; PER=${1:-12}
row2() { local p=$1 s=""; local c=${p%%:*} o=${p##*:}; for n in $NODES; do s="$s$(head1 "$c" "$o" "$n")"; done; echo "$o $s"; }
export -f row2
state2() { # pairsfile(cid id) label
	export NODES
	awk '{print $1":"$2}' "$1" | xargs -P 6 -I{} bash -c 'row2 {}' > "/work/state.$2"
}
summary() { echo "== $1 ($(date -u +%T), epoch $(epoch)); columns: $NODES"; awk '{print $2}' "/work/state.$1" | sort | uniq -c | sort -rn; }
: > /work/$TAG.pairs
for c in $(cat /work/b2.t.cids); do
	put_n "$c" "$PER" s06 /work/$TAG.o.$c >/dev/null
	sed "s/^/$c /" /work/$TAG.o.$c >> /work/$TAG.pairs
done
log "$TAG: stored $(wc -l < /work/$TAG.pairs) objects in 8 containers"
NODES="s05 s06 s07 s08"; state2 /work/$TAG.pairs $TAG-0; summary $TAG-0
for n in s05 s06 s07 s08; do
	v="HOST_$n"; echo "  $n holds $(curl -s --max-time 5 http://${!v}:9090/metrics | awk '/^neofs_node_object_counter.*phy/{s+=$2} END {print s}') objects"
done
E0=$(epoch)
log "$TAG: stop s05"
dk s05 stop -t 20 nb-s05 >/dev/null; T0=$(date +%s)
: > /work/$TAG.tpairs; acked=0; failed=0
while read -r c o; do
	t=$(neofs-cli object delete -r "$(ep s06)" -c $CFG --cid "$c" --oid "$o" 2>&1 | awk '/ID:/{print $NF}' | head -1)
	if [ -n "$t" ]; then echo "$c $t $o" >> /work/$TAG.tpairs; acked=$((acked+1)); else failed=$((failed+1)); fi
done < /work/$TAG.pairs
log "$TAG: deletes acknowledged=$acked failed=$failed"
log "$TAG: start s05 (down for $(( $(date +%s) - T0 )) s)"
dk s05 start nb-s05 >/dev/null
for i in $(seq 1 60); do neofs-cli control healthcheck --endpoint "$(ctl s05)" -c /rig/cli/s05.yml 2>/dev/null | grep -q "Health status: READY" && break; sleep 2; done
T1=$(date +%s)
log "$TAG: s05 is ready"
# acknowledged deletes only
awk 'NR==FNR{a[$3]=1; next} ($2 in a)' /work/$TAG.tpairs /work/$TAG.pairs > /work/$TAG.acked
while :; do
	NODES="s05"; state2 /work/$TAG.acked $TAG-obj; state2 /work/$TAG.tpairs $TAG-tomb
	log "$TAG: +$(( $(date +%s) - T1 ))s  s05 serves $(count_at $TAG-obj 1 H) deleted objects, answers removed for $(count_at $TAG-obj 1 R), has $(count_at $TAG-tomb 1 H) of $(wc -l < /work/$TAG.tpairs) tombstones"
	[ "$(epoch)" -ge $((E0+10)) ] && break
	sleep 15
done
NODES="s05 s06 s07 s08"
state2 /work/$TAG.acked $TAG-final.objects; summary $TAG-final.objects
state2 /work/$TAG.tpairs $TAG-final.tombstones; summary $TAG-final.tombstones
wait_epoch $((E0+13))
state2 /work/$TAG.acked $TAG-settled.objects; summary $TAG-settled.objects
log "$TAG: done"
