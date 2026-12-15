# d3V.sh [NODE] [OBJECTS]
# A shard is evacuated while copies on the node's other shard are still marked for removal as redundant.
#   1. shard S is set read-only and evacuated to the other shard O, then set read-write again
#      (the objects are on both shards now, S is their preferred one);
#   2. as soon as the node logs "marked redundant local object copy" for objects of the test container
#      (the policer marks the copies on O), S is set read-only and evacuated again;
#   3. where are the objects that were marked before that second evacuation?
# Per object the node's `control object status` is read: "S only", "S+O", "O only".
. /work/lib.sh
N=${1:-s07}; K=${2:-120}; T=d3V.$N
NODES="s05 s06 s07 s08"; export NODES
c=$(mk_container "REP 2 IN X CBF 2 SELECT 2 FROM F AS X FILTER BenchNode EQ s05 OR BenchNode EQ s06 OR BenchNode EQ s07 OR BenchNode EQ s08 AS F")
[ -n "$c" ] || { echo "container not created"; exit 1; }
sleep 5
log "$T node $N ($(dk "$N" exec "nb-$N" neofs-node --version 2>/dev/null | sed -n 2p)), container $c"
echo "  stored through s01: $(put_n "$c" "$K" s01 /work/$T.ids 2>/dev/null) of $K"
sleep 20
shards_of() { obj_status "$N" "$c" "$1" | awk '/Shard ID:/{print $3}' | sort | tr '\n' ' '; }
: > /work/$T.where
while read -r id; do echo "$id $(shards_of "$id")" >> /work/$T.where; done < /work/$T.ids
S=$(awk 'NF==2{print $2}' /work/$T.where | sort | uniq -c | sort -rn | awk 'NR==1{print $2}')
O=$(shard_ids "$N" | grep -v "^$S$" | head -1)
awk -v s="$S" 'NF==2 && $2==s {print $1}' /work/$T.where > /work/$T.L
echo "  shard S=$S holds $(wc -l < /work/$T.L) of the objects, other shard O=$O"
where() { w=$(shards_of "$1"); case "$w" in "$S ") echo S;; "$O ") echo O;; *"$S"*"$O"*|*"$O"*"$S"*) echo B;; *) echo X;; esac; }
census() { s=0; b=0; o=0; x=0
	while read -r id; do case "$(where "$id")" in S) s=$((s+1));; O) o=$((o+1));; B) b=$((b+1));; *) x=$((x+1));; esac; done < "$2"
	echo "  $(date -u +%T) e=$(epoch) $1: S only $s, S+O $b, O only $o, neither $x"; }
evac() { neofs-cli control shards evacuate --id "$S" --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" -t 180s 2>&1 | tr '\n' ' '; }
marked() { dk "$N" logs --since "$1" "nb-$N" 2>&1 | grep 'marked redundant local object copy' | grep -o "$c/[A-Za-z0-9]*" | cut -d/ -f2 | sort -u; }

echo "1. first evacuation, then the shard is writable again"
echo "  set-mode read-only: $(set_mode "$N" "$S" read-only)"
echo "  evacuate: $(evac)"
census "after the first evacuation" /work/$T.L
t1=$(date -u +%Y-%m-%dT%H:%M:%S); s1=$(date -u +%s)
echo "  set-mode read-write: $(set_mode "$N" "$S" read-write)"

echo "2. second evacuation as soon as copies are marked as redundant"
n=0; for i in $(seq 1 450); do marked "$t1" > /work/$T.M0; n=$(wc -l < /work/$T.M0); [ "$n" -gt 0 ] && break; sleep 2; done
echo "  $(date -u +%T) first marks seen $(( $(date -u +%s) - s1 )) s after read-write: $n object(s)"
[ "$n" -gt 0 ] || { echo "  no copy was marked in 15 minutes"; set_mode "$N" "$S" read-write > /dev/null; neofs-cli container delete -r "$(ep s01)" -c $CFG --cid "$c" --await > /dev/null 2>&1; log "$T done (nothing to show)"; exit 0; }
echo "  set-mode read-only: $(set_mode "$N" "$S" read-only)"
echo "  evacuate: $(evac)"
t2=$(date -u +%Y-%m-%dT%H:%M:%S)
marked "$t1" > /work/$T.M
# only the objects of S count: their copy on O was the redundant one
awk 'NR==FNR{a[$1]=1; next} ($1 in a)' /work/$T.L /work/$T.M > /work/$T.ML
echo "  $(date -u +%T) copies on O marked as redundant before the second evacuation ended: $(wc -l < /work/$T.ML)"
census "these objects, right after the second evacuation" /work/$T.ML

echo "3. the shard stays read-only"
for i in 1 2 3 4 5 6; do sleep 45; census "marked before the evacuation, step $i" /work/$T.ML; done
census "all objects of S, at the end" /work/$T.L
echo "  marked after the second evacuation: $(marked "$t2" | wc -l)"

echo "clean up"
echo "  set-mode read-write: $(set_mode "$N" "$S" read-write)"
neofs-cli container delete -r "$(ep s01)" -c $CFG --cid "$c" --await > /dev/null 2>&1 && echo "  container deleted"
log "$T done"
