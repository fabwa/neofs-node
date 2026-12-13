# d3S2.sh
# DeleteBucket through the S3 gateway (default settings, all eight nodes as peers) for a bucket
# that still has an object, while every node that holds the object is away:
#   a) `REP 1`, the holder stopped (`docker stop`)
#   b) default policy `REP 2`, one holder in maintenance and the other one stopped
# A request that the gateway answers with 500 (it went through a node that is away) is repeated
# up to 8 times; the number of 500 answers is printed.
. /work/lib.sh; . /work/s3lib.sh; . /work/d3/s3creds.sh
NODES="s01 s02 s03 s04 s05 s06 s07 s08"; export NODES
T=$(date +%s)
LC() { echo "<CreateBucketConfiguration xmlns=\"http://s3.amazonaws.com/doc/2006-03-01/\"><LocationConstraint>$1</LocationConstraint></CreateBucketConfiguration>"; }
s3r() { local st n=0 i; for i in 1 2 3 4 5 6 7 8; do st=$(s3 "$@"); [ "$st" != 500 ] && break; n=$((n+1)); sleep 1; done; echo "$n" > /work/d3S2.n500; echo "$st"; }
n500() { cat /work/d3S2.n500; }
cidof() { curl -s -I --max-time 20 --aws-sigv4 "aws:amz:us-east-1:s3" --user "$AK:$SK" "http://$GW/$1" | tr -d "\r" | awk -F": " 'tolower($1)=="x-container-id"{print $2}'; }
oids() { neofs-cli object search -r "$(ep s01)" -c $CFG --cid "$1" --filters "FilePath EQ k" 2>&1 | grep -E "^[1-9A-HJ-NP-Za-km-z]{43,44}$"; }
holders() { local s; s=$(row "$1" "$2" | awk '{print $2}'); local i=1; for n in $NODES; do [ "$(echo "$s" | cut -c$i)" = H ] && printf '%s ' "$n"; i=$((i+1)); done; }
nmof() { local v="HOST_$1"; r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "${!v}:" | awk '{print $4}'); echo "${r:-absent}"; }
on() { for i in 1 2 3 4 5 6; do neofs-cli control set-status --status online --endpoint "$(ctl "$1")" -c "/rig/cli/$1.yml" > /dev/null 2>&1 && break; sleep 3; done; }
try() { # bucket cid
	st=$(s3r GET "/$1?list-type=2"); echo "  list objects -> $st, $(grep -o "<Key>" /work/s3.body | wc -l) keys (500 answers before: $(n500))"
	st=$(s3r DELETE "/$1"); echo "  DELETE bucket -> $st ($(grep -o "<Code>[^<]*" /work/s3.body | head -1 | cut -c7-)) (500 answers before: $(n500))"
	sleep 5
	echo "  container in NeoFS afterwards: $(neofs-cli container get -r "$(ep s01)" -c $CFG --cid "$2" 2>&1 | head -1 | cut -c1-90)"
}
head -c 2048 /dev/urandom > /work/d3S2.obj
log "d3S2 gateway $GW, netmap ONLINE=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -c ONLINE)"

echo "a. REP 1, the holder stopped"
B=d3s2-a-$T; echo "  create: $(s3 PUT /$B -H "Content-Type: application/xml" -d "$(LC rep1)")"; sleep 6
echo "  put k: $(s3 PUT /$B/k -T /work/d3S2.obj)"; sleep 3
C=$(cidof $B); O=$(oids "$C" | head -1); M=$(holders "$C" "$O" | awk '{print $1}')
echo "  container $C, object $O, held by $M"
echo "  all online: DELETE bucket -> $(s3 DELETE /$B) ($(grep -o "<Code>[^<]*" /work/s3.body | head -1 | cut -c7-))"
dk "$M" stop -t 30 "nb-$M" > /dev/null 2>&1; sleep 5
echo "  $(date -u +%T) e=$(epoch) $M stopped, network map says $(nmof "$M")"
try "$B" "$C"
dk "$M" start "nb-$M" > /dev/null 2>&1; sleep 30
E0=$(epoch); wait_epoch $((E0+2)); sleep 6
echo "  $(date -u +%T) e=$(epoch) $M started again, network map says $(nmof "$M"); netmap ONLINE=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -c ONLINE)"

echo "b. REP 2 (the gateway's default policy), one holder in maintenance, the other one stopped"
B=d3s2-b-$T; echo "  create: $(s3 PUT /$B)"; sleep 6
echo "  put k: $(s3 PUT /$B/k -T /work/d3S2.obj)"; sleep 3
C=$(cidof $B); O=$(oids "$C" | head -1); H=$(holders "$C" "$O"); M=$(echo "$H" | awk '{print $1}'); S=$(echo "$H" | awk '{print $2}')
echo "  container $C ($(neofs-cli container get -r "$(ep s01)" -c $CFG --cid "$C" 2>&1 | grep -A2 "placement policy" | tr '\n' ' ' | tr -s ' ' | cut -c1-80)), object $O, held by $H"
echo "  all online: DELETE bucket -> $(s3 DELETE /$B) ($(grep -o "<Code>[^<]*" /work/s3.body | head -1 | cut -c7-))"
neofs-cli control set-status --status maintenance --endpoint "$(ctl "$M")" -c "/rig/cli/$M.yml" > /dev/null 2>&1
E0=$(epoch); wait_epoch $((E0+1)); sleep 6
echo "  $(date -u +%T) e=$(epoch) $M in maintenance, network map says $(nmof "$M")"
echo "  with only $M in maintenance: DELETE bucket -> $(s3r DELETE /$B) ($(grep -o "<Code>[^<]*" /work/s3.body | head -1 | cut -c7-)) (500 answers before: $(n500))"
dk "$S" stop -t 30 "nb-$S" > /dev/null 2>&1; sleep 5
echo "  $(date -u +%T) e=$(epoch) $S stopped as well, network map says $(nmof "$S")"
try "$B" "$C"
dk "$S" start "nb-$S" > /dev/null 2>&1; sleep 30
on "$M"
E0=$(epoch); wait_epoch $((E0+2)); sleep 6
echo "  $(date -u +%T) e=$(epoch) $S started, $M online again; netmap ONLINE=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -c ONLINE)"
log "d3S2 done"
