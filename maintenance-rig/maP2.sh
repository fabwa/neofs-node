# MP2: REP 1 over s01..s04. Objects stored while s03 is in maintenance (through a container node, through an outside node)
# and while s03 is stopped: where is the copy, and can the object be read?
. /work/lib.sh
NODES="s01 s02 s03 s04"; export NODES
c=$(mk_container "REP 1 IN X CBF 1 SELECT 4 FROM F AS X FILTER BenchNode EQ s01 OR BenchNode EQ s02 OR BenchNode EQ s03 OR BenchNode EQ s04 AS F")
[ -n "$c" ] || { echo "container not created"; exit 1; }
echo "$c" > /work/MP2.cid; sleep 5
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$HOST_s03:" | awk "{print \$4}"); echo "${r:-absent}"; }
# objects of file $1 that none of s01 s02 s04 holds (asked on each node itself)
only3() { state "$c" "$1" "$2" >/dev/null; awk "{ if (substr(\$2,1,1)!=\"H\" && substr(\$2,2,1)!=\"H\" && substr(\$2,4,1)!=\"H\") print \$1 }" "/work/state.$2" > "/work/$2.only3"; echo "$(wc -l < "/work/$2.only3") of $(wc -l < "$1") on none of s01 s02 s04"; }
reads() { # idfile via
	ok=0; bad=0; : > /work/MP2.err
	while read -r id; do r=$(timeout 20 neofs-cli object get -r "$(ep "$2")" -c $CFG --cid "$c" --oid "$id" --file /dev/null --no-progress 2>&1); if [ $? -eq 0 ]; then ok=$((ok+1)); else bad=$((bad+1)); echo "$r" | tr "\n" " " | sed -E "s/[1-9A-HJ-NP-Za-km-z]{43,44}/<id>/g" | cut -c1-120 >> /work/MP2.err; echo >> /work/MP2.err; fi; done < "$1"
	echo "GET through $2: $bad of $((ok+bad)) fail$( [ $bad -gt 0 ] && echo " ($(sort /work/MP2.err | uniq -c | sort -rn | head -2 | tr "\n" ";" | tr -s " "))")"
}
log "MP2 container $c (REP 1 over s01..s04)"
neofs-cli control set-status --status maintenance --endpoint "$(ctl s03)" -c /rig/cli/s03.yml >/dev/null 2>&1; E0=$(epoch); wait_epoch $((E0+1)); sleep 6
log "MP2 s03 in maintenance, network map says $(nm)"
echo "  PUT through s01 (container node): $(put_n "$c" 24 s01 /work/MP2.a 2>/dev/null) of 24 stored; $(only3 /work/MP2.a MP2a)"
echo "    $(reads /work/MP2.a s02)"; echo "    $(reads /work/MP2.a s05)"
echo "  PUT through s05 (outside node): $(put_n "$c" 24 s05 /work/MP2.b 2>/dev/null) of 24 stored; $(only3 /work/MP2.b MP2b)"
echo "    $(reads /work/MP2.b s02)"; echo "    $(reads /work/MP2.b s05)"
for i in 1 2 3 4 5 6 7 8 9 10; do neofs-cli control set-status --status online --endpoint "$(ctl s03)" -c /rig/cli/s03.yml >/dev/null 2>&1 && break; sleep 3; done
E0=$(epoch); wait_epoch $((E0+2)); sleep 6
log "MP2 s03 online again, network map says $(nm)"
echo "    objects stored through s01 during the maintenance: $(reads /work/MP2.a s02)"
dk s03 stop -t 20 nb-s03 >/dev/null 2>&1; sleep 3
log "MP2 s03 stopped (docker stop), network map says $(nm)"
echo "  PUT through s01 (container node): $(put_n "$c" 24 s01 /work/MP2.c 2>/dev/null) of 24 stored; $(only3 /work/MP2.c MP2c)"
echo "    $(reads /work/MP2.c s02)"; echo "    $(reads /work/MP2.c s05)"
dk s03 start nb-s03 >/dev/null 2>&1; sleep 20
E0=$(epoch); wait_epoch $((E0+2)); sleep 6
log "MP2 s03 started again, network map says $(nm); netmap ONLINE=$(neofs-cli netmap snapshot -r "$(ep s07)" -c $CFG 2>&1 | grep -c ONLINE)"
neofs-cli container delete -r "$(ep s01)" -c $CFG --cid "$c" --await >/dev/null 2>&1 && echo "  container deleted"
log "MP2 done"
