# gwE5.sh: for how long an S3 client gets errors after a storage node went into maintenance.
# One client, a bucket whose policy excludes s03; a round of 30 GET and 10 PUT about every 15 s.
. /work/lib.sh; . /work/s3lib.sh; . /work/d3/s3creds.sh
T=$(date +%s); B=tm-wo3-$T
st() { neofs-cli control set-status --status $1 --endpoint "$(ctl s03)" -c /rig/cli/s03.yml > /dev/null 2>&1; }
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$HOST_s03:" | awk '{print $4}'); echo "${r:-absent}"; }
echo "create $B: $(s3 PUT /$B -H "Content-Type: application/xml" -d "<CreateBucketConfiguration xmlns=\"http://s3.amazonaws.com/doc/2006-03-01/\"><LocationConstraint>without-s03</LocationConstraint></CreateBucketConfiguration>")"; sleep 8
head -c 4096 /dev/urandom > /work/s3.obj
echo "put 30: $(for i in $(seq 1 30); do s3 PUT /$B/pre-$i -T /work/s3.obj; echo; done | sort | uniq -c | tr "\n" " ")"
rn=0
round() { rn=$((rn+1)); t=$(( $(date +%s) - T0 ))
	g=$(for i in $(seq 1 30); do s3 GET /$B/pre-$i; echo; done | grep -vc '^200$')
	p=$(for i in $(seq 1 10); do s3 PUT /$B/new-$rn-$i -T /work/s3.obj; echo; done | grep -vc '^200$')
	echo "  +$t s, e=$(epoch), network map says $(nm): GET $g of 30 fail, PUT $p of 10 fail"; }
T0=$(date +%s); log "all online"; round
E0=$(epoch); wait_epoch $((E0+1)); sleep 20
st maintenance; T0=$(date +%s); log "set-status maintenance sent to s03, 20 s after an epoch change"
for i in $(seq 1 22); do round; sleep 8; done
st online; E0=$(epoch); wait_epoch $((E0+1)); sleep 5; T0=$(date +%s); log "s03 online again"; round
