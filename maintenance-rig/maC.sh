# MC: search, erasure-coded container and two nodes in maintenance at once. Group g1 (s01..s04).
. /work/lib.sh
cid=$(cat /work/g1.t.cid); ecid=$(cat /work/g1.ec.cid); NODES="s01 s02 s03 s04"; export NODES; tag=mc$(date +%s)
st() { neofs-cli control set-status --status $2 --endpoint "$(ctl $1)" -c /rig/cli/$1.yml 2>&1 | tail -1; }
putattr() { # cid n via out
	: > "$4"; for i in $(seq 1 $2); do head -c 2048 /dev/urandom > /work/tmp.$$; o=$(neofs-cli object put -r "$(ep $3)" -c $CFG --cid "$1" --file /work/tmp.$$ --attributes mtest=$tag --no-progress 2>&1 | awk "/ID:/{print \$NF}" | head -1); [ -n "$o" ] && echo "$o" >> "$4"; done; rm -f /work/tmp.$$; wc -l < "$4"; }
srch() { # cid via -> number of ids found, or the error
	r=$(timeout 30 neofs-cli object search -r "$(ep $2)" -c $CFG --cid "$1" --filters "mtest EQ $tag" 2>&1); n=$(echo "$r" | grep -cE "^[1-9A-HJ-NP-Za-km-z]{43,44}$"); case "$r" in *incomplete*) echo "$n (says: may be incomplete)";; *maintenance*) echo "error: maintenance";; *rror*|*rpc*) echo "error: $(echo "$r" | tail -1 | cut -c1-80)";; *) echo "$n";; esac; }
rd() { # cid file via tries [get]
	ok=0; m=0; nf=0; o=0
	while read -r id _; do for i in $(seq 1 $4); do
		if [ "${5:-}" = get ]; then r=$(timeout 30 neofs-cli object get -r "$(ep $3)" -c $CFG --cid "$1" --oid "$id" --file /work/rd.tmp --no-progress 2>&1; rm -f /work/rd.tmp); else r=$(timeout 20 neofs-cli object head -r "$(ep $3)" -c $CFG --cid "$1" --oid "$id" 2>&1); fi
		case "$r" in *maintenance*) m=$((m+1));; *"not found"*) nf=$((nf+1));; *"ID: "*|*"saved"*|*"uccess"*) ok=$((ok+1));; *) o=$((o+1));; esac
	done; done < "$2"
	echo "ok=$ok maintenance=$m notfound=$nf other=$o"
}
log "MC put: $(putattr "$cid" 24 s01 /work/MC.rep) REP objects, $(putattr "$ecid" 16 s01 /work/MC.ec) EC 2/1 objects"; sleep 3
state "$cid" /work/MC.rep MCrep >/dev/null
echo "  all online: search finds (of 24) via s01: $(srch $cid s01), s02: $(srch $cid s02), s05 (outside): $(srch $cid s05); EC (of 16) via s01: $(srch $ecid s01), s05: $(srch $ecid s05)"
echo "  all online: EC HEAD via s02: $(rd $ecid /work/MC.ec s02 1) | EC GET via s05: $(rd $ecid /work/MC.ec s05 1 get)"
st s03 maintenance >/dev/null; E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "MC s03 in maintenance (network map shows it)"
echo "  search finds (of 24) via s01: $(srch $cid s01), s02: $(srch $cid s02), s04: $(srch $cid s04), s05 (outside): $(srch $cid s05); EC (of 16) via s01: $(srch $ecid s01), s05: $(srch $ecid s05)"
echo "  EC HEAD x2 via s01: $(rd $ecid /work/MC.ec s01 2) | via s02: $(rd $ecid /work/MC.ec s02 2) | via s05: $(rd $ecid /work/MC.ec s05 2)"
echo "  EC GET x2 via s01: $(rd $ecid /work/MC.ec s01 2 get) | via s05: $(rd $ecid /work/MC.ec s05 2 get)"
echo "  EC PUT via s01: $(putattr "$ecid" 8 s01 /work/MC.ec2) of 8 acknowledged; via s05: $(putattr "$ecid" 8 s05 /work/MC.ec3) of 8 acknowledged"
head -6 /work/MC.ec > /work/MC.ecdel; echo "  EC DELETE of 6 via s01: $(del_n "$ecid" /work/MC.ecdel s01 /work/MC.ecdelout)"
st s01 maintenance >/dev/null; E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "MC s01 and s03 both in maintenance: $(neofs-cli netmap snapshot -r "$(ep s02)" -c $CFG 2>&1 | grep -c MAINTENANCE) nodes MAINTENANCE in the network map"
awk "{ if (\$2 ~ /^H.H.$/) print \$1 }" /work/state.MCrep > /work/MC.both; awk "{ if (\$2 !~ /^H.H.$/) print \$1 }" /work/state.MCrep > /work/MC.other
echo "  $(wc -l < /work/MC.both) REP objects with both copies on s01+s03: HEAD x2 via s02: $(rd $cid /work/MC.both s02 2) | via s05: $(rd $cid /work/MC.both s05 2)"
echo "  $(wc -l < /work/MC.other) REP objects with a copy on s02 or s04: HEAD x2 via s02: $(rd $cid /work/MC.other s02 2) | via s05: $(rd $cid /work/MC.other s05 2)"
echo "  EC 2/1 objects (not deleted): HEAD x2 via s02: $(tail -10 /work/MC.ec > /work/MC.ecrest; rd $ecid /work/MC.ecrest s02 2) | GET via s05: $(rd $ecid /work/MC.ecrest s05 1 get)"
echo "  search REP (of 24) via s02: $(srch $cid s02), s05: $(srch $cid s05)"
st s01 online >/dev/null; st s03 online >/dev/null; E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "MC both online again: $(neofs-cli netmap snapshot -r "$(ep s02)" -c $CFG 2>&1 | grep -c MAINTENANCE) nodes MAINTENANCE; search REP via s05: $(srch $cid s05)"
