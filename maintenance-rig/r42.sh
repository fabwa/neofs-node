# r42.sh PHASE NODE
# A node in maintenance (shown by the network map) is restarted and later switched off again, as in
# an upgrade that is followed by more work on the machine. The caller restarts the node between
# `prep` and `watch`: with a binary that reports another version, or with the same binary (control).
#   prep:  container REP 2 over s05..s08, 48 objects; NODE is set to maintenance, until the network map shows it
#   watch: three epochs: the node's state in the network map, its healthcheck, what it serves itself
#   stop:  NODE is switched off; counted about every minute: its objects with two live copies on the
#          other three container nodes (HEAD with TTL 1), i.e. how many copies the other nodes re-created
#   end:   NODE is started and set online, the container is deleted
. /work/lib.sh
P=$1; N=${2:-s06}; T=closing/r42.$N
NODES="s05 s06 s07 s08"; export NODES
v="HOST_$N"; H=${!v}
IDX=$(echo $NODES | tr ' ' '\n' | grep -n "^$N$" | cut -d: -f1)
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$H:" | awk '{print $4}'); echo "${r:-absent}"; }
hc() { r=$(timeout 10 neofs-cli control healthcheck --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" 2>&1 | awk '/Network status/{print $3}'); echo "${r:-no-answer}"; }
ver() { docker -H "ssh://root@$H" exec "nb-$N" neofs-node --version 2>/dev/null | sed -n 2p | tr -s ' '; }
setst() { for i in 1 2 3 4 5 6; do r=$(neofs-cli control set-status --status "$1" --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" 2>&1) && break; sleep 3; done; echo "  $(date -u +%T) e=$(epoch) set-status $1: $(echo "$r" | tr '\n' ' ' | cut -c1-90)"; }
next_epoch() { E0=$(epoch); wait_epoch $((E0+1)); }
c=$(cat /work/$T.cid 2>/dev/null)
serve() { ok=0; n=0; while read -r id; do n=$((n+1)); [ "$(head1 "$c" "$id" "$N")" = H ] && ok=$((ok+1)); done < <(head -8 /work/$T.L); echo "$ok of $n"; }
two() { state "$c" /work/$T.L "r42$N" > /dev/null; awk -v i="$IDX" '{ s=substr($2,1,i-1) substr($2,i+1); n=gsub(/H/,"H",s); if (n>=2) t++ } END { printf "%d of %d", t+0, NR }' "/work/state.r42$N"; }
case "$P" in
prep)
	c=$(mk_container "REP 2 IN X CBF 2 SELECT 2 FROM F AS X FILTER BenchNode EQ s05 OR BenchNode EQ s06 OR BenchNode EQ s07 OR BenchNode EQ s08 AS F")
	[ -n "$c" ] || { echo "container not created"; exit 1; }
	echo "$c" > /work/$T.cid; sleep 5
	log "r42 node $N ($(ver)), container $c, epoch length $(neofs-cli netmap netinfo -r "$(ep s01)" -c $CFG 2>&1 | awk '/Epoch duration/{print $3}') s"
	echo "  stored through s01: $(put_n "$c" 48 s01 /work/$T.ids 2>/dev/null) of 48"; sleep 15
	state "$c" /work/$T.ids "r42$N.0" > /dev/null
	awk -v i="$IDX" 'substr($2,i,1)=="H"{print $1}' "/work/state.r42$N.0" > /work/$T.L
	echo "  $(date -u +%T) e=$(epoch) all online: network map $(nm), healthcheck $(hc), serves $(serve) | objects of $N with two live copies elsewhere: $(two)"
	next_epoch; sleep 3; setst maintenance; next_epoch; sleep 10
	echo "  $(date -u +%T) e=$(epoch) in maintenance: network map $(nm), healthcheck $(hc), serves $(serve)"
	;;
watch)
	sleep 6
	echo "  $(date -u +%T) e=$(epoch) after the restart ($(ver)): network map $(nm), healthcheck $(hc), serves $(serve)"
	for i in 1 2 3; do next_epoch; sleep 10; echo "  $(date -u +%T) e=$(epoch) epoch +$i: network map $(nm), healthcheck $(hc), serves $(serve)"; done
	;;
stop)
	echo "  $(date -u +%T) e=$(epoch) before the stop: network map $(nm) | objects of $N with two live copies elsewhere: $(two)"
	dk "$N" stop -t 20 "nb-$N" > /dev/null 2>&1
	log "r42 $N switched off"
	for t in 50 50 50; do sleep $t; echo "  $(date -u +%T) e=$(epoch) switched off: network map $(nm) | objects of $N with two live copies elsewhere: $(two)"; done
	;;
end)
	dk "$N" start "nb-$N" > /dev/null 2>&1; sleep 20; next_epoch; sleep 8
	echo "  $(date -u +%T) e=$(epoch) started again: network map $(nm), healthcheck $(hc)"
	setst online; next_epoch; sleep 8; setst online; next_epoch; sleep 8
	echo "  $(date -u +%T) e=$(epoch) end: network map $(nm), healthcheck $(hc)"
	neofs-cli container delete -r "$(ep s01)" -c $CFG --cid "$c" --await > /dev/null 2>&1 && echo "  container deleted"
	rm -f /work/$T.cid /work/$T.ids /work/$T.L
	log "r42 $N done"
	;;
esac
