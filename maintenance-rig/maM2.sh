# MM2: DELETE of objects s03 holds through a container node (s01), with s03 in maintenance and with s03 stopped; full client output.
. /work/lib.sh
cid=$(cat /work/g1.t.cid); NODES="s01 s02 s03 s04"; export NODES
norm() { sed -E "s/[1-9A-HJ-NP-Za-km-z]{43,44}/<id>/g" | tr "\n" " " | tr -s " " | cut -c1-260; }
dels() { while read -r id; do r=$(neofs-cli object delete -r "$(ep $2)" -c $CFG --cid "$cid" --oid "$id" 2>&1); echo "exit=$? $(echo "$r" | norm)"; done < "$1" | sort | uniq -c | sed "s/^/      /"; }
log "MM2 put $(put_n "$cid" 80 s01 /work/MM2.oids 2>/dev/null) objects"; sleep 3
state "$cid" /work/MM2.oids MM20 >/dev/null; awk "{ if (substr(\$2,3,1)==\"H\") print \$1 }" /work/state.MM20 > /work/MM2.on3
sed -n 1,12p /work/MM2.on3 > /work/MM2.a; sed -n 13,24p /work/MM2.on3 > /work/MM2.b
neofs-cli control set-status --status maintenance --endpoint "$(ctl s03)" -c /rig/cli/s03.yml >/dev/null 2>&1; E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "MM2 s03 in maintenance (network map shows it): DELETE of $(wc -l < /work/MM2.a) objects s03 holds, through s01 (container node); what the client printed:"; dels /work/MM2.a s01
neofs-cli control set-status --status online --endpoint "$(ctl s03)" -c /rig/cli/s03.yml >/dev/null 2>&1; E0=$(epoch); wait_epoch $((E0+1)); sleep 5
dk s03 stop -t 20 nb-s03 >/dev/null 2>&1; sleep 45
log "MM2 s03 stopped 45 s ago: DELETE of $(wc -l < /work/MM2.b) objects s03 holds, through s01; what the client printed:"; dels /work/MM2.b s01
dk s03 start nb-s03 >/dev/null 2>&1; E0=$(epoch); wait_epoch $((E0+1)); sleep 5; log "MM2 s03 started again"
