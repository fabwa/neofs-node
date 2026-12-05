# MF: set-status offline, then online again without a restart (node s08). Does the node stay in the network map?
. /work/lib.sh
N=s08
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s05)" -c $CFG 2>&1 | grep "$(eval echo \$HOST_$N):" | awk "{print \$4}"); echo "${r:-absent}"; }
hc() { neofs-cli control healthcheck --endpoint "$(ctl $N)" -c /rig/cli/$N.yml 2>&1 | head -1 | sed "s/Network status: //"; }
st() { neofs-cli control set-status --status $1 --endpoint "$(ctl $N)" -c /rig/cli/$N.yml 2>&1 | tail -1; }
log "MF start: netmap=$(nm) node=$(hc)"
echo "  set-status offline: $(st offline)"; E0=$(epoch); wait_epoch $((E0+2)); sleep 5
log "MF two epochs later: netmap=$(nm) node=$(hc)"
echo "  set-status online: $(st online)"; E0=$(epoch)
for i in 1 2 3 4 5 6 7; do wait_epoch $((E0+i)); sleep 8; echo "  online +$i epochs (e=$(epoch)): netmap=$(nm) node=$(hc)"; done
echo "  set-status online once more: $(st online)"; E0=$(epoch); wait_epoch $((E0+2)); sleep 8; log "MF two epochs later: netmap=$(nm) node=$(hc)"
dk $N restart -t 20 nb-$N >/dev/null 2>&1; E0=$(epoch); wait_epoch $((E0+2)); sleep 8; log "MF after a restart: netmap=$(nm) node=$(hc)"
