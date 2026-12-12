# d3D.sh early|late   (run with epochs of 180 s)
# REP 2 over s01..s04. Node s03 gets `set-status maintenance` and is then switched off (docker stop):
#   early: 10 s after the command, i.e. before the network map shows MAINTENANCE
#   late:  after the next epoch change, when the network map shows MAINTENANCE
# Counted for the objects with a copy on s03: how many have two live copies on s01, s02, s04
# (HEAD with TTL 1), i.e. how many copies the other nodes re-created.
. /work/lib.sh
MODE=${1:-early}; T=d3D.$MODE
NODES="s01 s02 s03 s04"; export NODES
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$HOST_s03:" | awk '{print $4}'); echo "${r:-absent}"; }
c=$(mk_container "REP 2 IN X CBF 2 SELECT 2 FROM F AS X FILTER BenchNode EQ s01 OR BenchNode EQ s02 OR BenchNode EQ s03 OR BenchNode EQ s04 AS F")
[ -n "$c" ] || { echo "container not created"; exit 1; }
sleep 5
log "$T container $c, epoch length $(neofs-cli netmap netinfo -r "$(ep s01)" -c $CFG 2>&1 | awk '/Epoch duration/{print $3}') s"
echo "  stored through s05: $(put_n "$c" 48 s05 /work/$T.ids 2>/dev/null) of 48"
sleep 15
state "$c" /work/$T.ids "$T.0" > /dev/null
awk 'substr($2,3,1)=="H"{print $1}' "/work/state.$T.0" > /work/$T.L
two() { state "$c" /work/$T.L "$T.x" > /dev/null; awk '{ s=substr($2,1,2) substr($2,4,1); n=gsub(/H/,"H",s); if (n>=2) t++ } END { printf "%d of %d", t+0, NR }' "/work/state.$T.x"; }
show() { echo "  $(date -u +%T) e=$(epoch) $1: network map says $(nm) | objects of s03 with two live copies elsewhere: $(two)"; }
show "all online"
E0=$(epoch); wait_epoch $((E0+1)); sleep 3
neofs-cli control set-status --status maintenance --endpoint "$(ctl s03)" -c /rig/cli/s03.yml > /dev/null 2>&1
echo "  $(date -u +%T) e=$(epoch) set-status maintenance sent"
if [ "$MODE" = early ]; then sleep 10; else E1=$(epoch); wait_epoch $((E1+1)); sleep 10; fi
show "before the stop"
dk s03 stop -t 20 nb-s03 > /dev/null 2>&1; ES=$(epoch)
log "$T s03 switched off"
for t in 55 55 50; do sleep $t; show "switched off"; done
wait_epoch $((ES+1)); sleep 45; show "one epoch change later"
sleep 60; show "another minute later"
dk s03 start nb-s03 > /dev/null 2>&1; sleep 25
for i in 1 2 3 4 5 6; do neofs-cli control set-status --status online --endpoint "$(ctl s03)" -c /rig/cli/s03.yml > /dev/null 2>&1 && break; sleep 3; done
E0=$(epoch); wait_epoch $((E0+1)); sleep 8
echo "  $(date -u +%T) e=$(epoch) s03 started and set online, network map says $(nm); netmap ONLINE=$(neofs-cli netmap snapshot -r "$(ep s07)" -c $CFG 2>&1 | grep -c ONLINE)"
neofs-cli container delete -r "$(ep s01)" -c $CFG --cid "$c" --await > /dev/null 2>&1 && echo "  container deleted"
log "$T done"
