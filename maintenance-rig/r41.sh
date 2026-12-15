# r41.sh NODE: a node whose maintenance the network map shows already is restarted (same binary),
# the maintenance command is repeated, later `set-status online`.
# Requests on the node: a HEAD with TTL 1 of an object it does not have: "refuses" is 1027, "serves" is 2049.
. /work/lib.sh
N=${1:-s08}; T=r41.$N
v="HOST_$N"; H=${!v}
cid=$(cat /work/g1.t.cid); oid=$(head -1 /work/MP8.absent)
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$H:" | awk "{print \$4}"); echo "${r:-absent}"; }
hc() { r=$(timeout 10 neofs-cli control healthcheck --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" 2>&1 | awk "/Network status/{print \$3}"); echo "${r:-no-answer}"; }
ask() { r=$(timeout 20 neofs-cli object head -r "$(ep $N)" -c $CFG --cid "$cid" --oid "$oid" --ttl 1 2>&1); case "$r" in *maintenance*) echo refuses;; *"not found"*) echo serves;; *) echo other;; esac; }
show() { echo "  $(date -u +%T) e=$(epoch) $1: network map $(nm), healthcheck $(hc), requests on the node: $(ask)"; }
setst() { r=$(neofs-cli control set-status --status "$1" --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" 2>&1); echo "  $(date -u +%T) e=$(epoch) set-status $1: $(echo "$r" | tr "\n" " " | cut -c1-90)"; }
next_epoch() { E0=$(epoch); wait_epoch $((E0+1)); }
log "$T node $N ($(docker -H "ssh://root@$H" exec "nb-$N" neofs-node --version 2>/dev/null | sed -n 2p))"
show "start"
setst maintenance; next_epoch; next_epoch; sleep 4; show "in maintenance, the network map shows it"
dk "$N" restart -t 20 "nb-$N" > /dev/null 2>&1; sleep 12; show "after the restart"
setst maintenance; sleep 2; show "after the command was repeated"
next_epoch; next_epoch; sleep 4; show "two epochs later"
setst online; next_epoch; next_epoch; sleep 4; show "two epochs after set-status online"
log "$T done"
