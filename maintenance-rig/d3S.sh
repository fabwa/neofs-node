# d3S.sh
# What an S3 client gets through the gateway (default settings, all eight nodes as peers)
# while one storage node is in maintenance.
# Part 1: buckets with one copy per object (location constraint "rep1" = `REP 1`), the node in
#         maintenance being the only holder of the object in question:
#   a) DeleteBucket of a bucket that still has an object
#   b) DELETE of an object
#   c) GET of a key whose newest version is on that node
# Part 2: bucket with the default policy (`REP 2`): AbortMultipartUpload.
# A request that the gateway answers with 500 (it went through the node in maintenance) is
# repeated up to 8 times; the number of 500 answers is printed.
. /work/lib.sh; . /work/s3lib.sh; . /work/d3/s3creds.sh
NODES="s01 s02 s03 s04 s05 s06 s07 s08"; export NODES
T=$(date +%s)
LC() { echo "<CreateBucketConfiguration xmlns=\"http://s3.amazonaws.com/doc/2006-03-01/\"><LocationConstraint>$1</LocationConstraint></CreateBucketConfiguration>"; }
s3r() { local st n=0 i; for i in 1 2 3 4 5 6 7 8; do st=$(s3 "$@"); [ "$st" != 500 ] && break; n=$((n+1)); sleep 1; done; echo "$n" > /work/d3S.n500; echo "$st"; }
n500() { cat /work/d3S.n500; }
cidof() { curl -s -I --max-time 20 --aws-sigv4 "aws:amz:us-east-1:s3" --user "$AK:$SK" "http://$GW/$1" | tr -d "\r" | awk -F": " 'tolower($1)=="x-container-id"{print $2}'; }
oids() { neofs-cli object search -r "$(ep s01)" -c $CFG --cid "$1" --filters "FilePath EQ k" 2>&1 | grep -E "^[1-9A-HJ-NP-Za-km-z]{43,44}$"; }   # objects of key "k"
holder() { local s; s=$(row "$1" "$2" | awk '{print $2}'); local i=1; for n in $NODES; do [ "$(echo "$s" | cut -c$i)" = H ] && { echo "$n"; return; }; i=$((i+1)); done; }
nmof() { local v="HOST_$1"; r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "${!v}:" | awk '{print $4}'); echo "${r:-absent}"; }
mm() { neofs-cli control set-status --status maintenance --endpoint "$(ctl "$1")" -c "/rig/cli/$1.yml" > /dev/null 2>&1; E0=$(epoch); wait_epoch $((E0+1)); sleep 6; echo "  $(date -u +%T) e=$(epoch) $1 in maintenance, network map says $(nmof "$1")"; }
on() { for i in 1 2 3 4 5 6; do neofs-cli control set-status --status online --endpoint "$(ctl "$1")" -c "/rig/cli/$1.yml" > /dev/null 2>&1 && break; sleep 3; done; E0=$(epoch); wait_epoch $((E0+1)); sleep 6; echo "  $(date -u +%T) e=$(epoch) $1 online again, network map says $(nmof "$1")"; }
head -c 2048 /dev/urandom > /work/d3S.obj
log "d3S gateway $GW, netmap ONLINE=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -c ONLINE)"

echo "1a. DeleteBucket of a bucket that has one object (REP 1)"
B=d3s-bkt-$T; echo "  create: $(s3 PUT /$B -H "Content-Type: application/xml" -d "$(LC rep1)")"; sleep 6
echo "  put k: $(s3 PUT /$B/k -T /work/d3S.obj)"; sleep 3
C=$(cidof $B); O=$(oids "$C" | head -1); M=$(holder "$C" "$O")
echo "  container $C, object $O, held by $M"
echo "  all online: DELETE bucket -> $(s3 DELETE /$B) ($(grep -o "<Code>[^<]*" /work/s3.body | head -1 | cut -c7-))"
mm "$M"
st=$(s3r GET "/$B?list-type=2"); echo "  list objects -> $st, $(grep -o "<Key>" /work/s3.body | wc -l) keys (500 answers before: $(n500))"
st=$(s3r DELETE /$B); echo "  DELETE bucket -> $st ($(grep -o "<Code>[^<]*" /work/s3.body | head -1 | cut -c7-)) (500 answers before: $(n500))"
sleep 5
st=$(s3r HEAD /$B -I); echo "  HEAD bucket -> $st"
echo "  container in NeoFS: $(neofs-cli container get -r "$(ep s01)" -c $CFG --cid "$C" 2>&1 | head -1 | cut -c1-90)"
on "$M"
for i in 1 2 3 4; do echo "  $(date -u +%T) object on $M (HEAD with TTL 1): $(head1 "$C" "$O" "$M")   [H holds, - not found]"; sleep 45; done

echo "1b. DELETE of an object (REP 1)"
B=d3s-del-$T; echo "  create: $(s3 PUT /$B -H "Content-Type: application/xml" -d "$(LC rep1)")"; sleep 6
echo "  put k: $(s3 PUT /$B/k -T /work/d3S.obj)"; sleep 3
C=$(cidof $B); O=$(oids "$C" | head -1); M=$(holder "$C" "$O")
echo "  container $C, object $O, held by $M"
mm "$M"
st=$(s3r DELETE /$B/k); echo "  DELETE k -> $st (500 answers before: $(n500))"
echo "  tombstones in the container (search through s01): $(neofs-cli object search -r "$(ep s01)" -c $CFG --cid "$C" --filters '$Object:objectType EQ TOMBSTONE' 2>&1 | grep -cE "^[1-9A-HJ-NP-Za-km-z]{43,44}$")"
on "$M"
st=$(s3r GET /$B/k); echo "  after the maintenance: GET k -> $st, $(wc -c < /work/s3.body) bytes; object on $M: $(head1 "$C" "$O" "$M")"

echo "1c. GET of a key with two versions (REP 1, versioning enabled)"
B=d3s-ver-$T; echo "  create: $(s3 PUT /$B -H "Content-Type: application/xml" -d "$(LC rep1)")"; sleep 6
echo "  enable versioning: $(s3 PUT "/$B?versioning" -H "Content-Type: application/xml" -d '<VersioningConfiguration xmlns="http://s3.amazonaws.com/doc/2006-03-01/"><Status>Enabled</Status></VersioningConfiguration>')"
C=$(cidof $B); prevH=""; n=0
while [ $n -lt 8 ]; do n=$((n+1)); printf 'version-%s' "$n" > /work/d3S.v; s3 PUT /$B/k -T /work/d3S.v > /dev/null; sleep 2
	O=$(oids "$C" | while read -r o; do [ -z "$(grep -x "$o" /work/d3S.seen 2>/dev/null)" ] && echo "$o"; done | head -1); echo "$O" >> /work/d3S.seen
	Hn=$(holder "$C" "$O"); echo "  put version-$n: object $O on $Hn"
	[ -n "$prevH" ] && [ "$Hn" != "$prevH" ] && break; prevH=$Hn
done
M=$Hn; rm -f /work/d3S.seen
st=$(s3 GET /$B/k); echo "  all online: GET k -> $st, body '$(cat /work/s3.body | cut -c1-20)'"
mm "$M"
st=$(s3r GET /$B/k); echo "  GET k -> $st, body '$(cat /work/s3.body | cut -c1-20)' (newest is version-$n) (500 answers before: $(n500))"
on "$M"
st=$(s3r GET /$B/k); echo "  after the maintenance: GET k -> $st, body '$(cat /work/s3.body | cut -c1-20)'"

echo "2. AbortMultipartUpload (default policy REP 2)"
B=d3s-mp-$T; echo "  create: $(s3 PUT /$B)"; sleep 6
: > /work/d3S.up
for i in $(seq 1 24); do s3 POST "/$B/mp-$i?uploads" > /dev/null; id=$(grep -o "<UploadId>[^<]*" /work/s3.body | cut -c11-); [ -n "$id" ] || continue; s3 PUT "/$B/mp-$i?partNumber=1&uploadId=$id" -T /work/d3S.obj > /dev/null; echo "mp-$i $id" >> /work/d3S.up; done
listed() { st=$(s3r GET "/$B?uploads&max-uploads=1000"); grep -o "<UploadId>[^<]*" /work/s3.body | cut -c11- > /work/d3S.listed; echo "$st, $(wc -l < /work/d3S.listed) uploads listed"; }
echo "  uploads created with one part each: $(wc -l < /work/d3S.up); list -> $(listed)"
abort() { # file of "key id" lines -> statuses and how many answered 204 but are still listed
	: > /work/d3S.ab; while read -r k id; do echo "$k $id $(s3 DELETE "/$B/$k?uploadId=$id")" >> /work/d3S.ab; done < "$1"
	sleep 3; listed > /dev/null
	echo "statuses: $(awk '{print $3}' /work/d3S.ab | sort | uniq -c | awk '{printf "%s x%s  ", $2, $1}'); answered 204 and still listed: $(awk '$3==204{print $2}' /work/d3S.ab | grep -cxFf /work/d3S.listed)"; }
head -4 /work/d3S.up > /work/d3S.up1; tail -n +5 /work/d3S.up > /work/d3S.up2
echo "  all online, abort of 4 -> $(abort /work/d3S.up1)"
mm s02
echo "  s02 in maintenance, abort of $(wc -l < /work/d3S.up2) -> $(abort /work/d3S.up2)"
on s02
echo "  after the maintenance: list -> $(listed)"
log "d3S done"
