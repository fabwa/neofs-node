# d3N.sh [NODE]
# What the request metrics of a node in maintenance say about the requests that it refuses.
# `REP 2` over s01..s04; 14 objects that have a copy on NODE; NODE in maintenance (shown by the
# network map). 14 HEAD and 14 GET requests are sent to NODE itself (TTL 1), and the node's
# `neofs_node_object_*_req_count` and `*_req_count_success` counters are read before and after.
. /work/lib.sh
M=${1:-s03}; T=d3N.$M
NODES="s01 s02 s03 s04"; export NODES
v="HOST_$M"; H=${!v}
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$H:" | awk '{print $4}'); echo "${r:-absent}"; }
snap() { curl -s --max-time 10 "http://$H:9090/metrics" | awk '$1 ~ /^neofs_node_object_(head|get)_req_count(_success)?$/ {print $1, $2}' | sort > "$1"; }
delta() { awk 'NR==FNR{a[$1]=$2; next} {printf "%s +%d  ", $1, $2-a[$1]}' "$1" "$2"; }
c=$(mk_container "REP 2 IN X CBF 2 SELECT 2 FROM F AS X FILTER BenchNode EQ s01 OR BenchNode EQ s02 OR BenchNode EQ s03 OR BenchNode EQ s04 AS F")
[ -n "$c" ] || { echo "container not created"; exit 1; }
sleep 5
log "$T container $c, node $M"
put_n "$c" 40 s05 /work/$T.ids > /dev/null 2>&1; sleep 15
state "$c" /work/$T.ids "$T.0" > /dev/null
awk 'substr($2,3,1)=="H"{print $1}' "/work/state.$T.0" | head -14 > /work/$T.L
echo "  objects with a copy on $M: $(wc -l < /work/$T.L)"
reqs() { # label
	snap /work/$T.m0
	hm=0; ho=0; gm=0; go=0
	while read -r id; do
		r=$(timeout 20 neofs-cli object head -r "$(ep "$M")" -c $CFG --cid "$c" --oid "$id" --ttl 1 2>&1); case "$r" in *maintenance*) hm=$((hm+1));; *"ID: "*) ho=$((ho+1));; esac
		r=$(timeout 20 neofs-cli object get -r "$(ep "$M")" -c $CFG --cid "$c" --oid "$id" --ttl 1 --file /work/$T.out --no-progress 2>&1); case "$r" in *maintenance*) gm=$((gm+1));; *"saved"*|*"success"*) go=$((go+1));; esac
	done < /work/$T.L
	sleep 3; snap /work/$T.m1
	echo "  $1: 14 HEAD: $ho served, $hm answered 'node is under maintenance'; 14 GET: $go served, $gm answered 'node is under maintenance'"
	echo "    counters of $M in that time: $(delta /work/$T.m0 /work/$T.m1)"; }
reqs "all online"
neofs-cli control set-status --status maintenance --endpoint "$(ctl "$M")" -c "/rig/cli/$M.yml" > /dev/null 2>&1
E0=$(epoch); wait_epoch $((E0+1)); sleep 6
echo "  $(date -u +%T) e=$(epoch) $M in maintenance, network map says $(nm); healthcheck: $(neofs-cli control healthcheck --endpoint "$(ctl "$M")" -c "/rig/cli/$M.yml" 2>&1 | tr '\n' ' ')"
reqs "in maintenance"
for i in 1 2 3 4 5 6; do neofs-cli control set-status --status online --endpoint "$(ctl "$M")" -c "/rig/cli/$M.yml" > /dev/null 2>&1 && break; sleep 3; done
E0=$(epoch); wait_epoch $((E0+1)); sleep 6
echo "  $(date -u +%T) e=$(epoch) $M online again, network map says $(nm)"
neofs-cli container delete -r "$(ep s01)" -c $CFG --cid "$c" --await > /dev/null 2>&1 && echo "  container deleted"
log "$T done"
