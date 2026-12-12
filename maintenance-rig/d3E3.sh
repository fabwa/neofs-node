# d3E3.sh [NODE]
# An upload that is in progress through NODE (fed at about 32 MiB/s, 640 MiB, about 20 s) when
#   a) nothing happens (control),
#   b) `set-status maintenance` arrives 6 s after the start,
#   c) the node is stopped gracefully (`docker stop -t 60`) 6 s after the start.
# Shown: what the client is told, and how many objects the container holds before and after
# (stored = physical objects, visible = objects a user can list).
. /work/lib.sh
N=${1:-s08}; T=d3E3.$N
NODES="s05 s06 s07 s08"; export NODES
v="HOST_$N"; H=${!v}
norm() { sed -E "s/[1-9A-HJ-NP-Za-km-z]{43,44}/<id>/g" | tr "\n" " " | tr -s " " | cut -c1-260; }
c=$(mk_container "REP 2 IN X CBF 2 SELECT 2 FROM F AS X FILTER BenchNode EQ s05 OR BenchNode EQ s06 OR BenchNode EQ s07 OR BenchNode EQ s08 AS F")
[ -n "$c" ] || { echo "container not created"; exit 1; }
sleep 5
log "$T node $N, container $c"
phy() { neofs-cli object search -r "$(ep s05)" -c $CFG --cid "$c" --phy 2>&1 | grep -cE "^[1-9A-HJ-NP-Za-km-z]{43,44}$"; }
roots() { neofs-cli object search -r "$(ep s05)" -c $CFG --cid "$c" --root 2>&1 | grep -cE "^[1-9A-HJ-NP-Za-km-z]{43,44}$"; }
upload() { # label action
	p0=$(phy); r0=$(roots); t0=$(date +%s)
	rm -f /work/$T.fifo; mkfifo /work/$T.fifo
	( for i in $(seq 1 40); do head -c 16777216 /dev/urandom; sleep 0.45; done > /work/$T.fifo 2>/dev/null ) &
	( timeout 300 neofs-cli object put -r "$(ep "$N")" -c $CFG --cid "$c" --file /work/$T.fifo --no-progress -t 240s > /work/$T.put 2>&1; echo "exit=$?" >> /work/$T.put ) &
	sleep 6; a=$(( $(date +%s) - t0 )); eval "$2"
	wait
	echo "  $1 (action after $a s): upload ended after $(( $(date +%s) - t0 )) s: $(norm < /work/$T.put)"
	sleep 10
	echo "    objects in the container before -> after: stored $p0 -> $(phy), visible $r0 -> $(roots)"
	rm -f /work/$T.fifo
}
upload "control, no interruption" "true"
upload "set-status maintenance" "neofs-cli control set-status --status maintenance --endpoint $(ctl "$N") -c /rig/cli/$N.yml > /dev/null 2>&1"
for i in 1 2 3 4 5 6; do neofs-cli control set-status --status online --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" > /dev/null 2>&1 && break; sleep 3; done
sleep 25
upload "docker stop -t 60" "docker -H ssh://root@$H stop -t 60 nb-$N > /dev/null 2>&1"
dk "$N" start "nb-$N" > /dev/null 2>&1; sleep 30
sleep 25
echo "  $(date -u +%T) e=$(epoch) $N started again; netmap ONLINE=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -c ONLINE)"
sleep 90
echo "    90 s later: stored $(phy), visible $(roots)"
neofs-cli container delete -r "$(ep s01)" -c $CFG --cid "$c" --await > /dev/null 2>&1 && echo "  container deleted"
log "$T done"
