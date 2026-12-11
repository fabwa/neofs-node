# MP4: REP 1 over s01..s04, s03 in maintenance, all nodes with items 1 to 6 of #4412.
# Objects stored during the maintenance: can they be read and deleted; do PUTs of big (split) objects succeed?
. /work/lib.sh
NODES="s01 s02 s03 s04"; export NODES
c=$(mk_container "REP 1 IN X CBF 1 SELECT 4 FROM F AS X FILTER BenchNode EQ s01 OR BenchNode EQ s02 OR BenchNode EQ s03 OR BenchNode EQ s04 AS F")
[ -n "$c" ] || { echo "container not created"; exit 1; }
sleep 5
norm() { sed -E "s/[1-9A-HJ-NP-Za-km-z]{43,44}/<id>/g" | tr "\n" " " | tr -s " " | cut -c1-170; }
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$HOST_s03:" | awk "{print \$4}"); echo "${r:-absent}"; }
sum() { sort "$1" | uniq -c | sort -rn | head -3 | sed "s/^ *//" | tr "\n" ";"; }
only3() { state "$c" "$1" "$2" >/dev/null; awk "{ if (substr(\$2,1,1)!=\"H\" && substr(\$2,2,1)!=\"H\" && substr(\$2,4,1)!=\"H\") print \$1 }" "/work/state.$2" > "/work/$2.only3"; awk "{ if (substr(\$2,1,1)==\"H\" || substr(\$2,2,1)==\"H\" || substr(\$2,4,1)==\"H\") print \$1 }" "/work/state.$2" > "/work/$2.other"; echo "$(wc -l < "/work/$2.only3") of $(wc -l < "$1") on none of s01 s02 s04"; }
reads() { ok=0; bad=0; : > /work/MP4.err
	while read -r id; do r=$(timeout 120 neofs-cli object get -r "$(ep "$2")" -c $CFG --cid "$c" --oid "$id" --file /dev/null --no-progress 2>&1); if [ $? -eq 0 ]; then ok=$((ok+1)); else bad=$((bad+1)); echo "$r" | norm >> /work/MP4.err; echo >> /work/MP4.err; fi; done < "$1"
	echo "GET through $2: $bad of $((ok+bad)) fail$( [ $bad -gt 0 ] && echo " ($(sum /work/MP4.err))")"; }
dels() { : > /work/MP4.del; while read -r id; do r=$(timeout 60 neofs-cli object delete -r "$(ep "$2")" -c $CFG --cid "$c" --oid "$id" 2>&1); echo "exit=$? $(echo "$r" | norm)" >> /work/MP4.del; done < "$1"; echo "DELETE through $2, $(wc -l < "$1") objects: $(sum /work/MP4.del)"; }
big() { n=$1; ok=0; bad=0; : > /work/MP4.berr; : > "$3"
	for i in $(seq 1 "$n"); do head -c 73400320 /dev/urandom > /work/MP4.big; r=$(timeout 300 neofs-cli object put -r "$(ep "$2")" -c $CFG --cid "$c" --file /work/MP4.big --no-progress 2>&1); rc=$?
		if [ $rc -eq 0 ]; then ok=$((ok+1)); echo "$r" | awk "/ID:/{print \$NF}" | head -1 >> "$3"; else bad=$((bad+1)); echo "exit=$rc $(echo "$r" | norm)" >> /work/MP4.berr; fi; done; rm -f /work/MP4.big
	echo "PUT of $n objects of 70 MiB through $2: $bad of $n fail$( [ $bad -gt 0 ] && echo " ($(sum /work/MP4.berr))")"; }
log "MP4 container $c (REP 1 over s01..s04); node versions: $(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | awk "/Version:/{print \$2}" | sort | uniq -c | tr "\n" " ")"
neofs-cli control set-status --status maintenance --endpoint "$(ctl s03)" -c /rig/cli/s03.yml >/dev/null 2>&1; E0=$(epoch); wait_epoch $((E0+1)); sleep 6
log "MP4 s03 in maintenance, network map says $(nm)"
echo "  PUT through s01 (container node): $(put_n "$c" 24 s01 /work/MP4.a 2>/dev/null) of 24 stored; $(only3 /work/MP4.a MP4a)"
echo "    $(reads /work/MP4.a s02)"; echo "    $(reads /work/MP4.a s05)"
head -n 3 /work/MP4a.only3 > /work/MP4.d1; tail -n +4 /work/MP4a.only3 > /work/MP4.d2; head -n 4 /work/MP4a.other > /work/MP4.d3
echo "    objects on s03 only: $(dels /work/MP4.d1 s02)"; echo "    objects on s03 only: $(dels /work/MP4.d2 s05)"; echo "    objects on another node: $(dels /work/MP4.d3 s02)"
echo "  PUT through s05 (outside node): $(put_n "$c" 24 s05 /work/MP4.b 2>/dev/null) of 24 stored; $(only3 /work/MP4.b MP4b)"
echo "    $(reads /work/MP4.b s02)"; echo "    $(reads /work/MP4.b s05)"
echo "  $(big 6 s01 /work/MP4.g1)"; [ -s /work/MP4.g1 ] && echo "    of those stored: $(reads /work/MP4.g1 s02)"
echo "  $(big 6 s05 /work/MP4.g2)"; [ -s /work/MP4.g2 ] && echo "    of those stored: $(reads /work/MP4.g2 s02)"
for i in 1 2 3 4 5 6 7 8 9 10; do neofs-cli control set-status --status online --endpoint "$(ctl s03)" -c /rig/cli/s03.yml >/dev/null 2>&1 && break; sleep 3; done
E0=$(epoch); wait_epoch $((E0+2)); sleep 6
log "MP4 s03 online again, network map says $(nm)"
grep -v -x -f /work/MP4.d3 /work/MP4.a > /work/MP4.a2
echo "    small objects stored through s01 during the maintenance, without the 4 deleted ones: $(reads /work/MP4.a2 s02)"
[ -s /work/MP4.g1 ] && echo "    big objects stored through s01 during the maintenance: $(reads /work/MP4.g1 s02)"
dk s03 stop -t 20 nb-s03 >/dev/null 2>&1; sleep 3
log "MP4 s03 stopped (docker stop), network map says $(nm)"
echo "  $(big 6 s01 /work/MP4.g3)"; [ -s /work/MP4.g3 ] && echo "    of those stored: $(reads /work/MP4.g3 s02)"
dk s03 start nb-s03 >/dev/null 2>&1; sleep 20
E0=$(epoch); wait_epoch $((E0+2)); sleep 6
log "MP4 s03 started again, network map says $(nm); netmap ONLINE=$(neofs-cli netmap snapshot -r "$(ep s07)" -c $CFG 2>&1 | grep -c ONLINE)"
neofs-cli container delete -r "$(ep s01)" -c $CFG --cid "$c" --await >/dev/null 2>&1 && echo "  container deleted"
log "MP4 done"
