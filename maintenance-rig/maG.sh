# MG: set-status online sent shortly before an epoch change (node s06). Does the node end up online?
. /work/lib.sh
N=s06
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s05)" -c $CFG 2>&1 | grep "$(eval echo \$HOST_$N):" | awk "{print \$4}"); echo "${r:-absent}"; }
hc() { neofs-cli control healthcheck --endpoint "$(ctl $N)" -c /rig/cli/$N.yml 2>&1 | head -1 | sed "s/Network status: //"; }
st() { neofs-cli control set-status --status $1 --endpoint "$(ctl $N)" -c /rig/cli/$N.yml 2>&1 | tail -1; }
tick() { e=$(epoch); while [ "$(epoch)" = "$e" ]; do sleep 0.3; done; }
for off in ${@:-30 56 58 59}; do
	st maintenance >/dev/null; E0=$(epoch); wait_epoch $((E0+1)); sleep 4
	a="in maintenance: netmap=$(nm) node=$(hc)"
	tick; sleep $off; st online >/dev/null; E1=$(epoch)
	wait_epoch $((E1+1)); sleep 10; b="+1: netmap=$(nm) node=$(hc)"
	wait_epoch $((E1+2)); sleep 10; c="+2: netmap=$(nm) node=$(hc)"
	wait_epoch $((E1+3)); sleep 10; d="+3: netmap=$(nm) node=$(hc)"
	log "MG online sent ${off}s after an epoch change | $a | $b | $c | $d"
	if [ "$(nm)" != ONLINE ]; then echo "  stuck; set-status online again: $(st online)"; E1=$(epoch); wait_epoch $((E1+2)); sleep 8; echo "  two epochs later: netmap=$(nm) node=$(hc)"; if [ "$(nm)" != ONLINE ]; then dk $N restart -t 20 nb-$N >/dev/null 2>&1; E1=$(epoch); wait_epoch $((E1+2)); sleep 8; echo "  after a restart: netmap=$(nm) node=$(hc)"; fi; fi
done
