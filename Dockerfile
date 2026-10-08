FROM rust:slim-bookworm AS builder

# git earns its place twice over: cargo fetches ears-rs from a git source, and
# nmsr-aas/build.rs shells out to `git rev-parse HEAD` for the version string and fails
# the build outright if it cannot. That is also why .dockerignore keeps .git/.
RUN apt-get update -y && apt-get --no-install-recommends install git libssl-dev pkg-config -y

WORKDIR /tmp/nmsr-rs/

# Build this repository, rather than a clone of upstream.
#
# Upstream's Dockerfile runs `git clone https://github.com/NickAcPT/nmsr-rs/` and builds
# that, ignoring the build context entirely. Which is right for NickAc, since that URL is
# his code - but for a fork it means our changes never reach the image. This file used to
# work around it by leaving the clone in place and copying ten .rs files over the top,
# immediately before the build.
#
# Two things were wrong with that. The clone tracked `main` with no pin, so an image built
# today and one built last month contained different upstream code; and the ten copied
# files were a frozen snapshot that silently reverted upstream's later edits to those same
# files. That is how the build lost `strip_alpha`, and with it the alpha split between the
# skin's first and second layer.
COPY . .

# Overlay local Kintare customizations on top of upstream
COPY ./nmsr-aas/src/model/request/mode.rs /tmp/nmsr-rs/nmsr-aas/src/model/request/mode.rs
COPY ./nmsr-aas/src/model/request/mod.rs /tmp/nmsr-rs/nmsr-aas/src/model/request/mod.rs
COPY ./nmsr-aas/src/model/request/entry.rs /tmp/nmsr-rs/nmsr-aas/src/model/request/entry.rs
COPY ./nmsr-aas/src/model/resolver/mod.rs /tmp/nmsr-rs/nmsr-aas/src/model/resolver/mod.rs
COPY ./nmsr-aas/src/routes/render.rs /tmp/nmsr-rs/nmsr-aas/src/routes/render.rs
COPY ./nmsr-aas/src/routes/render_model.rs /tmp/nmsr-rs/nmsr-aas/src/routes/render_model.rs
COPY ./nmsr-aas/src/routes/render_skin.rs /tmp/nmsr-rs/nmsr-aas/src/routes/render_skin.rs
COPY ./nmsr-aas/src/routes/mod.rs /tmp/nmsr-rs/nmsr-aas/src/routes/mod.rs
COPY ./nmsr-aas/src/routes/query.rs /tmp/nmsr-rs/nmsr-aas/src/routes/query.rs
COPY ./nmsr-aas/src/routes/extractors.rs /tmp/nmsr-rs/nmsr-aas/src/routes/extractors.rs

RUN RUSTFLAGS="-Ctarget-cpu=native" cargo build --release --bin nmsr-aas --features ears --package nmsr-aas

FROM rust:slim-bookworm

RUN apt-get update -y && apt-get --no-install-recommends install mesa-vulkan-drivers -y

WORKDIR /nmsr/

COPY --from=builder /tmp/nmsr-rs/target/release/nmsr-aas /nmsr/nmsr-aas
COPY ./config.toml /nmsr/config.toml

ENV NMSR_USE_SMAA=1
ENV NMSR_SAMPLE_COUNT=1
ENV WGPU_BACKEND=vulkan
ENV RUST_BACKTRACE=1

RUN chmod +x /nmsr/nmsr-aas

EXPOSE 8080

# Exec form, not shell form. `CMD /nmsr/nmsr-aas -c config.toml` runs under `/bin/sh -c`,
# which makes the shell PID 1: `docker stop` then delivers SIGTERM to the shell, which does
# not forward it, so the server never shuts down cleanly and is SIGKILLed once the grace
# period runs out. In exec form the server is PID 1 and receives the signal itself.
CMD ["/nmsr/nmsr-aas", "-c", "config.toml"]
