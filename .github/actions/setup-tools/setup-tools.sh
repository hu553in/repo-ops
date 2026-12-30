#!/usr/bin/env bash
set -euo pipefail

require_bool() {
  local name="$1"
  local value="$2"
  if [[ "$value" != "true" && "$value" != "false" ]]; then
    echo "::error::Invalid value for ${name}: expected 'true' or 'false' (got: ${value})"
    exit 1
  fi
}

require_bool "actionlint" "${INPUT_ACTIONLINT}"
require_bool "clang-format" "${INPUT_CLANG_FORMAT}"
require_bool "lefthook" "${INPUT_LEFTHOOK}"
require_bool "shfmt" "${INPUT_SHFMT}"
require_bool "shellcheck" "${INPUT_SHELLCHECK}"

: "${RUNNER_TEMP:?RUNNER_TEMP must be set}"
: "${GITHUB_PATH:?GITHUB_PATH must be set}"

platform="${RUNNER_OS:-}:${RUNNER_ARCH:-}"
case "$platform" in
Linux:X64 | Linux:ARM64 | macOS:X64 | macOS:ARM64) ;;
*)
  echo "::error::Unsupported runner platform for setup-tools: ${RUNNER_OS:-unknown}/${RUNNER_ARCH:-unknown}"
  exit 1
  ;;
esac

bin_dir="${RUNNER_TEMP}/repo-ops-tools/bin"
mkdir -p "$bin_dir"
work_dir="$(mktemp -d "${RUNNER_TEMP}/repo-ops-tools.XXXXXX")"
trap 'rm -rf -- "$work_dir"' EXIT

verify_sha256() {
  local expected="$1"
  local file="$2"
  if command -v sha256sum >/dev/null 2>&1; then
    printf '%s  %s\n' "$expected" "$file" | sha256sum -c -
  elif command -v shasum >/dev/null 2>&1; then
    printf '%s  %s\n' "$expected" "$file" | shasum -a 256 -c -
  else
    echo "::error::Neither sha256sum nor shasum is available to verify ${file}"
    exit 1
  fi
}

download_and_verify() {
  local url="$1"
  local dest="$2"
  local expected="$3"
  curl --fail --silent --show-error --location \
    --retry 3 --retry-delay 2 \
    --output "$dest" \
    "$url"
  verify_sha256 "$expected" "$dest"
}

install_binary() {
  local src="$1"
  local name="$2"
  chmod +x "$src"
  mv -f "$src" "${bin_dir}/${name}"
}

install_actionlint() {
  local version="1.7.12"
  local asset expected archive extract_dir
  case "$platform" in
  Linux:X64)
    asset="actionlint_${version}_linux_amd64.tar.gz"
    expected="8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8"
    ;;
  Linux:ARM64)
    asset="actionlint_${version}_linux_arm64.tar.gz"
    expected="325e971b6ba9bfa504672e29be93c24981eeb1c07576d730e9f7c8805afff0c6"
    ;;
  macOS:X64)
    asset="actionlint_${version}_darwin_amd64.tar.gz"
    expected="5b44c3bc2255115c9b69e30efc0fecdf498fdb63c5d58e17084fd5f16324c644"
    ;;
  macOS:ARM64)
    asset="actionlint_${version}_darwin_arm64.tar.gz"
    expected="aba9ced2dee8d27fecca3dc7feb1a7f9a52caefa1eb46f3271ea66b6e0e6953f"
    ;;
  esac
  archive="${work_dir}/${asset}"
  extract_dir="${work_dir}/actionlint-extract"
  mkdir -p "$extract_dir"
  download_and_verify \
    "https://github.com/rhysd/actionlint/releases/download/v${version}/${asset}" \
    "$archive" \
    "$expected"
  tar -xzf "$archive" -C "$extract_dir" actionlint
  install_binary "${extract_dir}/actionlint" "actionlint"
}

install_clang_format() {
  local version="23.1.8"
  local major="${version%%.*}"
  local asset expected download
  case "$platform" in
  Linux:X64)
    asset="clang-format-${major}_linux-amd64"
    expected="0d9e479ee4df2acc125aeaeca842d768cb733962b84d32e481c99b36b96d11ed"
    ;;
  Linux:ARM64)
    asset="clang-format-${major}_linux-arm64"
    expected="265b34ec0544788ca6372d4109e381ae8706daab0519a6a09c16af8168a4714b"
    ;;
  macOS:X64)
    asset="clang-format-${major}_macos-amd64"
    expected="aba9e164707239b9d276138d7c809c2157e983e16cf02718fe03813e9b32a082"
    ;;
  macOS:ARM64)
    asset="clang-format-${major}_macos-arm64"
    expected="9be81a58910e58e5ecb3e2424bd2158345b785f7b7ed0b4bce4c4bd9d7ddda23"
    ;;
  esac
  download="${work_dir}/${asset}"
  download_and_verify \
    "https://github.com/cpp-linter/clang-tools-static-binaries/releases/download/llvm-${version}/${asset}" \
    "$download" \
    "$expected"
  install_binary "$download" "clang-format"
}

install_lefthook() {
  local version="2.3.3"
  local asset expected download
  case "$platform" in
  Linux:X64)
    asset="lefthook_${version}_Linux_x86_64"
    expected="4c3fe083094aac832cd739a7bc66db729d176c4094b5a6440de122634504d7d7"
    ;;
  Linux:ARM64)
    asset="lefthook_${version}_Linux_arm64"
    expected="88f74d941442643f64d47ae88b0d7ab9bd33b96d2ebf561996cb4f2fe03b2956"
    ;;
  macOS:X64)
    asset="lefthook_${version}_MacOS_x86_64"
    expected="c8f2a02abc29db4c7294d79e5753ba8863dca6cc9ee6a66756e1c219fcf87aae"
    ;;
  macOS:ARM64)
    asset="lefthook_${version}_MacOS_arm64"
    expected="4ad2e85a039f06d1d8436625575bc9e9b90ed67f527e11e0d7564e50b6579576"
    ;;
  esac
  download="${work_dir}/${asset}"
  download_and_verify \
    "https://github.com/evilmartians/lefthook/releases/download/v${version}/${asset}" \
    "$download" \
    "$expected"
  install_binary "$download" "lefthook"
}

install_shfmt() {
  local version="v3.15.0"
  local asset expected download
  case "$platform" in
  Linux:X64)
    asset="shfmt_${version}_linux_amd64"
    expected="f2492d84c0608cccadabf7b1f94f0b669352f17c5d19ecac5f1418b6835f5e41"
    ;;
  Linux:ARM64)
    asset="shfmt_${version}_linux_arm64"
    expected="80d76b688845a088c186a33842ab92678de473535e8c4a52a8777d0c69bd435a"
    ;;
  macOS:X64)
    asset="shfmt_${version}_darwin_amd64"
    expected="443074cbeda9421d3733e33f2600f918f92a0e3386dfd012379a7c933f06e89d"
    ;;
  macOS:ARM64)
    asset="shfmt_${version}_darwin_arm64"
    expected="f47c095e05b61181986ae2043ff5025b6b7232ac194a75f519ab3f8e364653a9"
    ;;
  esac
  download="${work_dir}/${asset}"
  download_and_verify \
    "https://github.com/mvdan/sh/releases/download/${version}/${asset}" \
    "$download" \
    "$expected"
  install_binary "$download" "shfmt"
}

install_shellcheck() {
  local version="v0.12.0"
  local asset expected archive extract_dir
  case "$platform" in
  Linux:X64)
    asset="shellcheck-${version}.linux.x86_64.tar.xz"
    expected="28827970d4166f58329182a0593f506ea54b40e34f18414ff43392baff9dc754"
    ;;
  Linux:ARM64)
    asset="shellcheck-${version}.linux.aarch64.tar.xz"
    expected="ce1d8583a588c1065afc6808ee2d80746d463228323281e625300b3c5df35491"
    ;;
  macOS:X64)
    asset="shellcheck-${version}.darwin.x86_64.tar.xz"
    expected="31b90f7479ff233e612e5a30b8120bd16194bc7453e9dfdbec40328ad791850a"
    ;;
  macOS:ARM64)
    asset="shellcheck-${version}.darwin.aarch64.tar.xz"
    expected="4ea9ce683eb2a3350fb87940161b0c2c15e5d98dff3f410860401c9c9664c11a"
    ;;
  esac
  archive="${work_dir}/${asset}"
  extract_dir="${work_dir}/shellcheck-extract"
  mkdir -p "$extract_dir"
  download_and_verify \
    "https://github.com/koalaman/shellcheck/releases/download/${version}/${asset}" \
    "$archive" \
    "$expected"
  tar -xJf "$archive" -C "$extract_dir" "shellcheck-${version}/shellcheck"
  install_binary "${extract_dir}/shellcheck-${version}/shellcheck" "shellcheck"
}

if [[ "$INPUT_ACTIONLINT" == "true" ]]; then
  install_actionlint
fi
if [[ "$INPUT_CLANG_FORMAT" == "true" ]]; then
  install_clang_format
fi
if [[ "$INPUT_LEFTHOOK" == "true" ]]; then
  install_lefthook
fi
if [[ "$INPUT_SHFMT" == "true" ]]; then
  install_shfmt
fi
if [[ "$INPUT_SHELLCHECK" == "true" ]]; then
  install_shellcheck
fi

echo "$bin_dir" >>"$GITHUB_PATH"
