# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Language

All communication with the user, in the conversation, is in **French**.
Everything in the project stays in **English**: Dockerfiles, scripts, comments, documentation, and commit messages,
and so does everything written on GitHub: issues, pull requests, reviews, and every comment on them.

## Purpose

This repository builds Docker images used as base images for CircleCI jobs of Rust projects:
Rust toolchain, nightly with `rustfmt`, code coverage (`grcov`), and upload to Coveralls (`coveralls`).
There is no application code and no test suite: the "product" is one Dockerfile per Rust version.

## Layout

- `ci/circleci/rust-<version>/`: one self-contained folder per Rust version (the Docker build context).
  It holds the `Dockerfile` and a `bin/` folder, copied to `/home/circleci/bin/` (which is on the `PATH`).
- `.github/workflows/docker-release.yml`: publishes to Docker Hub when a GitHub release is published.

These images stand in for CircleCI's `cimg/rust` images and fill their gaps, without building `FROM` them:
they start from the standard image that CircleCI's own stack ultimately derives from, the official `rust` image,
to avoid the CVEs brought by `cimg/base`.
A new image follows the Rust version of the matching `cimg/rust` image (`<major>.<minor>/Dockerfile`
in `CircleCI-Public/cimg-rust`), patch level included: for example `cimg/rust` 1.98 installs 1.98.1,
so the folder is `rust-1.98.1` and the base image is `rust:1.98.1-bookworm`.

Adding a Rust version means copying the folder of the latest version,
then replacing the version everywhere in its `Dockerfile`: both `FROM` lines and `RUST_VERSION`.

## Local build

```sh
docker build -t rust-devtools-circleci:rust-1.100.1 ci/circleci/rust-1.100.1
```

## Publishing (CI)

- Triggered only by `release: published`; nothing is built on push or on pull requests.
- Only the `ci/circleci/rust-*/` folders changed since the previous release tag are rebuilt (`git diff` between tags);
  without a previous release, everything is rebuilt. Changing a file outside those folders triggers no rebuild.
- Pushed tag: `<DOCKER_USER>/rust-devtools-circleci:rust-<version>-<release_tag>`,
  built with Docker Build Cloud (`corebreaker/main`), for `linux/amd64` only.
- Docker Build Cloud accepts at most 4 concurrent builds for this account, hence `max-parallel: 4` on the matrix:
  without it, a release rebuilding more than 4 images fails with "concurrent build limit of 4 reached".
  To retry the failed images of a release, re-run its failed jobs (`gh run rerun <run id> --failed`).

## Dockerfile architecture

Multi-stage build:

1. `build` stage: compiles the tools (`grcov`, `coveralls`, plus `no-crlf` for ≥ 1.96) with `cargo install`.
2. Final stage: recreates the environment of the former `cimg/rust` images on top of `rust:<ver>-bookworm`,
   namely the `circleci` user (uid 1001, gid 1002) with passwordless sudo, the `coveralls` group,
   and the toolchain moved into `~/.cargo` and `~/.rustup` (required for the CircleCI cache of `~/.cargo`).
   The `PATH` is also re-exported through `/etc/profile.d/50-rust-devtools.sh`,
   because Debian resets it in login shells.
   Its packages are upgraded (`apt-get upgrade`) to the Debian security fixes available at build time;
   an image only gets newer fixes when its folder changes, since only changed folders are rebuilt.

Constraints:

- Both `FROM` lines must use **exactly** the same `rust:<ver>-bookworm` tag (never a bare `rust:<ver>`):
  otherwise the binaries built in the `build` stage fail at runtime on a GLIBC mismatch.
- `cargo install --locked` is required for the 1.78–1.80 images
  (grcov pinned to 0.8.20, which locks `time 0.3.36`; without it, error E0282 on Rust ≥ 1.80).
- Do not install `git-lfs`, although `cimg` ships it: Debian's package is built with Go 1.19,
  whose standard library brought all the critical vulnerabilities reported by Docker Scout.
  None of the projects using these images stores files with Git LFS,
  and a project that does can install it in its own job (the checkout otherwise leaves pointer files).

## Two generations of coverage script (`bin/coverage.sh`)

- **1.78 to 1.80 (legacy)**: gcov-based coverage through nightly (`-Zprofile`, zip archive of the `.gc*` files).
  The crate name is read from `Cargo.toml` by `bin/get_crate_name.py` (depends on `python3-toml`).
  `-Zprofile` was removed from nightly at the end of 2024, so these images pin the nightly of their Rust release date
  (`ARG RUST_NIGHTLY`) and symlink it as the `nightly` toolchain: `cargo +nightly` must keep working,
  since the projects using these images also run `cargo +nightly fmt`. Never switch them back to the latest nightly.
  The `-f` option exists only from 1.79, and gcov reports no line at all for functions that are never called.
- **1.96 and later**: native LLVM coverage (`-Cinstrument-coverage`, `.profraw` files in `target/profile/`),
  stable toolchain and the `llvm-tools` component; no more `get_crate_name.py`.
  Options: `-p <prefix>`, `-f <features>` or `-a` (all features), `-w` (`--all-targets`),
  and `-i <glob>`, repeatable, to ignore files.

In both generations, the report carries no token.
`COVERALLS_REPO_TOKEN` must still be set, since the script passes it to grcov for its `coveralls+` output,
but the script then deletes the `repo_token` that grcov writes into `target/coverage/coveralls.json`,
so that a job storing the report as an artifact does not publish the token:
the upload takes it from `coveralls -t` or from `COVERALLS_REPO_TOKEN`.
The grcov command printed in the log shows `$COVERALLS_REPO_TOKEN`, which bash expands only when it runs the command.

Files are edited on Windows and may contain CRLF line endings.
Images ≥ 1.96 run `no-crlf -r` on `bin/` at build time and make the scripts executable,
but older images do not: their scripts must stay with LF line endings.

## Testing an image without uploading to Coveralls

The CircleCI jobs of the projects using these images run `coverage.sh [-p crates/ -a -w]`,
then `coveralls circleci -r <repo> [-D target] -t $COVERALLS_REPO_TOKEN target/coverage/coveralls.json`.
To check an image, run the same commands in a container started with `--network none`
(fetch the dependencies first, then `docker network disconnect bridge <container>`),
with a dummy token, and add `-z` (`--no-send`) and `-O <file>` to `coveralls` to get the payload without sending it.
`coveralls` 0.1.x (legacy images) ignores `-O`: check the configuration it prints instead.
Check also that `jq .repo_token target/coverage/coveralls.json` prints `null`,
and that the log of `coverage.sh` shows `--token $COVERALLS_REPO_TOKEN`, never the dummy token.
