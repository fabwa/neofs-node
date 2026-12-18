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
| 1, REP and EC rows | `maJ.sh` | `logs/logs-MJ.log` |
| 1, DELETE row | `maM2.sh` | `logs/logs-MM2.log` (an earlier run, `maM.sh`, gave 2 of 10 and 0 of 10; its log cuts the error text) |
| 1, 70 MiB rows | `maI.sh` (maintenance), `maI2.sh` (stopped) | `logs/logs-MI.log`, `logs/logs-MI2.log`; GET through `s01`, `s02`, `s04` (container nodes) and `s05` (outside) |
| 1, search | `maE.sh`, `maE3.sh` (maintenance, three rounds each), `maE2.sh` (stopped, three rounds) | the lines "native search x8" in `logs/logs-ME.log`, `logs/logs-ME3.log`, `logs/logs-ME2.log`; `maJ.sh` has one more round of each kind (`logs/logs-MJ.log`: 1 of 8 and 0 of 8), not counted because that script does not tell `1027` from other errors |
| 1, S3 gateway, one client | `maE.sh` | `logs/logs-ME.log`, bucket `mm-wo3-...` |
| 1, S3 gateway, 16 clients | `maE4.sh` | `logs/logs-ME4.log` |
| 1, S3 gateway, node stopped | `maE2.sh` | `logs/logs-ME2.log`, bucket `st-wo3-...` |
| 1, S3 gateway, `peers_from_netmap: true` | `maE3.sh` | `logs/logs-ME3.log`, bucket `nm-wo3-...` |
| 2, deletes through an outside node, two and seven epochs | `maL.sh 2`, `maL.sh 7` | `logs/logs-ML2.log`, `logs/logs-ML7.log` |
| 2, what the client is told for such a delete | `maO.sh` | `logs/logs-MO.log` |
| 2, the same deletes through a container node | `maB.sh 7` | `logs/logs-MB7.log` (`maB.sh 2`: `logs/logs-MB2.log`) |
| 3, PUT rows | `maO.sh` | `logs/logs-MO.log` |
| 3, DELETE row | `maB.sh`, `maL.sh` | `logs/logs-MB2.log`, `logs/logs-MB7.log` (container node), `logs/logs-ML2.log`, `logs/logs-ML7.log` (outside node): the letter for `s03` right after it went online |
| 4, restarts | `maK.sh` | `logs/logs-MK.log` |
| 4, switched off | `maA.sh mm`, `maA.sh plain` | `logs/logs-MA-mm.log`, `logs/logs-MA-plain.log` |
| 4, offline then online | `maF.sh` | `logs/logs-MF.log` |
| 4, `state: offline` | `nodeinfo.sh` | `logs/logs-nodeinfo.log` |
| 5 | `maH.sh mm`, `maH.sh plain` | `logs/logs-MH-mm.log`, `logs/logs-MH-plain.log` |
| 6, two nodes of one container | `maC.sh` | `logs/logs-MC.log`, the lines after "s01 and s03 both in maintenance" |

Rows 3.4, 4.7, 4.8 and 4.9 and the second sentence of 4.1 were measured later,
with epochs of 15 s. Builds there: `036198df6` as above; `m6` is that commit
with the six changes merged for the issue (#4413 to #4416, #4425, #4426);
`m6-4433` is `m6` with #4433; `m6-pr4404` is `m6` with #4404 (`m6-pr4404x`: the
same with another version string). In these runs the node under test is named
in the log; a HEAD of an object that the node does not have tells whether it
serves (`2049`) or refuses (`1027`).

| Row of the issue | Script | Log |
|---|---|---|
| 3.4 | `maP4.sh` (`m6`) | `logs/logs-MP4.log`; a first run on `036198df6`, `maP2.sh`, gave 5 of 24: `logs/logs-MP1-MP2.log` |
| 4.1, the repeated command | `maP1.sh` | `logs/logs-MP1-MP2.log` |
| 4.7, offline and online | `maP3.sh` | `logs/logs-MP3.log` |
| 4.7, configuration reload | `maP8.sh` (`m6`) | `logs/final-4433/MP8-m6-s08.log` |
| 4.8, `online` | `maP7.sh NODE "OFFSETS"` (`m6`) | 15 of 15 in the last second: one in `logs/logs-MP4.log` (the line "s03 online again, network map says MAINTENANCE"; the node's log has the command one second before the epoch event), one in `logs/logs-MP7-1.log` (`s07`, 14.9 s), four in `logs/logs-MP7-2.log` (`s06`), three each in `logs/logs-MP7-3.log`, `logs/final-4433/MP7-m6-s06.log`, `logs/final-4404/MP7-m6-s06.log`; 0 of 6 earlier in the epoch: `logs/logs-MP6.log`, `logs/logs-MP7-1.log` |
| 4.8, `maintenance` | `maP9.sh NODE "OFFSETS"` (`m6`) | 8 of 9: `logs/logs-MP9-1.log` (2 of 3), `logs/final-4433/MP9-m6-s08.log`, `logs/final-4404/MP9-m6-s08.log` |
| 4.9 | `maP10.sh NODE` (`m6`) | `logs/final-4433/MP10-m6-s06.log`, `logs/final-4404/MP10-m6-s06.log` |
| 1.12 | `d3G.sh` (`m6`) | `logs/pass3/d3G-m6.log` |
| 1.13 | `d3E3.sh` (`m6`) | `logs/pass3/d3E3-m6.log` |
| 4.10 | `d3B.sh`, `d3B2.sh` (`m6`) | `logs/pass3/d3B-m6.log`; with the candidate record (`neofs-adm fschain netmap-candidates`) and the restart after the epoch change: `logs/pass3/d3B2-m6.log`; with #4404: `logs/pass3/d3B-4404.log`; with item 14 (version `v0.58.1-m6w2`: `m6` with #4433, #4448 and the two commits of item 14): `logs/pass8/d3B-i14-s06.log` |
| 4.11 | `d3H.sh` (`m6`) | `logs/pass3/d3H-m6.log` (the second case ran while the epoch was 180 s); with item 14 (`v0.58.1-m6w2`): `logs/pass8/d3H-i14-s07.log`, where the second case is as before |
| 5.1 | `d3A.sh mm`, `d3A.sh ctl` (`m6`) | `logs/pass3/d3A-mm.log`, `logs/pass3/d3A-ctl.log`; K1 are the objects with `s03` as the first reserve node, K2 with `s03` as the second one |
| 5.2 | `d3D.sh early`, `d3D.sh late` (`m6`, epochs of 180 s) | `logs/pass3/d3D-early.log`, `logs/pass3/d3D-late.log` |
| 6.1 | `d3F.sh` (`m6`) | `logs/pass3/d3F-m6.log`; X1 is `REP 2 CBF 1 SELECT 4`, X2 `EC 3/1 CBF 1 SELECT 4`, Y `REP 2 CBF 2 SELECT 2` |
| 2.4 | `d3I3.sh 7 s07`, `d3I3.sh 2 s03` (`m6`) | `logs/pass4/d3I3-long.log`, `logs/pass4/d3I3-short.log`; "live", "removed", "gone" are what `neofs-cli control object status` says on the node for the 16 objects |
| 4.12 | `d3N.sh` (`m6`) | `logs/pass4/d3N-m6.log` |
| 4.13 | `d3J.sh s06` (`m6`) | `logs/pass4/d3J-m6.log`; with #4433: `logs/pass4/d3J-4433.log` |

With the changes:

| Pull request | Script | Log |
|---|---|---|
| #4433 | `maP3.sh`, `maP8.sh` | `logs/final-4433/MP3-4433-s03.log`, `logs/final-4433/MP8-4433-s08.log` |
| #4404 | `maP1.sh`, `maP3.sh`, `maK.sh`, `maP7.sh`, `maP9.sh`, `maP10.sh` | `logs/final-4404/*-4404-*.log` (nodes `s03`, `s05`, `s07`; the `m6` nodes next to them ran at the same time) |
| #4404 with the candidate record read at start | `d3B.sh s06`, `d3B2.sh s07`, `r41.sh s08`, `maP7.sh s06`, `maP9.sh s07`, `maP10.sh s06` (`m6-4404c`: `m6` with #4433 and that version of #4404) | `logs/pass5/*-4404c-*.log`; for comparison `logs/pass3/d3B-m6.log` and `logs/pass3/d3B-4404.log` (the version before) |
| #4404, why the status is not just set in the command | `maP7.sh` | `logs/logs-MP7-2.log`, node `s07` (a build that sets the status when the command is given): 3 of 4 still end in MAINTENANCE |
| item 12 | `d3A.sh mm` | `logs/pass3/final-A-mm-i12.log` |
| item 15 | `d3W.sh s03` (master ba06ace97), `d3W.sh s04` (master with the change) | `logs/pass6/d3W-master-s03.log`, `logs/pass6/d3W-fix-s04.log`; for these runs `s01` to `s03` ran master ba06ace97 and `s04` the change, and the object requests were sent with a `neofs-cli` of that master. In the second run the `online` command for `s02` after the PUT group did not take effect (4.8); it was repeated after the run |
| item 13 | `d3G.sh` | `logs/pass3/final-G-i13.log` |
| item 8, the smaller change that replaces #4404 (a restarted node stays in maintenance; heartbeat and `set-status` go by the node's own state; no candidate record) | `maP7.sh s06 "14.9 14.9 14.9"`, `maP10.sh s06`, `maP9.sh s07 "14.9 14.9 14.9"`, `r41.sh s08` (version `v0.58.1-m6t1`: `m6` with #4433 and the two commits of the change) | `logs/pass7/*-i8-*.log`. What the node says about itself in these logs is its health check, which this change leaves as it is: it follows the network map, so for the epoch after a command in the last second it can still show the old state |
| evacuation of a shard (separate issue) | `d3C.sh` | `logs/pass3/d3C-m6.log`; with the fix: `logs/pass3/final-C-evac.log` |
| evacuation of a shard: a copy on the other shard that is marked as redundant | `d3V.sh NODE 240` | `logs/pass5/d3V-evacA-s06.log` (with #4436 only), `logs/pass8/d3V-evacE-s07.log` (with the change as it is after the review, version `v0.58.1-m6v5`), `logs/pass5/d3V-evacC-s07.log` and `logs/pass5/d3V-evacB-s07.log` (earlier versions of it); S is the shard that is evacuated, O the other one |
| S3 gateway: bucket with objects deleted, DELETE answered 204 (neofs-s3-gw issue) | `d3S.sh`, `d3S2.sh` | `logs/pass4/d3S-m6.log`, `logs/pass4/d3S2-m6.log`; what the gateway logged for the `REP 2` case of `d3S2.sh`: `logs/pass4/d3S2-gateway.log` (addresses replaced by node names) |
| S3 gateway: AbortMultipartUpload (neofs-s3-gw issue) | `d3M2.sh` | `logs/pass4/d3M2-m6.log` |
| S3 gateway: DELETE while one storage node is stopped and still in the network map, buckets with `EC 3/1`, `EC 2/1` and `REP 2` (neofs-s3-gw#1446) | `d3X.sh` (storage nodes `036198df6`, epochs of 60 s for the run) | `logs/pass8/d3X.log`: "found through" and "marked incomplete" are the gateway's search before a DELETE (`FilePath EQ key`), asked with `neofs-cli` through each of the other seven nodes |
| S3 gateway: the same in containers without a reserve node (`EC 3/1` over four nodes, `REP 2` over two) | `d3Y.sh` | `logs/pass8/d3Y.log`; what the gateway logged for the DELETE requests: `logs/pass8/d3Y-gateway.log` |
| S3 gateway: time until `DeleteBucket` answers 409, by the number of objects in the bucket | `d3Z.sh` | `logs/pass8/d3Z.log` |
| #4426, tombstones signed by the client and sent through an outside node | `maP5.sh` with `tsput/` | `logs/logs-MP5.log` |

## All of it on one build

On 18 December 2026 the observations that the issue lists as fixed were measured once more with all
eight storage nodes on master d57b73093, which has every merged item, and a `neofs-cli` of the same
master (Inner Ring nodes and contracts as before). Epochs of 60 s for the `ma[B-O]` scripts, `d3B.sh`
and `d3H.sh`, 15 s for the others. Logs in `logs/pass9/`; "before" is the number of the issue.

| Observation | Script | Log | Before | On master d57b73093 |
|---|---|---|---|---|
| 1.1 to 1.5 | `maJ.sh` | `maJ.log`, the lines `[maintenance]` | 22 of 48, 14 of 24, 16 of 40, 12 of 32, 13 of 32 fail | 0 of 48, 0 of 24, 0 of 40, 0 of 32, 0 of 32 |
| 1.6 | `maM2.sh` | `maM2.log` | 4 of 12 | 0 of 12 |
| 1.7 to 1.9 | `maI.sh` | `maI.log` | 5 of 12, 1 of 4, 2 of 3 | 0 of 12, 0 of 4, 0 of 3 |
| 1.10 | `maJ.sh`, `maE.sh` | `maJ.log`, `gw-stock-gwE.log` (the lines "native search") | 14 of 48 searches fail with `1027` | 0 of 40; the result is marked incomplete while the node is in maintenance, as with the node stopped |
| 1.12 | `d3G.sh` | `d3G.log` | 19 of 32 payload-only reads fail | 0 of 32 |
| 2.1 | `maL.sh 2` | `maL2.log` | 31 of 64 reads find a deleted object | 0 of 64, and 0 of 32 in each of the eight epochs after |
| 2.2 | `maL.sh 7` | `maL7.log` | all 16 objects back, 64 of 64 | 0 of 64, and 0 of 32 in each of the eight epochs after |
| 2.3 | `maB.sh 7` | `maB7.log` | 14 of 16 deletes accepted, none back | 16 of 16 accepted, none back |
| 3.3 | `maO.sh`, `maL.sh` | `maO.log`, `maL2.log`, `maL7.log` | the tombstone of a delete through an outside node does not reach the node | 16 of 16 deletes "removed successfully"; the node answers "already removed" for 16 of 16 right after it went online |
| 4.1 | `r41.sh s08`, `maP1.sh` | `r41-s08.log`, `maP1-s03.log` | serves 6 of 6 after the restart | refuses 6 of 6; the repeated command and `online` take effect |
| 4.4 | `maF.sh` | `maF.log` | ONLINE for three epochs, then dropped | ONLINE in all seven epochs |
| 4.5 | `nodeinfo.sh` | `nodeinfo.log` | `state: offline` for every node | `state: online` |
| 4.6 | `metric.sh s05` | `metric.log` | no metric | `neofs_node_state_netmap_status` changes 3 s after the command and back |
| 4.7 | `maP3.sh`, `maP8.sh s08` | `maP3-s03.log`, `maP8-s08.log` | ONLINE in the network map, refuses 6 of 6 | ONLINE and serves 6 of 6; after the reload ONLINE and serves |
| 4.8, `online` | `maP7.sh s06 "14.9 14.9 14.9"` | `maP7-s06.log` | 15 of 15 end as MAINTENANCE in the network map | 3 of 3 end ONLINE, one epoch after the command |
| 4.8, `maintenance` | `maP9.sh s07 "14.9 14.9 14.9"` | `maP9-s07.log` | 8 of 9 stay ONLINE in the network map | 3 of 3 end MAINTENANCE |
| 4.9 | `maP10.sh s06` | `maP10-s06.log` | the second command is ignored, 4 of 4 | 4 of 4 end in the state of the last command |
| 4.10 | `d3B.sh s06 8` | `d3B-s06.log` | ONLINE in the four epochs after, serves 13 of 13 | MAINTENANCE in the four epochs after, serves 0 of 6; the other way round ONLINE, serves 6 of 6 |
| 4.11, first case | `d3H.sh s07` | `d3H-s07.log` | absent in the six epochs after | in the network map in all six; the second case is as before |
| 4.12 | `d3W.sh s03` | `d3W-s03.log` | 14 of 14 refused requests counted as successful | 0 of 14 for each of PUT, SEARCH, HEAD, GET, DELETE |
| 4.13, the refusing | `d3J.sh s06` | `d3J-s06.log` | ONLINE in the network map, refuses | ONLINE and serves 6 of 6 in five epochs |
| 5, EC parts | `maH.sh mm` | `maH-mm.log` | 10 of 29 parts re-created within the first epoch | 0 of 33 in the three epochs until the node is dropped |
| 5.1 | `d3A.sh mm` | `d3A-mm.log` | 0 of 9 lost copies re-created in 16 minutes | 14 of 14 within two minutes |

`maO.log` also shows 3.1 and 3.2 as before (they stay).

1.11, the S3 gateway, with the storage nodes on that master and epochs of 60 s. Three binaries of the first
gateway: the 0.48.1 of the cluster ("stock"); 0.48.1 built with neofs-sdk-go f5c1a82, the commit before the
changes of the pool ("before"); 0.48.1 built with c1c12da, which has neofs-sdk-go#948, #947 and #946
("with"). `gwE.log` is `maE.sh` and `gwE4.log` is `maE4.sh`, both with the credentials of `d3/s3creds.sh`;
`gwE5.sh` sends a round of 30 GET and 10 PUT about every 9 s. All numbers are for the bucket whose policy
excludes the node in maintenance.

| | stock | before | with |
|---|---|---|---|
| one client, GET x60 / PUT x20 failing, round in the epoch of the command (`gw-*-gwE.log`) | 14 / 9 | 19 / 3 | 17 / 5 |
| the same three epochs later | 17 / 5 | 13 / 3 | 0 / 0 |
| 16 clients, first 150 s (`gw-*-gwE4.log`) | 203 of 39,506 | 204 of 39,240 | 66 of 42,208, all in the first 15 s |
| 16 clients, 90 s, two epochs later | 179 of 25,163 | 200 of 25,118 | 0 of 25,702 |
| one client, rounds until the network map shows the state (`gw-*-gwE5.log`) | | 5 of 5 with failures | 5 of 5 with failures (4 to 8 of 30 GET) |
| the 17 rounds after that | | 17 of 17 with failures (3 to 13 of 30 GET) | 0 of 17 |

4.2 on that master, `r42.sh` with epochs of 60 s: a node in maintenance is restarted by the wrapper, with a
binary that reports another version (`r42-other-version-s06.log`) or with the same binary
(`r42-same-binary-s07.log`), and switched off three epochs later.

Not quoted in the issue: the other lines of `maC.sh` (search, EC, objects
with a copy on another node; `logs/logs-MC.log`), `maG.sh` (`set-status online` sent
up to 59 s after an epoch change of 60 s epochs; the node ended ONLINE in all
four attempts, `logs/logs-MG.log`; `maP7.sh` sends it in the last second),
`maN.sh` (number of EC parts per node while a node is stopped,
`logs/logs-MN.log`).

The scripts `d3S.sh`, `d3S2.sh`, `d3M2.sh`, `d3X.sh`, `d3Y.sh` and `d3Z.sh` take their S3 credentials from a file
`d3/s3creds.sh` (`AK=...`, `SK=...`, issued with `neofs-s3-authmate issue-secret`
for the user wallet) and go through the first gateway; `rep1` is a location
constraint for `REP 1` in the gateway configuration.

How to read the logs:

- In the state lines every object has one letter per node, for a HEAD with
  TTL 1, i.e. asked on the node itself: `H` the node has it, `R` "already
  removed", `-` "not found", `M` "node is under maintenance", `E` anything
  else. `RRMR x7` means: seven objects with that pattern on `s01 s02 s03 s04`.
- `del_n` in `lib.sh` counts a delete as acknowledged when the client
  prints a tombstone ID. That includes "removed partially (incomplete
  status)", exit code 5. `maO.sh` and `maM2.sh` print the client's output
  and exit code for deletes. For PUT, `maO.sh` keeps the exit code and the
  last two lines of the output; exit code 5 is the client's code for
  "incomplete".
- In `logs-MH-*.log`, "REP 1:a 2:b" and "EC 2:a 3:b" count the objects by
  the number of OTHER nodes that answer for them (HEAD with TTL 1), so
  "EC 3" means that a part is on the container's fourth node as well.
- In the S3 logs a round is 60 GET, 30 HEAD, 20 PUT and 6 LIST per bucket;
  `200 x51  500 x9` means 51 answers with status 200 and 9 with 500.
- `logs-ME4.log` gives the failures per 15 s window.
- A stopped node is measured 45 s after `docker stop` in `maJ.sh`, `maM2.sh`
  and `maI2.sh`; `maE2.sh` measures 2 s, one epoch and three epochs after it.

Scripts are started by a small wrapper that runs them inside a container
that has `neofs-cli`, `jq`, `curl` and `docker`, with the rig directory at
`/rig` and this directory at `/work`. The restarts in `maK.sh` are done by
the wrapper between its steps (the binary inside the node's container is
replaced and the container restarted). `maP8.sh` changes the node's
configuration file on its host and sends SIGHUP.
