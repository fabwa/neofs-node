# d3W.sh NODE [OTHER]
# What the request counters of a storage node say about requests that it answers with an
# error status. All requests are sent to NODE (s03 or s04); its
# `neofs_node_object_*_req_count` and `*_req_count_success` counters are read before and after
# each group of requests. Groups:
#   served      14 each of PUT, SEARCH, HEAD, GET, DELETE in a public `REP 2` container over s01..s04
#   denied      the same by another user in a private container of the same policy
#   incomplete  6 PUT into a `REP 2` container over exactly s01 and OTHER (default s02), which
#               NODE is not part of, while OTHER is in maintenance
#   maintenance 14 each while NODE is in maintenance
# HEAD and GET have TTL 1 where they are served, so that NODE answers them from its own storage.
# s01..s04 run the build under test or the master it is based on; the other nodes and the
# client of the toolbox are older, so object requests are sent with a `neofs-cli` of the same
# master (/work/neofs-cli-node).
# While NODE is online, the policers of the other nodes send HEAD requests to it as well, so
# the HEAD counters grow by more than what the script sends.
. /work/lib.sh
M=${1:-s03}; O=${2:-s02}; T=d3W.$M
NODES="s01 s02 s03 s04"; export NODES
v="HOST_$M"; H=${!v}
ALT="--wallet /rig/wallets/alt.json"
CLI=/work/neofs-cli-node
POL="REP 2 IN X CBF 2 SELECT 2 FROM F AS X FILTER BenchNode EQ s01 OR BenchNode EQ s02 OR BenchNode EQ s03 OR BenchNode EQ s04 AS F"
nm() { local hv="HOST_$1"; r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "${!hv}:" | awk '{print $4}'); echo "${r:-absent}"; }
snap() { curl -s --max-time 10 "http://$H:9090/metrics" | awk '$1 ~ /^neofs_node_object_(put|delete|head|get|search)_req_count(_success)?$/ {print $1, $2}' | sort > "$1"; }
delta() { awk 'NR==FNR{a[$1]=$2; next} {d[$1]=$2-a[$1]} END {n=split("put search head get delete",o," "); for(i=1;i<=n;i++){k="neofs_node_object_" o[i] "_req_count"; printf "%s +%d, successful +%d;  ", toupper(o[i]), d[k], d[k "_success"]}}' "$1" "$2"; }
cls() { # exit code, output -> what the client was told
	case "$2" in
		*"under maintenance"*) echo "1027 node is under maintenance" ;;
		*denied*) echo "2048 access denied" ;;
		*) case "$1" in 0) echo "OK" ;; 5) echo "incomplete" ;; *) echo "exit code $1: $(echo "$2" | tr '\n' ' ' | cut -c1-120)" ;; esac ;;
	esac
}
# one request each; they print what the client was told
r_put() { head -c 2048 /dev/urandom > /work/$T.o; r=$(timeout 40 $CLI object put -r "$(ep "$M")" -c $CFG $2 --cid "$1" --file /work/$T.o --no-progress 2>&1); e=$?; [ $e = 0 ] && echo "$r" | awk '/ID:/{print $NF}' | head -1 >> /work/$T.put; cls $e "$r"; }
r_search() { r=$(timeout 40 $CLI object search -r "$(ep "$M")" -c $CFG $2 --cid "$1" 2>&1); cls $? "$r"; }
r_head() { r=$(timeout 40 $CLI object head -r "$(ep "$M")" -c $CFG $3 --cid "$1" --oid "$2" $4 2>&1); cls $? "$r"; }
r_get() { r=$(timeout 40 $CLI object get -r "$(ep "$M")" -c $CFG $3 --cid "$1" --oid "$2" $4 --file /work/$T.out --no-progress 2>&1); cls $? "$r"; }
r_del() { r=$(timeout 40 $CLI object delete -r "$(ep "$M")" -c $CFG $3 --cid "$1" --oid "$2" 2>&1); cls $? "$r"; }
tally() { sort | uniq -c | awk '{c=$1; $1=""; sub(/^ /,""); printf "%d x %s; ", c, $0}'; }
group() { # label, container, id file for HEAD/GET, id file for DELETE, wallet option, TTL option
	local label=$1 c=$2 ids=$3 del=$4 w=$5 ttl=$6
	snap /work/$T.m0
	echo "  $label"
	echo "    PUT:    $(for i in $(seq 1 14); do r_put "$c" "$w"; done | tally)"
	echo "    SEARCH: $(for i in $(seq 1 14); do r_search "$c" "$w"; done | tally)"
	echo "    HEAD:   $(while read -r id; do r_head "$c" "$id" "$w" "$ttl"; done < "$ids" | tally)"
	echo "    GET:    $(while read -r id; do r_get "$c" "$id" "$w" "$ttl"; done < "$ids" | tally)"
	echo "    DELETE: $(while read -r id; do r_del "$c" "$id" "$w"; done < "$del" | tally)"
	sleep 3; snap /work/$T.m1
	echo "    counters of $M: $(delta /work/$T.m0 /work/$T.m1)"
}
set_status() { # node status: gives the command and waits until the network map shows it
	local want; want=$(echo "$2" | tr a-z A-Z)
	for i in 1 2 3 4 5 6; do neofs-cli control set-status --status "$2" --endpoint "$(ctl "$1")" -c "/rig/cli/$1.yml" > /dev/null 2>&1 && break; sleep 3; done
	for i in $(seq 1 30); do [ "$(nm "$1")" = "$want" ] && break; sleep 5; done
	sleep 6
}

c1=$(mk_container "$POL")
cp=$(neofs-cli container create -r "$(ep s01)" -c $CFG --policy "$POL" --basic-acl private --await 2>&1 | awk '/container ID|CID/{print $NF}' | head -1)
c2=$(mk_container "REP 2 IN X CBF 1 SELECT 2 FROM F AS X FILTER BenchNode EQ s01 OR BenchNode EQ $O AS F")
[ -n "$c1" ] && [ -n "$cp" ] && [ -n "$c2" ] || { echo "container not created"; exit 1; }
sleep 5
log "$T node $M; containers: public $c1, private $cp, without reserve nodes (s01 and $O) $c2"
fill() { # container, number, id file: objects for the requests, written through s01
	: > "$3"
	for i in $(seq 1 "$2"); do head -c 2048 /dev/urandom > /work/$T.o; $CLI object put -r "$(ep s01)" -c $CFG --cid "$1" --file /work/$T.o --no-progress 2>&1 | awk '/ID:/{print $NF}' | head -1 >> "$3"; done
}
fill "$c1" 90 /work/$T.ids; fill "$cp" 14 /work/$T.pids; sleep 15
state "$c1" /work/$T.ids "$T.0" > /dev/null
col=$(echo $NODES | tr ' ' '\n' | grep -n "^$M$" | cut -d: -f1)
awk -v c="$col" 'substr($2,c,1)=="H"{print $1}' "/work/state.$T.0" > /work/$T.onM
head -14 /work/$T.onM > /work/$T.L; sed -n 15,28p /work/$T.onM > /work/$T.L2
echo "  objects of the public container with a copy on $M: $(wc -l < /work/$T.onM); in the private container: $(wc -l < /work/$T.pids)"

: > /work/$T.put
snap /work/$T.m0
echo "  served ($M online, network map says $(nm "$M"))"
echo "    PUT:    $(for i in $(seq 1 14); do r_put "$c1" ""; done | tally)"
echo "    SEARCH: $(for i in $(seq 1 14); do r_search "$c1" ""; done | tally)"
echo "    HEAD:   $(while read -r id; do r_head "$c1" "$id" "" "--ttl 1"; done < /work/$T.L | tally)"
echo "    GET:    $(while read -r id; do r_get "$c1" "$id" "" "--ttl 1"; done < /work/$T.L | tally)"
cp /work/$T.put /work/$T.del
echo "    DELETE: $(while read -r id; do r_del "$c1" "$id" ""; done < /work/$T.del | tally)"
sleep 3; snap /work/$T.m1
echo "    counters of $M: $(delta /work/$T.m0 /work/$T.m1)"

group "denied (another user, private container)" "$cp" /work/$T.pids /work/$T.pids "$ALT" ""

set_status "$O" maintenance
snap /work/$T.m0
echo "  incomplete ($O in maintenance, network map says $(nm "$O"); container over s01 and $O)"
echo "    PUT:    $(for i in 1 2 3 4 5 6; do r_put "$c2" ""; done | tally)"
sleep 3; snap /work/$T.m1
echo "    counters of $M: $(delta /work/$T.m0 /work/$T.m1)"
set_status "$O" online
echo "  $(date -u +%T) $O online again, network map says $(nm "$O")"

set_status "$M" maintenance
echo "  $(date -u +%T) e=$(epoch) $M in maintenance, network map says $(nm "$M")"
group "maintenance" "$c1" /work/$T.L /work/$T.L2 "" "--ttl 1"
set_status "$M" online
echo "  $(date -u +%T) e=$(epoch) $M online again, network map says $(nm "$M")"

for c in "$c1" "$cp" "$c2"; do neofs-cli container delete -r "$(ep s01)" -c $CFG --cid "$c" --await > /dev/null 2>&1 && echo "  container $c deleted"; done
rm -f /work/$T.o /work/$T.out
log "$T done"
