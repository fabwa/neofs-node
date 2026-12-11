# MP1: node s03 restarted while in maintenance (same binary); then the maintenance command is repeated.
. /work/lib.sh
cid=$(cat /work/g1.t.cid); NODES="s01 s02 s03 s04"; export NODES
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$HOST_s03:" | awk "{print \$4}"); echo "${r:-absent}"; }
hc() { neofs-cli control healthcheck --endpoint "$(ctl s03)" -c /rig/cli/s03.yml 2>&1 | head -1 | sed "s/Network status: //"; }
direct() { ok=0; m=0; o=0; while read -r id; do case "$(head1 "$cid" "$id" s03)" in H) ok=$((ok+1));; M) m=$((m+1));; *) o=$((o+1));; esac; done < /work/MP1.on3; echo "served=$ok refused(1027)=$m other=$o"; }
line() { echo "  $1: network map says $(nm); node says $(hc); $(wc -l < /work/MP1.on3) objects asked on the node itself: $(direct)"; }
cmd() { r=$(neofs-cli control set-status --status $1 --endpoint "$(ctl s03)" -c /rig/cli/s03.yml 2>&1); echo "exit=$? $(echo "$r" | tr "\n" " " | cut -c1-160)"; }
put_n "$cid" 20 s01 /work/MP1.oids >/dev/null 2>&1; sleep 3; state "$cid" /work/MP1.oids MP1a >/dev/null
awk "{ if (substr(\$2,3,1)==\"H\") print \$1 }" /work/state.MP1a | head -6 > /work/MP1.on3
log "MP1 start"; line "online"
echo "  set-status maintenance: $(cmd maintenance)"; E0=$(epoch); wait_epoch $((E0+1)); sleep 6; line "one epoch later"
dk s03 restart -t 20 nb-s03 >/dev/null 2>&1; sleep 20; log "MP1 node restarted (same binary)"; line "20 s after the restart"
echo "  set-status maintenance again: $(cmd maintenance)"; sleep 4; line "right after the repeated command"
E0=$(epoch); wait_epoch $((E0+2)); sleep 6; line "two epochs later"
echo "  set-status online: $(cmd online)"; E0=$(epoch); wait_epoch $((E0+2)); sleep 6; line "two epochs later"
log "MP1 done"
