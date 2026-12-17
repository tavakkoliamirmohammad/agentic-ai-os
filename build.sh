# Builds the desktop. This is a part of setup.sh; you do not run it yourself.
#
#   base     the vLLM image with Ubuntu packages on top. A new vLLM version builds everything again.
#   pieces   one per app, with only the files that the app adds
#   desktop  the base, all pieces and the look
#
# Every run looks for new versions, and builds only what changed. Each piece has a name made from what goes
# into it: the app's file, its version, the vLLM image and the pieces it needs. The same name is used again.
#
# These rules hold for every app, so that they cannot get in each other's way:
# 1. Ubuntu packages are only in the base. If an app needs one that is not there, the build adds it to the base
#    and remembers that in $STATE/ubuntu. So an app can stay when Ubuntu's packages get updates, as on any Ubuntu.
# 2. A piece only adds files. It never replaces a file of the base.
# 3. Two apps cannot bring the same file, unless one says that it needs the other (NEEDS).
# 4. An app that breaks a rule, cannot be installed or does not start is replaced by its last version that worked,
#    or left out. The others go on.

digest() { sha256sum | cut -c1-16; }
have()   { docker image inspect "$1" >/dev/null 2>&1; }
id_of()  { docker image inspect -f '{{.Id}}' "$1" 2>/dev/null; }
version_in() { docker image inspect -f '{{index .Config.Labels "version"}}' "$1" 2>/dev/null; }

# Runs a Docker build and shows everything it prints, with a name in front. The same goes to a log.
# Download bars are cut down to one line per 10%.
build() {  # name, options for docker build
  local name=$1; shift
  docker build --progress plain "$@" 2>&1 | sed -u 's/\r/\n/g' | tee "$WORK/$name.log" \
    | { grep --line-buffered -avE '^ *$|[#=O-] +[0-9]*([1-9]\.[0-9]|0\.[1-9])%|^#[0-9]+ [0-9.]+ [#=O -]*$' || true; } | sed -u "s/^/  [$name] /"
}
# Most downloads print nothing, so say twice a minute what is ready and what is not.
still_busy() {
  local app busy start=$SECONDS
  while sleep 30; do
    busy=""; for app in $APPS; do [ -e "$WORK/$app.done" ] || busy+=" $app"; done
    info "$((SECONDS - start)) s: $(($(wc -w <<< "$APPS") - $(wc -w <<< "$busy"))) of $(($(wc -w <<< "$APPS"))) apps are ready. Still downloading or installing:$busy"
  done
}
result() { ok "$*"; echo "  [ok] $*" >> "$WORK/summary"; }
warn()   { grep -qxF "  WARNING: $*" "$WORK/warned" || echo "  WARNING: $*" | tee -a "$WORK/warned"; echo "  WARNING: $*" >> "$WORK/summary"; }

get_base_image() {
  if ! have "$BASE_IMAGE"; then
    info "downloading $BASE_IMAGE, about 11 GB"
    retry 5 docker pull "$BASE_IMAGE" || die "could not download $BASE_IMAGE"
  fi
  info "getting Ubuntu's list of packages, once for everything in this run"
  printf 'FROM %s\nUSER root\nRUN apt-get update\n' "$BASE_IMAGE" > "$WORK/lists.Dockerfile"
  retry 3 build lists --no-cache -t spark-lists:now -f "$WORK/lists.Dockerfile" "$REPO/image" || die "could not get Ubuntu's list of packages"
}

# What apt would install, with the version of every package.
try_install() { docker run --rm --entrypoint apt-get spark-lists:now -s install --no-install-recommends --no-remove "$@" 2> "$WORK/apt.log" | grep '^Inst' | sort; }

build_base() {  # sets BASE. Our own Ubuntu packages, and the ones that apps turned out to need.
  local app packages versions fits
  packages=$(grep -v '^#' "$REPO/image/packages" | tr '\n' ' ')
  for app in $APPS; do packages+=" $(cat "$STATE/ubuntu/$app" 2>/dev/null || true)"; done
  if ! versions=$(try_install $packages); then
    # Find out which app's packages do not fit, and go on without those.
    packages=$(grep -v '^#' "$REPO/image/packages" | tr '\n' ' ')
    try_install $packages >/dev/null || die "Ubuntu cannot install the programs in image/packages: $(tail -3 "$WORK/apt.log")"
    for app in $APPS; do
      fits=$(cat "$STATE/ubuntu/$app" 2>/dev/null || true); [ -n "$fits" ] || continue
      if try_install $packages $fits >/dev/null; then packages+=" $fits"; continue; fi
      rm "$STATE/ubuntu/$app"     # maybe out of date, so it is looked up again, once
      if [ -e "$WORK/$app.forgot" ]; then echo "needs Ubuntu packages that do not fit with the others: $fits" > "$WORK/$app.no"; else touch "$WORK/$app.forgot"; fi
    done
    versions=$(try_install $packages)
  fi
  rm -rf "$WORK/base"; mkdir "$WORK/base"
  cp "$REPO/image/Dockerfile" "$WORK/base/"; printf '%s\n' $packages | sort -u > "$WORK/base/packages"
  BASE=spark-base:$( { echo "$BASE_IMAGE $versions"; cat "$WORK/base/Dockerfile" "$WORK/base/packages"; } | digest)
  if have "$BASE"; then ok "the base is up to date"; return; fi
  info "building the base: vLLM, Ubuntu's desktop and everyday tools"
  retry 3 build base --build-arg "BASE_IMAGE=$BASE_IMAGE" -t "$BASE" "$WORK/base" || die "the base could not be built. Log: $WORK/base.log"
  ok "the base is built"
}

# Makes the piece for one app and writes its name to $WORK/APP.piece. Runs in the background, next to the others.
# If that does not work, the reason is in $WORK/APP.why. With $WORK/APP.again, it has to be tried on a new base.
build_piece() {
  local app=$1 started=$SECONDS try=1 piece need names="" copies="" needs more VERSION
  . "$REPO/apps/lib.sh"; . "$REPO/apps/$app.sh"
  needs=$(cat "$WORK/$app.needs")
  for need in $needs; do
    while [ ! -e "$WORK/$need.done" ]; do sleep 1; done
    if [ -e "$WORK/$need.again" ]; then touch "$WORK/$app.again"; return 1; fi
    if [ ! -s "$WORK/$need.piece" ]; then echo "needs $need, which is not there" > "$WORK/$app.why"; return 1; fi
    names+=" $(id_of "$(cat "$WORK/$need.piece")")"; copies+="COPY --link --from=$(cat "$WORK/$need.piece") / /"$'\n'
  done
  if [ -e "$WORK/$app.no" ]; then cp "$WORK/$app.no" "$WORK/$app.why"; return 1; fi    # this run already found out that it cannot work
  if [ ! -s "$WORK/$app.version" ]; then    # looked up once per run
    VERSION=$(newest 2>/dev/null | head -1 || true)
    [[ $VERSION =~ ^[0-9A-Za-z.+~:_-]{1,60}$ ]] || VERSION=""     # an error page is not a version
    if [ -z "$VERSION" ]; then
      VERSION=$(version_in "spark-app-$app:good") || { echo "has no version: its newest version could not be looked up" > "$WORK/$app.why"; return 1; }
      info "$app: could not look up the newest version, so it stays at $VERSION"
    fi
    echo "$VERSION" > "$WORK/$app.version"
  fi
  VERSION=$(cat "$WORK/$app.version")
  # The 2 is the way pieces are made. Raise it if image/collect changes, so that all are made again.
  piece=spark-app-$app:$( { echo "2 $BASE_IMAGE $VERSION $names"; cat "$REPO/apps/$app.sh"; } | digest)
  if have "$piece"; then
    if is_bad "$piece"; then cp "$WORK/$app.reason" "$WORK/$app.why"; return 1; fi
    if [ -e "$WORK/$app.fresh" ]; then result "$app $VERSION, new"; else result "$app $VERSION, already here"; fi
  else
    cat > "$WORK/$app.Dockerfile" <<DOCKERFILE
FROM $BASE AS work
USER root
${copies}COPY image/collect apps/lib.sh apps/$app.sh /build/
ENV VERSION=$VERSION
RUN --mount=type=bind,from=spark-lists:now,source=/var/lib/apt/lists,target=/var/lib/apt/lists,rw bash /build/collect $app $needs
FROM scratch
COPY --from=work /out /
LABEL version="$VERSION"
DOCKERFILE
    until build "$app" --no-cache -t "$piece" -f "$WORK/$app.Dockerfile" "$REPO"; do
      more=$(sed -n 's/.*NEEDS-UBUNTU: \([a-z0-9 .+-]*\)$/\1/p' "$WORK/$app.log" | tail -1)
      if [ -n "$more" ]; then
        if remember "$app" $more; then info "$app needs Ubuntu packages that are not in the base yet: $more. Adding them."; touch "$WORK/$app.again"
        else echo "installs its own version of Ubuntu packages that are in the base: $more" | tee "$WORK/$app.no" > "$WORK/$app.why"; fi
        return 1
      fi
      more=$(sed -n 's/.*STOP: //p' "$WORK/$app.log" | tail -1)
      if [ -n "$more" ]; then echo "cannot be used: $more" | tee "$WORK/$app.no" > "$WORK/$app.why"; return 1; fi
      if [ "$try" = 3 ]; then echo "could not be installed" | tee "$WORK/$app.no" > "$WORK/$app.why"; return 1; fi
      try=$((try + 1)); info "$app: that failed. Trying again in 10 seconds ($try of 3)"; sleep 10
    done
    touch "$WORK/$app.fresh"
    result "$app $VERSION, new ($((SECONDS - started)) s)"
  fi
  echo "$piece" > "$WORK/$app.piece"
}
is_bad() { grep -qxF "$(id_of "$1")" "$WORK/bad"; }   # it was tried in this run, and did not work
remember() {  # app, Ubuntu packages. Fails if it knew them all.
  local list="$STATE/ubuntu/$1" before; shift
  before=$(cat "$list" 2>/dev/null || true)
  printf '%s\n' $before "$@" | sort -u > "$list.new"; mv "$list.new" "$list"
  [ "$(printf '%s\n' $before | sort -u)" != "$(cat "$list")" ]
}

look_at_apps() {  # finds mistakes in the app files, and writes down what each app needs, directly and indirectly
  local app need all seen=" "
  for app in $APPS; do
    [ -f "$REPO/apps/$app.sh" ] || die "there is no apps/$app.sh"
    bash -n "$REPO/apps/$app.sh" || die "apps/$app.sh has a mistake in it"
    all=" "
    for need in $(NEEDS=""; . "$REPO/apps/$app.sh"; echo $NEEDS); do
      [[ $seen == *" $need "* ]] || die "$app needs $need, so $need has to come before it in APPS (settings.sh)"
      all+="$(cat "$WORK/$need.needs") $need "
    done
    for need in $APPS; do [[ $all != *" $need "* ]] || printf '%s ' "$need"; done > "$WORK/$app.needs"
    seen+="$app "
  done
}

build_pieces() {
  local app ticker jobs=()
  rm -f "$WORK"/*.piece "$WORK"/*.done "$WORK"/*.again "$WORK"/*.why "$WORK/summary"
  info "looking up the newest version of each app, and installing the new ones side by side"
  for app in $APPS; do
    { build_piece "$app" || [ -e "$WORK/$app.again" ] || fall_back "$app"; touch "$WORK/$app.done"; } </dev/null &
    jobs+=($!)
  done
  still_busy & ticker=$!
  wait "${jobs[@]}"
  kill "$ticker"; wait "$ticker" 2>/dev/null || true
}

fall_back() {  # app. Uses the last version that worked, or leaves the app out.
  local app=$1 piece why; why=$(cat "$WORK/$1.why" 2>/dev/null || echo "could not be installed")
  if have "spark-app-$app:good" && ! is_bad "spark-app-$app:good"; then
    piece=spark-app-$app:back-$(id_of "spark-app-$app:good" | cut -c8-23)    # a name that always means the same piece
    docker tag "spark-app-$app:good" "$piece"; echo "$piece" > "$WORK/$app.piece"
    warn "$app $why. Using the last version that worked, $(version_in "spark-app-$app:good"). Log: $WORK/$app.log"
  else
    rm -f "$WORK/$app.piece"
    warn "$app $why, and there is no earlier version that works, so it is left out. Log: $WORK/$app.log"
  fi
  echo "$app" >> "$WORK/problems"
}

put_together() {  # base + pieces + desktop -> spark-sandbox:new
  local app
  rm -rf "$WORK/final"; mkdir -p "$WORK/final"
  cp "$REPO"/image/desktop/* "$REPO/image/finish" "$WORK/final/"
  : > "$WORK/final/buttons"; : > "$WORK/final/order"
  {
    echo "FROM $BASE"
    for app in $APPS; do
      [ -s "$WORK/$app.piece" ] || continue
      echo "COPY --link --from=$(cat "$WORK/$app.piece") / /"
      echo "$app" >> "$WORK/final/order"
      # Where | name | description | command | terminal, window or web | app
      ( BUTTON=""; . "$REPO/apps/$app.sh"; [ -z "$BUTTON" ] || awk -F'|' -v app="$app" '{print $0 (NF < 5 ? " | terminal" : "") " | " app}' <<< "$BUTTON" ) >> "$WORK/final/buttons"
    done
    echo 'USER root'
    echo 'COPY buttons order /usr/local/share/spark/'
    echo 'COPY make-look.py start-look start-ollama welcome.py finish /usr/local/lib/'
    echo 'RUN bash /usr/local/lib/finish'
    echo 'USER guest'
    [ "$KEEP" = no ] || echo 'RUN mkdir /home/guest/keep'
    # OpenCode is left as it ships. Only a hidden key needs a setting: the address of
    # the proxy that adds it. The key written here is a stand-in.
    if [ "$CLOUD" != no ]; then
      echo "{ \"providers\": { \"$CLOUD\": { \"settings\": { \"baseURL\": \"http://keyproxy:8787/v1\" } } } }" > "$WORK/final/opencode.json"
      echo 'COPY --chown=guest:guest opencode.json /home/guest/.config/opencode/opencode.json'
      echo 'ENV OPENCODE_API_KEY=added-by-the-proxy'
    fi
    echo 'ENV NPM_CONFIG_PREFIX=/home/guest/.local'     # "npm install -g" works without sudo
    echo 'CMD ["bash", "-c", ". /usr/local/lib/start-ollama; . /usr/local/lib/start-look; exec dbus-run-session -- startxfce4"]'
  } > "$WORK/final/Dockerfile"
  # Made from everything above. The same label means there is nothing to build or test.
  WANT=$(cat "$WORK"/final/* "$REPO"/models/*.yaml | digest)
  [ "$(label spark-sandbox)" != "$WANT" ] || return 0
  [ "$(label spark-sandbox:new)" != "$WANT" ] || return 0
  retry 3 build desktop --label "setup=$WANT" -t spark-sandbox:new "$WORK/final" || die "the desktop could not be put together. Log: $WORK/desktop.log"
}
label() { docker image inspect -f '{{index .Config.Labels "setup"}}' "$1" 2>/dev/null || true; }

check_apps() {  # image. Prints the apps that do not work in the finished desktop.
  docker run --rm -v "$REPO/apps:/apps:ro" -v "$REPO/image/check:/check:ro" "$1" \
    bash /check $(for app in $APPS; do [ ! -s "$WORK/$app.piece" ] || echo "$app"; done)
}

build_desktop() {  # sets IMAGE: spark-sandbox if nothing changed, spark-sandbox:new if it has to be tested
  local round failed app
  mkdir -p "$WORK" "$STATE/ubuntu"; : > "$WORK/bad"; : > "$WORK/warned"
  rm -f "$WORK"/*.needs "$WORK"/*.version "$WORK"/*.fresh "$WORK"/*.forgot "$WORK"/*.no
  look_at_apps
  get_base_image
  # One round is enough if every app works. After a change to the base, or an app that fails, there is another one.
  for round in 1 2 3 4 5 6 7 8; do
    : > "$WORK/problems"
    build_base
    build_pieces
    if compgen -G "$WORK/*.again" >/dev/null; then continue; fi
    echo; echo "  Apps:"; sort "$WORK/summary"; echo
    put_together
    IMAGE=spark-sandbox:new
    if [ "$(label spark-sandbox)" = "$WANT" ]; then IMAGE=spark-sandbox; ok "nothing changed since the last time"; return; fi
    info "checking every app in the new desktop"
    failed=$(check_apps "$IMAGE" 2> >(tee "$WORK/check.log" >&2)) || die "the new desktop does not start. Log: $WORK/check.log"
    if [ -z "$failed" ]; then ok "every app in the new desktop works"; return; fi
    for app in $failed; do
      cp "$WORK/check.log" "$WORK/$app.log"; { echo "does not work in the finished desktop:"; sed -n "s/^---- $app: //p" "$WORK/check.log"; } | tr '\n' ' ' > "$WORK/$app.reason"
      if [ -e "$WORK/$app.fresh" ] || [[ $(cat "$WORK/$app.piece") == *:back-* ]]; then
        id_of "$(cat "$WORK/$app.piece")" >> "$WORK/bad"
      else   # an older piece on a newer base: install it again before giving up on it
        info "$app does not work any more. Installing it again."
        docker rmi -f "$(cat "$WORK/$app.piece")" >/dev/null 2>&1 || true
      fi
    done
  done
  die "there is still a problem after $round rounds, so nothing was changed. See the warnings above"
}

keep_pieces() {  # after all tests: remember these pieces as the ones that work, and delete older ones
  local app image
  for app in $APPS; do
    if [ -s "$WORK/$app.piece" ]; then docker tag "$(cat "$WORK/$app.piece")" "spark-app-$app:good"; fi
  done
  docker images --format '{{.Repository}}:{{.Tag}}' | sed -n 's/^spark-app-\(.*\):good$/\1/p' | while read -r app; do
    grep -qxF "$app" <<< "$(printf '%s\n' $APPS)" || docker rmi "spark-app-$app:good" >/dev/null 2>&1 || true     # no longer in the list
  done
  docker images --format '{{.Repository}}:{{.Tag}}' | grep -E '^spark-(app-[a-z0-9-]+|base|lists):' | grep -v ':good$' | while read -r image; do
    [ "$image" = "$BASE" ] || [ "$image" = spark-lists:now ] || grep -qxF "$image" "$WORK"/*.piece || docker rmi "$image" >/dev/null 2>&1 || true
  done
}
