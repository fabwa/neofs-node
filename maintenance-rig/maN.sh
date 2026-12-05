# MN: where the parts of EC 2/1 objects are (per node, asked on the node itself) before, during and after s03 is stopped.
. /work/lib.sh
ecid=$(cat /work/g1.ec.cid)
parts() { # oid -> "n1 n2 n3 n4" number of part objects each node holds for this parent
	o=""; for n in s01 s02 s03 s04; do c=$(timeout 20 neofs-cli object search -r "$(ep $n)" -c $CFG --cid "$ecid" --ttl 1 --filters "\$Object:split.parent EQ $1" 2>&1 | grep -cE "^[1-9A-HJ-NP-Za-km-z]{43,44}$"); o="$o$c"; done; echo "$o"; }
dist() { while read -r id; do parts "$id"; done < "$1" | sort | uniq -c | awk "{printf \"%s x%s  \", \$2, \$1}"; }
log "MN put $(put_n "$ecid" 30 s01 /work/MN.oids 2>/dev/null) EC 2/1 objects"; sleep 4
echo "  test of the listing for one object, per node (s01 s02 s03 s04): $(parts "$(head -1 /work/MN.oids)")"
while read -r id; do p=$(parts "$id"); [ "$(echo $p | cut -c3)" != 0 ] && echo "$id"; done < /work/MN.oids > /work/MN.on3
log "MN $(wc -l < /work/MN.on3) objects have a part on s03; parts per node s01 s02 s03 s04 (digits), all online: $(dist /work/MN.on3)"
dk s03 stop -t 20 nb-s03 >/dev/null 2>&1; E0=$(epoch); log "MN s03 stopped"
wait_epoch $((E0+1)); sleep 40; log "MN one epoch later (s03 cannot answer, its digit is 0): $(dist /work/MN.on3)"
wait_epoch $((E0+2)); sleep 20; log "MN two epochs later: $(dist /work/MN.on3)"
dk s03 start nb-s03 >/dev/null 2>&1; E0=$(epoch); wait_epoch $((E0+2)); sleep 20; log "MN two epochs after the start: $(dist /work/MN.on3)"
