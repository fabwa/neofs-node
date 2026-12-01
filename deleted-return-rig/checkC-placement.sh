. /work/lib.sh
cid=$(cat /work/g1.t.cid)
order() { neofs-cli object nodes -r "$(ep s02)" -c $CFG --cid "$cid" --oid "$1" 2>&1 | grep -o "BenchNode: s0[0-9]" | grep -o "s0[0-9]" | tr "\n" " "; }
export -f order; export cid
one() { o=$1; ord=$(order $o); set -- $ord; res=acked; grep -q "^$o ERR" /work/C.del && res=REFUSED; t=$(awk -v o=$o "\$1==o{print \$2}" /work/C.del); ts=$(awk -v t="$t" "\$1==t{print \$2}" /work/state.C-1.tombstones.in-maintenance); echo "first=$1 second=$2 delete=$res tombstone_during_maintenance=${ts:-none}"; }
export -f one
cat /work/C.oids | xargs -P 6 -I{} bash -c "one {}" | sort | uniq -c
