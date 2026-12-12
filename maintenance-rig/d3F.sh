# d3F.sh NODE "n1 n2 n3 n4" VIA
# A node in maintenance is switched off for longer than the cleanup threshold and is removed from
# the network map. What happens to containers whose policy selects exactly as many nodes as the
# group has (no spare node to select), compared with a policy that can do with fewer?
#   X1: REP 2 IN X CBF 1 SELECT 4 FROM F AS X     (four nodes selected, four exist)
#   X2: EC 3/1 IN X CBF 1 SELECT 4 FROM F AS X    (smallest cluster for EC 3/1)
#   Y : REP 2 IN X CBF 2 SELECT 2 FROM F AS X     (as in the issue's measurements)
# Per container and step: GET of 12 objects stored beforehand through a remaining container node
# and through a node outside the container, and 2 PUTs through the container node.
. /work/lib.sh
N=${1:-s08}; G=${2:-"s05 s06 s07 s08"}; OUT=${3:-s01}; T=d3F.$N
NODES="$G"; export NODES
set -- $G; F="BenchNode EQ $1 OR BenchNode EQ $2 OR BenchNode EQ $3 OR BenchNode EQ $4"
IN=$(for n in $G; do [ "$n" != "$N" ] && { echo "$n"; break; }; done)
v="HOST_$N"; H=${!v}
nm() { r=$(neofs-cli netmap snapshot -r "$(ep "$OUT")" -c $CFG 2>&1 | grep "$H:" | awk '{print $4}'); echo "${r:-absent}"; }
norm() { sed -E "s/[1-9A-HJ-NP-Za-km-z]{43,44}/<id>/g" | tr "\n" " " | tr -s " " | cut -c1-150; }
sum() { sort "$1" | uniq -c | sort -rn | head -2 | sed "s/^ *//" | tr "\n" ";"; }
declare -A C
C[X1]=$(mk_container "REP 2 IN X CBF 1 SELECT 4 FROM F AS X FILTER $F AS F")
C[X2]=$(mk_container "EC 3/1 IN X CBF 1 SELECT 4 FROM F AS X FILTER $F AS F")
C[Y]=$(mk_container "REP 2 IN X CBF 2 SELECT 2 FROM F AS X FILTER $F AS F")
sleep 5
log "$T node $N of group ($G), entry nodes: $IN (container node), $OUT (outside); containers X1=${C[X1]} X2=${C[X2]} Y=${C[Y]}"
for k in X1 X2 Y; do [ -n "${C[$k]}" ] || { echo "container $k not created"; exit 1; }; echo "  $k: stored $(put_n "${C[$k]}" 12 "$OUT" /work/$T.$k.ids 2>/dev/null) of 12"; done
gets() { # key via
	ok=0; bad=0; : > /work/$T.err
	while read -r id; do r=$(timeout 40 neofs-cli object get -r "$(ep "$2")" -c $CFG --cid "${C[$1]}" --oid "$id" --file /dev/null --no-progress 2>&1); if [ $? -eq 0 ]; then ok=$((ok+1)); else bad=$((bad+1)); echo "$r" | norm >> /work/$T.err; echo >> /work/$T.err; fi; done < /work/$T.$1.ids
	echo "GET via $2 $bad of $((ok+bad)) fail$( [ $bad -gt 0 ] && echo " ($(sum /work/$T.err))")"; }
puts() { # key via
	ok=0; bad=0; : > /work/$T.err
	for i in 1 2; do head -c 2048 /dev/urandom > /work/$T.tmp; r=$(timeout 40 neofs-cli object put -r "$(ep "$2")" -c $CFG --cid "${C[$1]}" --file /work/$T.tmp --no-progress 2>&1); if [ $? -eq 0 ]; then ok=$((ok+1)); else bad=$((bad+1)); echo "$r" | norm >> /work/$T.err; echo >> /work/$T.err; fi; done
	echo "PUT via $2 $bad of 2 fail$( [ $bad -gt 0 ] && echo " ($(sum /work/$T.err))")"; }
show() { echo "  $(date -u +%T) e=$(epoch) $1: network map says $(nm)"; for k in X1 X2 Y; do echo "    $k: $(gets $k "$IN"); $(gets $k "$OUT"); $(puts $k "$IN")"; done; }
show "all online"
neofs-cli control set-status --status maintenance --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" > /dev/null 2>&1
E0=$(epoch); wait_epoch $((E0+1)); sleep 6
show "$N in maintenance, running"
dk "$N" stop -t 20 "nb-$N" > /dev/null 2>&1
log "$T $N switched off"
for i in 1 2 3 4 5 6; do E0=$(epoch); wait_epoch $((E0+1)); sleep 5; show "switched off, epoch +$i"; done
dk "$N" start "nb-$N" > /dev/null 2>&1; sleep 30
E0=$(epoch); wait_epoch $((E0+2)); sleep 6
show "$N started again"
log "$T netmap ONLINE=$(neofs-cli netmap snapshot -r "$(ep "$OUT")" -c $CFG 2>&1 | grep -c ONLINE)"
for k in X1 X2 Y; do neofs-cli container delete -r "$(ep "$OUT")" -c $CFG --cid "${C[$k]}" --await > /dev/null 2>&1; done; echo "  containers deleted"
log "$T done"
