# Cluster runs for "maintenance mode"

Scripts and logs of the runs quoted in the issue. They use `neofs-cli`,
`curl` (for the S3 gateway) and `docker stop` / `docker start` only, and
expect a running cluster described by a `rig.json` as
[neofs-bench](https://github.com/nspcc-dev/neofs-bench) writes it: storage
nodes named `s01`..`s08` with a `BenchNode` attribute, a user wallet, one
`neofs-cli` config per node for the control service, two S3 gateways.

The cluster: 4 inner ring nodes and 8 storage nodes, one per machine
(2 vCPU, 4 GB), built from master 036198df6 (the code involved is the same
in release 0.59.0); two shards per storage node, write cache off, 60 s
epochs, node configuration at its defaults; contract cleanup threshold 3;
S3 gateway 0.48.1 with all eight nodes as `peers`. Containers: `g1` is
`REP 2 IN X CBF 2 SELECT 2` over `s01`-`s04` (two holders per object, two
reserve nodes), `g2` the same over `s05`-`s08`, `g1.ec` is
`EC 2/1 IN X CBF 1 SELECT 4` over `s01`-`s04`. The node that is put into
maintenance or stopped is `s03` (`s07` in `maA.sh`, `s06` in `maG.sh`,
`s08` in `maF.sh`). "Outside node" is `s05`, which is in none of the `g1`
containers.

| Section of the issue | Script | Log |
|---|---|---|
| 1, REP, EC and search rows | `maJ.sh` | `logs/logs-MJ.log` |
| 1, DELETE row | `maM2.sh` | `logs/logs-MM2.log` (an earlier run, `maM.sh`, gave 2 of 10 and 0 of 10; its log cuts the error text) |
| 1, 70 MiB rows | `maI.sh`, `maI2.sh` | `logs/logs-MI.log`, `logs/logs-MI2.log` |
| 2, deletes through an outside node, two and seven epochs | `maL.sh 2`, `maL.sh 7` | `logs/logs-ML2.log`, `logs/logs-ML7.log` |
| 2, what the client is told for such a delete | `maO.sh` | `logs/logs-MO.log` |
| 2, the same deletes through a container node | `maB.sh 2`, `maB.sh 7` | `logs/logs-MB2.log`, `logs/logs-MB7.log` |
| 3 | `maO.sh` | `logs/logs-MO.log` |
| 4, restarts | `maK.sh` | `logs/logs-MK.log` |
| 4, switched off | `maA.sh mm`, `maA.sh plain` | `logs/logs-MA-mm.log`, `logs/logs-MA-plain.log` |
| 4, offline then online | `maF.sh` | `logs/logs-MF.log` |
| 4, `state: offline` | `nodeinfo.sh` | `logs/logs-nodeinfo.log` |
| 5 | `maH.sh mm`, `maH.sh plain` | `logs/logs-MH-mm.log`, `logs/logs-MH-plain.log` |
| 6, one client | `maE.sh` | `logs/logs-ME.log`, bucket `mm-wo3-...` |
| 6, 16 clients | `maE4.sh` | `logs/logs-ME4.log` |
| 6, node stopped | `maE2.sh` | `logs/logs-ME2.log`, bucket `st-wo3-...` |
| 6, `peers_from_netmap: true` | `maE3.sh` | `logs/logs-ME3.log` |

Not quoted in the issue: `maC.sh` (search, EC and two nodes in maintenance
at once, `logs/logs-MC.log`), `maG.sh` (`set-status online` sent shortly
before an epoch change; the node ended ONLINE in all four attempts,
`logs/logs-MG.log`), `maN.sh` (number of EC parts per node while a node is
stopped, `logs/logs-MN.log`).

How to read the logs:

- In the state lines every object has one letter per node, for a HEAD with
  TTL 1, i.e. asked on the node itself: `H` the node has it, `R` "already
  removed", `-` "not found", `M` "node is under maintenance", `E` anything
  else. `RRMR x7` means: seven objects with that pattern on `s01 s02 s03 s04`.
- `del_n` in `lib.sh` counts a delete as acknowledged when the client
  prints a tombstone ID. That includes "removed partially (incomplete
  status)", exit code 5. `maO.sh` and `maM2.sh` print the client's full
  output and exit code.
- In the S3 logs a round is 60 GET, 30 HEAD, 20 PUT and 6 LIST per bucket;
  `200 x51  500 x9` means 51 answers with status 200 and 9 with 500.
- `logs-ME4.log` gives the failures per 15 s window.

Scripts are started by a small wrapper that runs them inside a container
that has `neofs-cli`, `jq`, `curl` and `docker`, with the rig directory at
`/rig` and this directory at `/work`. The restarts in `maK.sh` are done by
the wrapper between its steps (the binary inside the node's container is
replaced and the container restarted).
