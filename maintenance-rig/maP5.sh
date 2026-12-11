# MP5: tombstones that the client formed and signed itself ("ready" objects), sent through an outside node (s05)
# while s03 is in maintenance. Group g1 (REP 2 on s01..s04). For comparison: neofs-cli object delete through s05.
. /work/lib.sh
cid=$(cat /work/g1.t.cid); NODES="s01 s02 s03 s04"; export NODES
letters() { state "$cid" "$1" "$2" >/dev/null; awk "{print \$2}" "/work/state.$2" | sort | uniq -c | awk "{printf \"%s x%s  \", \$2, \$1}"; }
norm() { sed -E "s/[1-9A-HJ-NP-Za-km-z]{43,44}/<id>/g" | tr -s " "; }
tick() { e=$(epoch); while [ "$(epoch)" = "$e" ]; do sleep 0.2; done; }
st() { neofs-cli control set-status --status $1 --endpoint "$(ctl s03)" -c /rig/cli/s03.yml >/dev/null 2>&1; }
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$HOST_s03:" | awk "{print \$4}"); echo "${r:-absent}"; }
put_n "$cid" 40 s01 /work/MP5.pre >/dev/null 2>&1; sleep 3; state "$cid" /work/MP5.pre MP50 >/dev/null
awk "{ if (substr(\$2,3,1)==\"H\") print \$1 }" /work/state.MP50 | head -16 > /work/MP5.all
head -8 /work/MP5.all > /work/MP5.ready; tail -n +9 /work/MP5.all > /work/MP5.cli
tick; sleep 2; st maintenance; tick; tick; sleep 3
log "MP5 s03 in maintenance, network map says $(nm); versions: $(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | awk "/Version:/{print \$2}" | sort | uniq -c | tr "\n" " ")"
echo "  objects s03 holds, per node (s01 s02 s03 s04; H has it, M maintenance, R already removed, - not found): ready set $(letters /work/MP5.ready MP5a) | cli set $(letters /work/MP5.cli MP5b)"
E=$(epoch)
echo "  ready tombstones through s05 (outside node), what the tool printed:"; /work/tsput -ep "$(ep s05)" -cid "$cid" -exp $((E+60)) $(cat /work/MP5.ready) 2>&1 | norm | sed -E "s/^<id> tombstone <id>: //" | sort | uniq -c | sed "s/^/      /"
echo "  neofs-cli object delete through s05, what the CLI printed:"; while read -r id; do r=$(neofs-cli object delete -r "$(ep s05)" -c $CFG --cid "$cid" --oid "$id" 2>&1); echo "exit=$? $(echo "$r" | tr "\n" " " | norm | cut -c1-120)"; done < /work/MP5.cli | sort | uniq -c | sed "s/^/      /"
sleep 3
echo "  during the maintenance: ready set $(letters /work/MP5.ready MP5c) | cli set $(letters /work/MP5.cli MP5d)"
tick; sleep 3; st online; sleep 4
echo "  4 s after set-status online (network map still says $(nm)): ready set $(letters /work/MP5.ready MP5e) | cli set $(letters /work/MP5.cli MP5f)"
tick; tick; sleep 5
log "MP5 done: network map says $(nm); ready set $(letters /work/MP5.ready MP5g) | cli set $(letters /work/MP5.cli MP5h)"
