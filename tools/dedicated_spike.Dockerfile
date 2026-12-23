# Issue #1427, spike step S4: the headless dedicated server on Linux, for runs
# under a CPU and memory limit. Not used by the game, its export or its relay.
# NEVER BUILT OR RUN: the #1427 session could not run Docker (see Part 2 of
# docs/plans/1427-dedicated-server.md). Build from committed files only:
#   git archive HEAD | docker build -t pf1427-spike -f tools/dedicated_spike.Dockerfile -
FROM debian:bookworm-slim
RUN apt-get update \
	&& apt-get install -y --no-install-recommends ca-certificates curl unzip libfontconfig1 \
	&& rm -rf /var/lib/apt/lists/*
# The engine version this repository pins, checked against the release's own sums.
RUN cd /tmp \
	&& base=https://github.com/godotengine/godot/releases/download/4.6.2-stable \
	&& zip=Godot_v4.6.2-stable_linux.x86_64.zip \
	&& curl -fsSLO "$base/$zip" \
	&& curl -fsSL -o sums "$base/SHA512-SUMS.txt" \
	&& grep " $zip\$" sums | sha512sum -c - \
	&& unzip -q "$zip" \
	&& mv Godot_v4.6.2-stable_linux.x86_64 /usr/local/bin/godot \
	&& rm -f "$zip" sums
COPY . /game
WORKDIR /game
RUN godot --headless --path /game --import
ENTRYPOINT ["godot", "--headless", "--path", "/game", "-s", "tools/dedicated_spike.gd", "--"]
