#!/usr/bin/env bash
# Takes one encrypted job from branch i-$SID, runs its run.sh, and packs the encrypted result.
set -u
case "$SID" in *[!a-z0-9-]*|"") echo "bad sid"; exit 1;; esac
W=/home/runner/b; mkdir -p $W/job $W/out
dec(){ openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 -pass env:RUNNER_KEY; }
enc(){ openssl enc -aes-256-cbc -pbkdf2 -iter 200000 -salt -pass env:RUNNER_KEY; }
git init -q $W/in
git -C $W/in fetch -q --depth 1 "https://github.com/${GITHUB_REPOSITORY}.git" "i-$SID" || { echo "no job"; exit 1; }
git -C $W/in show FETCH_HEAD:job.enc | dec | tar -xz -C $W/job || { echo "cannot unpack"; exit 1; }
# A job may ask to keep the runner's preinstalled tools (NO_CLEANUP=1 in its job.env).
grep -qx 'NO_CLEANUP=1' $W/job/job.env 2>/dev/null || \
  sudo rm -rf /usr/share/dotnet /usr/local/lib/android /opt/ghc /opt/hostedtoolcache/CodeQL >/dev/null 2>&1
(cd $W/job && env -u RUNNER_KEY OUT=$W/out timeout 19000 bash run.sh) > $W/out/log.txt 2>&1
rc=$?
echo $rc > $W/out/exit
sudo chown -R "$(id -u):$(id -g)" $W/out
tar -cz -C $W/out . | enc > "$GITHUB_WORKSPACE/out.tar.gz.enc"
echo "exit $rc"
