# MO: three precision checks with s03 in maintenance: (a) what the CLI reports for deletes through an outside node,
# (b) copies on s03 for PUTs through a container node vs an outside node, (c) PUT into a container WITHOUT reserve nodes.
. /work/lib.sh
cid=$(cat /work/g1.t.cid); NODES="s01 s02 s03 s04"; export NODES
norm() { sed -E "s/[1-9A-HJ-NP-Za-km-z]{43,44}/<id>/g" | tr "\n" " " | tr -s " " | cut -c1-230; }
c2=$(mk_container "REP 2 IN X CBF 1 SELECT 2 FROM F AS X FILTER BenchNode EQ s03 OR BenchNode EQ s04 AS F"); sleep 5
log "MO container without reserve nodes (REP 2 over exactly s03 and s04): $c2; nodes: $(neofs-cli container nodes -r "$(ep s01)" -c $CFG --cid "$c2" 2>&1 | grep -o "BenchNode: s0[0-9]" | sort -u | tr "\n" " ")"
putraw() { # cid via n -> distinct normalized outcomes with counts
	for i in $(seq 1 $3); do head -c 2048 /dev/urandom > /work/o.tmp; r=$(neofs-cli object put -r "$(ep $2)" -c $CFG --cid "$1" --file /work/o.tmp --no-progress 2>&1); echo "exit=$? $(echo "$r" | tail -2 | norm)"; done | sort | uniq -c | sed "s/^/      /"; }
echo "  all online, PUT x4 into it through s04 (container node):"; putraw $c2 s04 4; echo "  all online, PUT x4 through s05 (outside):"; putraw $c2 s05 4
put_n "$cid" 44 s01 /work/MO.pre >/dev/null 2>&1; sleep 3; state "$cid" /work/MO.pre MO0 >/dev/null
awk "{ if (substr(\$2,3,1)==\"H\") print \$1 }" /work/state.MO0 | head -16 > /work/MO.del
neofs-cli control set-status --status maintenance --endpoint "$(ctl s03)" -c /rig/cli/s03.yml >/dev/null 2>&1; E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "MO s03 in maintenance (network map shows it)"
echo "  (c) PUT x6 into the container without reserve nodes, through s04 (container node):"; putraw $c2 s04 6; echo "  (c) PUT x6 through s05 (outside):"; putraw $c2 s05 6
put_n "$cid" 12 s01 /work/MO.pa >/dev/null 2>&1; put_n "$cid" 12 s05 /work/MO.pb >/dev/null 2>&1
echo "  (a) DELETE of $(wc -l < /work/MO.del) objects s03 holds, through s05 (outside); what the CLI printed:"
while read -r id; do r=$(neofs-cli object delete -r "$(ep s05)" -c $CFG --cid "$cid" --oid "$id" 2>&1); echo "exit=$? $(echo "$r" | norm)"; done < /work/MO.del | sort | uniq -c | sed "s/^/      /"
state "$cid" /work/MO.del MOd >/dev/null; echo "  tombstones right after (letters s01 s02 s03 s04): $(awk "{print \$2}" /work/state.MOd | sort | uniq -c | awk "{printf \"%s x%s  \", \$2, \$1}")"
neofs-cli control set-status --status online --endpoint "$(ctl s03)" -c /rig/cli/s03.yml >/dev/null 2>&1; sleep 5
state "$cid" /work/MO.pa MOa >/dev/null; state "$cid" /work/MO.pb MOb >/dev/null
log "MO s03 online again. (b) objects written during the maintenance that have a copy on s03: through a container node $(awk "{ if (substr(\$2,3,1)==\"H\") n++ } END {print n+0}" /work/state.MOa) of $(wc -l < /work/MO.pa) ($(awk "{print \$2}" /work/state.MOa | sort | uniq -c | awk "{printf \"%s x%s  \", \$2, \$1}")); through an outside node $(awk "{ if (substr(\$2,3,1)==\"H\") n++ } END {print n+0}" /work/state.MOb) of $(wc -l < /work/MO.pb) ($(awk "{print \$2}" /work/state.MOb | sort | uniq -c | awk "{printf \"%s x%s  \", \$2, \$1}"))"
E0=$(epoch); wait_epoch $((E0+1)); sleep 5; log "MO done"
