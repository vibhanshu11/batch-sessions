#!/usr/bin/env bash
# Takes encrypted messages from branch i-$SID, runs them, and returns encrypted results on branch o-$SID.
set -u
case "$SID" in *[!a-z0-9-]*|"") echo "bad sid"; exit 1;; esac
W=/home/runner/w; mkdir -p $W/proj $W/st; cd $W
URL="https://x-access-token:${GH_TOKEN}@github.com/${GITHUB_REPOSITORY}.git"
dec(){ openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 -pass env:RUNNER_KEY; }
enc(){ openssl enc -aes-256-cbc -pbkdf2 -iter 200000 -salt -pass env:RUNNER_KEY; }
git init -q in; git init -q -b "o-$SID" out
git -C in remote add origin "$URL"; git -C out remote add origin "$URL"
git -C out config user.name runner; git -C out config user.email runner@localhost
one(){ # seq
  local n=$1 d=$W/st/$1; mkdir -p $d/res
  git -C in show "FETCH_HEAD:$n.enc" 2>/dev/null | dec 2>/dev/null | tar -xz -C $d 2>/dev/null || return 0
  local net=off; [ -f $d/net ] && net=on
  [ -d $d/files ] && rsync -a $d/files/ $W/proj/
  local t=1500; [ -f $d/timeout ] && t=$(cat $d/timeout)
  if [ $net = on ]; then
    (cd $W/proj && OUT=$d/res timeout $t bash $d/cmd.sh) > $d/res/log.txt 2>&1
  else
    (cd $W/proj && sudo unshare -n -- sudo -u runner env -u RUNNER_KEY -u GH_TOKEN HOME=$HOME PATH="$HOME/.elan/bin:$PATH" OUT=$d/res timeout $t bash $d/cmd.sh) > $d/res/log.txt 2>&1
  fi
  echo $? > $d/res/exit
  tar -cz -C $d/res . | enc > $d/r.enc
  ( flock 9; cp $d/r.enc out/$n.enc; cd out; git add -A; git commit -q -m r; for k in 1 2 3 4 5; do git push -q -f origin "o-$SID" 2>/dev/null && break; sleep 2; done ) 9>$W/lock >/dev/null 2>&1
  rm -f $W/st/$n.run
}
last=$(date +%s); start=$last; next=1
while :; do
  now=$(date +%s)
  [ $((now-start)) -gt 20700 ] && break
  if ls $W/st/*.run >/dev/null 2>&1; then last=$now; fi
  [ $((now-last)) -gt 3000 ] && break
  if git -C in fetch -q --depth 1 origin "i-$SID" 2>/dev/null; then
    while git -C in cat-file -e "FETCH_HEAD:$next.enc" 2>/dev/null; do
      while [ "$(ls $W/st/*.run 2>/dev/null | wc -l)" -ge 3 ]; do sleep 1; done
      touch $W/st/$next.run; last=$(date +%s)
      if [ $next = 1 ]; then one 1; else one $next & fi   # message 1 is the set-up and runs alone
      next=$((next+1))
    done
  fi
  sleep 3
done
wait
echo "session closed"
