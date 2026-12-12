# d3G.sh [NODE]
# Large objects (stored as several parts), REP 2 over s05..s08, NODE in maintenance (shown by the
# network map). Each object is read through every other container node and through a node outside
# the container, in two ways:
#   full:          neofs-cli object get
#   payload only:  neofs-cli object get --payload-only   (what the S3 and REST gateways request)
# Counted: reads that fail, and the bytes received before the failure.
. /work/lib.sh
N=${1:-s07}; T=d3G.$N; SIZE=${2:-314572800}; K=${3:-4}
NODES="s05 s06 s07 s08"; export NODES
v="HOST_$N"; H=${!v}
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$H:" | awk '{print $4}'); echo "${r:-absent}"; }
norm() { sed -E "s/[1-9A-HJ-NP-Za-km-z]{43,44}/<id>/g" | tr "\n" " " | tr -s " " | cut -c1-200; }
sum() { sort "$1" | uniq -c | sort -rn | head -3 | sed "s/^ *//" | tr "\n" ";"; }
c=$(mk_container "REP 2 IN X CBF 2 SELECT 2 FROM F AS X FILTER BenchNode EQ s05 OR BenchNode EQ s06 OR BenchNode EQ s07 OR BenchNode EQ s08 AS F")
[ -n "$c" ] || { echo "container not created"; exit 1; }
sleep 5
log "$T node $N, container $c, $K objects of $((SIZE/1048576)) MiB each (maximum object size 64 MiB)"
: > /work/$T.ids
for i in $(seq 1 "$K"); do head -c "$SIZE" /dev/urandom > /work/$T.big; id=$(timeout 300 neofs-cli object put -r "$(ep s01)" -c $CFG --cid "$c" --file /work/$T.big --no-progress 2>&1 | awk '/ID:/{print $NF}' | head -1); [ -n "$id" ] && echo "$id" >> /work/$T.ids; done
rm -f /work/$T.big
echo "  stored through s01: $(wc -l < /work/$T.ids) of $K"
sleep 15
reads() { # via flag label
	ok=0; bad=0; : > /work/$T.err
	while read -r id; do rm -f /work/$T.out
		r=$(timeout 300 neofs-cli object get -r "$(ep "$1")" -c $CFG --cid "$c" --oid "$id" --file /work/$T.out --no-progress $2 2>&1); rc=$?
		sz=$(stat -c %s /work/$T.out 2>/dev/null || echo 0)
		if [ $rc -eq 0 ] && [ "$sz" -eq "$SIZE" ]; then ok=$((ok+1)); else bad=$((bad+1)); echo "exit=$rc after $((sz/1048576)) MiB: $(echo "$r" | norm)" >> /work/$T.err; fi
	done < /work/$T.ids
	rm -f /work/$T.out
	echo "    via $1, $3: $bad of $((ok+bad)) fail$( [ $bad -gt 0 ] && echo " ($(sum /work/$T.err))")"; }
round() { echo "  $(date -u +%T) e=$(epoch) $1: network map says $(nm)"; for via in $2; do reads "$via" "" "full"; reads "$via" "--payload-only" "payload only"; done; }
OTHERS=$(for n in $NODES; do [ "$n" != "$N" ] && printf '%s ' "$n"; done)
round "all online" "$OTHERS s01"
neofs-cli control set-status --status maintenance --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" > /dev/null 2>&1
E0=$(epoch); wait_epoch $((E0+1)); sleep 6
round "$N in maintenance" "$OTHERS s01"
round "$N in maintenance, second pass" "$OTHERS s01"
for i in 1 2 3 4 5 6; do neofs-cli control set-status --status online --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" > /dev/null 2>&1 && break; sleep 3; done
E0=$(epoch); wait_epoch $((E0+2)); sleep 6
dk "$N" stop -t 20 "nb-$N" > /dev/null 2>&1; sleep 5
round "$N stopped (docker stop)" "$OTHERS s01"
dk "$N" start "nb-$N" > /dev/null 2>&1; sleep 30
E0=$(epoch); wait_epoch $((E0+2)); sleep 6
echo "  $(date -u +%T) e=$(epoch) $N started again, network map says $(nm); netmap ONLINE=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -c ONLINE)"
neofs-cli container delete -r "$(ep s01)" -c $CFG --cid "$c" --await > /dev/null 2>&1 && echo "  container deleted"
log "$T done"
