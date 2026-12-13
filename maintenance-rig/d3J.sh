# d3J.sh NODE
# A running node in maintenance is removed from the network map by the administrator
# (`neofs-adm fschain remove-nodes`, which also ticks an epoch), as a stand-in for a node
# whose heartbeats did not arrive for longer than the cleanup threshold.
# What does the node do by itself afterwards?
. /work/lib.sh
N=${1:-s06}; T=d3J.$N
NODES="s05 s06 s07 s08"; export NODES
v="HOST_$N"; H=${!v}
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$H:" | awk '{print $4}'); echo "${r:-absent}"; }
cand() { r=$(neofs-adm fschain netmap-candidates -c /rig/adm.yml 2>&1 | grep "$H:" | awk '{print $4}'); echo "${r:-absent}"; }
hc() { r=$(timeout 10 neofs-cli control healthcheck --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" 2>&1 | awk '/Network status/{print $3}'); echo "${r:-no-answer}"; }
c=$(mk_container "REP 2 IN X CBF 2 SELECT 2 FROM F AS X FILTER BenchNode EQ s05 OR BenchNode EQ s06 OR BenchNode EQ s07 OR BenchNode EQ s08 AS F")
[ -n "$c" ] || { echo "container not created"; exit 1; }
sleep 5
put_n "$c" 16 s01 /work/$T.ids > /dev/null 2>&1; sleep 10
: > /work/$T.on; while read -r id; do [ "$(head1 "$c" "$id" "$N")" = H ] && echo "$id" >> /work/$T.on; done < /work/$T.ids
serve() { ok=0; n=0; while read -r id; do n=$((n+1)); [ "$(head1 "$c" "$id" "$N")" = H ] && ok=$((ok+1)); done < /work/$T.on; echo "$ok of $n"; }
show() { echo "  $(date -u +%T) e=$(epoch) $1: candidate record $(cand) | network map $(nm) | healthcheck $(hc) | serves $(serve)"; }
next_epoch() { E0=$(epoch); wait_epoch $((E0+1)); }
KEY=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$H:" | awk '{print $3}')
log "$T node $N ($(docker -H "ssh://root@$H" exec "nb-$N" neofs-node --version 2>/dev/null | sed -n 2p)), container $c"
show "start"
neofs-cli control set-status --status maintenance --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" > /dev/null 2>&1
next_epoch; sleep 8; show "in maintenance"
t0=$(date -u +%Y-%m-%dT%H:%M:%S)
echo "  $(date -u +%T) e=$(epoch) neofs-adm fschain remove-nodes: $(neofs-adm fschain remove-nodes "$KEY" -c /rig/adm.yml 2>&1 | tail -1 | cut -c1-120)"
sleep 6; show "after the removal"
for i in 1 2 3 4 5; do next_epoch; sleep 8; show "epoch +$i"; done
echo "    node log: $(dk "$N" logs --since "$t0" "nb-$N" 2>&1 | grep -E "bootstrapping node|can't send heartbeat|stopped local node's maintenance|started local node's maintenance" | sed -E 's/^[^ ]+ +//' | cut -c1-110 | sort | uniq -c | tr '\n' ';' | cut -c1-600)"
echo "clean up"
for s in maintenance online online; do neofs-cli control set-status --status $s --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" > /dev/null 2>&1; next_epoch; sleep 8; done
show "end"
neofs-cli container delete -r "$(ep s01)" -c $CFG --cid "$c" --await > /dev/null 2>&1 && echo "  container deleted"
log "$T done"
