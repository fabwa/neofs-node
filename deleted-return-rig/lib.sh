#!/usr/bin/env bash
# Runs INSIDE the toolbox container (neofs-cli, jq, bash). /rig is the rig
# directory, /work the experiment directory.
set -u
W=/rig/wallets/user.json
export NEOFS_CLI_PASSWORD=bench
CFG=/work/cli-user.yml
[ -e $CFG ] || printf 'wallet: /rig/wallets/user.json\npassword: bench\n' > $CFG

# name -> host
declare -A HOST
while read -r n h; do HOST[$n]=$h; done < <(jq -r '.storage[] | "\(.name) \(.host)"' /rig/rig.json)
NODES=$(jq -r '.storage[].name' /rig/rig.json | tr '\n' ' ')
for n in "${!HOST[@]}"; do export "HOST_$n=${HOST[$n]}"; done
ep() { local v="HOST_$1"; echo "${!v}:8080"; }
ctl() { local v="HOST_$1"; echo "${!v}:8081"; }
shard_ids() { neofs-cli control shards list --endpoint "$(ctl "$1")" -c "/rig/cli/$1.yml" 2>&1 | awk '/^Shard/{gsub(":","",$2); print $2}'; }
set_mode() { # node shard mode
	neofs-cli control shards set-mode --id "$2" --mode "$3" --endpoint "$(ctl "$1")" -c "/rig/cli/$1.yml" 2>&1 | tail -1
}
obj_status() { # node cid oid
	neofs-cli control object status --object "$2/$3" --endpoint "$(ctl "$1")" -c "/rig/cli/$1.yml" 2>&1
}

epoch() { neofs-cli netmap epoch -r "$(ep s01)" -c $CFG 2>/dev/null; }
wait_epoch() { # until current epoch >= $1
	while :; do e=$(epoch); [ -n "$e" ] && [ "$e" -ge "$1" ] && break; sleep 5; done
}
log() { echo "$(date -u +%T) e=$(epoch) $*"; }

mk_container() { # policy [name]
	neofs-cli container create -r "$(ep s01)" -c $CFG --policy "$1" --basic-acl public-read-write --await 2>&1 | awk '/container ID|CID/{print $NF}' | head -1
}

put_one() { # cid file via -> oid
	neofs-cli object put -r "$(ep "$3")" -c $CFG --cid "$1" --file "$2" --no-progress 2>&1 | awk '/ID:/{print $NF}' | head -1
}
export -f put_one

put_n() { # cid n via outfile [size]
	local cid=$1 n=$2 via=$3 out=$4 size=${5:-2048}
	: > "$out"
	for i in $(seq 1 "$n"); do
		head -c "$size" /dev/urandom > /work/tmp.$$.$i
		oid=$(neofs-cli object put -r "$(ep "$via")" -c $CFG --cid "$cid" --file /work/tmp.$$.$i --no-progress 2>&1 | awk '/ID:/{print $NF}' | head -1)
		rm -f /work/tmp.$$.$i
		[ -n "$oid" ] && echo "$oid" >> "$out"
	done
	wc -l < "$out"
}

del_n() { # cid oidfile via outfile(oid tomb|ERR)
	local cid=$1 f=$2 via=$3 out=$4
	: > "$out"
	while read -r oid; do
		r=$(neofs-cli object delete -r "$(ep "$via")" -c $CFG --cid "$cid" --oid "$oid" 2>&1); rc=$?
		t=$(echo "$r" | awk '/ID:/{print $NF}' | head -1)
		# acknowledged means status OK: an "incomplete" answer also prints the ID, with a non-zero exit
		if [ $rc -eq 0 ] && [ -n "$t" ]; then echo "$oid $t" >> "$out"; else echo "$oid ERR $(echo "$r" | tr '\n' ' ' | cut -c1-160)" >> "$out"; fi
	done < "$f"
	echo "acked=$(grep -vc ' ERR' "$out") failed=$(grep -c ' ERR' "$out")"
}

# One letter per node for an object: H has it, R "already removed" (2052),
# - not found (2049), M maintenance, E other error / no answer.
head1() { # cid oid node
	r=$(timeout 20 neofs-cli object head -r "$(ep "$3")" -c $CFG --cid "$1" --oid "$2" --ttl 1 2>&1)
	case "$r" in
		*"already removed"*) printf R ;;
		*"not found"*) printf -- - ;;
		*maintenance*) printf M ;;
		*"ID: "*) printf H ;;
		*) printf E ;;
	esac
}
export -f head1 ep ctl
export CFG

row() { # cid id -> "id letters"
	local s=""
	for n in $NODES; do s="$s$(head1 "$1" "$2" "$n")"; done
	echo "$2 $s"
}
export -f row
state() { # cid idfile(first column = id) label -> lines "id <letters per node>" and a summary
	local cid=$1 f=$2 label=$3 out=/work/state.$3
	export NODES
	awk '{print $1}' "$f" | xargs -P 6 -I{} bash -c "row $cid {}" > "$out"
	echo "== $label ($(date -u +%T), epoch $(epoch)); columns: $NODES"
	awk '{print $2}' "$out" | sort | uniq -c | sort -rn
}

# what a client sees through each node (default TTL: the node asks the others)
client_view() { # cid idfile label
	local cid=$1 f=$2
	for n in $NODES; do
		ok=0; rem=0; nf=0; err=0
		while read -r id _; do
			r=$(timeout 20 neofs-cli object head -r "$(ep "$n")" -c $CFG --cid "$cid" --oid "$id" 2>&1)
			case "$r" in *"already removed"*) rem=$((rem+1));; *"not found"*) nf=$((nf+1));; *"ID: "*) ok=$((ok+1));; *) err=$((err+1));; esac
		done < "$f"
		echo "  via $n: readable=$ok removed=$rem notfound=$nf error=$err"
	done
}

dk() { # node docker-args...
	local n=$1; shift
	local v="HOST_$n"
	docker -H "ssh://root@${!v}" "$@"
}
# count of ids in a state file whose letter for node index $2 (1-based) is $3
count_at() { awk -v i="$2" -v c="$3" '{ if (substr($2,i,1)==c) n++ } END { print n+0 }' "/work/state.$1"; }
