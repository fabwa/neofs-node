# d3A.sh mm|ctl
# REP 2 over s01..s04. Node s03 is put into maintenance (mm) or left online (ctl); then s04 is
# stopped like a failed node. Question: are the copies that s04 held re-created on a healthy node
# when s03 is only a RESERVE node of the object (it never held a copy)?
# Classes (placement order from `object nodes --short`, taken while all nodes are online):
#   K1: s04 is one of the two primary nodes, s03 is the first reserve node
#   K2: s04 is one of the two primary nodes, s03 is the second reserve node
# Counted per class: objects with two live copies on s01, s02, s03 (HEAD with TTL 1).
. /work/lib.sh
MODE=${1:-mm}; N=${2:-60}; T=d3A.$MODE
NODES="s01 s02 s03 s04"; export NODES
declare -A NAME; for n in "${!HOST[@]}"; do NAME[${HOST[$n]}]=$n; done
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$1:" | awk '{print $4}'); echo "${r:-absent}"; }
c=$(mk_container "REP 2 IN X CBF 2 SELECT 2 FROM F AS X FILTER BenchNode EQ s01 OR BenchNode EQ s02 OR BenchNode EQ s03 OR BenchNode EQ s04 AS F")
[ -n "$c" ] || { echo "container not created"; exit 1; }
sleep 5
log "$T container $c, epoch length $(neofs-cli netmap netinfo -r "$(ep s01)" -c $CFG 2>&1 | awk '/Epoch duration/{print $3}') s"
echo "  stored through s05: $(put_n "$c" "$N" s05 /work/$T.ids 2>/dev/null) of $N"
sleep 20
: > /work/$T.order
while read -r id; do
	o=$(neofs-cli object nodes -r "$(ep s01)" -c $CFG --cid "$c" --oid "$id" --short 2>&1 | grep -oE 'grpc://[0-9.]+' | sed 's#grpc://##' | while read -r ip; do printf '%s ' "${NAME[$ip]}"; done)
	echo "$id $o" >> /work/$T.order
done < /work/$T.ids
awk '($2=="s04"||$3=="s04") && $2!="s03" && $3!="s03" && $4=="s03" {print $1}' /work/$T.order > /work/$T.K1
awk '($2=="s04"||$3=="s04") && $2!="s03" && $3!="s03" && $5=="s03" {print $1}' /work/$T.order > /work/$T.K2
echo "  classes: K1 (s04 primary, s03 first reserve) $(wc -l < /work/$T.K1), K2 (s04 primary, s03 second reserve) $(wc -l < /work/$T.K2), of $(wc -l < /work/$T.order)"
two() { # idfile label -> "x of y with two live copies on s01,s02,s03"
	state "$c" "$1" "$T.$2" > /dev/null
	awk '{ s=substr($2,1,3); n=gsub(/H/,"H",s); if (n>=2) t++ } END { printf "%d of %d", t+0, NR }' "/work/state.$T.$2"
}
show() { echo "  $(date -u +%T) e=$(epoch) $1: s03=$(nm "$HOST_s03") s04=$(nm "$HOST_s04") | two live copies: K1 $(two /work/$T.K1 K1), K2 $(two /work/$T.K2 K2)"; }
show "all online"
if [ "$MODE" = mm ]; then
	neofs-cli control set-status --status maintenance --endpoint "$(ctl s03)" -c /rig/cli/s03.yml > /dev/null 2>&1
	E0=$(epoch); wait_epoch $((E0+1)); sleep 6
	show "s03 in maintenance"
fi
dk s04 stop -t 20 nb-s04 > /dev/null 2>&1
log "$T s04 stopped"
for i in 1 2 3 4 5 6 7 8; do sleep 110; show "s04 stopped, step $i"; done
echo "  copies of K1 per node (s01 s02 s03 s04; H holds, - not found, M maintenance, E no answer):"; awk '{print $2}' "/work/state.$T.K1" | sort | uniq -c | sed 's/^/    /'
echo "  copies of K2 per node:"; awk '{print $2}' "/work/state.$T.K2" | sort | uniq -c | sed 's/^/    /'
if [ "$MODE" = mm ]; then
	for i in 1 2 3 4 5 6 7 8 9 10; do neofs-cli control set-status --status online --endpoint "$(ctl s03)" -c /rig/cli/s03.yml > /dev/null 2>&1 && break; sleep 3; done
	E0=$(epoch); wait_epoch $((E0+1)); sleep 6
	log "$T s03 online again"
	for i in 1 2 3; do sleep 110; show "s03 online again, s04 still stopped, step $i"; done
fi
dk s04 start nb-s04 > /dev/null 2>&1; sleep 30
E0=$(epoch); wait_epoch $((E0+2)); sleep 6
show "s04 started again"
log "$T netmap ONLINE=$(neofs-cli netmap snapshot -r "$(ep s07)" -c $CFG 2>&1 | grep -c ONLINE)"
neofs-cli container delete -r "$(ep s01)" -c $CFG --cid "$c" --await > /dev/null 2>&1 && echo "  container deleted"
log "$T done"
