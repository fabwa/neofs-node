# ME: what an S3 client gets through a gateway while storage node s03 is in maintenance.
# Two buckets: one with the default policy (REP 2 over the network), one whose policy excludes s03.
. /work/lib.sh; . /work/s3lib.sh
T=$(date +%s); B1=st-rep2-$T; B2=st-wo3-$T
st() { neofs-cli control set-status --status $1 --endpoint "$(ctl s03)" -c /rig/cli/s03.yml 2>&1 | tail -1; }
hist() { sort | uniq -c | awk "{printf \"%s x%s  \", \$2, \$1}"; }
echo "create $B1: $(s3 PUT /$B1)  create $B2: $(s3 PUT /$B2 -H "Content-Type: application/xml" -d "<CreateBucketConfiguration xmlns=\"http://s3.amazonaws.com/doc/2006-03-01/\"><LocationConstraint>without-s03</LocationConstraint></CreateBucketConfiguration>")"
sleep 8
head -c 4096 /dev/urandom > /work/s3.obj
for b in $B1 $B2; do echo "put 30 into $b: $(for i in $(seq 1 30); do s3 PUT /$b/pre-$i -T /work/s3.obj; echo; done | hist)"; done
for b in $B1 $B2; do c=$(curl -s -I --max-time 20 --aws-sigv4 "aws:amz:us-east-1:s3" --user "$AK:$SK" "http://$GW/$b" | tr -d "\r" | awk -F": " "tolower(\$1)==\"x-container-id\"{print \$2}"); echo "$b container $c nodes: $(neofs-cli container nodes -r "$(ep s01)" -c $CFG --cid "$c" 2>&1 | grep -o "BenchNode: s0[0-9]" | sort -u | tr "\n" " " | sed "s/BenchNode: //g")"; done
round() { # label
	rn=$((${rn:-0}+1))
	for b in $B1 $B2; do
		g=$(for r in 1 2; do for i in $(seq 1 30); do s3 GET /$b/pre-$i; echo; done; done | hist)
		h=$(for i in $(seq 1 30); do s3 HEAD /$b/pre-$i -I; echo; done | hist)
		p=$(for i in $(seq 1 20); do s3 PUT /$b/new-$rn-$i -T /work/s3.obj; echo; done | hist)
		l=$(for i in 1 2 3 4 5 6; do c=$(s3 GET "/$b?list-type=2&prefix=pre-&max-keys=1000"); echo "$c/$(grep -o "<Key>" /work/s3.body | wc -l)keys"; done | hist)
		echo "  [$1] $b: GET x60: $g| HEAD x30: $h| PUT x20: $p| LIST of the 30 pre- keys x6 (status/keys returned): $l"
	done
	gc=$(cat /work/g1.t.cid); e=0; inc=0; for i in 1 2 3 4 5 6 7 8; do r=$(timeout 30 neofs-cli object search -r "$(ep s05)" -c $CFG --cid "$gc" --filters "mtest EQ none" 2>&1); case "$r" in *maintenance*) e=$((e+1));; *incomplete*) inc=$((inc+1));; esac; done
	echo "  [$1] native search x8 through s05 (outside) in a container that includes s03: failed with maintenance=$e, flagged incomplete=$inc"
}
log "ME2 baseline"; round "all online"
dk s03 stop -t 20 nb-s03 >/dev/null 2>&1; sleep 2
log "ME2 s03 stopped (docker stop), same epoch"; round "first epoch"
E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "ME2 one epoch after the stop"; round "in the network map"
wait_epoch $((E0+3)); log "ME2 two epochs later"; round "+2 epochs"
echo "  last error body: $(grep -o "<Code>[^<]*</Code><Message>[^<]*" /work/s3.body | head -1 | cut -c1-200)"
dk s03 start nb-s03 >/dev/null 2>&1; E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "ME2 s03 started again"; round "online again"
