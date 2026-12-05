# ME4: many parallel S3 clients while s03 is in maintenance. Bucket B excludes s03 (policy without-s03).
. /work/lib.sh; . /work/s3lib.sh
T=$(date +%s); B=pl-wo3-$T; W=${1:-16}
st() { neofs-cli control set-status --status $1 --endpoint "$(ctl s03)" -c /rig/cli/s03.yml 2>&1 | tail -1; }
echo "create $B: $(s3 PUT /$B -H "Content-Type: application/xml" -d "<CreateBucketConfiguration xmlns=\"http://s3.amazonaws.com/doc/2006-03-01/\"><LocationConstraint>without-s03</LocationConstraint></CreateBucketConfiguration>")"; sleep 8
head -c 4096 /dev/urandom > /work/s3.obj
echo "put 30: $(for i in $(seq 1 30); do s3 PUT /$B/pre-$i -T /work/s3.obj; echo; done | sort | uniq -c | tr "\n" " ")"
export AK SK GW B
worker() { end=$(( $(date +%s) + $1 )); while [ $(date +%s) -lt $end ]; do c=$(curl -s -o /dev/null -w "%{http_code}" --max-time 30 --aws-sigv4 "aws:amz:us-east-1:s3" --user "$AK:$SK" "http://$GW/$B/pre-$((RANDOM%30+1))"); echo "$(date +%s) $c"; done; }
export -f worker
load() { # label seconds
	: > /work/pl.out; seq 1 $W | xargs -P $W -I{} bash -c "worker $2" >> /work/pl.out 2>/dev/null
	t0=$(head -1 /work/pl.out | cut -d" " -f1)
	echo "  [$1] $W parallel clients, $2 s, GET on a bucket that does not use s03: $(awk -v t0=$t0 "{w=int((\$1-t0)/15); n[w]++; if (\$2!=200) f[w]++} END {for (i=0;i<=20;i++) if (n[i]) printf \"%ds: %d of %d fail  \", i*15, f[i]+0, n[i]}" /work/pl.out)| total: $(awk "{n++; if (\$2!=200) f++} END {printf \"%d of %d fail (%.1f%%)\", f+0, n, 100*f/n}" /work/pl.out)"
}
log "ME4 baseline"; load "all online" 30
st maintenance >/dev/null; sleep 1
log "ME4 s03 switched to maintenance"; load "maintenance, first 150 s" 150
E0=$(epoch); wait_epoch $((E0+2)); log "ME4 two epochs later"; load "maintenance, later" 90
st online >/dev/null; E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "ME4 s03 online again"; load "online again" 30
