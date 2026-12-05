# MI: objects larger than the maximum object size (split into parts) while s03 is in maintenance. Group g1.
. /work/lib.sh
cid=$(cat /work/g1.t.cid); SZ=$((70*1024*1024))
st() { neofs-cli control set-status --status $1 --endpoint "$(ctl s03)" -c /rig/cli/s03.yml 2>&1 | tail -1; }
head -c $SZ /dev/urandom > /work/big.bin
putbig() { # via n out
	: > "$3"; ok=0; for i in $(seq 1 $2); do r=$(timeout 300 neofs-cli object put -r "$(ep $1)" -c $CFG --cid "$cid" --file /work/big.bin --no-progress 2>&1); o=$(echo "$r" | awk "/ID:/{print \$NF}" | head -1); if [ -n "$o" ]; then echo "$o" >> "$3"; ok=$((ok+1)); else echo "    put error: $(echo "$r" | tail -1 | cut -c1-160)"; fi; done; echo "$ok of $2 acknowledged"; }
getbig() { # file via
	ok=0; m=0; o=0; while read -r id; do r=$(timeout 300 neofs-cli object get -r "$(ep $2)" -c $CFG --cid "$cid" --oid "$id" --file /work/big.out --no-progress 2>&1); if [ -s /work/big.out ] && [ "$(stat -c %s /work/big.out)" = "$SZ" ]; then ok=$((ok+1)); else case "$r" in *maintenance*) m=$((m+1));; *) o=$((o+1)); echo "    get error: $(echo "$r" | tail -1 | cut -c1-160)";; esac; fi; rm -f /work/big.out; done < "$1"; echo "ok=$ok maintenance=$m other=$o"; }
log "MI all online: PUT of 70 MiB objects via s01: $(putbig s01 4 /work/MI.pre)"
echo "  GET via s02: $(getbig /work/MI.pre s02) | via s05 (outside): $(getbig /work/MI.pre s05)"
st maintenance >/dev/null; E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "MI s03 in maintenance (network map shows it)"
echo "  GET of the 4 existing objects via s01: $(getbig /work/MI.pre s01) | via s02: $(getbig /work/MI.pre s02) | via s04: $(getbig /work/MI.pre s04) | via s05 (outside): $(getbig /work/MI.pre s05)"
echo "  PUT via s01: $(putbig s01 3 /work/MI.new1)"
echo "  PUT via s05 (outside): $(putbig s05 3 /work/MI.new2)"
st online >/dev/null; E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "MI s03 online again: GET of the 4 via s05: $(getbig /work/MI.pre s05)"
cat /work/MI.pre /work/MI.new1 /work/MI.new2 2>/dev/null > /work/MI.all; echo "  cleanup: $(del_n "$cid" /work/MI.all s01 /work/MI.delout)"; rm -f /work/big.bin
