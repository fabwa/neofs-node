. /work/lib.sh
cid=$(cat /work/g1.t.cid)
NODES="s03"
st() { neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -E "^.Node|BenchNode" | paste - - | grep "BenchNode: s03" | grep -o "ONLINE\|MAINTENANCE\|OFFLINE"; }
direct() { ok=0; m=0; o2=0; while read -r o; do case "$(head1 "$cid" "$o" s03)" in H) ok=$((ok+1));; M) m=$((m+1));; *) o2=$((o2+1));; esac; done < /work/C.kept; echo "  HEAD with TTL 1 on s03 itself: served=$ok under-maintenance=$m other=$o2"; }
log "s03 online ($(st))"; direct
neofs-cli control set-status --status maintenance --endpoint "$(ctl s03)" -c /rig/cli/s03.yml 2>&1 | tail -1
E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "s03 in maintenance, network map says $(st)"; direct
log "restart the node process"
dk s03 restart -t 20 nb-s03 >/dev/null
for i in $(seq 1 60); do neofs-cli control healthcheck --endpoint "$(ctl s03)" -c /rig/cli/s03.yml 2>/dev/null | grep -q "Health status: READY" && break; sleep 2; done
sleep 5
log "after restart, network map says $(st); node says: $(neofs-cli control healthcheck --endpoint "$(ctl s03)" -c /rig/cli/s03.yml 2>&1 | tr "\n" " ")"; direct
E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "one epoch later, network map says $(st)"; direct
neofs-cli control set-status --status online --endpoint "$(ctl s03)" -c /rig/cli/s03.yml 2>&1 | tail -1
E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "set online again, network map says $(st)"; direct
