#!/usr/bin/env bash
# Turns one DGX Spark into a one-person machine that wipes itself on logout.
# For all Sparks at once, see README.md.
#
#   sudo bash setup.sh                 install, or update everything
#   sudo bash setup.sh --try           only build the desktop and start every app; sessions do not change
#   sudo bash setup.sh --back          go back to the desktop from before the last update
#   sudo bash setup.sh --stop          stop a setup that is running
#   sudo bash setup.sh --undo          put the normal login screen back
#
# Options for installing. They can be combined; give the same ones every time:
#   --keep          the "keep" folder survives logout
#   --subscription  also your OpenCode Go plan, key hidden
#   --cloud         also OpenCode pay-as-you-go, key hidden
#   --from IMAGE    copy a finished desktop from another Spark (used by fleet/update.yml)
#
# It runs in the background, so a lost connection does not stop it. Start it again to
# see how far it is. Sessions switch to a new version only if all tests pass.
set -euo pipefail
. "$(dirname "$0")/common.sh"

MODELS_DIR="/srv/models"             # survives the wipe; read-only as /models
OLLAMA_DIR="/usr/share/ollama/.ollama/models"     # this machine's Ollama models, shared read-only
[ -d "$OLLAMA_DIR" ] || OLLAMA_DIR="/srv/ollama"  # a machine without its own Ollama
CLOUD_MODEL="kimi-k3"                # only used to test your OpenCode key

DIR=/etc/spark-sandbox               # only root can look inside
GDM=/etc/gdm3/custom.conf
SESSION=/usr/local/bin/spark-sandbox-session
CONF=/usr/local/etc/spark-sandbox.conf
FIREWALL=/usr/local/sbin/spark-sandbox-firewall
UNIT=/etc/systemd/system/spark-sandbox-firewall.service
XSESSION=/usr/share/xsessions/spark-sandbox.desktop
XORG=/etc/X11/xorg.conf.d/90-spark-sandbox.conf
ACCOUNT=/var/lib/AccountsService/users/kiosk
FIRMWARE=/var/lib/spark-sandbox-firmware

[ "$(id -u)" = 0 ] || die "run this with sudo"
UNDO=no; BACK=no; STOP=no; TRY=no; FROM=""; args=("$@")
while [ $# -gt 0 ]; do
  case "$1" in
    --keep) KEEP=yes ;;
    --subscription) CLOUD=opencode-go ;;
    --cloud) CLOUD=opencode ;;
    --from) FROM=${2:?--from needs an image}; shift ;;
    --back) BACK=yes ;;
    --try) TRY=yes ;;
    --stop) STOP=yes ;;
    --undo) UNDO=yes ;;
    *) die "unknown option: $1" ;;
  esac
  shift
done

if [ "$STOP" = yes ]; then
  systemctl stop spark-setup 2>/dev/null && echo "Stopped. Run it again to continue." || echo "No setup is running."
  exit 0
fi
[ "${SPARK_SETUP:-}" = running ] || ! systemctl is-active --quiet spark-setup || [ "$BACK$UNDO" = nono ] || die "a setup is running. Wait for it, or use --stop"

if [ "$UNDO" = yes ]; then
  [ -f "$GDM.before-spark-sandbox" ] && mv "$GDM.before-spark-sandbox" "$GDM"
  rm -f "$XSESSION" "$XORG" "$ACCOUNT" "$SESSION" "$CONF"
  docker rm -fv spark-session spark-test spark-keyproxy >/dev/null 2>&1 || true
  systemctl disable --now spark-sandbox-firewall >/dev/null 2>&1 || true
  while iptables -D INPUT -i sandbox0 -j DROP 2>/dev/null; do :; done
  while iptables -D DOCKER-USER -i sandbox0 -o sandbox0 -j RETURN 2>/dev/null; do :; done
  for net in 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 100.64.0.0/10 169.254.0.0/16; do
    while iptables -D DOCKER-USER -i sandbox0 -d "$net" -j DROP 2>/dev/null; do :; done
  done
  rm -f "$UNIT" "$FIREWALL" "$FIRMWARE"
  systemctl daemon-reload
  docker network rm sandbox >/dev/null 2>&1 || true
  rm -rf "$DIR" "$STATE"
  echo "Undone. Reboot to get the normal login screen back."
  echo "Left in place: the 'kiosk' user, the 'spark-' Docker images, and any"
  echo "saved files. To delete those files: sudo docker volume rm spark-keep"
  echo "The downloaded models are still in $MODELS_DIR."
  exit 0
fi

. "$REPO/build.sh"
if [ "$BACK" = yes ]; then
  have spark-sandbox:previous || die "there is no earlier desktop on this machine"
  docker tag spark-sandbox spark-sandbox:swap
  docker tag spark-sandbox:previous spark-sandbox
  docker tag spark-sandbox:swap spark-sandbox:previous
  docker rmi spark-sandbox:swap >/dev/null
  echo "The earlier desktop is back, from the next login on. Run --back again to undo this."
  exit 0
fi

# ---- run in the background, and show the log here ---------------------------
if [ "${SPARK_SETUP:-}" != running ]; then
  if [ "$CLOUD" != no ] && ! systemctl is-active --quiet spark-setup; then
    read -rsp "OpenCode API key (hidden): " KEY; echo
    [ -n "$KEY" ] || die "no key given"
    printf 'Authorization: Bearer %s' "$KEY" \
      | curl -fsS -m 20 -o /dev/null -H @- https://opencode.ai/console/api/v2/me || die "OpenCode rejected that key"
    install -d -m 700 "$DIR"
    ( umask 077; printf 'OPENCODE_KEY=%s\n' "$KEY" > "$DIR/key.new" ); unset KEY
    ok "OpenCode accepted the key"
  fi
  in_background setup.sh ${args[@]+"${args[@]}"}
fi
install -d -m 700 "$DIR"; install -d "$WORK"

STAGE="starting"
stage() {  # number, title, what to expect
  STAGE="stage $1 of 9, $2"
  printf '\n======== [%s of 9] %s   (%s, %s min since start)\n' "$1" "$2" "$(date +%H:%M:%S)" "$((SECONDS / 60))"
  printf '         %s\n' "$3"
}
finished() {
  local code=$?
  case "$code" in
    0|3) ;;
    *) echo; echo "STOPPED in $STAGE (exit code $code)."; echo "Everything shown here is also in $LOG" ;;
  esac
  echo "$code" > "$STATE/result"; sleep 1
}
trap finished EXIT
trap 'exit 143' TERM
echo
if [ "$TRY" = yes ]; then
  STAGE="the build"
  echo "Spark sandbox setup, $(date '+%Y-%m-%d %H:%M'), only a try. The sessions do not change."
  build_desktop
  echo "======== Built in $((SECONDS / 60)) min $((SECONDS % 60)) s. To start using it, run setup.sh without --try."
  exit 0
fi
echo "Spark sandbox setup, $(date '+%Y-%m-%d %H:%M')"
echo "  1 check this machine        4 build the desktop    7 check the sandbox"
echo "  2 update the system         5 download the models  8 test vLLM and Ollama"
echo "  3 write the model settings  6 set up the firewall  9 switch the login screen"
echo "It runs in the background: if this window closes, it continues."

# ---- checks, before anything is changed -------------------------------------
stage 1 "Check this machine" "Nothing is changed in this stage."
info "machine: $(cat /sys/class/dmi/id/product_name 2>/dev/null || echo unknown), kernel $(uname -r)"
info "vLLM $VLLM_VERSION, and the newest version of: $(echo $APPS)"
info "options: keep folder=$KEEP, OpenCode key=$CLOUD${FROM:+, copied from $FROM}"
[ "$(uname -m)" = aarch64 ] || die "this is not an ARM machine, so not a Spark"
grep -q gdm3 /etc/X11/default-display-manager 2>/dev/null || die "this script expects the GDM login screen"
command -v docker >/dev/null || die "Docker is not installed"
systemctl is-active --quiet ssh.service || systemctl is-active --quiet ssh.socket \
  || die "turn SSH on first: afterwards you need it to administer this machine"

list() { grep -vE '^[[:space:]]*(#|$)' "$REPO/models/$1.list" || true; }
ollama_has() { [ -f "$OLLAMA_DIR/manifests/registry.ollama.ai/library/${1%%:*}/${1#*:}" ]; }
need=60
while read -r name repo size; do
  [ -z "$name" ] || [ -f "$MODELS_DIR/$name/.complete" ] || need=$((need + size))
done <<< "$(list vllm)"
while read -r name size; do
  [ -z "$name" ] || ollama_has "$name" || need=$((need + size))
done <<< "$(list ollama)"
free=$(df -BG --output=avail / | tail -1 | tr -dc 0-9)
[ "$free" -ge "$need" ] || die "needs $need GB of free disk space, and only $free GB is free"
ok "processor, login screen, Docker and SSH"
ok "disk space: $free GB free, up to $need GB needed"

# ---- the Spark itself: DGX OS, NVIDIA driver and firmware --------------------
# NVIDIA's steps. It has to be dist-upgrade: a plain upgrade installs a new kernel
# but holds back the matching graphics driver.
stage 2 "Update the system" "System packages, graphics driver and firmware. Keep it plugged in."
timedatectl set-timezone "$TIMEZONE"   # sessions use the same
ok "time: $(date)"
info "now: kernel $(uname -r), graphics driver $(cat /sys/module/nvidia/version 2>/dev/null || echo none)"
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a
info "getting the list of updates"
apt-get -o DPkg::Lock::Timeout=600 update
info "packages to update: $(apt list --upgradable 2>/dev/null | grep -c upgradable || true). Do not stop the script while they install."
apt-get -o DPkg::Lock::Timeout=600 -o Dpkg::Options::=--force-confdef \
  -o Dpkg::Options::=--force-confold -y dist-upgrade
restart=no
[ ! -f /var/run/reboot-required ] || restart=yes
# A new driver was installed, but the old one is still loaded.
[ "$(modinfo -F version nvidia 2>/dev/null)" = "$(cat /sys/module/nvidia/version 2>/dev/null)" ] || restart=yes
ok "system packages are up to date"
info "looking for firmware updates"
fwupdmgr refresh --force >/dev/null 2>&1 || true
if updates=$(fwupdmgr get-updates --json 2>/dev/null); then
  updates=$(python3 -c 'import json, sys
print(sorted((d.get("Name"), r.get("Version")) for d in json.load(sys.stdin).get("Devices", []) for r in d.get("Releases", [])))' <<< "$updates")
  if [ "$updates" = "[]" ]; then   # it can succeed with an empty list
    ok "no firmware updates"
  elif [ "$updates" = "$(cat "$FIRMWARE" 2>/dev/null)" ]; then
    echo "WARNING: this firmware update was already tried and is still pending: $updates"
  elif info "firmware to install: $updates" && fwupdmgr update -y --no-reboot-check; then
    echo "$updates" > "$FIRMWARE"; restart=yes
  else
    echo "WARNING: the firmware update failed. Continuing without it."
  fi
else
  ok "no firmware updates"
fi
next=$(basename "$(readlink -f /boot/vmlinuz)"); next=${next#vmlinuz-}
modinfo -k "$next" nvidia >/dev/null 2>&1 \
  || die "kernel $next, which starts next, has no NVIDIA driver. Do NOT reboot before that is fixed."
ok "kernel $next starts next, and has graphics driver $(modinfo -k "$next" -F version nvidia)"
if [ "$restart" = yes ]; then
  echo
  echo "The Spark's updates are installed but need a restart. Run: sudo reboot"
  echo "Then run this same command again to continue."
  echo
  echo "If firmware was updated, the machine can restart several times and show a black"
  echo "screen for some minutes. Do NOT unplug it or press the power button: cutting"
  echo "the power during a firmware update can break the machine."
  exit 3
fi
ok "the Spark is up to date, no restart needed"

# ---- model settings ---------------------------------------------------------
# To start one in a session:  vllm serve --config /models/NAME.yaml
stage 3 "Write the model settings" "How vLLM runs each model. Takes a second."
install -d -m 755 "$MODELS_DIR"
install -m 644 "$REPO"/models/*.yaml "$MODELS_DIR/"
ok "wrote $(ls "$MODELS_DIR"/*.yaml | tr '\n' ' ')"

# ---- the desktop image ------------------------------------------------------
if [ -z "$FROM" ]; then
  stage 4 "Build the desktop" "Only apps with a new version are installed again. A log for each app is in $WORK."
  build_desktop
else
  stage 4 "Copy the desktop" "From the Spark that built and tested it. Only the parts that changed are copied."
  install -d "$WORK"
  retry 5 docker pull -q "$FROM" || die "could not copy $FROM"
  IMAGE=spark-sandbox:new
  if [ "$(docker image inspect -f '{{.Id}}' "$FROM")" = "$(docker image inspect -f '{{.Id}}' spark-sandbox 2>/dev/null)" ]; then
    IMAGE=spark-sandbox; ok "this version is already here"
  else
    docker tag "$FROM" spark-sandbox:new; ok "the desktop is copied"
  fi
fi

# ---- the models, stored outside the container so they survive the wipe -------
fetch() {  # folder name, Hugging Face repo
  local cache mount=()
  if [ -f "$MODELS_DIR/$1/.complete" ]; then ok "$1 is already on this machine"; return; fi
  # Copy from a Hugging Face cache on this machine, if somebody already has it.
  for cache in /root/.cache/huggingface/hub /home/*/.cache/huggingface/hub; do
    if [ -f "$cache/models--${2//\//--}/refs/main" ]; then mount=(-v "$cache:/hfcache:ro"); info "found a copy in $cache, using that where possible"; break; fi
  done
  info "downloading $2 to $MODELS_DIR/$1. If it stops, run the script again to continue."
  docker run --rm -i --user root -v "$MODELS_DIR:/out" ${mount[@]+"${mount[@]}"} "$IMAGE" python3 - "$1" "$2" <<'EOF'
import os, sys, time
from huggingface_hub import snapshot_download
name, repo = sys.argv[1:]
known = f"/hfcache/models--{repo.replace('/', '--')}/refs/main"
reuse = {"cache_dir": "/hfcache", "revision": open(known).read().strip()} if os.path.exists(known) else {}
for attempt in range(1, 6):
    try:
        snapshot_download(repo, local_dir=f"/out/{name}", **reuse)
        break
    except Exception as e:
        if attempt == 5: raise
        print(f"  ---> that failed: {e}\n  ---> continuing the download in 10 seconds ({attempt + 1} of 5)", flush=True)
        time.sleep(10)
EOF
  chmod -R a+rX "$MODELS_DIR/$1"
  touch "$MODELS_DIR/$1/.complete"
  ok "$1 is downloaded: $(du -sh "$MODELS_DIR/$1" | cut -f1)"
}
stage 5 "Download the models" "Stored outside the container, so they survive the wipe. Only missing ones are downloaded."
while read -r name repo size; do
  [ -z "$name" ] || fetch "$name" "$repo" </dev/null
done <<< "$(list vllm)"
while read -r name size; do
  [ -n "$name" ] || continue
  if ollama_has "$name"; then ok "$name is already on this machine"; continue; fi
  info "downloading $name, $size GB"
  if [ "$OLLAMA_DIR" != /srv/ollama ]; then retry 5 ollama pull "$name" </dev/null >/dev/null 2>&1   # this machine's own Ollama
  else
    install -d -m 755 "$OLLAMA_DIR"
    retry 5 docker run --rm --user root -e OLLAMA_MODELS=/models -v "$OLLAMA_DIR:/models" "$IMAGE" \
      bash -c 'ollama serve >/dev/null 2>&1 & sleep 4; ollama pull "$0" >/dev/null 2>&1' "$name"
  fi && ok "$name is downloaded" || echo "WARNING: could not download $name. Continuing without it."
done <<< "$(list ollama)"

# ---- network, and the key proxy if asked for --------------------------------
stage 6 "Set up the firewall" "Sessions may use the internet, but not this machine or your local network."
docker network inspect sandbox >/dev/null 2>&1 \
  || docker network create -o com.docker.network.bridge.name=sandbox0 sandbox >/dev/null
docker rm -f spark-keyproxy >/dev/null 2>&1 || true
rm -f "$DIR/key.env"
if [ "$CLOUD" != no ]; then
OPENCODE_PATH=/inference
[ "$CLOUD" = opencode ] || OPENCODE_PATH=/inference/go
mv "$DIR/key.new" "$DIR/key.env"
sed "s#\$OPENCODE_PATH#$OPENCODE_PATH#" "$REPO/host/Caddyfile" > "$DIR/Caddyfile"
docker pull -q caddy:2-alpine >/dev/null
docker run -d --name spark-keyproxy --restart unless-stopped \
  --network sandbox --network-alias keyproxy --dns 1.1.1.1 \
  --env-file "$DIR/key.env" -v "$DIR/Caddyfile:/etc/caddy/Caddyfile:ro" \
  caddy:2-alpine >/dev/null
fi

# ---- firewall: sessions reach the internet, not this host, LAN or tailnet ---
install -m 755 "$REPO/host/firewall" "$FIREWALL"
cat > "$UNIT" <<EOF
[Unit]
Description=Keep Spark sandbox sessions off the LAN
After=docker.service
Requires=docker.service
PartOf=docker.service
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=$FIREWALL
[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable spark-sandbox-firewall >/dev/null 2>&1
systemctl restart spark-sandbox-firewall
ok "firewall is on, and starts at every boot"

# ---- checks, while the normal login screen is still in place ----------------
stage 7 "Check the sandbox" "Starts short test containers. The normal login screen is still in place."
t() { docker run --rm --network sandbox --dns 1.1.1.1 --gpus all "$IMAGE" bash -c "$1"; }
t 'nvidia-smi -L' || die "the container cannot see the GPU"
ok "a session can use the GPU"
t 'curl -fsS -m 20 -o /dev/null https://opencode.ai' || die "a session cannot reach the internet"
ok "a session can reach the internet"
[ "$CLOUD" = no ] || t 'curl -fsS -m 20 -o /dev/null http://keyproxy:8787/v1/models' || die "the key proxy is not answering"
# A blocked connection hangs (124). Connected or refused means it got through.
blocked() { t "timeout 3 bash -c '</dev/tcp/$1/$2' 2>/dev/null; [ \$? = 124 ]"; }
GW=$(ip -4 route show default | awk '{print $3; exit}')
ME=$(ip -4 route get 1.1.1.1 | awk '{for (i=1; i<NF; i++) if ($i == "src") print $(i+1)}')
info "trying to break out to this machine ($ME) and the router ($GW). This should fail."
blocked "$ME" 22 || die "a session can still reach this machine, so the firewall is not working"
ok "a session cannot reach this machine"
for port in 53 80 443; do
  blocked "$GW" "$port" || die "a session can still reach your router, so the firewall is not working"
done
ok "a session cannot reach the router"

t 'echo "  ---> OpenCode $(opencode --version)"' || die "OpenCode does not run"
ok "OpenCode runs"

# ---- try the models on a new version ----------------------------------------
stage 8 "Test vLLM and Ollama" "Starts each one the way a user would, and asks it a question."
if [ "$CLOUD" != no ]; then
  t "timeout 120 opencode run --standalone -m $CLOUD/$CLOUD_MODEL 'Reply with OK.' </dev/null" \
    || die "OpenCode could not use your key through the proxy"
  ok "the OpenCode cloud models work, with the key hidden"
fi
summary=""
if [ "$IMAGE" = spark-sandbox:new ]; then
mem=$(awk '/MemTotal/{printf "%dg", $2/1048576*0.9}' /proc/meminfo)
works() {  # start a model with the same limits a session has, and ask it something
  local tries=0 answer
  docker rm -fv spark-test >/dev/null 2>&1 || true
  docker run -d --name spark-test --network sandbox --dns 1.1.1.1 --gpus all \
    --memory "$mem" --memory-swap "$mem" --shm-size 16g \
    --ulimit memlock=-1 --ulimit stack=67108864 \
    -v "$MODELS_DIR:/models:ro" spark-sandbox:new vllm serve --config "/models/$1.yaml" >/dev/null || return 1
  until docker exec spark-test curl -fs -m 2 -o /dev/null http://127.0.0.1:8000/health; do
    tries=$((tries + 1))
    [ $((tries % 6)) != 0 ] || info "$((tries * 5 / 60)) min $((tries * 5 % 60)) s, loading. vLLM says: $(docker logs --tail 1 spark-test 2>&1 | tr -d '\r' | cut -c1-110)"
    [ "$tries" -le 360 ] && [ "$(docker inspect -f '{{.State.Running}}' spark-test)" = true ] || return 1
    sleep 5
  done
  ok "$1 has started. Asking it to write a line of Python."
  answer=$(docker exec spark-test curl -fsS -m 300 http://127.0.0.1:8000/v1/chat/completions \
    -H 'Content-Type: application/json' \
    -d "{\"model\":\"$1\",\"messages\":[{\"role\":\"user\",\"content\":\"Write a Python line that prints hello.\"}]}") || return 1
  [[ $answer == *print* ]]
}
rm -rf "$WORK/cache"; mkdir -p "$WORK/cache"
first=""
[ -n "$(list vllm)" ] || info "no vLLM model chosen yet, so only Ollama is tested"
while read -r name repo size; do
  [ -n "$name" ] && [ -f "$MODELS_DIR/$name.yaml" ] || continue
  info "starting $name with vLLM. The first start is slow, and 30 minutes is the limit."
  if works "$name" </dev/null; then
    ok "$name answered correctly"
    summary+="  $name: works"$'\n'
    # Keep what vLLM compiled, so this model starts faster in later sessions.
    for d in vllm flashinfer triton; do
      docker cp -q "spark-test:/home/guest/.cache/$d" "$WORK/cache/" 2>/dev/null || true
    done
  else
    docker logs spark-test > "$WORK/$name.log" 2>&1 || true
    [ -n "$first" ] || { tail -40 "$WORK/$name.log"; docker rm -fv spark-test >/dev/null 2>&1 || true
      die "$name does not start on the new version, so nothing was switched. Full log: $WORK/$name.log"; }
    summary+="  $name: does not work with this vLLM version yet. Log: $WORK/$name.log"$'\n'
  fi
  first=done
done <<< "$(list vllm)"
docker rm -fv spark-test >/dev/null 2>&1 || true

# Ollama: the smallest model on this machine has to answer, using the GPU.
if [ -d "$OLLAMA_DIR" ]; then
  info "starting Ollama and asking its smallest model"
  if docker run --rm --network sandbox --dns 1.1.1.1 --gpus all -v "$OLLAMA_DIR:/ollama:ro" "$IMAGE" bash -c '
      . /usr/local/lib/start-ollama; sleep 5; ollama list
      m=$(ollama list | awk "NR>1 {s=\$3*(\$4==\"GB\"?1000:1); if (!n || s<min) {min=s; n=\$1}} END {print n}")
      echo "asking $m"; timeout 600 ollama run "$m" "Reply with OK." </dev/null && ollama ps && ollama ps | grep -q GPU \
        || { cat /tmp/ollama.log; exit 1; }' > "$WORK/ollama.log" 2>&1; then
    ok "Ollama answered, using the GPU. Models: $(awk '/^NAME/{on=1;next} /^asking/{exit} on{printf "%s ", $1}' "$WORK/ollama.log")"
    summary+="  Ollama: works"$'\n'
  else
    tail -15 "$WORK/ollama.log"
    summary+="  Ollama: does not work. Log: $WORK/ollama.log"$'\n'
  fi
fi

# Everything passed: make it the version that sessions use. Keep the old one, for --back.
info "switching the sessions to this version, and keeping the old one for --back"
older=$(docker image inspect -f '{{.Id}}' spark-sandbox:previous 2>/dev/null || true)
! have spark-sandbox || docker tag spark-sandbox spark-sandbox:previous
if [ -z "$FROM" ]; then
  printf 'FROM spark-sandbox:new\nCOPY --chown=guest:guest cache /home/guest/.cache\n' \
    | docker build -q -t spark-sandbox -f - "$WORK" >/dev/null
  keep_pieces
else
  docker tag spark-sandbox:new spark-sandbox
fi
docker rmi spark-sandbox:new >/dev/null 2>&1 || true
[ -z "$older" ] || docker rmi "$older" >/dev/null 2>&1 || true
# Docker also keeps old layers in its build cache. Drop what was not used for a week.
docker builder prune -af --filter until=168h >/dev/null 2>&1 || true
ok "sessions use this version from the next login on"
else
  ok "nothing changed since the last successful test. Skipping it."
fi

# ---- the monitor: log straight in to the sandbox ----------------------------
stage 9 "Switch the login screen" "After the next reboot, the monitor opens the throwaway desktop."
id kiosk >/dev/null 2>&1 || adduser --disabled-password --gecos "" kiosk >/dev/null
# Docker access is root-equivalent, but nobody ever gets a shell as kiosk: it
# has no password and its only session is the script below.
usermod -aG docker kiosk

install -m 755 "$REPO/host/session" "$SESSION"
# The kiosk account may not look inside Ollama's folder, so this is checked here.
install -d /usr/local/etc
printf 'KEEP=%s\nMODELS_DIR=%s\nOLLAMA_DIR=%s\n' "$KEEP" "$MODELS_DIR" "$([ ! -d "$OLLAMA_DIR" ] || echo "$OLLAMA_DIR")" > "$CONF"
cat > "$XSESSION" <<EOF
[Desktop Entry]
Type=Application
Name=Spark sandbox
Exec=$SESSION
EOF
install -d /etc/X11/xorg.conf.d /var/lib/AccountsService/users
# Ctrl+Alt+F3 stays available: it opens a text login that asks for your password.
cat > "$XORG" <<'EOF'
Section "ServerFlags"
    Option "DontZap" "true"
EndSection
EOF
printf '[User]\nSession=spark-sandbox\nXSession=spark-sandbox\nSystemAccount=false\n' > "$ACCOUNT"
[ -f "$GDM.before-spark-sandbox" ] || cp -a "$GDM" "$GDM.before-spark-sandbox"
cat > "$GDM" <<'EOF'
[daemon]
WaylandEnable=false
AutomaticLoginEnable=true
AutomaticLogin=kiosk
EOF
ok "the 'kiosk' account logs in by itself and starts the desktop"
ok "your old login settings are saved in $GDM.before-spark-sandbox"

echo
echo "======== Finished in $((SECONDS / 60)) min"
printf '%s' "$summary"
if [ -s "$WORK/problems" ] && [ -z "$FROM" ]; then echo "  Not updated, see the warnings above: $(sort -u "$WORK/problems" | tr '\n' ' ')"; fi
echo
echo "Done. The next login gets this version. After the first install, reboot once."
echo "Administer this machine over SSH, or press Ctrl+Alt+F3 at its keyboard and log in"
echo "with your own account. Ctrl+Alt+F2 goes back to the desktop."
echo "If something is wrong with the new version:  sudo bash setup.sh --back"
echo "This output is saved in $LOG"
