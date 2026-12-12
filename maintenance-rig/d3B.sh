# d3B.sh NODE [DELAY]
# A set-status command followed by a restart of the node (same binary, same configuration)
# BEFORE the next epoch, i.e. before the network map shows the new state.
#   case A: ONLINE node, `set-status maintenance`, DELAY s later `docker restart`
#   case C: node in maintenance (shown by the network map), `set-status online`, DELAY s later `docker restart`
# Shown at each step: the node's state in the network map (asked on s01), the node's own
# healthcheck, and how many of the objects it holds it serves itself (HEAD with TTL 1).
. /work/lib.sh
N=${1:-s06}; D=${2:-8}; T=d3B.$N
NODES="s05 s06 s07 s08"; export NODES
v="HOST_$N"; H=${!v}
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$H:" | awk '{print $4}'); echo "${r:-absent}"; }
hc() { r=$(timeout 10 neofs-cli control healthcheck --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" 2>&1 | awk '/Network status/{print $3}'); echo "${r:-no-answer}"; }
c=$(mk_container "REP 2 IN X CBF 2 SELECT 2 FROM F AS X FILTER BenchNode EQ s05 OR BenchNode EQ s06 OR BenchNode EQ s07 OR BenchNode EQ s08 AS F")
[ -n "$c" ] || { echo "container not created"; exit 1; }
sleep 5
put_n "$c" 16 s01 /work/$T.ids > /dev/null 2>&1; sleep 10
: > /work/$T.on; while read -r id; do [ "$(head1 "$c" "$id" "$N")" = H ] && echo "$id" >> /work/$T.on; done < /work/$T.ids
serve() { ok=0; n=0; while read -r id; do n=$((n+1)); [ "$(head1 "$c" "$id" "$N")" = H ] && ok=$((ok+1)); done < /work/$T.on; echo "$ok of $n"; }
show() { echo "  $(date -u +%T) e=$(epoch) $1: network map $(nm), healthcheck $(hc), serves $(serve)"; }
setst() { for i in 1 2 3 4 5 6; do r=$(neofs-cli control set-status --status "$1" --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" 2>&1) && break; sleep 3; done; echo "  $(date -u +%T) e=$(epoch) set-status $1: $(echo "$r" | tr '\n' ' ' | cut -c1-90)"; }
next_epoch() { E0=$(epoch); wait_epoch $((E0+1)); }
log "$T node $N ($(docker -H "ssh://root@$H" exec "nb-$N" neofs-node --version 2>/dev/null | sed -n 2p)), container $c, epoch length $(neofs-cli netmap netinfo -r "$(ep s01)" -c $CFG 2>&1 | awk '/Epoch duration/{print $3}') s, restart $D s after the command"
show "start"

echo "case A: set-status maintenance, restart before the next epoch"
next_epoch; sleep 2
setst maintenance; sleep "$D"; show "before the restart"
dk "$N" restart -t 20 "nb-$N" > /dev/null 2>&1; sleep 12; show "after the restart"
for i in 1 2 3 4; do next_epoch; sleep 8; show "epoch +$i"; done

echo "case C: node in maintenance, set-status online, restart before the next epoch"
setst maintenance; next_epoch; sleep 8; setst maintenance; next_epoch; sleep 8; show "in maintenance"
next_epoch; sleep 2
setst online; sleep "$D"; show "before the restart"
dk "$N" restart -t 20 "nb-$N" > /dev/null 2>&1; sleep 12; show "after the restart"
for i in 1 2 3 4; do next_epoch; sleep 8; show "epoch +$i"; done

echo "clean up"
setst maintenance; next_epoch; sleep 8; setst online; next_epoch; sleep 8; setst online; next_epoch; sleep 8; show "end"
neofs-cli container delete -r "$(ep s01)" -c $CFG --cid "$c" --await > /dev/null 2>&1 && echo "  container deleted"
log "$T done"
