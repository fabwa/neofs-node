# MP8: a node in maintenance gets a changed attribute by a configuration reload (SIGHUP). usage: maP8.sh NODE
. /work/lib.sh
N=$1; hostv="HOST_$N"; H=${!hostv}
cid=$(cat /work/g1.t.cid); oid=$(head -1 /work/MP8.absent)
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$H:" | awk "{print \$4}"); echo "${r:-absent}"; }
price() { neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -A12 "$H:" | awk "/Price:/{print \$2; exit}"; }
hc() { neofs-cli control healthcheck --endpoint "$(ctl $N)" -c /rig/cli/$N.yml 2>&1 | head -1 | sed "s/Network status: //"; }
cmd() { r=$(neofs-cli control set-status --status $1 --endpoint "$(ctl $N)" -c /rig/cli/$N.yml 2>&1); echo "exit=$? $(echo "$r" | tr "\n" " " | cut -c1-120)"; }
tick() { e=$(epoch); while [ "$(epoch)" = "$e" ]; do sleep 0.2; done; }
# a HEAD of an object the node does not have, asked on the node itself: a node in maintenance answers 1027, any other 2049
ask() { r=$(timeout 20 neofs-cli object head -r "$(ep $N)" -c $CFG --cid "$cid" --oid "$oid" --ttl 1 2>&1); case "$r" in *maintenance*) echo "refuses (1027)";; *"not found"*) echo "serves (2049 for an object it does not have)";; *) echo "other: $(echo "$r" | tr "\n" " " | cut -c1-100)";; esac; }
line() { echo "  $1: network map says $(nm), Price there $(price); node says $(hc); asked on the node itself: $(ask)"; }
setprice() { ssh -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null root@$H "sed -i \"s/Price:[0-9]*/Price:$1/\" /var/lib/docker/volumes/nb-$N-etc/_data/config.yml && docker kill -s HUP nb-$N" >/dev/null 2>&1; }
log "MP8 $N start: version $(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep -A12 "$H:" | awk "/Version:/{print \$2; exit}")"; line "online"
tick; sleep 2; echo "  set-status maintenance: $(cmd maintenance)"; tick; tick; sleep 3; line "in maintenance"
tick; sleep 3; setprice 11; echo "  attribute Price changed in the configuration, SIGHUP sent"; sleep 3; line "3 s later"
tick; tick; sleep 4; line "two epoch changes later"
echo "  set-status online: $(cmd online)"; sleep 3; line "3 s later"
log "MP8 $N restoring"
if [ "$(ask | cut -c1-7)" = refuses ]; then tick; sleep 3; cmd maintenance >/dev/null; tick; tick; sleep 3; tick; sleep 3; cmd online >/dev/null; fi
tick; sleep 3; setprice 10; tick; tick; sleep 4; line "end"
log "MP8 $N done: netmap ONLINE=$(neofs-cli netmap snapshot -r "$(ep s07)" -c $CFG 2>&1 | grep -c ONLINE)"
