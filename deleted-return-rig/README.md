# Cluster runs for "deleted objects come back"

Scripts and logs of the runs quoted in the issue (the issue's run names are in the table below). They use `neofs-cli` only
(and `docker` to stop a node), and expect a running cluster described by a
`rig.json` as [neofs-bench](https://github.com/nspcc-dev/neofs-bench) writes
it: storage nodes named `s01`..`s08` with a `BenchNode` attribute, a user
wallet, one `neofs-cli` config per node for the control service.

The cluster: 4 inner ring nodes and 8 storage nodes, one per machine
(2 vCPU, 4 GB), built from master 036198df6; two shards per storage node,
write cache off, 60 s epochs, node configuration at its defaults. Containers
are `REP 2` (run E: `EC 2/1`) pinned to four nodes, `s01`-`s04` or
`s05`-`s08`, so that two runs can go side by side.

| Script | What it does | Log |
|---|---|---|
| `setup.sh`, `setupB2.sh` | create the pinned containers | |
| `expA.sh` | one shard of `s01` is read-only for 20 s while 60 objects are deleted | `logs/A.log` |
| `expF.sh` | the same shard is read-only, 40 objects are deleted, then `control shards evacuate` | `logs/F.log` |
| `expB.sh` | `s05` is down for 29 s while 98 objects are deleted; 6,500 objects per node | `logs/B.log` |
| `expB2.sh`, `B2watch.sh` | the same with 82,000 objects per node, test objects in eight containers. In the run quoted, the follow loop of `expB2.sh` did not work (it used an `xargs` option the container's BusyBox lacks; fixed here), so `B2watch.sh` followed the run from a second shell | `logs/B2.log`, `logs/B2-follow.log` |
| | which nodes stored the tombstones of B and B2, from the nodes' own logs; object counts before B | `logs/B-tombstone-placement.log` |
| `expC.sh` | `s03` is in maintenance for four minutes while 59 objects are deleted | `logs/C.log`, `logs/C-refused.log` (the refused deletes with their status) |
| `checkC-placement.sh` | placement order of every object of run C against what happened to its delete | `logs/C-placement.log` |
| `checkC-reads.sh` | HEAD and GET through the other nodes while `s03` is in maintenance | `logs/C-reads.log` |
| `checkE5-restart-in-maintenance.sh` | `s03` is restarted while in maintenance | `logs/E5-restart-in-maintenance.log` |
| `expE.sh` | EC 2/1: one shard on each of two nodes is read-only for 25 s while 80 objects are deleted | `logs/E.log` |

A delete counts as acknowledged when `neofs-cli object delete` exits with 0 and prints the tombstone's ID (`del_n` in `lib.sh`). The runs A, B, B2, C and E were made with an earlier `del_n` that looked at the printed ID only; that every tombstone counted there was stored on at least as many nodes as the policy asks for is in the state lines of A, C and E and in `logs/B-tombstone-placement.log`.

`run.sh SCRIPT` runs a script inside a container that has `neofs-cli`,
`jq` and `docker`, with the rig directory at `/rig` and this directory at
`/work`. `uploader/` is a small program that writes many small objects
(the "ballast" of run B2); build it inside this repository with
`go build ./deleted-return-rig/uploader`.

In the state lines every object has one letter per node, for a HEAD with
TTL 1: `H` the node has it, `R` "already removed", `-` "not found",
`M` "node is under maintenance", `E` anything else.
