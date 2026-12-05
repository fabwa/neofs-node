# MM: DELETE of objects s03 holds, through a container node (s01) and an outside node (s05), with s03 in maintenance and with s03 stopped.
. /work/lib.sh
cid=$(cat /work/g1.t.cid); NODES="s01 s02 s03 s04"; export NODES
log "MM put $(put_n "$cid" 110 s01 /work/MM.oids 2>/dev/null) objects"; sleep 3
state "$cid" /work/MM.oids MM0 >/dev/null; awk "{ if (substr(\$2,3,1)==\"H\") print \$1 }" /work/state.MM0 > /work/MM.on3
log "MM $(wc -l < /work/MM.on3) of them are on s03"
sed -n 1,10p /work/MM.on3 > /work/MM.a1; sed -n 11,20p /work/MM.on3 > /work/MM.a5; sed -n 21,30p /work/MM.on3 > /work/MM.b1; sed -n 31,40p /work/MM.on3 > /work/MM.b5
neofs-cli control set-status --status maintenance --endpoint "$(ctl s03)" -c /rig/cli/s03.yml >/dev/null 2>&1; E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "MM s03 in maintenance: DELETE of $(wc -l < /work/MM.a1) through s01: $(del_n "$cid" /work/MM.a1 s01 /work/MM.a1o) | DELETE of $(wc -l < /work/MM.a5) through s05 (outside): $(del_n "$cid" /work/MM.a5 s05 /work/MM.a5o)"
echo "  errors: $(grep -h " ERR" /work/MM.a1o /work/MM.a5o | cut -d" " -f3- | cut -c1-110 | sort | uniq -c | tr "\n" ";")"
neofs-cli control set-status --status online --endpoint "$(ctl s03)" -c /rig/cli/s03.yml >/dev/null 2>&1; E0=$(epoch); wait_epoch $((E0+1)); sleep 5
dk s03 stop -t 20 nb-s03 >/dev/null 2>&1; sleep 45
log "MM s03 stopped 45 s ago: DELETE of $(wc -l < /work/MM.b1) through s01: $(del_n "$cid" /work/MM.b1 s01 /work/MM.b1o) | DELETE of $(wc -l < /work/MM.b5) through s05 (outside): $(del_n "$cid" /work/MM.b5 s05 /work/MM.b5o)"
echo "  errors: $(grep -h " ERR" /work/MM.b1o /work/MM.b5o | cut -d" " -f3- | cut -c1-110 | sort | uniq -c | tr "\n" ";")"
dk s03 start nb-s03 >/dev/null 2>&1; E0=$(epoch); wait_epoch $((E0+1)); sleep 5; log "MM s03 started again"
