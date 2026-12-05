# MJ: the same native requests with node s03 (a) in maintenance and (b) simply stopped. Group g1 (REP 2 on s01..s04) and g1.ec (EC 2/1).
. /work/lib.sh
cid=$(cat /work/g1.t.cid); ecid=$(cat /work/g1.ec.cid); NODES="s01 s02 s03 s04"; export NODES
rq() { # cid file via tries head|get -> ok / maintenance / other
	ok=0; m=0; o=0
	while read -r id _; do for i in $(seq 1 $4); do
		if [ "$5" = get ]; then r=$(timeout 30 neofs-cli object get -r "$(ep $3)" -c $CFG --cid "$1" --oid "$id" --file /work/rq.tmp --no-progress 2>&1; rm -f /work/rq.tmp); else r=$(timeout 20 neofs-cli object head -r "$(ep $3)" -c $CFG --cid "$1" --oid "$id" 2>&1); fi
		case "$r" in *maintenance*) m=$((m+1));; *"ID: "*|*saved*|*uccess*) ok=$((ok+1));; *) o=$((o+1));; esac
	done; done < "$2"
	echo "$ok ok, $m maintenance, $o other"
}
srch() { e=0; inc=0; okc=0; for i in 1 2 3 4 5 6 7 8; do r=$(timeout 30 neofs-cli object search -r "$(ep $2)" -c $CFG --cid "$1" --filters "mtest EQ none" 2>&1); case "$r" in *maintenance*) e=$((e+1));; *incomplete*) inc=$((inc+1));; *Found*) okc=$((okc+1));; *) e=$((e+1));; esac; done; echo "$okc complete, $inc flagged incomplete, $e failed"; }
measure() { # label
	echo "  [$1] REP 2, $(wc -l < /work/MJ.on3) objects s03 holds: HEAD x4 through s05 (outside): $(rq $cid /work/MJ.on3 s05 4 head) | GET x2 through s05: $(rq $cid /work/MJ.on3 s05 2 get)"
	echo "  [$1] REP 2, the $(wc -l < /work/MJ.first3) of them that a container node without a copy has to fetch (HEAD x2 through each non-holder): $(while read -r id l; do for n in s01 s02 s04; do i=$(echo "s01 s02 s03 s04" | tr " " "\n" | grep -n "^$n$" | cut -d: -f1); [ "$(echo $l | cut -c$i)" = "-" ] && echo "$id $n"; done; done < /work/MJ.first3 > /work/MJ.pairs; ok=0; m=0; o=0; while read -r id n; do for t in 1 2; do r=$(timeout 20 neofs-cli object head -r "$(ep $n)" -c $CFG --cid "$cid" --oid "$id" 2>&1); case "$r" in *maintenance*) m=$((m+1));; *"ID: "*) ok=$((ok+1));; *) o=$((o+1));; esac; done; done < /work/MJ.pairs; echo "$ok ok, $m maintenance, $o other")"
	echo "  [$1] EC 2/1, $(wc -l < /work/MJ.ec) objects: GET x2 through s01 (container node): $(rq $ecid /work/MJ.ec s01 2 get) | GET x2 through s05: $(rq $ecid /work/MJ.ec s05 2 get) | HEAD x2 through s05: $(rq $ecid /work/MJ.ec s05 2 head)"
	echo "  [$1] search x8 through s05: REP container: $(srch $cid s05) | through s01: $(srch $cid s01)"
	head -$2 /work/MJ.del.$3 > /work/MJ.delnow; echo "  [$1] DELETE of $(wc -l < /work/MJ.delnow) objects s03 holds, through s01: $(del_n "$cid" /work/MJ.delnow s01 /work/MJ.delout.$3) | PUT x10 through s01: $(put_n "$cid" 10 s01 /work/MJ.p1 2>/dev/null) acknowledged, through s05: $(put_n "$cid" 10 s05 /work/MJ.p2 2>/dev/null) acknowledged"
}
log "MJ put: $(put_n "$cid" 90 s01 /work/MJ.rep 2>/dev/null) REP objects, $(put_n "$ecid" 16 s01 /work/MJ.ec 2>/dev/null) EC objects"; sleep 3
state "$cid" /work/MJ.rep MJ0 >/dev/null
awk "{ if (substr(\$2,3,1)==\"H\") print \$1, \$2 }" /work/state.MJ0 > /work/MJ.all3
head -12 /work/MJ.all3 > /work/MJ.on3; sed -n 13,22p /work/MJ.all3 > /work/MJ.first3
sed -n 23,38p /work/MJ.all3 | cut -d" " -f1 > /work/MJ.del.a; sed -n 39,54p /work/MJ.all3 | cut -d" " -f1 > /work/MJ.del.b; sed -n 55,70p /work/MJ.all3 | cut -d" " -f1 > /work/MJ.del.c
log "MJ $(wc -l < /work/MJ.all3) of the REP objects are on s03"
measure "all online" 16 a
neofs-cli control set-status --status maintenance --endpoint "$(ctl s03)" -c /rig/cli/s03.yml >/dev/null 2>&1; E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "MJ s03 in maintenance (network map shows it)"; measure "maintenance" 16 b
neofs-cli control set-status --status online --endpoint "$(ctl s03)" -c /rig/cli/s03.yml >/dev/null 2>&1; E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "MJ s03 online again"
dk s03 stop -t 20 nb-s03 >/dev/null 2>&1; sleep 45
log "MJ s03 stopped 45 s ago (network map still says ONLINE)"; measure "stopped" 16 c
dk s03 start nb-s03 >/dev/null 2>&1; E0=$(epoch); wait_epoch $((E0+1)); sleep 5; log "MJ s03 started again"
