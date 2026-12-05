# MA: a node is switched off while in maintenance ($1=mm) or while online ($1=plain).
# Group g2 (s05..s08, REP 2 on four nodes), node s07. Follows the network map and the live copies.
. /work/lib.sh
mode=$1; cid=$(cat /work/g2.t.cid); NODES="s05 s06 s07 s08"; export NODES
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s05)" -c $CFG 2>&1 | grep "$HOST_s07:" | awk "{print \$4}"); echo "${r:-absent}"; }
copies() { # label: distribution of live copies (letters H) among the objects s07 held
	state "$cid" /work/MA.on7 MA >/dev/null
	echo "  $1: netmap(s07)=$(nm) | objects by letters s05 s06 s07 s08: $(awk "{print \$2}" /work/state.MA | sort | uniq -c | awk "{printf \"%s x%s  \", \$2, \$1}")| live copies: $(awk "{n=gsub(/H/,\"H\",\$2); c[n]++} END {for (k in c) printf \"%s copies: %s objects  \", k, c[k]}" /work/state.MA)"
}
log "MA[$mode] put 24 objects via s05"
put_n "$cid" 24 s05 /work/MA.oids >/dev/null 2>&1; sleep 3
state "$cid" /work/MA.oids MA0 >/dev/null
awk "{ if (substr(\$2,3,1)==\"H\") print \$1 }" /work/state.MA0 > /work/MA.on7
log "MA[$mode] $(wc -l < /work/MA.on7) of them are on s07"; copies "start"
if [ "$mode" = mm ]; then
	neofs-cli control set-status --status maintenance --endpoint "$(ctl s07)" -c /rig/cli/s07.yml 2>&1 | tail -1
	E0=$(epoch); wait_epoch $((E0+1)); sleep 5
	log "MA[$mode] s07 in maintenance"; copies "in maintenance, node up"
fi
dk s07 stop -t 20 nb-s07 >/dev/null 2>&1; log "MA[$mode] s07 stopped"; Estop=$(epoch)
sleep 20; copies "20 s after stop"
for i in 1 2 3 4 5 6; do wait_epoch $((Estop+i)); sleep 25; copies "stop +$i epochs (e=$(epoch))"; done
dk s07 start nb-s07 >/dev/null 2>&1; log "MA[$mode] s07 started"; Est=$(epoch)
sleep 20; echo "  node says: $(neofs-cli control healthcheck --endpoint "$(ctl s07)" -c /rig/cli/s07.yml 2>&1 | tr "\n" " ")"; copies "20 s after start"
for i in 1 2 3 4; do wait_epoch $((Est+i)); sleep 25; echo "  node says: $(neofs-cli control healthcheck --endpoint "$(ctl s07)" -c /rig/cli/s07.yml 2>&1 | tr "\n" " ")"; copies "start +$i epochs (e=$(epoch))"; done
log "MA[$mode] done"
