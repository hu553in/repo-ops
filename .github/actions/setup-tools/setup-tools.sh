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

tools=(
  "action-validator:INPUT_ACTION_VALIDATOR"
  "actionlint:INPUT_ACTIONLINT"
  "clang-format:INPUT_CLANG_FORMAT"
  "clang-tidy:INPUT_CLANG_TIDY"
  "lefthook:INPUT_LEFTHOOK"
  "shfmt:INPUT_SHFMT"
  "shellcheck:INPUT_SHELLCHECK"
  "squawk:INPUT_SQUAWK"
  "trivy:INPUT_TRIVY"
)

for entry in "${tools[@]}"; do
  tool="${entry%%:*}"
  var="${entry#*:}"
  require_bool "$tool" "${!var}"
done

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

install_tool() {
  local name="$1"
  local url="$2"
  local expected="$3"
  local member="${4:-}"
  local download="${work_dir}/${url##*/}"

  curl --fail --silent --show-error --location \
    --retry 3 --retry-delay 2 \
    --output "$download" \
    "$url"
  verify_sha256 "$expected" "$download"

  local src="$download"
  if [[ -n "$member" ]]; then
    local extract_dir="${work_dir}/${name}-extract"
    mkdir -p "$extract_dir"
    case "$download" in
    *.tar.gz) tar -xzf "$download" -C "$extract_dir" "$member" ;;
    *.tar.xz) tar -xJf "$download" -C "$extract_dir" "$member" ;;
    *)
      echo "::error::Unsupported archive format for ${name}: ${download}"
      exit 1
      ;;
    esac
    src="${extract_dir}/${member}"
  fi

  chmod +x "$src"
  mv -f "$src" "${bin_dir}/${name}"
}

resolve_and_install() {
  local tool="$1"
  local url expected member=""

  case "${tool}:${platform}" in
  action-validator:Linux:X64)
    url="https://github.com/mpalmer/action-validator/releases/download/v0.9.0/action-validator_linux_amd64"
    expected="9f42f94fca5b8d04c13bccfbb331104b37a9250650d89ae58dc888d46206f9b9"
    ;;
  action-validator:Linux:ARM64)
    url="https://github.com/mpalmer/action-validator/releases/download/v0.9.0/action-validator_linux_arm64"
    expected="0fe137986e838c68f760d9a60569cf6749192fa6315915f19ba0c7d11d8e3d9a"
    ;;
  action-validator:macOS:X64)
    url="https://github.com/mpalmer/action-validator/releases/download/v0.9.0/action-validator_darwin_amd64"
    expected="b64010874b70e7e65e3ccd767d6b1c6e6d3a82a5a43748ddd9be2c817970a41d"
    ;;
  action-validator:macOS:ARM64)
    url="https://github.com/mpalmer/action-validator/releases/download/v0.9.0/action-validator_darwin_arm64"
    expected="1451a573f8d51ade3d21de7b02cc8a6fcc87b0936e9feb617d197f568b879f6b"
    ;;

  actionlint:Linux:X64)
    url="https://github.com/rhysd/actionlint/releases/download/v1.7.12/actionlint_1.7.12_linux_amd64.tar.gz"
    expected="8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8"
    member="actionlint"
    ;;
  actionlint:Linux:ARM64)
    url="https://github.com/rhysd/actionlint/releases/download/v1.7.12/actionlint_1.7.12_linux_arm64.tar.gz"
    expected="325e971b6ba9bfa504672e29be93c24981eeb1c07576d730e9f7c8805afff0c6"
    member="actionlint"
    ;;
  actionlint:macOS:X64)
    url="https://github.com/rhysd/actionlint/releases/download/v1.7.12/actionlint_1.7.12_darwin_amd64.tar.gz"
    expected="5b44c3bc2255115c9b69e30efc0fecdf498fdb63c5d58e17084fd5f16324c644"
    member="actionlint"
    ;;
  actionlint:macOS:ARM64)
    url="https://github.com/rhysd/actionlint/releases/download/v1.7.12/actionlint_1.7.12_darwin_arm64.tar.gz"
    expected="aba9ced2dee8d27fecca3dc7feb1a7f9a52caefa1eb46f3271ea66b6e0e6953f"
    member="actionlint"
    ;;

  clang-format:Linux:X64)
    url="https://github.com/cpp-linter/clang-tools-static-binaries/releases/download/llvm-23.1.8/clang-format-23_linux-amd64"
    expected="0d9e479ee4df2acc125aeaeca842d768cb733962b84d32e481c99b36b96d11ed"
    ;;
  clang-format:Linux:ARM64)
    url="https://github.com/cpp-linter/clang-tools-static-binaries/releases/download/llvm-23.1.8/clang-format-23_linux-arm64"
    expected="265b34ec0544788ca6372d4109e381ae8706daab0519a6a09c16af8168a4714b"
    ;;
  clang-format:macOS:X64)
    url="https://github.com/cpp-linter/clang-tools-static-binaries/releases/download/llvm-23.1.8/clang-format-23_macos-amd64"
    expected="aba9e164707239b9d276138d7c809c2157e983e16cf02718fe03813e9b32a082"
    ;;
  clang-format:macOS:ARM64)
    url="https://github.com/cpp-linter/clang-tools-static-binaries/releases/download/llvm-23.1.8/clang-format-23_macos-arm64"
    expected="9be81a58910e58e5ecb3e2424bd2158345b785f7b7ed0b4bce4c4bd9d7ddda23"
    ;;

  clang-tidy:Linux:X64)
    url="https://github.com/cpp-linter/clang-tools-static-binaries/releases/download/llvm-23.1.8/clang-tidy-23_linux-amd64"
    expected="ee89b04038125c8dfb55ab5bfa4554cd73aff8da79e5dce9a4f0ee90b26925fc"
    ;;
  clang-tidy:Linux:ARM64)
    url="https://github.com/cpp-linter/clang-tools-static-binaries/releases/download/llvm-23.1.8/clang-tidy-23_linux-arm64"
    expected="67cf7a2d459faee07aed34a5537538daac40fbfc19e43ca0d6bc877f66d32d4c"
    ;;
  clang-tidy:macOS:X64)
    url="https://github.com/cpp-linter/clang-tools-static-binaries/releases/download/llvm-23.1.8/clang-tidy-23_macos-amd64"
    expected="d9a010707688bd8cf32e20d6af9997797530fd04ff1f424f729e609d17f251fd"
    ;;
  clang-tidy:macOS:ARM64)
    url="https://github.com/cpp-linter/clang-tools-static-binaries/releases/download/llvm-23.1.8/clang-tidy-23_macos-arm64"
    expected="cc022c5761d805bf2f84d44b60a0b2ecda059e26126663f2142681b38b8c24bc"
    ;;

  lefthook:Linux:X64)
    url="https://github.com/evilmartians/lefthook/releases/download/v2.3.3/lefthook_2.3.3_Linux_x86_64"
    expected="4c3fe083094aac832cd739a7bc66db729d176c4094b5a6440de122634504d7d7"
    ;;
  lefthook:Linux:ARM64)
    url="https://github.com/evilmartians/lefthook/releases/download/v2.3.3/lefthook_2.3.3_Linux_arm64"
    expected="88f74d941442643f64d47ae88b0d7ab9bd33b96d2ebf561996cb4f2fe03b2956"
    ;;
  lefthook:macOS:X64)
    url="https://github.com/evilmartians/lefthook/releases/download/v2.3.3/lefthook_2.3.3_MacOS_x86_64"
    expected="c8f2a02abc29db4c7294d79e5753ba8863dca6cc9ee6a66756e1c219fcf87aae"
    ;;
  lefthook:macOS:ARM64)
    url="https://github.com/evilmartians/lefthook/releases/download/v2.3.3/lefthook_2.3.3_MacOS_arm64"
    expected="4ad2e85a039f06d1d8436625575bc9e9b90ed67f527e11e0d7564e50b6579576"
    ;;

  shfmt:Linux:X64)
    url="https://github.com/mvdan/sh/releases/download/v3.15.0/shfmt_v3.15.0_linux_amd64"
    expected="f2492d84c0608cccadabf7b1f94f0b669352f17c5d19ecac5f1418b6835f5e41"
    ;;
  shfmt:Linux:ARM64)
    url="https://github.com/mvdan/sh/releases/download/v3.15.0/shfmt_v3.15.0_linux_arm64"
    expected="80d76b688845a088c186a33842ab92678de473535e8c4a52a8777d0c69bd435a"
    ;;
  shfmt:macOS:X64)
    url="https://github.com/mvdan/sh/releases/download/v3.15.0/shfmt_v3.15.0_darwin_amd64"
    expected="443074cbeda9421d3733e33f2600f918f92a0e3386dfd012379a7c933f06e89d"
    ;;
  shfmt:macOS:ARM64)
    url="https://github.com/mvdan/sh/releases/download/v3.15.0/shfmt_v3.15.0_darwin_arm64"
    expected="f47c095e05b61181986ae2043ff5025b6b7232ac194a75f519ab3f8e364653a9"
    ;;

  shellcheck:Linux:X64)
    url="https://github.com/koalaman/shellcheck/releases/download/v0.12.0/shellcheck-v0.12.0.linux.x86_64.tar.xz"
    expected="28827970d4166f58329182a0593f506ea54b40e34f18414ff43392baff9dc754"
    member="shellcheck-v0.12.0/shellcheck"
    ;;
  shellcheck:Linux:ARM64)
    url="https://github.com/koalaman/shellcheck/releases/download/v0.12.0/shellcheck-v0.12.0.linux.aarch64.tar.xz"
    expected="ce1d8583a588c1065afc6808ee2d80746d463228323281e625300b3c5df35491"
    member="shellcheck-v0.12.0/shellcheck"
    ;;
  shellcheck:macOS:X64)
    url="https://github.com/koalaman/shellcheck/releases/download/v0.12.0/shellcheck-v0.12.0.darwin.x86_64.tar.xz"
    expected="31b90f7479ff233e612e5a30b8120bd16194bc7453e9dfdbec40328ad791850a"
    member="shellcheck-v0.12.0/shellcheck"
    ;;
  shellcheck:macOS:ARM64)
    url="https://github.com/koalaman/shellcheck/releases/download/v0.12.0/shellcheck-v0.12.0.darwin.aarch64.tar.xz"
    expected="4ea9ce683eb2a3350fb87940161b0c2c15e5d98dff3f410860401c9c9664c11a"
    member="shellcheck-v0.12.0/shellcheck"
    ;;

  squawk:Linux:X64)
    url="https://github.com/sbdchd/squawk/releases/download/v2.77.0/squawk-linux-x64"
    expected="375bf3d208936ea3832a940fbf487f9651d66504b110a8b68cb9619af37d8d77"
    ;;
  squawk:Linux:ARM64)
    url="https://github.com/sbdchd/squawk/releases/download/v2.77.0/squawk-linux-arm64"
    expected="adca0189c5b9d3fc87bbfbe9016d9c9bdaef8feae6b7a79a1d357e1ee1c56ebd"
    ;;
  squawk:macOS:X64)
    url="https://github.com/sbdchd/squawk/releases/download/v2.77.0/squawk-darwin-x64"
    expected="cb4db3085c04657a28fbc6e3b3208dfce3d40385349b8731fd3afd1f7b662864"
    ;;
  squawk:macOS:ARM64)
    url="https://github.com/sbdchd/squawk/releases/download/v2.77.0/squawk-darwin-arm64"
    expected="056e34f00423f8865a8f6620a926b21c99d90428e4dd39842fdb059b3a7e5af4"
    ;;

  trivy:Linux:X64)
    url="https://github.com/aquasecurity/trivy/releases/download/v0.77.0/trivy_0.77.0_Linux-64bit.tar.gz"
    expected="c9504e6ff8184b91e8e7266c84ad8538f76347f1e5488e07cb083855883cd9a6"
    member="trivy"
    ;;
  trivy:Linux:ARM64)
    url="https://github.com/aquasecurity/trivy/releases/download/v0.77.0/trivy_0.77.0_Linux-ARM64.tar.gz"
    expected="fd74c0251b136a68532f1cdbe38c3a52c2da1b4f11b0b81f643babfbc36ca595"
    member="trivy"
    ;;
  trivy:macOS:X64)
    url="https://github.com/aquasecurity/trivy/releases/download/v0.77.0/trivy_0.77.0_macOS-64bit.tar.gz"
    expected="80418b41b3371b2013a28d438f6051e0d430ba6619a71efb4bcb423b367fdfd7"
    member="trivy"
    ;;
  trivy:macOS:ARM64)
    url="https://github.com/aquasecurity/trivy/releases/download/v0.77.0/trivy_0.77.0_macOS-ARM64.tar.gz"
    expected="83a0ed9b360e31c07b9bdfed3dadea01136f83fbe3b7f6f57112b2aa033783c5"
    member="trivy"
    ;;

  *)
    echo "::error::Missing setup-tools entry for ${tool} on ${platform}"
    exit 1
    ;;
  esac

  install_tool "$tool" "$url" "$expected" "$member"
}

for entry in "${tools[@]}"; do
  tool="${entry%%:*}"
  var="${entry#*:}"
  if [[ "${!var}" == "true" ]]; then
    resolve_and_install "$tool"
  fi
done

echo "$bin_dir" >>"$GITHUB_PATH"
