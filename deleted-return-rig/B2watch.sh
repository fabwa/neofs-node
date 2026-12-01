#!/usr/bin/env bash
# Follows run B2 (its own follow loop is broken: BusyBox xargs has no -L).
. /work/lib.sh
TAG=B2; E0=${1:?epoch of the delete}
row2() { local p=$1 s=""; local c=${p%%:*} o=${p##*:}; for n in $NODES; do s="$s$(head1 "$c" "$o" "$n")"; done; echo "$o $s"; }
export -f row2
state2() { export NODES; awk '{print $1":"$2}' "$1" | xargs -P 6 -I{} bash -c 'row2 {}' > "/work/state.$2"; }
summary() { echo "== $1 ($(date -u +%T), epoch $(epoch)); columns: $NODES"; awk '{print $2}' "/work/state.$1" | sort | uniq -c | sort -rn; }
until grep -q "s05 is ready" /work/B2.log; do sleep 3; done
T1=$(date +%s)
awk 'NR==FNR{a[$3]=1; next} ($2 in a)' /work/$TAG.tpairs /work/$TAG.pairs > /work/$TAG.acked
log "W: $(wc -l < /work/$TAG.acked) acknowledged deletes, $(wc -l < /work/$TAG.tpairs) tombstones; following s05"
while :; do
	NODES="s05"; state2 /work/$TAG.acked W-obj; state2 /work/$TAG.tpairs W-tomb
	log "W: +$(( $(date +%s) - T1 ))s  s05 serves $(count_at W-obj 1 H) deleted objects, answers removed for $(count_at W-obj 1 R), not found for $(count_at W-obj 1 -); has $(count_at W-tomb 1 H) of $(wc -l < /work/$TAG.tpairs) tombstones"
	[ "$(epoch)" -ge $((E0+9)) ] && break
	sleep 10
done
NODES="s05 s06 s07 s08"
state2 /work/$TAG.acked W-final.objects; summary W-final.objects
state2 /work/$TAG.tpairs W-final.tombstones; summary W-final.tombstones
wait_epoch $((E0+13))
state2 /work/$TAG.acked W-settled.objects; summary W-settled.objects
log "W: what a client sees at the end (HEAD through s06)"
ok=0; while read -r c o; do timeout 20 neofs-cli object head -r "$(ep s06)" -c $CFG --cid "$c" --oid "$o" 2>&1 | grep -q "ID: " && ok=$((ok+1)); done < /work/$TAG.acked
log "W: readable through s06: $ok of $(wc -l < /work/$TAG.acked)"
log "W: done"
