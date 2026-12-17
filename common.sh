# Settings and messages used by setup.sh.
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$REPO/settings.sh"
BASE_IMAGE="vllm/vllm-openai:v$VLLM_VERSION"
KEEP=no; CLOUD=no
STATE=/var/lib/spark-sandbox
WORK=$STATE/build                    # the pieces of the desktop, and a log for each app
LOG=/var/log/spark-sandbox-setup.log
die()  { echo "ERROR: $*" >&2; exit 1; }
ok()   { echo "  [ok] $*"; }
info() { echo "  ---> $*"; }
retry() {  # number of tries, command. Wi-Fi can drop in the middle of a download.
  local n=$1 i=1; shift
  until "$@"; do
    [ "$i" -lt "$n" ] || return 1
    i=$((i + 1)); info "that failed. Trying again in 10 seconds ($i of $n)"; sleep 10
  done
}

stop_too() {  # after Ctrl+C
  local answer=""
  trap - INT
  echo; read -rp "Stop the setup too? Type y to stop it. Press Enter to let it continue in the background: " answer || true
  if [ "$answer" = y ]; then systemctl stop spark-setup 2>/dev/null || true; echo "Stopped. What was finished is kept. Run the same command to continue."
  else echo "It keeps running. Run the same command to see it again."; fi
  exit 130
}

# Runs a script as a background service and shows its log here, so a lost connection does not stop it.
# Started a second time, it only shows the progress of the one that is running.
in_background() {  # script, options
  local script=$1 from pid; shift
  install -d "$STATE"
  if systemctl is-active --quiet spark-setup; then
    info "already running. This shows its progress."
    from=$(cat "$STATE/from")
  else
    touch "$LOG"; from=$(($(wc -l < "$LOG") + 1)); echo "$from" > "$STATE/from"; rm -f "$STATE/result"
    # It works from its own copy, so nothing can change the files while it runs.
    rm -rf "$STATE/copy"; mkdir "$STATE/copy"; tar -C "$REPO" --exclude=.git --exclude=.work -c . | tar -C "$STATE/copy" -x --no-same-owner
    systemd-run -q --collect --unit=spark-setup --setenv=SPARK_SETUP=running --setenv=HOME=/root \
      -p "StandardOutput=append:$LOG" -p "StandardError=append:$LOG" bash "$STATE/copy/$script" "$@"
  fi
  trap 'stop_too' INT
  pid=$(systemctl show -p MainPID --value spark-setup 2>/dev/null || echo 0)
  if [ "${pid:-0}" != 0 ]; then tail -n "+$from" -f --pid="$pid" "$LOG"; else sleep 2; tail -n "+$from" "$LOG"; fi
  exit "$(cat "$STATE/result" 2>/dev/null || echo 1)"
}
