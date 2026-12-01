#!/usr/bin/env bash
# Exit 1 while a "scrollTo" view command dispatched on the UI thread from a frame callback leaves the ScrollView's scrollY
# where it was when that frame draws, 0 once every such frame draws at the scrollY it asked for, 2 when another step
# fails, among them a direct View.scrollTo in the same callback not drawing at the scrollY it asked for.
# Needs adb with one Android device attached (ANDROID_SERIAL picks one of several), node, yarn and a JDK.
set -u

package=com.reproducerapp
log_tag=ViewCommandFrameReproducer
frames_per_phase=20

fail_step() {
    echo "step failed: $1"
    exit 2
}

# Sets the named variable to a device property, without the carriage return adb's shell ends it with.
read_device_property() {
    local value
    value="$(adb shell getprop "$2")" || fail_step "adb shell getprop $2: ${value}"
    printf -v "$1" '%s' "${value//$'\r'/}"
}

# Prints what MainActivity logged, each line without logcat's prefix.
app_log() {
    local log
    log="$(adb logcat -d -s "${log_tag}:I" 2> /dev/null)" || return 1
    log="${log//$'\r'/}"
    sed -nE "s/^.*${log_tag}[^:]*: //p" <<< "${log}"
}

# Waits up to the given seconds for MainActivity to log "done", printing its log once it has.
wait_for_done() {
    local seconds=$1 attempt log
    for ((attempt = 1; attempt <= seconds; attempt += 1)); do
        log="$(app_log)" || log=""
        if grep -qx "done" <<< "${log}"; then
            printf '%s\n' "${log}"
            return 0
        fi
        sleep 1
    done
    printf '%s\n' "${log}"
    return 1
}

# The verdict from MainActivity's log: for each frame of a phase, the scrollY it asked for and the scrollY at its draw.
verdict() {
    local log=$1 phase frame asked drawn previous same late
    if grep -q "no draw before the next frame" <<< "${log}"; then
        echo "step failed: a frame that moved the marker did not draw before the next frame"
        return 2
    fi
    local -A on_time=() late_by_one=()
    for phase in direct command; do
        previous=0 same=0 late=0
        for ((frame = 1; frame <= frames_per_phase; frame += 1)); do
            local line
            line="$(grep -E "^${phase} frame ${frame}: " <<< "${log}")" || line=""
            if [[ ! "${line}" =~ asked\ for\ scrollY\ ([0-9]+),\ scrollY\ at\ this\ frame\'s\ draw\ ([0-9]+) ]]; then
                echo "step failed: MainActivity logged no draw for ${phase} frame ${frame}"
                return 2
            fi
            asked=${BASH_REMATCH[1]} drawn=${BASH_REMATCH[2]}
            if ((drawn == asked)); then
                same=$((same + 1))
            elif ((drawn == previous)); then
                late=$((late + 1))
            fi
            previous=${asked}
        done
        on_time[${phase}]=${same}
        late_by_one[${phase}]=${late}
        echo "${phase}: ${same} of ${frames_per_phase} frames drew at the scrollY they asked for, ${late} at the scrollY the frame before asked for"
    done
    if ((on_time[direct] != frames_per_phase)); then
        echo "step failed: View.scrollTo in the frame callback drew at the scrollY it asked for in only ${on_time[direct]} of ${frames_per_phase} frames"
        return 2
    fi
    if ((on_time[command] == frames_per_phase)); then
        echo "SUMMARY: every frame that dispatched the scrollTo command on the UI thread drew at the scrollY it asked for, as View.scrollTo did"
        return 0
    fi
    if ((late_by_one[command] > 0 && on_time[command] + late_by_one[command] == frames_per_phase)); then
        echo "SUMMARY: ${late_by_one[command]} of ${frames_per_phase} frames that dispatched the scrollTo command on the UI thread drew at the scrollY the frame before asked for; View.scrollTo in the same callback drew at the scrollY it asked for in ${on_time[direct]} of ${frames_per_phase}"
        return 1
    fi
    echo "step failed: in the command phase ${on_time[command]} frames drew on time and ${late_by_one[command]} a frame late, of ${frames_per_phase}"
    return 2
}

main() {
    local here app
    here="$(cd "$(dirname "$0")" && pwd)"
    app="${here}/ReproducerApp"

    local system node_version java_version
    system="$(uname -sm)"
    node_version="$(node --version 2>&1)" || fail_step "node --version: ${node_version}"
    java_version="$(java -version 2>&1)" || fail_step "java -version: ${java_version}"
    echo "${system}, node ${node_version}, ${java_version%%$'\n'*}"

    local device_state
    device_state="$(adb get-state 2>&1)"
    [[ "${device_state}" == "device" ]] || fail_step "adb get-state: ${device_state}"
    local model release sdk abi
    read_device_property model ro.product.model
    read_device_property release ro.build.version.release
    read_device_property sdk ro.build.version.sdk
    read_device_property abi ro.product.cpu.abi
    echo "device: ${model}, Android ${release} (API ${sdk}), ${abi}"

    local install_output react_native_version
    install_output="$(cd "${app}" && timeout 900 yarn install --frozen-lockfile --non-interactive 2>&1)" ||
        { printf '%s\n' "${install_output}" | tail -n 20; fail_step "yarn install"; }
    react_native_version="$(cd "${app}" && node -p 'require("react-native/package.json").version' 2>&1)" ||
        fail_step "reading react-native's version: ${react_native_version}"
    echo "react-native ${react_native_version}"

    echo "== ./gradlew :app:assembleRelease -PreactNativeArchitectures=${abi}"
    local build_output
    build_output="$(cd "${app}/android" && timeout 1500 ./gradlew --no-daemon --console=plain :app:assembleRelease \
        "-PreactNativeArchitectures=${abi}" 2>&1)" ||
        { printf '%s\n' "${build_output}" | tail -n 40; fail_step "the release build"; }

    local apk install_result
    apk="${app}/android/app/build/outputs/apk/release/app-release.apk"
    if command -v cygpath > /dev/null; then
        apk="$(cygpath -m "${apk}")"
    fi
    install_result="$(adb install -r "${apk}" 2>&1)" || fail_step "adb install: ${install_result}"
    adb shell am force-stop "${package}"
    adb logcat -c || fail_step "adb logcat -c"
    echo "== the app scrolls the ScrollView ${frames_per_phase} frames with View.scrollTo, then ${frames_per_phase} frames with the scrollTo command"
    adb shell am start -W -n "${package}/.MainActivity" > /dev/null || fail_step "starting ${package}"

    local log
    log="$(wait_for_done 60)" || { printf '%s\n' "${log}"; fail_step "MainActivity logged no \"done\" within 60 s"; }
    printf '%s\n' "${log}"
    adb shell am force-stop "${package}"

    verdict "${log}"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
