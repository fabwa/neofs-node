AK=$(jq -r .user.access_key /rig/rig.json); SK=$(jq -r .user.secret_key /rig/rig.json)
GW=${GW:-$(jq -r ".s3[0].endpoint" /rig/rig.json)}
s3() { # method path [curl args...] -> prints http status (body to /work/s3.body)
	local m=$1 p=$2; shift 2
	curl -s -o /work/s3.body -w "%{http_code}" --max-time 30 --aws-sigv4 "aws:amz:us-east-1:s3" --user "$AK:$SK" -X "$m" "$@" "http://$GW$p"
}
