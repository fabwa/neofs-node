# d3Y.sh [NODE]
# DELETE through the S3 gateway in containers that have exactly as many nodes as the policy
# needs (no reserve node), while ONE of these nodes is switched off and still in the network map:
#   T1: EC 3/1 over four nodes (s05..s08)
#   T2: REP 2 over two nodes (s05, s06)
# The containers are made with neofs-cli and used through the gateway under their container ID
# as the bucket name. NODE (default s06) is the node that is stopped; it is in both.
#   1. containers, four objects each through the gateway
#   2. NODE is stopped; the gateway's search before a DELETE through the nodes that are left
#   3. through the gateway: DELETE of a key, GET of it, DELETE of a key that does not exist;
#      the same DELETE with neofs-cli for another object (what the storage node answers)
#   4. NODE is started again: what it says about the deleted objects
. /work/lib.sh; . /work/s3lib.sh; . /work/d3/s3creds.sh
NODES="s01 s02 s03 s04 s05 s06 s07 s08"; export NODES
M=${1:-s06}
s3r() { local st n=0 i; for i in 1 2 3 4 5 6 7 8; do st=$(s3 "$@"); [ "$st" != 500 ] && break; n=$((n+1)); sleep 1; done; echo "$n" > /work/d3Y.n500; echo "$st"; }
n500() { cat /work/d3Y.n500; }
code() { grep -o "<Code>[^<]*" /work/s3.body | head -1 | cut -c7-; }
oidof() { neofs-cli object search -r "$(ep s05)" -c $CFG --cid "$1" --filters "FilePath EQ $2" 2>&1 | grep -E "^[1-9A-HJ-NP-Za-km-z]{43,44}$" | head -1; }
nmof() { local v="HOST_$1"; r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "${!v}:" | awk '{print $4}'); echo "${r:-absent}"; }
tombs() { neofs-cli object search -r "$(ep s05)" -c $CFG --cid "$1" --filters '$Object:objectType EQ TOMBSTONE' 2>&1 | grep -cE "^[1-9A-HJ-NP-Za-km-z]{43,44}$"; }
srch1() { local out rc n inc=no; out=$(timeout 40 neofs-cli object search -r "$(ep "$1")" -c $CFG --cid "$2" --filters "FilePath EQ $3" 2>&1); rc=$?
	n=$(echo "$out" | grep -cE "^[1-9A-HJ-NP-Za-km-z]{43,44}$"); echo "$out" | grep -qi incomplete && inc=yes; echo "$n $rc $inc"; }
srch() { local c=$1 k=$2 via=$3 tot=0 found=0 inc=0 n nf rc ic
	for n in $via; do read -r nf rc ic <<< "$(srch1 "$n" "$c" "$k")"; tot=$((tot+1)); [ "$nf" -ge 1 ] && found=$((found+1)); [ "$ic" = yes ] && inc=$((inc+1)); done
	echo "found through $found of $tot nodes, marked incomplete by $inc of $tot"; }

head -c 2048 /dev/urandom > /work/d3Y.obj
log "d3Y (epoch length $(neofs-cli netmap netinfo -r "$(ep s01)" -c $CFG 2>&1 | awk '/Epoch duration/{print $3}') s), node to stop: $M"
declare -A C SET O1 O2
SET[T1]="s05 s06 s07 s08"; SET[T2]="s05 s06"
C[T1]=$(mk_container "EC 3/1 IN X CBF 1 SELECT 4 FROM F AS X FILTER BenchNode EQ s05 OR BenchNode EQ s06 OR BenchNode EQ s07 OR BenchNode EQ s08 AS F")
C[T2]=$(mk_container "REP 2 IN X CBF 1 SELECT 2 FROM F AS X FILTER BenchNode EQ s05 OR BenchNode EQ s06 AS F")
echo "1. containers"
for t in T1 T2; do c=${C[$t]}; [ -n "$c" ] || { echo "  $t: container not created, stop"; exit 1; }
	sleep 6; for i in 1 2 3 4; do st=$(s3 PUT /$c/k$i -T /work/d3Y.obj); done; sleep 4
	O1[$t]=$(oidof "$c" k1); O2[$t]=$(oidof "$c" k2)
	echo "  $t: container $c on ${SET[$t]}; last PUT through the gateway -> $st; GET k1 -> $(s3 GET /$c/k1); holders of k1 (s01..s08): $(row "$c" "${O1[$t]}" | awk '{print $2}')"
	[ -n "${O1[$t]}" ] && [ -n "${O2[$t]}" ] || { echo "  $t: objects not found, stop"; exit 1; }
done

echo "2. $M is stopped"
dk "$M" stop -t 20 "nb-$M" > /dev/null 2>&1; sleep 8
echo "  $(date -u +%T) e=$(epoch) $M stopped; network map says $(nmof "$M")"
for t in T1 T2; do c=${C[$t]}; left=$(for n in ${SET[$t]}; do [ "$n" != "$M" ] && printf '%s ' "$n"; done)
	echo "  $t: search for k1 through the container nodes that are left ($left): $(srch "$c" k1 "$left"); for a key that does not exist: $(srch "$c" no-such-key "$left")"
done

echo "3. through the gateway, $M still stopped"
for t in T1 T2; do c=${C[$t]}; left=$(for n in ${SET[$t]}; do [ "$n" != "$M" ] && printf '%s ' "$n"; done); via=${left%% *}
	st=$(s3r DELETE /$c/k1); echo "  $t: DELETE k1 -> $st ($(code)) (500 answers before: $(n500)); tombstones in the container now: $(tombs "$c")"
	st=$(s3r GET /$c/k1); echo "  $t: GET k1 -> $st ($(code)) (500 answers before: $(n500))"
	st=$(s3r DELETE /$c/k1); echo "  $t: DELETE k1 once more -> $st ($(code)) (500 answers before: $(n500))"
	st=$(s3r DELETE /$c/no-such-key); echo "  $t: DELETE of a key that does not exist -> $st (500 answers before: $(n500))"
	r=$(neofs-cli object delete -r "$(ep "$via")" -c $CFG --cid "$c" --oid "${O2[$t]}" 2>&1); rc=$?
	echo "  $t: neofs-cli object delete of k2 through $via -> exit code $rc: $(echo "$r" | tr '\n' ' ' | sed 's/[0-9]\{1,3\}\.[0-9]\{1,3\}\.[0-9]\{1,3\}\.[0-9]\{1,3\}/<address>/g' | cut -c1-330)"
	echo "  $t: tombstones in the container now: $(tombs "$c"); k2 on the nodes (s01..s08; H holds, R already removed, - not found, E no answer): $(row "$c" "${O2[$t]}" | awk '{print $2}')"
done
echo "  $(date -u +%T) e=$(epoch) network map says $(nmof "$M") for $M"

echo "4. $M is started again"
dk "$M" start "nb-$M" > /dev/null 2>&1; sleep 15
for i in 0 1 2 3; do
	line="  $(date -u +%T) e=$(epoch) network map: $(nmof "$M"); on $M:"
	for t in T1 T2; do line="$line $t k1=$(head1 "${C[$t]}" "${O1[$t]}" "$M") k2=$(head1 "${C[$t]}" "${O2[$t]}" "$M")"; done
	echo "$line"; E0=$(epoch); wait_epoch $((E0+1)); sleep 6
done
for t in T1 T2; do c=${C[$t]}; echo "  $t: GET k1 -> $(s3r GET /$c/k1), GET k2 -> $(s3r GET /$c/k2), GET k3 -> $(s3r GET /$c/k3)"; done

echo "clean up"
for t in T1 T2; do c=${C[$t]}; for k in k3 k4; do s3r DELETE /$c/$k > /dev/null; done
	echo "  $t: container delete -> $(neofs-cli container delete -r "$(ep s01)" -c $CFG --cid "$c" --await 2>&1 | tail -1 | cut -c1-80)"; done
log "d3Y done; network map says $(nmof "$M") for $M, $(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -c ONLINE) nodes ONLINE"
