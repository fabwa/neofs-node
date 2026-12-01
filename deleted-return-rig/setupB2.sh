#!/usr/bin/env bash
# Eight ballast and eight test containers on the second node group, so that
# test objects are spread over the policers' listing order.
. /work/lib.sh
P="REP 2 IN X CBF 2 SELECT 2 FROM F AS X FILTER BenchNode EQ s05 OR BenchNode EQ s06 OR BenchNode EQ s07 OR BenchNode EQ s08 AS F"
for kind in b t; do
	f=/work/b2.$kind.cids
	[ -s $f ] && [ "$(wc -l < $f)" -ge 8 ] && continue
	: > $f
	for i in 1 2 3 4 5 6 7 8; do mk_container "$P" >> $f; done
	echo "$kind: $(wc -l < $f) containers"
done
