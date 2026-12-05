# ML: as MB, but the deletes of objects s03 holds go through an OUTSIDE node (s05). Writes and deletes while s03 is in maintenance for $1 epochs, then its return.
# Group g1 (s01..s04, REP 2 on four nodes). Letters per node: H has it, R already removed, - not found, M maintenance, E error.
. /work/lib.sh
D=$1; cid=$(cat /work/g1.t.cid); NODES="s01 s02 s03 s04"; export NODES; tag=ML$D
letters() { state "$cid" "/work/$tag.$1" "$tag.$2" >/dev/null; awk "{print \$2}" "/work/state.$tag.$2" | sort | uniq -c | awk "{printf \"%s x%s  \", \$2, \$1}"; }
reads() { # file node tries: what a client gets with default TTL
	ok=0; rem=0; nf=0; m=0; o=0
	while read -r id _; do for i in $(seq 1 $3); do
		r=$(timeout 20 neofs-cli object head -r "$(ep $2)" -c $CFG --cid "$cid" --oid "$id" 2>&1)
		case "$r" in *"already removed"*) rem=$((rem+1));; *"not found"*) nf=$((nf+1));; *maintenance*) m=$((m+1));; *"ID: "*) ok=$((ok+1));; *) o=$((o+1));; esac
	done; done < "/work/$tag.$1"
	echo "served=$ok removed=$rem notfound=$nf maintenance=$m other=$o"
}
st() { neofs-cli control set-status --status $1 --endpoint "$(ctl s03)" -c /rig/cli/s03.yml 2>&1 | tail -1; }
log "$tag put 40 objects via s01"
put_n "$cid" 40 s01 /work/$tag.pre >/dev/null 2>&1; sleep 3
state "$cid" /work/$tag.pre $tag.pre0 >/dev/null
awk "{ if (substr(\$2,3,1)==\"H\") print \$1 }" /work/state.$tag.pre0 | head -16 > /work/$tag.del
awk "{ if (substr(\$2,3,1)!=\"H\") print \$1 }" /work/state.$tag.pre0 | head -8 > /work/$tag.del2
st maintenance >/dev/null
log "$tag s03 switched to maintenance; same epoch (network map still says online):"
echo "  PUT via s01 (container node): $(put_n "$cid" 8 s01 /work/$tag.put0a 2>/dev/null) of 8 acknowledged"
echo "  PUT via s05 (outside node): $(put_n "$cid" 8 s05 /work/$tag.put0b 2>/dev/null) of 8 acknowledged"
E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "$tag network map shows maintenance"
echo "  PUT via s01: $(put_n "$cid" 12 s01 /work/$tag.put1a 2>/dev/null) of 12 acknowledged"
echo "  PUT via s05: $(put_n "$cid" 12 s05 /work/$tag.put1b 2>/dev/null) of 12 acknowledged"
cat /work/$tag.put1a /work/$tag.put1b > /work/$tag.put1
echo "  where the new objects are (s01 s02 s03 s04): $(letters put1 put1)"
echo "  DELETE of 16 objects s03 holds, via s05 (outside node): $(del_n "$cid" /work/$tag.del s05 /work/$tag.delout)"
echo "  DELETE of 8 objects s03 does not hold, via s05: $(del_n "$cid" /work/$tag.del2 s05 /work/$tag.del2out)"
grep -v " ERR" /work/$tag.delout | cut -d" " -f1 > /work/$tag.deleted
echo "  the $(wc -l < /work/$tag.deleted) deleted objects s03 holds, per node: $(letters deleted delmm)"
wait_epoch $((E0+1+D)); sleep 3
log "$tag $D epochs in maintenance; before going online: deleted objects per node: $(letters deleted before)"
st online >/dev/null; sleep 4
log "$tag s03 set online (flag cleared, network map follows)"
echo "  deleted objects, asked on each node itself: $(letters deleted after0)"
echo "  client reads of the deleted objects via s05 (outside), 4 tries each: $(reads deleted s05 4)"
echo "  client reads of the deleted objects via s02, 2 tries each: $(reads deleted s02 2)"
echo "  objects written during maintenance, per node: $(letters put1 p0)"
En=$(epoch)
for i in 1 2 3 4 5 6 7 8; do wait_epoch $((En+i)); sleep 20
	echo "  online +$i epochs (e=$(epoch)): deleted: $(letters deleted a$i)| via s05 x2: $(reads deleted s05 2) | written during maintenance: $(letters put1 p$i)"
done
log "$tag done"
