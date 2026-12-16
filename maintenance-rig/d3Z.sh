# d3Z.sh
# How long DeleteBucket takes to answer 409 BucketNotEmpty, by the number of objects in the
# bucket (default policy REP 2, all nodes online). The gateway looks for one object
# (`SetCount(1)`), but its search helper follows the cursor to the end.
. /work/lib.sh; . /work/s3lib.sh; . /work/d3/s3creds.sh
T=$(date +%s); head -c 1024 /dev/urandom > /work/d3Z.obj
log "d3Z ($(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -c ONLINE) nodes ONLINE)"
for N in 2 50 200; do B=d3z-$N-$T
	echo "  bucket with $N objects: create -> $(s3 PUT /$B)"; sleep 6
	for i in $(seq 1 $N); do s3 PUT /$B/k$i -T /work/d3Z.obj > /dev/null; done; sleep 3
	st=$(s3 GET "/$B?list-type=2&max-keys=1000"); echo "  $N objects put, list -> $st with $(grep -o "<Key>" /work/s3.body | wc -l) keys"
	line="  DeleteBucket with $N objects:"
	for r in 1 2 3; do st=$(curl -s -o /work/s3.body -w "%{http_code} in %{time_total} s" --max-time 120 --aws-sigv4 "aws:amz:us-east-1:s3" --user "$AK:$SK" -X DELETE "http://$GW/$B"); line="$line ${st%% *} ($(grep -o "<Code>[^<]*" /work/s3.body | head -1 | cut -c7-)) ${st#* };"; done
	echo "$line"
	echo "  for comparison, list with max-keys=1 -> $(curl -s -o /work/s3.body -w "%{http_code} in %{time_total} s" --max-time 120 --aws-sigv4 "aws:amz:us-east-1:s3" --user "$AK:$SK" "http://$GW/$B?list-type=2&max-keys=1")"
done
echo "clean up"
for N in 2 50 200; do B=d3z-$N-$T
	s3 GET "/$B?list-type=2&max-keys=1000" > /dev/null; grep -o "<Key>[^<]*" /work/s3.body | cut -c6- > /work/d3Z.keys
	while read -r k; do s3 DELETE "/$B/$k" > /dev/null; done < /work/d3Z.keys; sleep 2
	echo "  $(wc -l < /work/d3Z.keys) objects deleted, DeleteBucket -> $(s3 DELETE /$B)"; done
log "d3Z done"
