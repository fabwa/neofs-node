#!/usr/bin/env bash
# On the harness host: run a script from /root/dr/work inside the toolbox.
# usage: run.sh SCRIPT [args]
docker run --rm --network host -v /root/neofs-bench/.rig:/rig -v /root/dr/work:/work -v /root/.ssh/neofs-bench:/root/.ssh:ro --entrypoint bash neofs-bench:dr "/work/$1" "${@:2}"
