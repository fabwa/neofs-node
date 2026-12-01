#!/usr/bin/env bash
# Two containers pinned to two disjoint groups of four nodes, REP 2 each
# (the #4315 topology twice), so two experiments can run side by side.
. /work/lib.sh
pol() { echo "REP 2 IN X CBF 2 SELECT 2 FROM F AS X FILTER BenchNode EQ $1 OR BenchNode EQ $2 OR BenchNode EQ $3 OR BenchNode EQ $4 AS F"; }
for g in "g1 s01 s02 s03 s04" "g2 s05 s06 s07 s08"; do
	set -- $g
	for kind in t b; do  # t: test objects, b: ballast
		f=/work/$1.$kind.cid
		[ -s $f ] && continue
		cid=$(mk_container "$(pol $2 $3 $4 $5)")
		echo "$cid" > $f
		echo "$1.$kind $cid"
	done
done
for g in g1 g2; do neofs-cli container nodes -r "$(ep s01)" -c $CFG --cid "$(cat /work/$g.t.cid)" 2>&1 | grep -c "BenchNode"; done
