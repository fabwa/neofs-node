# d3I3.sh EPOCHS [NODE]
# A delete that the node in maintenance cannot store when it arrives: is it applied later?
# `REP 2` over four nodes (s01..s04 for NODE s03, s05..s08 for NODE s07); NODE is in maintenance
# (shown by the network map) and both of its shards are read-only at the moment of the deletes,
# as for work on a disk, and writable again right after. 16 objects that have a copy on NODE
# are deleted through a node outside the container. The maintenance then lasts EPOCHS more
# epochs (tombstone lifetime of this build: 5 epochs).
# Counted per epoch, for the 16 objects:
#   on NODE (`neofs-cli control object status`, which works during the maintenance):
#     live = stored and not marked as removed, removed = stored and "IN GRAVEYARD", gone = not stored
#   afterwards also what NODE answers itself (HEAD, TTL 1) and what a client gets through the
#   outside node (HEAD, default TTL).
. /work/lib.sh
N=${1:-2}; M=${2:-s03}; T=d3I3.$N.$M
if [ "$M" = s07 ]; then NODES="s05 s06 s07 s08"; OUT=s01; IDX=3; else NODES="s01 s02 s03 s04"; OUT=s05; IDX=3; fi
export NODES
OTHERS=$(for n in $NODES; do [ "$n" != "$M" ] && printf '%s ' "$n"; done)
v="HOST_$M"; H=${!v}
nm() { r=$(neofs-cli netmap snapshot -r "$(ep "$OUT")" -c $CFG 2>&1 | grep "$H:" | awk '{print $4}'); echo "${r:-absent}"; }
set -- $NODES
c=$(mk_container "REP 2 IN X CBF 2 SELECT 2 FROM F AS X FILTER BenchNode EQ $1 OR BenchNode EQ $2 OR BenchNode EQ $3 OR BenchNode EQ $4 AS F")
[ -n "$c" ] || { echo "container not created"; exit 1; }
sleep 5
log "$T container $c over $NODES, node $M, outside node $OUT, maintenance of $N epochs after the deletes"
echo "  stored through $OUT: $(put_n "$c" 44 "$OUT" /work/$T.ids 2>/dev/null) of 44"
sleep 15
state "$c" /work/$T.ids "$T.0" > /dev/null
awk -v i="$IDX" 'substr($2,i,1)=="H"{print $1}' "/work/state.$T.0" | head -16 > /work/$T.L
echo "  objects with a copy on $M used below: $(wc -l < /work/$T.L)"
onnode() { # node -> "live=.. removed=.. gone=.."
	local g=0 a=0 x=0 s id
	while read -r id; do s=$(obj_status "$1" "$c" "$id" 2>&1); case "$s" in *GRAVEYARD*) g=$((g+1));; *AVAILABLE*) a=$((a+1));; *) x=$((x+1));; esac; done < /work/$T.L
	echo "live=$a removed=$g gone=$x"; }
elsewhere() { local n s=""; for n in $OTHERS; do s="$s $n: $(onnode "$n");"; done; echo "$s"; }
tombs() { k=0; while read -r t; do s=""; for nd in $OTHERS; do s="$s$(head1 "$c" "$t" "$nd")"; done; [ "$s" = HHH ] && k=$((k+1)); done < /work/$T.ts; echo "$k of $(wc -l < /work/$T.ts)"; }
own() { r=0; h=0; o=0; while read -r id; do x=$(head1 "$c" "$id" "$M"); case "$x" in R) r=$((r+1));; H) h=$((h+1));; *) o=$((o+1));; esac; done < /work/$T.L; echo "$h served, $r 'already removed', $o not found"; }
client() { ok=0; rem=0; oth=0; while read -r id; do r=$(timeout 20 neofs-cli object head -r "$(ep "$OUT")" -c $CFG --cid "$c" --oid "$id" 2>&1); case "$r" in *"already removed"*) rem=$((rem+1));; *"ID: "*) ok=$((ok+1));; *) oth=$((oth+1));; esac; done < /work/$T.L; echo "$ok served, $rem 'already removed', $oth not found"; }
echo "  before: on $M: $(onnode "$M")"
neofs-cli control set-status --status maintenance --endpoint "$(ctl "$M")" -c "/rig/cli/$M.yml" > /dev/null 2>&1
E0=$(epoch); wait_epoch $((E0+1)); sleep 6
log "$T $M in maintenance, network map says $(nm)"
for sh in $(shard_ids "$M"); do set_mode "$M" "$sh" read-only > /dev/null; done
echo "  shards of $M: $(neofs-cli control shards list --endpoint "$(ctl "$M")" -c "/rig/cli/$M.yml" 2>&1 | awk '/^Mode/{print $2}' | tr '\n' ' ')"
D0=$(date +%s)
echo "  DELETE of the $(wc -l < /work/$T.L) objects through $OUT: $(del_n "$c" /work/$T.L "$OUT" /work/$T.del)"
awk '$2!="ERR"{print $2}' /work/$T.del > /work/$T.ts
echo "  tombstones stored on each of $OTHERS(HEAD, TTL 1): $(tombs)"
for sh in $(shard_ids "$M"); do set_mode "$M" "$sh" read-write > /dev/null; done
echo "  $(date -u +%T) shards of $M writable again $(( $(date +%s) - D0 )) s after the first delete: $(neofs-cli control shards list --endpoint "$(ctl "$M")" -c "/rig/cli/$M.yml" 2>&1 | awk '/^Mode/{print $2}' | tr '\n' ' ')"
E1=$(epoch)
for i in $(seq 1 "$N"); do wait_epoch $((E1+i)); sleep 20; echo "  $(date -u +%T) e=$(epoch) in maintenance, epoch +$i: network map $(nm); on $M: $(onnode "$M"); tombstones on each of the others: $(tombs); copies there:$(elsewhere)"; done
for i in 1 2 3 4 5 6; do neofs-cli control set-status --status online --endpoint "$(ctl "$M")" -c "/rig/cli/$M.yml" > /dev/null 2>&1 && break; sleep 3; done
E2=$(epoch); wait_epoch $((E2+1)); sleep 6
log "$T $M online again, network map says $(nm); $(( $(date +%s) - D0 )) s after the first delete"
for i in 0 1 2 3 4; do
	wait_epoch $((E2+1+i)); sleep 10
	echo "  $(date -u +%T) e=$(epoch) online, epoch +$i: on $M: $(onnode "$M"); $M itself: $(own); client through $OUT: $(client); tombstones on each of the others: $(tombs); copies there:$(elsewhere)"
done
neofs-cli container delete -r "$(ep "$OUT")" -c $CFG --cid "$c" --await > /dev/null 2>&1 && echo "  container deleted"
log "$T done"
