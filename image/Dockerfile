# The base: vLLM, Ubuntu's desktop and everyday tools. The apps are added on top by build.sh.
ARG BASE_IMAGE=vllm/vllm-openai:latest
# The glass and the window animations. Ubuntu's own picom is too old to animate.
FROM ubuntu:24.04 AS glass
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates git gcc g++ libc6-dev make cmake \
      meson ninja-build pkg-config uthash-dev libconfig-dev libdbus-1-dev libegl-dev libgl-dev libepoxy-dev libev-dev \
      libpcre2-dev libpixman-1-dev libx11-xcb-dev libxcb1-dev libxcb-composite0-dev libxcb-damage0-dev libxcb-glx0-dev \
      libxcb-image0-dev libxcb-present-dev libxcb-randr0-dev libxcb-render0-dev libxcb-render-util0-dev \
      libxcb-shape0-dev libxcb-util-dev libxcb-xfixes0-dev \
 && git clone -q --depth 1 -b v13 https://github.com/yshui/picom /src && cd /src \
 && [ "$(git rev-parse HEAD)" = d87a5ba3af7a9ee3c4e040ee29b2dea7e9e46317 ] \
 && meson setup --buildtype=release -Dwith_docs=false build && ninja -C build src/picom

FROM $BASE_IMAGE
USER root
ENV DEBIAN_FRONTEND=noninteractive
# The package list comes from spark-lists, which build.sh downloads once for every run.
COPY packages /tmp/packages
# Docker images leave out fzf's key bindings, so they are taken from its package.
# The list also has what the apps turned out to need, see build.sh.
RUN --mount=type=bind,from=spark-lists:now,source=/var/lib/apt/lists,target=/var/lib/apt/lists,rw \
    apt-get install -y --no-install-recommends --no-remove $(cat /tmp/packages) \
 && cd /tmp && apt-get download fzf && dpkg -x fzf_*.deb fzf && install -Dm644 fzf/usr/share/doc/fzf/examples/key-bindings.bash /usr/share/fzf/key-bindings.bash \
 && rm -rf /tmp/fzf* /tmp/packages
COPY --from=glass /src/build/src/picom /usr/local/bin/picom
# python3 is vLLM's own Python here. The welcome window needs Ubuntu's, which is 3.12.
RUN picom --version && /usr/bin/python3.12 -c 'import gi; gi.require_version("Adw", "1")' \
 && useradd -m -s /bin/bash guest && echo 'guest ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/guest
USER guest
WORKDIR /home/guest
RUN mkdir -p .config/opencode .cache .local/bin
# Caches the guest can write to, and time for big models to load.
ENV TRITON_CACHE_DIR=/home/guest/.cache/triton UV_CACHE_DIR=/home/guest/.cache/uv VLLM_ENGINE_READY_TIMEOUT_S=1800
ENV PATH="/home/guest/.opencode/bin:/home/guest/.local/bin:${PATH}"
# Without this, terminals show ? instead of symbols and accented letters.
ENV LANG=C.UTF-8
ENTRYPOINT []
