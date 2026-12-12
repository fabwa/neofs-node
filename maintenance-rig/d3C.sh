# d3C.sh [NODE]
# Disk replacement as documented: set a shard read-only, evacuate it to the node's other shard,
# then wait before the disk is taken out. Question: do the evacuated copies stay on the other shard?
# Per object of the read-only shard S (other shard O) the node's `control object status` is read:
#   "S only"  the copy is on the read-only shard only
#   "S+O"     the copy is on both shards (state right after a successful evacuation)
#   "O only"  the copy is on the other shard only
. /work/lib.sh
N=${1:-s07}; T=d3C.$N
NODES="s05 s06 s07 s08"; export NODES
c=$(mk_container "REP 2 IN X CBF 2 SELECT 2 FROM F AS X FILTER BenchNode EQ s05 OR BenchNode EQ s06 OR BenchNode EQ s07 OR BenchNode EQ s08 AS F")
[ -n "$c" ] || { echo "container not created"; exit 1; }
sleep 5
log "$T node $N, container $c"
echo "  stored through s01: $(put_n "$c" 60 s01 /work/$T.ids 2>/dev/null) of 60"
sleep 20
shards_of() { obj_status "$N" "$c" "$1" | awk '/Shard ID:/{print $3}' | sort | tr '\n' ' '; }
: > /work/$T.where
while read -r id; do echo "$id $(shards_of "$id")" >> /work/$T.where; done < /work/$T.ids
echo "  objects on $N per shard before:"; awk 'NF==2{print $2}' /work/$T.where | sort | uniq -c | sed 's/^/    /'
S=$(awk 'NF==2{print $2}' /work/$T.where | sort | uniq -c | sort -rn | awk 'NR==1{print $2}')
O=$(shard_ids "$N" | grep -v "^$S$" | head -1)
awk -v s="$S" 'NF==2 && $2==s {print $1}' /work/$T.where > /work/$T.L
echo "  shard S=$S (to be replaced) holds $(wc -l < /work/$T.L) of the objects, other shard O=$O"
census() { s=0; b=0; o=0; x=0
	while read -r id; do w=$(shards_of "$id"); case "$w" in "$S ") s=$((s+1));; "$O ") o=$((o+1));; *"$S"*"$O"*|*"$O"*"$S"*) b=$((b+1));; *) x=$((x+1));; esac; done < /work/$T.L
	echo "  $(date -u +%T) e=$(epoch) $1: S only $s, S+O $b, O only $o, neither $x"; }
census "before"
echo "  set-mode read-only: $(set_mode "$N" "$S" read-only)"
t0=$(date -u +%Y-%m-%dT%H:%M:%S)
echo "  evacuate: $(neofs-cli control shards evacuate --id "$S" --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" -t 120s 2>&1 | tr '\n' ' ')"
census "right after the evacuation"
for i in 1 2 3 4 5 6 7 8 9 10; do sleep 80; census "shard still read-only, step $i"; done
echo "  node log since the evacuation: 'marked redundant local object copy' $(dk "$N" logs --since "$t0" "nb-$N" 2>&1 | grep -c 'marked redundant local object copy') lines, of them with this container $(dk "$N" logs --since "$t0" "nb-$N" 2>&1 | grep 'marked redundant local object copy' | grep -c "$c")"
dk "$N" logs --since "$t0" "nb-$N" 2>&1 | grep 'marked redundant local object copy' | grep "$c" | head -2 | cut -c1-330 | sed 's/^/    /'
echo "  set-mode read-write: $(set_mode "$N" "$S" read-write)"
sleep 150; census "shard read-write again"
neofs-cli container delete -r "$(ep s01)" -c $CFG --cid "$c" --await > /dev/null 2>&1 && echo "  container deleted"
log "$T done"
