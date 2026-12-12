FROM rust:1.100.1-bookworm AS build

RUN apt-get update \
    && apt-get install -y --no-install-recommends libgit2-dev \
    && rm -rf /var/lib/apt/lists/*

RUN cargo install --version 0.10.7 grcov
RUN cargo install --version 0.2.0 -F libgit coveralls
RUN cargo install --version 1.0.3 no-crlf

# ---------------------------------------------------------------------------------------------------------------------
FROM rust:1.100.1-bookworm

# Recreate the "circleci" environment provided by the cimg/rust images (circleci user + sudo, toolbox, PATH)
# on top of the official Rust base image, which does not ship the vulnerable container tools.
# Upgrade its packages to the security fixes published since it was built. Unlike cimg, leave git-lfs out:
# Debian builds it with Go 1.19, whose standard library brought all the critical vulnerabilities of these images.
RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get upgrade -y \
    && apt-get install -y --no-install-recommends \
        sudo \
        jq \
        zip \
        cmake \
        python3-toml \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd -g 1002 circleci \
    && useradd -m -u 1001 -g 1002 -s /bin/bash circleci \
    && echo 'circleci ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/50-circleci \
    && chmod 0440 /etc/sudoers.d/50-circleci \
    && groupadd -g 1000 coveralls \
    && usermod -aG coveralls circleci

# Move the Rust toolchain into the circleci home (like cimg: ~/.cargo and ~/.rustup), so that the CircleCI cache
# of ~/.cargo and toolchain installation by the circleci user keep working.
RUN mv /usr/local/rustup /home/circleci/.rustup \
    && mv /usr/local/cargo /home/circleci/.cargo \
    && chown -R circleci:circleci /home/circleci/.rustup /home/circleci/.cargo

ENV RUSTUP_HOME=/home/circleci/.rustup \
    CARGO_HOME=/home/circleci/.cargo \
    RUST_VERSION=1.100.1 \
    RUST_LOG=info \
    PATH=/home/circleci/.cargo/bin:/home/circleci/bin:/home/circleci/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

# Debian resets the PATH in login shells (unlike Ubuntu/cimg): re-export the toolbox paths through /etc/profile.d,
# so that cargo, rustc and grcov are found in every shell.
RUN printf '%s\n' 'export PATH="/home/circleci/.cargo/bin:/home/circleci/bin:/home/circleci/.local/bin:$PATH"' \
        > /etc/profile.d/50-rust-devtools.sh \
    && chmod 0644 /etc/profile.d/50-rust-devtools.sh

COPY --chown=circleci:circleci bin /home/circleci/bin/
COPY --chown=circleci:circleci --from=build /usr/local/cargo/bin/grcov /home/circleci/.cargo/bin/
COPY --chown=circleci:circleci --from=build /usr/local/cargo/bin/coveralls /home/circleci/.cargo/bin/
COPY --chown=circleci:circleci --from=build /usr/local/cargo/bin/no-crlf /home/circleci/.cargo/bin/

USER circleci
WORKDIR /home/circleci

RUN no-crlf -r /home/circleci/bin/ && chmod +x /home/circleci/bin/*

RUN rustup toolchain install nightly
RUN rustup component add --toolchain nightly-x86_64-unknown-linux-gnu rustfmt
RUN rustup component add llvm-tools
