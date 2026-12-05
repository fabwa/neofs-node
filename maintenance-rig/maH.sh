# MH: node s03 switched off, in maintenance ($1=mm) or plainly ($1=plain): what the other nodes do with
# REP 2 objects and with EC 2/1 parts it held. Group g1 (policer pass there is minutes, not hours).
. /work/lib.sh
mode=$1; cid=$(cat /work/g1.t.cid); ecid=$(cat /work/g1.ec.cid); NODES="s01 s02 s03 s04"; export NODES
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$HOST_s03:" | awk "{print \$4}"); echo "${r:-absent}"; }
cnt() { # cid file label -> number of objects whose copies/parts on the OTHER nodes (s01 s02 s04) are 1, 2, 3
	state "$1" "$2" "$3" >/dev/null; awk "{s=substr(\$2,1,2) substr(\$2,4,1); n=gsub(/H/,\"H\",s); c[n]++} END {printf \"1:%d 2:%d 3:%d\", c[1], c[2], c[3]}" /work/state.$3; }
log "MH[$mode] put $(put_n "$cid" 40 s01 /work/MH.rep 2>/dev/null) REP 2 and $(put_n "$ecid" 40 s01 /work/MH.ec 2>/dev/null) EC 2/1 objects"; sleep 3
state "$cid" /work/MH.rep MHr0 >/dev/null; awk "{ if (substr(\$2,3,1)==\"H\") print \$1 }" /work/state.MHr0 > /work/MH.rep3
state "$ecid" /work/MH.ec MHe0 >/dev/null; awk "{ if (substr(\$2,3,1)==\"H\") print \$1 }" /work/state.MHe0 > /work/MH.ec3
log "MH[$mode] on s03: $(wc -l < /work/MH.rep3) REP objects, $(wc -l < /work/MH.ec3) EC objects; on the other nodes (count of objects by number of copies/parts): REP $(cnt $cid /work/MH.rep3 MHr) | EC $(cnt $ecid /work/MH.ec3 MHe)"
if [ "$mode" = mm ]; then neofs-cli control set-status --status maintenance --endpoint "$(ctl s03)" -c /rig/cli/s03.yml >/dev/null 2>&1; E0=$(epoch); wait_epoch $((E0+1)); sleep 5; log "MH[$mode] s03 in maintenance, still up: REP $(cnt $cid /work/MH.rep3 MHr) | EC $(cnt $ecid /work/MH.ec3 MHe)"; fi
dk s03 stop -t 20 nb-s03 >/dev/null 2>&1; Es=$(epoch); log "MH[$mode] s03 stopped"
for i in 1 2 3 4 5 6 7 8; do wait_epoch $((Es+i)); sleep 30; echo "  stop +$i epochs (e=$(epoch)) netmap(s03)=$(nm): REP $(cnt $cid /work/MH.rep3 MHr) | EC $(cnt $ecid /work/MH.ec3 MHe)"; done
dk s03 start nb-s03 >/dev/null 2>&1; Es=$(epoch); log "MH[$mode] s03 started"
for i in 1 2 3; do wait_epoch $((Es+i)); sleep 20; state "$cid" /work/MH.rep3 MHr9 >/dev/null; state "$ecid" /work/MH.ec3 MHe9 >/dev/null
	echo "  start +$i epochs netmap(s03)=$(nm): REP letters $(awk "{print \$2}" /work/state.MHr9 | sort | uniq -c | awk "{printf \"%s x%s  \", \$2, \$1}")| EC letters $(awk "{print \$2}" /work/state.MHe9 | sort | uniq -c | awk "{printf \"%s x%s  \", \$2, \$1}")"; done
log "MH[$mode] done"
