# MK: node s03 restarted while in maintenance, with the same binary and with a binary of another version.
. /work/lib.sh
cid=$(cat /work/g1.t.cid); NODES="s01 s02 s03 s04"; export NODES
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$HOST_s03:" | awk "{print \$4}"); echo "${r:-absent}"; }
ver() { neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -A12 "$HOST_s03:" | awk "/Version:/{print \$2; exit}"; }
hc() { neofs-cli control healthcheck --endpoint "$(ctl s03)" -c /rig/cli/s03.yml 2>&1 | head -1 | sed "s/Network status: //"; }
direct() { ok=0; m=0; o=0; while read -r id; do case "$(head1 "$cid" "$id" s03)" in H) ok=$((ok+1));; M) m=$((m+1));; *) o=$((o+1));; esac; done < /work/MK.on3; echo "served=$ok refused(1027)=$m other=$o"; }
line() { echo "  $1: network map says $(nm) (version there: $(ver)); node says $(hc); $(wc -l < /work/MK.on3) objects asked on the node itself: $(direct)"; }
st() { neofs-cli control set-status --status $1 --endpoint "$(ctl s03)" -c /rig/cli/s03.yml >/dev/null 2>&1; E0=$(epoch); wait_epoch $((E0+1)); sleep 6; }
case "$1" in
 prep) put_n "$cid" 20 s01 /work/MK.oids >/dev/null 2>&1; sleep 3; state "$cid" /work/MK.oids MK0 >/dev/null; awk "{ if (substr(\$2,3,1)==\"H\") print \$1 }" /work/state.MK0 | head -6 > /work/MK.on3; log "MK start"; line "online";;
 maint) st maintenance; log "MK set-status maintenance, one epoch later"; line "in maintenance";;
 online) st online; log "MK set-status online, one epoch later"; line "online";;
 show) sleep 12; log "MK $2"; line "20 s after the restart"; for i in $(seq 1 $3); do E0=$(epoch); wait_epoch $((E0+1)); sleep 6; line "+$i epoch(s)"; done;;
esac
