# d3X.sh [NODE]   (default: the node is chosen so that it holds objects of all three buckets)
# What a DELETE through the S3 gateway does while ONE storage node is switched off and still in
# the network map, for buckets with the policies EC 3/1, EC 2/1 and REP 2 (location constraints
# "ec3-1", "ec2-1", "rep2" of the gateway). In each bucket the keys in question are held by that
# node (a part of the object for EC, a copy for REP 2).
#   1. three buckets with objects; NODE is stopped
#   2. the search that the gateway does before a DELETE (`FilePath EQ key`), asked through each of
#      the other seven nodes: how many objects it finds and whether the result is marked
#      incomplete; the same for a key that does not exist
#   3. through the gateway: GET and DELETE of a key, DELETE of a key that does not exist, a
#      multi-object delete of one key that exists and one that does not, list, DeleteBucket
#   4. NODE is started again: what it says about the deleted objects in the following epochs
# A request that the gateway answers with 500 is repeated up to 8 times; the number of 500
# answers is printed.
. /work/lib.sh; . /work/s3lib.sh; . /work/d3/s3creds.sh
NODES="s01 s02 s03 s04 s05 s06 s07 s08"; export NODES
M=${1:-auto}; T=$(date +%s)
LC() { echo "<CreateBucketConfiguration xmlns=\"http://s3.amazonaws.com/doc/2006-03-01/\"><LocationConstraint>$1</LocationConstraint></CreateBucketConfiguration>"; }
s3r() { local st n=0 i; for i in 1 2 3 4 5 6 7 8; do st=$(s3 "$@"); [ "$st" != 500 ] && break; n=$((n+1)); sleep 1; done; echo "$n" > /work/d3X.n500; echo "$st"; }
n500() { cat /work/d3X.n500; }
code() { grep -o "<Code>[^<]*" /work/s3.body | head -1 | cut -c7-; }
cidof() { curl -s -I --max-time 20 --aws-sigv4 "aws:amz:us-east-1:s3" --user "$AK:$SK" "http://$GW/$1" | tr -d "\r" | awk -F": " 'tolower($1)=="x-container-id"{print $2}'; }
oidof() { neofs-cli object search -r "$(ep s01)" -c $CFG --cid "$1" --filters "FilePath EQ $2" 2>&1 | grep -E "^[1-9A-HJ-NP-Za-km-z]{43,44}$" | head -1; }
nmof() { local v="HOST_$1"; r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "${!v}:" | awk '{print $4}'); echo "${r:-absent}"; }
# the gateway's search before a DELETE, through one node: "<objects found> <exit code> <incomplete yes|no>"
srch1() { local out rc n inc=no; out=$(timeout 40 neofs-cli object search -r "$(ep "$1")" -c $CFG --cid "$2" --filters "FilePath EQ $3" 2>&1); rc=$?
	n=$(echo "$out" | grep -cE "^[1-9A-HJ-NP-Za-km-z]{43,44}$"); echo "$out" | grep -qi incomplete && inc=yes
	echo "$out" | grep -vE "^[1-9A-HJ-NP-Za-km-z]{43,44}$" | tr '\n' ' ' | sed 's/[0-9]\{1,3\}\.[0-9]\{1,3\}\.[0-9]\{1,3\}\.[0-9]\{1,3\}/<address>/g' | cut -c1-260 > /work/d3X.msg; echo "$n $rc $inc"; }
# the same through each of the other seven nodes: summary
srch() { local c=$1 k=$2 found=0 inc=0 codes="" n nf rc ic; : > /work/d3X.msgs
	for n in $OTHERS; do read -r nf rc ic <<< "$(srch1 "$n" "$c" "$k")"
		[ "$nf" -ge 1 ] && found=$((found+1)); [ "$ic" = yes ] && inc=$((inc+1)); codes="$codes$rc "
		cat /work/d3X.msg >> /work/d3X.msgs; echo >> /work/d3X.msgs; done
	echo "found through $found of 7 nodes, marked incomplete by $inc of 7 (exit codes of the seven searches: $codes)"; }
tombs() { neofs-cli object search -r "$(ep s01)" -c $CFG --cid "$1" --filters '$Object:objectType EQ TOMBSTONE' 2>&1 | grep -cE "^[1-9A-HJ-NP-Za-km-z]{43,44}$"; }
mdel() { # bucket key1 key2 -> status and what the answer lists
	local body="<Delete><Object><Key>$2</Key></Object><Object><Key>$3</Key></Object></Delete>" md5 st
	md5=$(printf '%s' "$body" | openssl dgst -md5 -binary | base64)
	st=$(s3r POST "/$1?delete" -H "Content-MD5: $md5" -H "Content-Type: application/xml" -d "$body")
	echo "$st: $(grep -o "<Deleted>" /work/s3.body | wc -l) deleted, $(grep -o "<Error>" /work/s3.body | wc -l) errors $(grep -o "<Code>[^<]*" /work/s3.body | cut -c7- | tr '\n' ' ') (500 answers before: $(n500))"; }

head -c 2048 /dev/urandom > /work/d3X.obj
s3 GET / > /dev/null; OLD=$(grep -o "<Name>d3x-[^<]*" /work/s3.body | cut -c7- | tr '\n' ' ')
log "d3X ($(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -c ONLINE) nodes ONLINE, epoch length $(neofs-cli netmap netinfo -r "$(ep s01)" -c $CFG 2>&1 | awk '/Epoch duration/{print $3}') s)"

declare -A BK CID K1 K2 O1 O2
echo "1. buckets"
: > /work/d3X.held
for P in ec3-1 ec2-1 rep2; do
	B=d3x-$P-$T; BK[$P]=$B
	echo "  $P: create bucket -> $(s3 PUT /$B -H "Content-Type: application/xml" -d "$(LC $P)")"; sleep 6
	nk=12; [ "$P" = rep2 ] && nk=24
	for i in $(seq 1 $nk); do s3 PUT /$B/k$i -T /work/d3X.obj > /dev/null; done; sleep 4
	C=$(cidof $B); CID[$P]=$C
	pol=$(neofs-cli container get -r "$(ep s01)" -c $CFG --cid "$C" 2>&1 | grep -A2 -i "placement policy" | tail -n +2 | tr '\n' ' ' | tr -s ' ')
	for i in $(seq 1 $nk); do o=$(oidof "$C" "k$i"); [ -n "$o" ] && echo "$P k$i $o $(row "$C" "$o" | awk '{print $2}')" >> /work/d3X.held; done
	echo "  $P: container $C, policy: $pol; $nk objects; nodes s01..s08 holding a part or copy of at least one: $(awk -v p=$P '$1==p{for(i=1;i<=8;i++) if(substr($4,i,1)=="H") c[i]=1} END{s="";for(i=1;i<=8;i++) s=s (c[i]?"H":"-"); print s}' /work/d3X.held)"
done
# the node to stop: the one (not s01, which is asked for the network map) with objects in all three buckets, most in the scarcest
if [ "$M" = auto ]; then
	M=$(for i in 2 3 4 5 6 7 8; do awk -v i=$i '{ if (substr($4,i,1)=="H") c[$1]++ } END { m=1e9; for (p in c) n++; if (n<3) m=0; else for (p in c) if (c[p]<m) m=c[p]; print m, "s0" i }' /work/d3X.held; done | sort -rn | head -1 | awk '$1>=2{print $2}')
	[ -n "$M" ] || { echo "  no node holds two objects of each bucket, stop"; exit 1; }
fi
OTHERS=$(for n in $NODES; do [ "$n" != "$M" ] && printf '%s ' "$n"; done)
mi=${M#s0}; echo "  node to stop: $M"
for P in ec3-1 ec2-1 rep2; do
	set -- $(awk -v p=$P -v i=$mi '$1==p && substr($4,i,1)=="H"{print $2 ":" $3 ":" $4}' /work/d3X.held)
	[ $# -ge 2 ] || { echo "  $P: fewer than two objects on $M, stop"; exit 1; }
	K1[$P]=$(echo "$1" | cut -d: -f1); O1[$P]=$(echo "$1" | cut -d: -f2); K2[$P]=$(echo "$2" | cut -d: -f1); O2[$P]=$(echo "$2" | cut -d: -f2)
	echo "  $P: $# objects have a part or copy on $M; used here: ${K1[$P]} (${O1[$P]}, holders $(echo "$1" | cut -d: -f3)) and ${K2[$P]}; all online: GET ${K1[$P]} -> $(s3 GET /${BK[$P]}/${K1[$P]})"
done

echo "2. $M is stopped"
dk "$M" stop -t 20 "nb-$M" > /dev/null 2>&1; sleep 8
echo "  $(date -u +%T) e=$(epoch) $M stopped; network map says $(nmof "$M")"
for P in ec3-1 ec2-1 rep2; do C=${CID[$P]}
	echo "  $P: search for ${K1[$P]}: $(srch "$C" "${K1[$P]}")"; m=$(grep -v "^ *$" /work/d3X.msgs | sort | uniq -c | sort -rn | head -1)
	echo "  $P: search for a key that does not exist: $(srch "$C" "no-such-key")"
	[ -n "$m" ] && echo "  $P: what the client prints besides the objects (most frequent, with its count): $m"
done

echo "3. through the gateway, $M still stopped"
for P in ec3-1 ec2-1 rep2; do B=${BK[$P]}; C=${CID[$P]}
	st=$(s3r GET /$B/${K1[$P]}); echo "  $P: GET ${K1[$P]} -> $st (500 answers before: $(n500))"
	st=$(s3r DELETE /$B/${K1[$P]}); echo "  $P: DELETE ${K1[$P]} -> $st (500 answers before: $(n500))"
	st=$(s3r GET /$B/${K1[$P]}); echo "  $P: GET ${K1[$P]} -> $st ($(code)) (500 answers before: $(n500)); tombstones in the container: $(tombs "$C")"
	st=$(s3r DELETE /$B/no-such-key); echo "  $P: DELETE of a key that does not exist -> $st (500 answers before: $(n500))"
	echo "  $P: multi-object delete of ${K2[$P]} and a key that does not exist -> $(mdel "$B" "${K2[$P]}" "no-such-key-2")"
	st=$(s3r GET "/$B?list-type=2"); echo "  $P: list -> $st, $(grep -o "<Key>" /work/s3.body | wc -l) keys (500 answers before: $(n500))"
	st=$(s3r DELETE /$B); echo "  $P: DeleteBucket -> $st ($(code)) (500 answers before: $(n500))"
done
echo "  $(date -u +%T) e=$(epoch) network map says $(nmof "$M") for $M"

echo "4. $M is started again"
dk "$M" start "nb-$M" > /dev/null 2>&1; sleep 15
for i in 0 1 2 3 4 5; do
	line="  $(date -u +%T) e=$(epoch) network map: $(nmof "$M"); on $M (H holds, R already removed, - not found):"
	for P in ec3-1 ec2-1 rep2; do line="$line $P ${K1[$P]}=$(head1 "${CID[$P]}" "${O1[$P]}" "$M") ${K2[$P]}=$(head1 "${CID[$P]}" "${O2[$P]}" "$M")"; done
	echo "$line"
	E0=$(epoch); wait_epoch $((E0+1)); sleep 6
done
for P in ec3-1 ec2-1 rep2; do B=${BK[$P]}
	echo "  $P: GET ${K1[$P]} -> $(s3r GET /$B/${K1[$P]}), GET ${K2[$P]} -> $(s3r GET /$B/${K2[$P]}), list -> $(s3r GET "/$B?list-type=2") with $(grep -o "<Key>" /work/s3.body | wc -l) keys"
done

echo "clean up"
for P in ec3-1 ec2-1 rep2; do B=${BK[$P]}
	s3r GET "/$B?list-type=2&max-keys=1000" > /dev/null; grep -o "<Key>[^<]*" /work/s3.body | cut -c6- > /work/d3X.keys
	while read -r k; do s3r DELETE "/$B/$k" > /dev/null; done < /work/d3X.keys
	sleep 2; echo "  $P: $(wc -l < /work/d3X.keys) objects deleted, DeleteBucket -> $(s3r DELETE /$B)"
done
for B in $OLD; do s3r GET "/$B?list-type=2&max-keys=1000" > /dev/null; grep -o "<Key>[^<]*" /work/s3.body | cut -c6- > /work/d3X.keys
	while read -r k; do s3r DELETE "/$B/$k" > /dev/null; done < /work/d3X.keys; sleep 2; echo "  bucket of an earlier, aborted run $B: $(wc -l < /work/d3X.keys) objects deleted, DeleteBucket -> $(s3r DELETE /$B)"; done
log "d3X done; network map says $(nmof "$M") for $M, $(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -c ONLINE) nodes ONLINE"
