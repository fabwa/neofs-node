# metric.sh NODE: what the node's metric for its network state shows while it goes into maintenance and back.
. /work/lib.sh
N=${1:-s05}; v="HOST_$N"; H=${!v}
m() { curl -s --max-time 10 "http://$H:9090/metrics" | grep -v '^#' | grep 'netmap_status' | tr '\n' ' '; }
nm() { r=$(neofs-cli netmap snapshot -r "$(ep s01)" -c $CFG 2>&1 | grep "$H:" | awk '{print $4}'); echo "${r:-absent}"; }
st() { neofs-cli control set-status --status "$1" --endpoint "$(ctl "$N")" -c "/rig/cli/$N.yml" > /dev/null 2>&1; }
log "$N online: network map $(nm); metric: $(m)" | sed "s/$H/$N/g"
st maintenance; sleep 3
log "$N 3 s after set-status maintenance: network map $(nm); metric: $(m)" | sed "s/$H/$N/g"
E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "$N after the epoch change: network map $(nm); metric: $(m)" | sed "s/$H/$N/g"
st online; E0=$(epoch); wait_epoch $((E0+1)); sleep 5
log "$N after set-status online and an epoch change: network map $(nm); metric: $(m)" | sed "s/$H/$N/g"
