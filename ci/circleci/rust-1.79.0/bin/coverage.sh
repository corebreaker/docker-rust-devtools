#! /usr/bin/env bash
GRCOV_ARGS=
if [ "$1" = "-p" ]; then
  GRCOV_ARGS=" --prefix-dir '$2'"
  shift 2
fi

TEST_ARGS=
if [ "$1" = "-f" ]; then
  TEST_ARGS="-F $2"
  shift 2
fi

while [ "$1" = "-i" ]; do
  GRCOV_ARGS="$GRCOV_ARGS --ignore '$2'"
  shift 2
done

NAME="$1"
if [ -z $NAME ]; then
  NAME=$(get_crate_name.py)
fi

echo "Name: $NAME"

export CARGO_INCREMENTAL=0
export RUSTFLAGS="-Cinstrument-coverage -Zprofile -Ccodegen-units=1 -Copt-level=0 -Coverflow-checks=off"
export LLVM_PROFILE_FILE="default.profraw"
export CARGO_NET_GIT_FETCH_WITH_CLI=true

echo 'Run tests'
cargo +nightly test --lib $TEST_ARGS
if [ $? -ne 0 ]; then
  exit 1
fi

mkdir target/coverage >/dev/null 2>&1

echo 'Select files and store them into a Zip archive'
zip -0 ./target/coverage/cov-binaries.zip $(find target/debug/deps -name "$NAME*.gc*" -print)

# The token is escaped, so that the printed command shows the variable, not its value: bash expands it at run time.
COV_CMD='/tmp/do-coverage.sh'
cat >$COV_CMD <<EOF
grcov ./target/coverage/cov-binaries.zip \
  -s . \
  -b target \
  -t coveralls+ \
  --token \$COVERALLS_REPO_TOKEN \
  --excl-line 'unreachable' \
  --excl-start '// no-coverage:start' \
  --excl-stop '// no-coverage:stop' \
  $GRCOV_ARGS \
  --ignore '*/.cargo/*' \
  --ignore '*/target/debug/build/*' \
  --llvm \
  --ignore-not-existing \
  -o target/coverage/coveralls.json
EOF

echo 'Produce file for Coveralls with this command:'
cat $COV_CMD
bash $COV_CMD
if [ $? -ne 0 ]; then
  exit 1
fi

# Remove the token that grcov writes into the report, so that storing the report as an artifact does not publish it:
# the upload takes the token from `coveralls -t` or from COVERALLS_REPO_TOKEN.
echo 'Remove the token from the report'
REPORT=target/coverage/coveralls.json
jq -c 'del(.repo_token)' "$REPORT" > "$REPORT.tmp" && mv "$REPORT.tmp" "$REPORT"

