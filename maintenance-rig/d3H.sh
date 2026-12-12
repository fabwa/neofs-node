# d3H.sh NODE
# A command that is taken back before the network map changed:
#   case 1: ONLINE node, `set-status offline`, 4 s later `set-status online`
#   case 2: node in maintenance (shown by the network map), `set-status offline`, 4 s later `set-status maintenance`
# Shown per epoch: the node's candidate record, its state in the network map, its healthcheck.
. /work/lib.sh
N=${1:-s06}; T=d3H.$N
v="HOST_$N"; H=${!v}
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$H:" | awk '{print $4}'); echo "${r:-absent}"; }
cand() { r=$(neofs-adm fschain netmap-candidates -c /rig/adm.yml 2>&1 | grep "$H:" | awk '{print $4, $5, $6, $7}'); echo "${r:-absent}"; }
hc() { r=$(timeout 10 neofs-cli control healthcheck --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" 2>&1 | awk '/Network status/{print $3}'); echo "${r:-no-answer}"; }
show() { echo "  $(date -u +%T) e=$(epoch) $1: candidate record $(cand) | network map $(nm) | healthcheck $(hc)"; }
setst() { r=$(neofs-cli control set-status --status "$1" --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" 2>&1 | tr '\n' ' '); echo "  $(date -u +%T) e=$(epoch) set-status $1: $r"; }
next_epoch() { E0=$(epoch); wait_epoch $((E0+1)); }
log "$T node $N, epoch length $(neofs-cli netmap netinfo -r "$(ep s01)" -c $CFG 2>&1 | awk '/Epoch duration/{print $3}') s"
echo "case 1: online -> offline -> online, 4 s apart"
next_epoch; sleep 2; show "before"
setst offline; sleep 4; setst online; sleep 3; show "after both commands"
for i in 1 2 3 4 5 6; do next_epoch; sleep 6; show "epoch +$i"; done
setst online; next_epoch; sleep 6; next_epoch; sleep 6; show "after one more set-status online and two epochs"
echo "case 2: maintenance -> offline -> maintenance, 4 s apart"
setst maintenance; next_epoch; sleep 6; show "in maintenance"
next_epoch; sleep 2
setst offline; sleep 4; setst maintenance; sleep 3; show "after both commands"
for i in 1 2 3 4 5 6; do next_epoch; sleep 6; show "epoch +$i"; done
echo "clean up"
for s in online maintenance online online; do setst $s; next_epoch; sleep 6; done
show "end"
log "$T done"
