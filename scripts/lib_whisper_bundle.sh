#!/usr/bin/env bash
set -euo pipefail

# shellcheck disable=SC2034
SIXADADDY_BUNDLED_WHISPER_NAME="whisper-cli"
SIXADADDY_BUNDLED_REQUIRED_LIBS=(
  "libwhisper.1.dylib"
  "libggml.0.dylib"
  "libggml-cpu.0.dylib"
  "libggml-blas.0.dylib"
  "libggml-metal.0.dylib"
  "libggml-base.0.dylib"
)

s6d_has_required_libs() {
  local lib_dir="$1"
  for lib in "${SIXADADDY_BUNDLED_REQUIRED_LIBS[@]}"; do
    [[ -f "${lib_dir}/${lib}" ]] || return 1
  done
  return 0
}

s6d_resolve_whisper_cli_path() {
  if [[ -n "${SIXADADDY_WHISPER_CLI_PATH:-}" ]]; then
    if [[ -x "${SIXADADDY_WHISPER_CLI_PATH}" ]]; then
      echo "${SIXADADDY_WHISPER_CLI_PATH}"
      return 0
    fi
    echo "[error] SIXADADDY_WHISPER_CLI_PATH is set but not executable: ${SIXADADDY_WHISPER_CLI_PATH}" >&2
    return 1
  fi

  if command -v whisper-cli >/dev/null 2>&1; then
    command -v whisper-cli
    return 0
  fi

  local candidates=(
    "/opt/homebrew/bin/whisper-cli"
    "/usr/local/bin/whisper-cli"
    "/usr/bin/whisper-cli"
  )

  for candidate in "${candidates[@]}"; do
    if [[ -x "${candidate}" ]]; then
      echo "${candidate}"
      return 0
    fi
  done

  return 1
}

s6d_resolve_whisper_lib_dir() {
  local whisper_cli="$1"
  local -a candidates=()

  local cli_dir
  cli_dir="$(cd "$(dirname "${whisper_cli}")" && pwd)"
  candidates+=("${cli_dir}/../lib")
  candidates+=("${cli_dir}/../libexec/lib")

  if command -v brew >/dev/null 2>&1; then
    local brew_prefix
    brew_prefix="$(brew --prefix whisper-cpp 2>/dev/null || true)"
    if [[ -n "${brew_prefix}" ]]; then
      candidates+=("${brew_prefix}/libexec/lib")
      candidates+=("${brew_prefix}/lib")
    fi
  fi

  local real_cli
  real_cli="$(python3 - <<'PY' "${whisper_cli}"
import os,sys
print(os.path.realpath(sys.argv[1]))
PY
)"
  local real_cli_dir
  real_cli_dir="$(cd "$(dirname "${real_cli}")" && pwd)"
  candidates+=("${real_cli_dir}/../lib")
  candidates+=("${real_cli_dir}/../libexec/lib")

  local -a checked=()
  for candidate in "${candidates[@]}"; do
    local normalized
    normalized="$(python3 - <<'PY' "${candidate}"
import os,sys
print(os.path.normpath(sys.argv[1]))
PY
)"

    local seen=false
    for existing in "${checked[@]-}"; do
      if [[ "${existing}" == "${normalized}" ]]; then
        seen=true
        break
      fi
    done
    if [[ "${seen}" == true ]]; then
      continue
    fi
    checked+=("${normalized}")

    if [[ -d "${normalized}" ]] && s6d_has_required_libs "${normalized}"; then
      echo "${normalized}"
      return 0
    fi
  done

  return 1
}

s6d_patch_install_names() {
  local target="$1"

  while IFS= read -r dep; do
    [[ -z "${dep}" ]] && continue

    case "${dep}" in
      @rpath/libwhisper*.dylib|@rpath/libggml*.dylib)
        # already portable
        ;;
      *libwhisper*.dylib|*libggml*.dylib)
        local base
        base="$(basename "${dep}")"
        install_name_tool -change "${dep}" "@rpath/${base}" "${target}" || true
        ;;
      *)
        ;;
    esac
  done < <(otool -L "${target}" | tail -n +2 | awk '{print $1}')
}

s6d_ensure_rpath() {
  local binary="$1"
  if ! otool -l "${binary}" | awk '/LC_RPATH/{getline;getline;print}' | grep -Fq '@loader_path/../lib'; then
    install_name_tool -add_rpath '@loader_path/../lib' "${binary}" || true
  fi
}

s6d_bundle_whisper_runtime() {
  local macos_path="$1"
  local contents_path="$2"

  local whisper_cli
  whisper_cli="$(s6d_resolve_whisper_cli_path || true)"
  if [[ -z "${whisper_cli}" ]]; then
    cat >&2 <<MSG
[error] whisper-cli를 찾을 수 없습니다.
        먼저 한 번만 아래를 실행하세요:
        ./scripts/setup_whisper_cpp.sh
MSG
    return 1
  fi

  local whisper_lib_dir
  whisper_lib_dir="$(s6d_resolve_whisper_lib_dir "${whisper_cli}" || true)"
  if [[ -z "${whisper_lib_dir}" ]]; then
    cat >&2 <<MSG
[error] whisper runtime 라이브러리를 찾을 수 없습니다.
        whisper-cli: ${whisper_cli}
        whisper-cpp 설치 상태를 확인하고 다시 시도하세요.
MSG
    return 1
  fi

  local lib_path="${contents_path}/lib"
  mkdir -p "${macos_path}" "${lib_path}"

  local bundled_cli="${macos_path}/${SIXADADDY_BUNDLED_WHISPER_NAME}"
  cp -L "${whisper_cli}" "${bundled_cli}"
  chmod +x "${bundled_cli}"

  for lib in "${SIXADADDY_BUNDLED_REQUIRED_LIBS[@]}"; do
    cp -L "${whisper_lib_dir}/${lib}" "${lib_path}/${lib}"
    chmod 755 "${lib_path}/${lib}"
  done

  s6d_ensure_rpath "${bundled_cli}"
  s6d_patch_install_names "${bundled_cli}"

  for lib in "${SIXADADDY_BUNDLED_REQUIRED_LIBS[@]}"; do
    local lib_file="${lib_path}/${lib}"
    install_name_tool -id "@rpath/${lib}" "${lib_file}" || true
    s6d_patch_install_names "${lib_file}"
  done

  echo "[bundle] Bundled whisper runtime"
  echo "         cli: ${whisper_cli}"
  echo "         lib: ${whisper_lib_dir}"
}
