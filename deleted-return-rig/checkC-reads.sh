. /work/lib.sh
cid=$(cat /work/g1.t.cid)
grep " ERR" /work/C.del | cut -d" " -f1 > /work/C.kept   # the 7 objects whose delete was refused: still stored, first node s03
viewall() { for n in s01 s02 s04; do ok=0; m=0; other=0; while read -r o; do r=$(timeout 20 neofs-cli object head -r "$(ep $n)" -c $CFG --cid "$cid" --oid "$o" 2>&1); case "$r" in *"ID: "*) ok=$((ok+1));; *maintenance*) m=$((m+1));; *) other=$((other+1));; esac; done < /work/C.kept; echo "  HEAD via $n: ok=$ok under-maintenance=$m other=$other"; done; }
log "before: all nodes online"; viewall
neofs-cli control set-status --status maintenance --endpoint "$(ctl s03)" -c /rig/cli/s03.yml 2>&1 | tail -1
E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "s03 in maintenance"; viewall
o=$(head -1 /work/C.kept); log "GET of one of them via s02:"; timeout 20 neofs-cli object get -r "$(ep s02)" -c $CFG --cid "$cid" --oid "$o" --file /work/c3.tmp --no-progress 2>&1 | tail -1 | cut -c1-200
neofs-cli control set-status --status online --endpoint "$(ctl s03)" -c /rig/cli/s03.yml 2>&1 | tail -1
E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "s03 online again"; viewall
neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -c "ONLINE"
