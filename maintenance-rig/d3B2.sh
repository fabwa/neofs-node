# d3B2.sh NODE [DELAY]
# As case A of d3B.sh (`set-status maintenance`, then a restart of the node before the next epoch),
# with the node's CANDIDATE record in the Netmap contract read before and after
# (`neofs-adm fschain netmap-candidates`), to show what undoes the command.
. /work/lib.sh
N=${1:-s06}; D=${2:-8}; T=d3B2.$N
v="HOST_$N"; H=${!v}
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$H:" | awk '{print $4}'); echo "${r:-absent}"; }
cand() { r=$(neofs-adm fschain netmap-candidates -c /rig/adm.yml 2>&1 | grep "$H:" | awk '{print $4, $5, $6, $7}'); echo "${r:-absent}"; }
hc() { r=$(timeout 10 neofs-cli control healthcheck --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" 2>&1 | awk '/Network status/{print $3}'); echo "${r:-no-answer}"; }
ni() { r=$(timeout 10 neofs-cli netmap nodeinfo -r "$(ep "$N")" -c $CFG 2>&1 | awk '/state:/{print $2}'); echo "${r:-no-answer}"; }
show() { echo "  $(date -u +%T) e=$(epoch) $1: candidate record $(cand) | network map $(nm) | node: healthcheck $(hc), netmap nodeinfo $(ni)"; }
next_epoch() { E0=$(epoch); wait_epoch $((E0+1)); }
log "$T node $N ($(docker -H "ssh://root@$H" exec "nb-$N" neofs-node --version 2>/dev/null | sed -n 2p)), restart $D s after the command"
for round in 1 2; do
	next_epoch; sleep 2
	show "round $round, before"
	r=$(neofs-cli control set-status --status maintenance --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" 2>&1 | tr '\n' ' ')
	echo "  $(date -u +%T) e=$(epoch) set-status maintenance: $r"
	for i in $(seq 1 "$D"); do sleep 1; c=$(cand); case "$c" in MAINTENANCE*) break;; esac; done
	show "after the command"
	t0=$(date -u +%Y-%m-%dT%H:%M:%S)
	dk "$N" restart -t 20 "nb-$N" > /dev/null 2>&1
	for i in 1 2 3 4 5 6 7 8; do sleep 2; c2=$(cand); case "$c2" in ONLINE*) break;; esac; done
	show "after the restart"
	echo "    node log after the restart: $(dk "$N" logs --since "$t0" "nb-$N" 2>&1 | grep -E 'network map contains this node, sending heartbeat|bootstrapping node' | head -2 | sed -E 's/^[^ ]+ +//' | cut -c1-160 | tr '\n' ';')"
	for i in 1 2; do next_epoch; sleep 8; show "epoch +$i"; done
done
echo "control: the same command, restart only after the network map shows MAINTENANCE"
next_epoch; sleep 2
neofs-cli control set-status --status maintenance --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" > /dev/null 2>&1
next_epoch; sleep 8; show "after the command and one epoch change"
dk "$N" restart -t 20 "nb-$N" > /dev/null 2>&1; sleep 14; show "after the restart"
for i in 1 2; do next_epoch; sleep 8; show "epoch +$i"; done
echo "clean up"
for s in maintenance online online; do neofs-cli control set-status --status $s --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" > /dev/null 2>&1; next_epoch; sleep 8; done
show "end"
log "$T done"
