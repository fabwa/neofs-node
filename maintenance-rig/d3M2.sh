# d3M2.sh [N] [NODE]
# AbortMultipartUpload through the S3 gateway (default settings, all eight nodes as peers,
# bucket with the default policy `REP 2`) while storage node NODE is in maintenance.
# N uploads with one part each; 20 are aborted with all nodes online, the others once each
# during the maintenance. After the maintenance, with all nodes online again:
#   - which of the uploads that were answered 204 are still listed by ListMultipartUploads
#   - which of those that are gone have left their part object in the container
. /work/lib.sh; . /work/s3lib.sh; . /work/d3/s3creds.sh
N=${1:-120}; M=${2:-s02}
T=$(date +%s)
nmof() { local v="HOST_$1"; r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "${!v}:" | awk '{print $4}'); echo "${r:-absent}"; }
head -c 2048 /dev/urandom > /work/d3M2.obj
log "d3M2 gateway, netmap ONLINE=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -c ONLINE)"
B=d3m2-$T; echo "  create: $(s3 PUT /$B)"; sleep 6
C=$(curl -s -I --max-time 20 --aws-sigv4 "aws:amz:us-east-1:s3" --user "$AK:$SK" "http://$GW/$B" | tr -d "\r" | awk -F": " 'tolower($1)=="x-container-id"{print $2}')
echo "  container $C, its nodes: $(neofs-cli container nodes -r "$(ep s01)" -c $CFG --cid "$C" 2>&1 | grep -o "BenchNode: s0[0-9]" | cut -c12- | sort | tr '\n' ' ')"
: > /work/d3M2.up
for i in $(seq 1 "$N"); do s3 POST "/$B/mp-$i?uploads" > /dev/null; id=$(grep -o "<UploadId>[^<]*" /work/s3.body | cut -c11-); [ -n "$id" ] || continue; s3 PUT "/$B/mp-$i?partNumber=1&uploadId=$id" -T /work/d3M2.obj > /dev/null; echo "mp-$i $id" >> /work/d3M2.up; done
list() { # -> /work/d3M2.listed (one upload ID per line); prints the status
	local st=000 i; for i in 1 2 3 4 5 6 7 8; do st=$(s3 GET "/$B?uploads&max-uploads=1000"); [ "$st" = 200 ] && break; sleep 1; done
	if [ "$st" = 200 ]; then grep -o "<UploadId>[^<]*" /work/s3.body | cut -c11- > /work/d3M2.listed; else echo "LISTING-FAILED" > /work/d3M2.listed; fi
	echo "$st"; }
inlist() { awk 'NR==FNR{l[$1]=1; next} ($1 in l){n++} END{print n+0}' /work/d3M2.listed -; }   # stdin: upload IDs
parts() { neofs-cli object search -r "$(ep s01)" -c $CFG --cid "$C" --filters "S3-MP-Upload EQ $1" --filters "S3-MetaType EQ multipartPart" 2>&1 | grep -cE "^[1-9A-HJ-NP-Za-km-z]{43,44}$"; }
echo "  uploads created with one part each: $(wc -l < /work/d3M2.up); ListMultipartUploads -> $(list), $(wc -l < /work/d3M2.listed) listed"
abort() { : > "$2"; while read -r k id; do echo "$k $id $(s3 DELETE "/$B/$k?uploadId=$id")" >> "$2"; done < "$1"; awk '{print $3}' "$2" | sort | uniq -c | awk '{printf "%s x%s  ", $2, $1}'; }
head -20 /work/d3M2.up > /work/d3M2.up1; tail -n +21 /work/d3M2.up > /work/d3M2.up2
echo "  all online, 20 aborts -> answers: $(abort /work/d3M2.up1 /work/d3M2.ab1)"
sleep 3; echo "    ListMultipartUploads -> $(list); of the 20 still listed: $(awk '{print $2}' /work/d3M2.ab1 | inlist)"
neofs-cli control set-status --status maintenance --endpoint "$(ctl "$M")" -c "/rig/cli/$M.yml" > /dev/null 2>&1
E0=$(epoch); wait_epoch $((E0+1)); sleep 6
echo "  $(date -u +%T) e=$(epoch) $M in maintenance, network map says $(nmof "$M")"
echo "  $M in maintenance, $(wc -l < /work/d3M2.up2) aborts -> answers: $(abort /work/d3M2.up2 /work/d3M2.ab2)"
for i in 1 2 3 4 5 6; do neofs-cli control set-status --status online --endpoint "$(ctl "$M")" -c "/rig/cli/$M.yml" > /dev/null 2>&1 && break; sleep 3; done
E0=$(epoch); wait_epoch $((E0+1)); sleep 6
echo "  $(date -u +%T) e=$(epoch) $M online again, network map says $(nmof "$M"); netmap ONLINE=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -c ONLINE)"
echo "  ListMultipartUploads -> $(list), $(wc -l < /work/d3M2.listed) listed"
echo "    of the $(awk '$3==204' /work/d3M2.ab2 | wc -l) uploads answered 204: still listed $(awk '$3==204{print $2}' /work/d3M2.ab2 | inlist)"
echo "    of the $(awk '$3==500' /work/d3M2.ab2 | wc -l) uploads answered 500: still listed $(awk '$3==500{print $2}' /work/d3M2.ab2 | inlist)"
gone=0; left=0
while read -r k id st; do [ "$st" = 204 ] || continue; [ "$(echo "$id" | inlist)" = 0 ] || continue; gone=$((gone+1)); [ "$(parts "$id")" -gt 0 ] && left=$((left+1)); done < /work/d3M2.ab2
echo "    of the $gone uploads answered 204 and not listed any more: part object still in the container for $left"
g1=0; l1=0; while read -r k id st; do g1=$((g1+1)); [ "$(parts "$id")" -gt 0 ] && l1=$((l1+1)); done < /work/d3M2.ab1
echo "    for comparison, of the $g1 aborted with all nodes online: part object still in the container for $l1"
log "d3M2 done"
