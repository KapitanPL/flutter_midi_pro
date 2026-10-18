#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONAN_HOME="${CONAN_HOME:-/tmp/flutter_midi_pro_conan_home}"
BUILD_ROOT="${BUILD_ROOT:-/tmp/flutter_midi_pro_fluidsynth_build}"
FLUIDSYNTH_VERSION="${FLUIDSYNTH_VERSION:-v2.5.4}"
FLUIDSYNTH_COMMIT="${FLUIDSYNTH_COMMIT:-57c19522838331da5aeae95433b0d776734907d8}"
ANDROID_NDK="${ANDROID_NDK:-/home/tpnsvo/Android/SDK/ndk/30.0.14904198}"
ANDROID_ABI="${ANDROID_ABI:-arm64-v8a}"
ARTIFACT_ROOT="${ARTIFACT_ROOT:-${BUILD_ROOT}/artifacts}"
INSTALL_ARTIFACTS=false

for argument in "$@"; do
  case "${argument}" in
    --help)
      echo "Build FluidSynth for Android into an isolated artifact directory."
      echo
      echo "Options:"
      echo "  --install  Copy verified artifacts into the plugin source tree"
      echo
      echo "Optional environment variables:"
      echo "  CONAN_HOME=${CONAN_HOME}"
      echo "  BUILD_ROOT=${BUILD_ROOT}"
      echo "  ARTIFACT_ROOT=${ARTIFACT_ROOT}"
      echo "  FLUIDSYNTH_VERSION=${FLUIDSYNTH_VERSION}"
      echo "  FLUIDSYNTH_COMMIT=${FLUIDSYNTH_COMMIT}"
      echo "  ANDROID_NDK=${ANDROID_NDK}"
      echo "  ANDROID_ABI=${ANDROID_ABI}  # arm64-v8a or x86_64"
      exit 0
      ;;
    --install)
      INSTALL_ARTIFACTS=true
      ;;
    *)
      echo "Unknown argument: ${argument}" >&2
      exit 2
      ;;
  esac
done

case "${ANDROID_ABI}" in
  arm64-v8a)
    CONAN_HOST_PROFILE="android-arm64"
    ANDROID_LIBCXX_DIR="aarch64-linux-android"
    BUILD_SUFFIX="arm64"
    ;;
  x86_64)
    CONAN_HOST_PROFILE="android-x86_64"
    ANDROID_LIBCXX_DIR="x86_64-linux-android"
    BUILD_SUFFIX="x86_64"
    ;;
  *)
    echo "Unsupported ANDROID_ABI='${ANDROID_ABI}'. Supported: arm64-v8a, x86_64" >&2
    exit 2
    ;;
esac

SOURCE_DIR="${BUILD_ROOT}/fluidsynth-${FLUIDSYNTH_VERSION}"
BUILD_DIR="${BUILD_ROOT}/build-${BUILD_SUFFIX}"
INSTALL_DIR="${BUILD_ROOT}/install-${BUILD_SUFFIX}"
CONAN_OUT="${BUILD_ROOT}/conan-${BUILD_SUFFIX}"
ARTIFACT_DIR="${ARTIFACT_ROOT}/${ANDROID_ABI}"

mkdir -p "${BUILD_ROOT}"

if [[ ! -d "${SOURCE_DIR}/.git" ]]; then
  git clone --depth 1 --branch "${FLUIDSYNTH_VERSION}" \
    https://github.com/FluidSynth/fluidsynth.git "${SOURCE_DIR}"
fi

git -C "${SOURCE_DIR}" submodule update --init --depth 1 gcem

ACTUAL_COMMIT="$(git -C "${SOURCE_DIR}" rev-parse HEAD)"
if [[ "${ACTUAL_COMMIT}" != "${FLUIDSYNTH_COMMIT}" ]]; then
  echo "FluidSynth source mismatch: expected ${FLUIDSYNTH_COMMIT}, got ${ACTUAL_COMMIT}" >&2
  exit 1
fi

CONAN_HOME="${CONAN_HOME}" conan install "${ROOT_DIR}/tools/conan/deps_probe" \
  --profile:host="${ROOT_DIR}/tools/conan/profiles/${CONAN_HOST_PROFILE}" \
  --profile:build="${ROOT_DIR}/tools/conan/profiles/linux-build" \
  --lockfile="${ROOT_DIR}/tools/conan/android-arm64.lock" \
  --build=missing \
  -r=conancenter \
  -of="${CONAN_OUT}"

cmake -S "${SOURCE_DIR}" -B "${BUILD_DIR}" -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE="${CONAN_OUT}/conan_toolchain.cmake" \
  -DCMAKE_INSTALL_PREFIX="${INSTALL_DIR}" \
  -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=ON \
  -DSndFile_WITH_EXTERNAL_LIBS=ON \
  -Dosal=cpp11 \
  -Denable-libsndfile=ON \
  -Denable-libinstpatch=OFF \
  -Denable-native-dls=OFF \
  -Denable-opensles=ON \
  -Denable-oboe=OFF \
  -Denable-openmp=OFF \
  -Denable-threads=ON \
  -Denable-alsa=OFF \
  -Denable-pulseaudio=OFF \
  -Denable-pipewire=OFF \
  -Denable-jack=OFF \
  -Denable-portaudio=OFF \
  -Denable-sdl3=OFF \
  -Denable-oss=OFF \
  -Denable-dbus=OFF \
  -Denable-ladspa=OFF \
  -Denable-readline=OFF \
  -Denable-network=OFF \
  -Denable-ipv6=OFF \
  -Denable-aufile=OFF \
  -Denable-midishare=OFF \
  -Denable-floats=ON \
  -DCMAKE_SHARED_LINKER_FLAGS="-Wl,-z,max-page-size=16384"

cmake --build "${BUILD_DIR}" --target install -- -j"$(nproc)"

mkdir -p "${ARTIFACT_DIR}"
cp "${INSTALL_DIR}/lib/libfluidsynth.so" "${ARTIFACT_DIR}/libfluidsynth.so"
cp "${ANDROID_NDK}/toolchains/llvm/prebuilt/linux-x86_64/sysroot/usr/lib/${ANDROID_LIBCXX_DIR}/libc++_shared.so" \
  "${ARTIFACT_DIR}/libc++_shared.so"

readelf -lW "${ARTIFACT_DIR}/libfluidsynth.so" \
  | awk '$1 == "LOAD" && $NF != "0x4000" { bad = 1 } END { exit bad }'
readelf -lW "${ARTIFACT_DIR}/libc++_shared.so" \
  | awk '$1 == "LOAD" && $NF != "0x4000" { bad = 1 } END { exit bad }'

sha256sum "${ARTIFACT_DIR}/libfluidsynth.so" \
  "${ARTIFACT_DIR}/libc++_shared.so" > "${ARTIFACT_DIR}/SHA256SUMS"

if [[ "${INSTALL_ARTIFACTS}" == true ]]; then
  DESTINATION="${ROOT_DIR}/android/src/main/cpp/fluidsynth/lib/${ANDROID_ABI}"
  cp "${ARTIFACT_DIR}/libfluidsynth.so" "${DESTINATION}/libfluidsynth.so"
  cp "${ARTIFACT_DIR}/libc++_shared.so" "${DESTINATION}/libc++_shared.so"
  cp -R "${INSTALL_DIR}/include/." "${ROOT_DIR}/android/src/main/cpp/fluidsynth/include/"
  echo "Installed verified artifacts into ${DESTINATION}."
else
  echo "Staged verified artifacts in ${ARTIFACT_DIR}."
fi

echo "FluidSynth ${FLUIDSYNTH_VERSION} (${FLUIDSYNTH_COMMIT}) ${ANDROID_ABI} rebuild complete."
