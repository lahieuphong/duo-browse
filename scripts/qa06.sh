#!/bin/bash
# Kiểm thử RC1 của DuoBrowse (DUOBROWSE-06): build, test và kiểm tra gói có thể chạy lại.
#
# Mỗi nhóm ghi .xcresult và log vào thư mục riêng ngoài Git. Một nhóm trượt thì lưu lỗi rồi chạy tiếp các
# nhóm độc lập; mã thoát cuối là 0 chỉ khi mọi nhóm đã chọn đều đạt. Script không bao giờ cài app lên iPhone
# thật, không ký, không tải lên Apple và không xóa DerivedData chung.
#
# Dùng:
#   scripts/qa06.sh <nhóm>... --sim <UDID> [--out <thư mục>] [--iterations <n>] [--base <SHA>] [--keep]
#   scripts/qa06.sh --digest     In mã băm nội dung mã nguồn (giống dòng “Băm mã nguồn” trong summary.txt).
#
# Nhóm:
#   regression   Toàn bộ test thường (unit, WebKit, UI) trên --sim.
#   perf         Bộ đo dài của bản 05 (TEST_RUNNER_DUOBROWSE_PERF=1) trên --sim.
#   qa03-loop    Chạy riêng QA03-01 --iterations lượt liên tiếp (mặc định 10) trên --sim.
#   release      Build Release cho simulator và iphoneos (không ký), kiểm tra gói, rồi chạy QA06-10
#                (hai trang HTTPS thật, cần mạng) với app Release trên một simulator tạm mới, cùng loại với
#                --sim. App Release dùng kho dữ liệu thật, nên không chạy trên --sim; simulator tạm bị xóa khi xong.
#   upgrade      QA06-01: tạo hai simulator riêng cùng loại với --sim. Một máy cài mới bản hiện tại; máy kia cài
#                bản --base (mặc định 426755e, dựng từ git archive ở thư mục tạm), nạp dữ liệu mẫu rồi cài đè bản
#                hiện tại và kiểm tra. Hai simulator tạo ra bị xóa khi xong, trừ khi có --keep.
#   screenshots  Ảnh minh chứng QA (bản Debug, trang thử nghiệm cục bộ) trên --sim, xuất thành PNG.
#   all          regression, perf, qa03-loop, release (không gồm upgrade và screenshots).
#
# --keep giữ DerivedData của lần chạy (mặc định bị xóa khi xong) và các simulator tạm của nhóm release và upgrade.
#
# “Băm mã nguồn” băm nội dung mọi tệp đã theo dõi hoặc mới (không bị .gitignore) trong DuoBrowse, hai target test,
# project và scripts. Chạy --digest trên một commit cho cùng giá trị nghĩa là kết quả thuộc đúng mã của commit đó.
#
# Ví dụ:
#   scripts/qa06.sh regression qa03-loop --sim "$SIM_ID" --out ~/Desktop/qa06-se-$(date +%Y%m%d-%H%M%S)

set -euo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
PROJECT="$REPO/DuoBrowse.xcodeproj"
SCHEME=DuoBrowse
BUNDLE_ID=io.github.lahieuphong.DuoBrowse
QA03_TEST=DuoBrowseUITests/QA03UITests/testQA03_01_TabsKeepPagesDraftsReadingPositionAndLayout

usage() {
    sed -n '2,31p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
}

die() {
    echo "qa06: $*" >&2
    exit 2
}

GROUPS_TO_RUN=()
SIM_ID=""
OUT=""
ITERATIONS=10
BASE=426755e
KEEP=0
DIGEST_ONLY=0
CODE_PATHS=(DuoBrowse DuoBrowseTests DuoBrowseUITests DuoBrowse.xcodeproj scripts)

source_digest() {
    (cd "$REPO" && git ls-files -z -c -o --exclude-standard -- "${CODE_PATHS[@]}" | LC_ALL=C sort -z \
        | xargs -0 shasum -a 256 2> /dev/null | shasum -a 256 | cut -c1-16)
}

while [ $# -gt 0 ]; do
    case "$1" in
        regression|perf|qa03-loop|release|upgrade|screenshots) GROUPS_TO_RUN+=("$1") ;;
        all) GROUPS_TO_RUN+=(regression perf qa03-loop release) ;;
        --sim) [ $# -ge 2 ] || die "thiếu giá trị cho --sim"; SIM_ID=$2; shift ;;
        --out) [ $# -ge 2 ] || die "thiếu giá trị cho --out"; OUT=$2; shift ;;
        --iterations) [ $# -ge 2 ] || die "thiếu giá trị cho --iterations"; ITERATIONS=$2; shift ;;
        --base) [ $# -ge 2 ] || die "thiếu giá trị cho --base"; BASE=$2; shift ;;
        --keep) KEEP=1 ;;
        --digest) DIGEST_ONLY=1 ;;
        -h|--help) usage ;;
        *) die "không hiểu tham số: $1 (xem --help)" ;;
    esac
    shift
done

if [ "$DIGEST_ONLY" -eq 1 ]; then
    source_digest
    exit 0
fi
[ ${#GROUPS_TO_RUN[@]} -gt 0 ] || usage
[ -n "$SIM_ID" ] || die "cần --sim <UDID> (xcrun simctl list devices available)"
case "$ITERATIONS" in ''|*[!0-9]*) die "--iterations phải là số nguyên dương" ;; esac
[ "$ITERATIONS" -ge 1 ] || die "--iterations phải lớn hơn 0"
xcrun simctl list devices available | grep -q "($SIM_ID)" || die "không có simulator $SIM_ID trong danh sách khả dụng"
git -C "$REPO" rev-parse --verify --quiet "$BASE^{commit}" > /dev/null || die "không tìm thấy mã --base $BASE"

if [ -z "$OUT" ]; then
    OUT="${TMPDIR:-/tmp}/duobrowse-qa06/$(date +%Y%m%d-%H%M%S)"
fi
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd -P)
case "$OUT/" in "$(cd "$REPO" && pwd -P)/"*) die "--out phải nằm ngoài repo để .xcresult và log không vào Git" ;; esac
[ -z "$(ls -A "$OUT")" ] || die "--out phải là thư mục mới hoặc trống: $OUT"

SUMMARY="$OUT/summary.txt"
FAILED=0
DD="$OUT/DerivedData"

note() {
    echo "$*" | tee -a "$SUMMARY"
}

{
    echo "DuoBrowse QA06 — $(date '+%Y-%m-%d %H:%M:%S')"
    echo "Mã: $(git -C "$REPO" rev-parse HEAD)$([ -z "$(git -C "$REPO" status --porcelain -- "${CODE_PATHS[@]}")" ] || echo ' + thay đổi chưa commit')"
    echo "Băm mã nguồn: $(source_digest)"
    echo "Xcode: $(xcodebuild -version | tr '\n' ' ')"
    echo "Simulator: $(xcrun simctl list devices available -j | python3 -I -c '
import json, sys
for runtime, devices in json.load(sys.stdin)["devices"].items():
    for d in devices:
        if d["udid"] == sys.argv[1]:
            print(d["name"], "·", runtime.rsplit(".", 1)[-1].replace("iOS-", "iOS ").replace("-", "."))' "$SIM_ID")"
    echo "Tải máy lúc bắt đầu: $(uptime | sed 's/.*load averages*: //')"
} > "$SUMMARY"

boot() {
    xcrun simctl boot "$1" 2> /dev/null || true
    xcrun simctl bootstatus "$1" -b > /dev/null
}

# Tạo một simulator mới cùng loại máy và runtime với --sim, in UDID của nó.
create_sim_like_target() {
    local kind
    kind=$(xcrun simctl list devices available -j | python3 -I -c '
import json, sys
for runtime, devices in json.load(sys.stdin)["devices"].items():
    for d in devices:
        if d["udid"] == sys.argv[1]: print(d["deviceTypeIdentifier"], runtime)' "$SIM_ID")
    xcrun simctl create "$1" "${kind% *}" "${kind#* }"
}

# Tắt rồi xóa các simulator tạm, hoặc giữ lại nếu có --keep.
remove_temporary_sims() {
    local device
    for device in "$@"; do xcrun simctl shutdown "$device" 2> /dev/null || true; done
    if [ "$KEEP" -eq 0 ]; then
        xcrun simctl delete "$@"
        note "  đã xóa simulator tạm"
    else
        note "  giữ lại simulator tạm (--keep):$(for device in "$@"; do printf ' %s…' "${device:0:8}"; done)"
    fi
}

# In số bài phát hiện/chạy/đạt/trượt/bỏ qua của một .xcresult. Trả về 1 nếu không có bài nào được chạy.
count_results() {
    xcrun xcresulttool get test-results summary --path "$1" > "$1.summary.json" 2> /dev/null || {
        note "  (không đọc được $1)"
        return 1
    }
    python3 -I - "$1.summary.json" "$SUMMARY" << 'PY'
import json, sys
s = json.load(open(sys.argv[1]))
runs = {k: sum(d.get(k, 0) for d in s.get("devicesAndConfigurations", [])) for k in ("passedTests", "failedTests", "skippedTests", "expectedFailures")}
total = s.get("totalTestCount", s["passedTests"] + s["failedTests"] + s["skippedTests"] + s.get("expectedFailures", 0))
expected = s.get("expectedFailures", 0)
line = ("  bài: {t} phát hiện · {p} đạt · {f} trượt · {sk} bỏ qua{ef} · lượt chạy: {rp} đạt, {rf} trượt, {rs} bỏ qua · kết quả: {r}"
        .format(t=total, p=s["passedTests"], f=s["failedTests"], sk=s["skippedTests"],
                ef=" · {} lỗi dự kiến (XCTExpectFailure)".format(expected) if expected else "",
                rp=runs["passedTests"], rf=runs["failedTests"], rs=runs["skippedTests"], r=s.get("result")))
for failure in s.get("testFailures", [])[:20]:
    text = ((failure.get("failureText") or "").splitlines() or [""])[0][:300]
    line += "\n  TRƯỢT {}: {}".format(failure.get("testIdentifierString", failure.get("testName")), text)
print(line)
open(sys.argv[2], "a").write(line + "\n")
sys.exit(1 if total - s["skippedTests"] == 0 else 0)
PY
}

# run_xcodebuild <log> <đối số xcodebuild...>: ghi toàn bộ log, chỉ in dòng tóm tắt, trả về đúng mã thoát của
# xcodebuild (PIPESTATUS đọc ngay sau đường ống, nên tee và grep không che mã lỗi).
run_xcodebuild() {
    local log=$1
    shift
    set +e
    xcodebuild "$@" 2>&1 | tee "$log" | grep --line-buffered -E '^(Test Suite .* (passed|failed)|\*\* .* \*\*|.*error:)'
    local statuses=("${PIPESTATUS[@]}")
    set -e
    return "${statuses[0]}"
}

group_regression() {
    local status=0
    boot "$SIM_ID"
    run_xcodebuild "$OUT/regression.log" test -project "$PROJECT" -scheme "$SCHEME" \
        -destination "platform=iOS Simulator,id=$SIM_ID" -derivedDataPath "$DD" \
        -parallel-testing-enabled NO -resultBundlePath "$OUT/regression.xcresult" || status=$?
    count_results "$OUT/regression.xcresult" || status=1
    return "$status"
}

group_perf() {
    local status=0
    boot "$SIM_ID"
    TEST_RUNNER_DUOBROWSE_PERF=1 run_xcodebuild "$OUT/perf.log" test -project "$PROJECT" -scheme "$SCHEME" \
        -destination "platform=iOS Simulator,id=$SIM_ID" -derivedDataPath "$DD" -parallel-testing-enabled NO \
        -only-testing:DuoBrowseTests/PerformanceMeasurementTests -only-testing:DuoBrowseUITests/QA05UITests \
        -resultBundlePath "$OUT/perf.xcresult" || status=$?
    count_results "$OUT/perf.xcresult" || status=1
    return "$status"
}

group_qa03_loop() {
    local status=0
    boot "$SIM_ID"
    run_xcodebuild "$OUT/qa03-loop.log" test -project "$PROJECT" -scheme "$SCHEME" \
        -destination "platform=iOS Simulator,id=$SIM_ID" -derivedDataPath "$DD" -parallel-testing-enabled NO \
        -only-testing:"$QA03_TEST" -test-iterations "$ITERATIONS" \
        -resultBundlePath "$OUT/qa03-loop.xcresult" || status=$?
    grep -E "^Test Case .*(passed|failed)" "$OUT/qa03-loop.log" | awk '{print "  lượt " NR ": " $(NF-2)}' | tee -a "$SUMMARY" || true
    count_results "$OUT/qa03-loop.xcresult" || status=1
    return "$status"
}

# Kiểm tra một DuoBrowse.app đã build: Info.plist, tài nguyên, privacy manifest và không còn phần kiểm thử.
inspect_app() {
    local app=$1 label=$2 status=0
    local plist="$app/Info.plist"
    [ -f "$plist" ] || { note "  $label: thiếu $plist"; return 1; }
    note "  $label: $(plutil -extract CFBundleDisplayName raw "$plist") · $(plutil -extract CFBundleIdentifier raw "$plist") · $(plutil -extract CFBundleShortVersionString raw "$plist") ($(plutil -extract CFBundleVersion raw "$plist")) · iOS $(plutil -extract MinimumOSVersion raw "$plist")+ · UIDeviceFamily $(plutil -extract UIDeviceFamily json -o - "$plist")"
    local orientations
    if orientations=$(plutil -extract 'UISupportedInterfaceOrientations~iphone' json -o - "$plist" 2> /dev/null) \
        || orientations=$(plutil -extract UISupportedInterfaceOrientations json -o - "$plist" 2> /dev/null); then
        note "    hướng: $orientations"
    else
        note "    hướng: THIẾU"; status=1
    fi
    plutil -extract UILaunchScreen json -o - "$plist" > /dev/null 2>&1 && note "    launch screen: có" || { note "    launch screen: THIẾU"; status=1; }
    plutil -extract CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName raw "$plist" > /dev/null 2>&1 \
        && note "    icon: $(plutil -extract CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName raw "$plist"), Assets.car $( [ -f "$app/Assets.car" ] && echo có || echo THIẾU)" \
        || { note "    icon: THIẾU trong Info.plist"; status=1; }
    if [ -f "$app/PrivacyInfo.xcprivacy" ] && plutil -lint "$app/PrivacyInfo.xcprivacy" > /dev/null; then
        note "    PrivacyInfo.xcprivacy: có, hợp lệ"
    else
        note "    PrivacyInfo.xcprivacy: THIẾU hoặc lỗi"; status=1
    fi
    local usage
    usage=$(plutil -convert json -o - "$plist" | python3 -I -c 'import json,sys; print(" ".join(sorted(k for k in json.load(sys.stdin) if k.endswith("UsageDescription") or k == "UIBackgroundModes")) or "không có")')
    note "    khóa quyền và chạy nền: $usage"
    local leaked=""
    for marker in duobrowse-test -DuoBrowseUITesting DuoBrowseKeepLayout duobrowse.test injectStateForTesting \
        simulateDividerDrag swapForTesting setInspectable "Trang thử nghiệm" DUOBROWSE_; do
        if LC_ALL=C grep -aqF -- "$marker" "$app/DuoBrowse"; then leaked="$leaked $marker"; fi
    done
    if [ -n "$leaked" ]; then
        note "    phần kiểm thử còn trong file chạy:$leaked"; status=1
    else
        note "    file chạy không chứa trang thử, cờ UI test hay hàm kiểm thử"
    fi
    return "$status"
}

group_release() {
    local status=0
    run_xcodebuild "$OUT/release-simulator.log" build -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
        -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" || status=1
    run_xcodebuild "$OUT/release-iphoneos.log" build -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
        -destination 'generic/platform=iOS' -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO || status=1
    inspect_app "$DD/Build/Products/Release-iphonesimulator/DuoBrowse.app" "Release simulator" || status=1
    inspect_app "$DD/Build/Products/Release-iphoneos/DuoBrowse.app" "Release iphoneos (không ký, không cài được)" || status=1

    # App Release không có cờ kiểm thử nên ghi vào kho dữ liệu thật của app: chạy trên simulator tạm mới cài,
    # để kết quả không phụ thuộc dữ liệu cũ (kể cả cặp còn sót từ một lượt trượt) và không đụng dữ liệu của --sim.
    local release_sim
    release_sim=$(create_sim_like_target "DuoBrowse QA06 Release")
    note "  simulator tạm cho app Release: ${release_sim:0:8}… (mới, cùng loại với --sim)"
    boot "$release_sim"

    # Gói UI test (Debug) trỏ vào app Release: bỏ gói unit test, thay đường dẫn app đích.
    run_xcodebuild "$OUT/release-ui-build.log" build-for-testing -project "$PROJECT" -scheme "$SCHEME" \
        -destination "platform=iOS Simulator,id=$release_sim" -derivedDataPath "$DD" || status=1
    local source
    source=$(ls "$DD"/Build/Products/DuoBrowse_iphonesimulator*.xctestrun 2> /dev/null | grep -v release | head -1 || true)
    if [ -z "$source" ]; then
        note "  không tìm thấy .xctestrun"
        remove_temporary_sims "$release_sim"
        return 1
    fi
    python3 -I - "$source" "$DD/Build/Products/DuoBrowse_release.xctestrun" << 'PY'
import plistlib, sys
with open(sys.argv[1], "rb") as f:
    d = plistlib.load(f)
targets = d["TestConfigurations"][0]["TestTargets"] if "TestConfigurations" in d else [d[k] for k in d if isinstance(d[k], dict) and "UITargetAppPath" in d[k]]
for t in targets:
    if "UITargetAppPath" in t:
        t["UITargetAppPath"] = t["UITargetAppPath"].replace("Debug-iphonesimulator", "Release-iphonesimulator")
        t["DependentProductPaths"] = [p.replace("Debug-iphonesimulator/DuoBrowse.app", "Release-iphonesimulator/DuoBrowse.app")
                                      for p in t.get("DependentProductPaths", []) if "DuoBrowseTests.xctest" not in p]
if "TestConfigurations" in d:
    d["TestConfigurations"][0]["TestTargets"] = [t for t in targets if "UITargetAppPath" in t]
else:
    d.pop("DuoBrowseTests", None)
with open(sys.argv[2], "wb") as f:
    plistlib.dump(d, f)
PY
    TEST_RUNNER_DUOBROWSE_RELEASE_CHECK=1 run_xcodebuild "$OUT/release-ui.log" test-without-building \
        -xctestrun "$DD/Build/Products/DuoBrowse_release.xctestrun" -destination "platform=iOS Simulator,id=$release_sim" \
        -parallel-testing-enabled NO -only-testing:DuoBrowseUITests/QA06UITests/testQA06_10_RealPagesPairPrivateTabAndRelaunch \
        -resultBundlePath "$OUT/release-ui.xcresult" || status=1
    count_results "$OUT/release-ui.xcresult" || status=1
    remove_temporary_sims "$release_sim"
    return "$status"
}

group_screenshots() {
    local status=0
    boot "$SIM_ID"
    TEST_RUNNER_DUOBROWSE_SCREENSHOTS=1 run_xcodebuild "$OUT/screenshots.log" test -project "$PROJECT" \
        -scheme "$SCHEME" -destination "platform=iOS Simulator,id=$SIM_ID" -derivedDataPath "$DD" \
        -parallel-testing-enabled NO -only-testing:DuoBrowseUITests/QA06UITests/testQA06_EvidenceScreenshots \
        -resultBundlePath "$OUT/screenshots.xcresult" || status=1
    count_results "$OUT/screenshots.xcresult" || status=1
    mkdir -p "$OUT/screenshots"
    xcrun xcresulttool export attachments --path "$OUT/screenshots.xcresult" --output-path "$OUT/screenshots" > /dev/null || status=1
    python3 -I - "$OUT/screenshots" << 'PY'
import json, os, sys
folder = sys.argv[1]
for test in json.load(open(os.path.join(folder, "manifest.json"))):
    for item in test["attachments"]:
        name = item["suggestedHumanReadableName"].split("_")[0]
        source = os.path.join(folder, item["exportedFileName"])
        if source.endswith(".png") and name.startswith("QA06-") and os.path.exists(source):
            os.rename(source, os.path.join(folder, name + ".png"))
        elif os.path.exists(source):
            os.remove(source)  # ảnh và video tự động của XCTest khi trượt vẫn nằm trong .xcresult
os.remove(os.path.join(folder, "manifest.json"))
PY
    note "  ảnh: $OUT/screenshots"
    return "$status"
}

# Dữ liệu của app trên một simulator, đọc thẳng từ thư mục dữ liệu của app (UserDefaults của app không nằm trong
# miền mà `simctl spawn defaults` đọc). In một dòng: phần đầu UUID hai hồ sơ, bố cục, số tệp thư viện và số kho
# WebKit có cookie thử. Không in nội dung tệp.
app_state() {
    local container
    container=$(xcrun simctl get_app_container "$1" "$BUNDLE_ID" data 2> /dev/null) || { echo "app chưa được cài"; return 0; }
    python3 -I - "$container" "$BUNDLE_ID" << 'PY'
import os, plistlib, sys
root, bundle = sys.argv[1], sys.argv[2]
try:
    with open(os.path.join(root, "Library", "Preferences", bundle + ".plist"), "rb") as f:
        prefs = plistlib.load(f)
except (OSError, plistlib.InvalidFileException):
    prefs = {}
def short(key):
    value = prefs.get(key)
    return "-" if value is None else str(value)[:8]
library = os.path.join(root, "Library", "Application Support", "DuoBrowse")
files = [n for _, _, names in os.walk(library) for n in names]
stores = os.path.join(root, "Library", "WebKit", bundle, "WebsiteDataStore")
with_cookie = 0
for store in sorted(os.listdir(stores)) if os.path.isdir(stores) else []:
    found = False
    for folder, _, names in os.walk(os.path.join(stores, store)):
        for name in names:
            try:
                with open(os.path.join(folder, name), "rb") as f:
                    found = found or b"qa06_upgrade" in f.read()
            except OSError:
                pass
    with_cookie += found
print(f"UUID A {short('duobrowse.profile.A')}… B {short('duobrowse.profile.B')}… · bố cục "
      f"{prefs.get('duobrowse.layout.first', '-')} {prefs.get('duobrowse.layout.firstFraction', '-')} · "
      f"{len(files)} tệp thư viện · {with_cookie} kho có cookie thử")
PY
}

# Các khóa duobrowse.* trong UserDefaults của app, mỗi dòng một khóa=giá trị, đã sắp xếp.
app_defaults() {
    local container
    container=$(xcrun simctl get_app_container "$1" "$BUNDLE_ID" data 2> /dev/null) || return 0
    python3 -I - "$container/Library/Preferences/$BUNDLE_ID.plist" << 'PY'
import plistlib, sys
try:
    with open(sys.argv[1], "rb") as f:
        prefs = plistlib.load(f)
except (OSError, plistlib.InvalidFileException):
    sys.exit(0)
for key in sorted(k for k in prefs if k.startswith("duobrowse.")):
    print(f"{key}={prefs[key]!r}")
PY
}

group_upgrade() {
    local status=0
    local fresh upgraded
    fresh=$(create_sim_like_target "DuoBrowse QA06 cài mới")
    upgraded=$(create_sim_like_target "DuoBrowse QA06 nâng cấp")
    note "  simulator tạm (mới, cùng loại với --sim): cài mới ${fresh:0:8}…, nâng cấp ${upgraded:0:8}…"

    # Bản hiện tại: build một lần, dùng cho cả hai máy.
    run_xcodebuild "$OUT/upgrade-new-build.log" build-for-testing -project "$PROJECT" -scheme "$SCHEME" \
        -destination "platform=iOS Simulator,id=$fresh" -derivedDataPath "$DD" || status=1
    local new_app="$DD/Build/Products/Debug-iphonesimulator/DuoBrowse.app"

    boot "$fresh"
    TEST_RUNNER_DUOBROWSE_INSTALL_CHECK=fresh run_xcodebuild "$OUT/upgrade-fresh.log" test-without-building \
        -project "$PROJECT" -scheme "$SCHEME" -destination "platform=iOS Simulator,id=$fresh" -derivedDataPath "$DD" \
        -only-testing:DuoBrowseUITests/QA06UITests/testQA06_01_FirstScreenAfterInstall \
        -resultBundlePath "$OUT/upgrade-fresh.xcresult" || status=1
    note "  cài mới:"
    count_results "$OUT/upgrade-fresh.xcresult" || status=1
    note "    dữ liệu sau lần mở đầu: $(app_state "$fresh")"

    # Bản cũ: dựng từ git archive ở thư mục tạm, kèm tệp nạp dữ liệu mẫu của bản hiện tại.
    local old_src="$OUT/old-src" old_dd="$OUT/DerivedData-old"
    mkdir -p "$old_src"
    git -C "$REPO" archive "$BASE" | tar -x -C "$old_src"
    cp "$REPO/DuoBrowseTests/UpgradeCheckTests.swift" "$old_src/DuoBrowseTests/"
    boot "$upgraded"
    run_xcodebuild "$OUT/upgrade-old-build.log" build-for-testing -project "$old_src/DuoBrowse.xcodeproj" \
        -scheme "$SCHEME" -destination "platform=iOS Simulator,id=$upgraded" -derivedDataPath "$old_dd" || status=1
    xcrun simctl install "$upgraded" "$old_dd/Build/Products/Debug-iphonesimulator/DuoBrowse.app"
    # Mở bản cũ một lần như người dùng: app tạo UUID hai hồ sơ. Chờ tới khi cả hai nằm trong tệp trên đĩa.
    xcrun simctl launch "$upgraded" "$BUNDLE_ID" > /dev/null
    local tries=0
    until app_defaults "$upgraded" | grep -q '^duobrowse\.profile\.A=' \
        && app_defaults "$upgraded" | grep -q '^duobrowse\.profile\.B='; do
        tries=$((tries + 1))
        [ "$tries" -le 60 ] || { note "  bản cũ chưa ghi UUID hai hồ sơ xuống đĩa sau 30 giây"; status=1; break; }
        sleep 0.5
    done
    xcrun simctl terminate "$upgraded" "$BUNDLE_ID" 2> /dev/null || true
    local first_ids
    first_ids=$(app_defaults "$upgraded" | grep '^duobrowse\.profile\.' || true)
    note "  bản $BASE, lần mở đầu: $(app_state "$upgraded")"

    # Nạp dữ liệu mẫu bằng mã của bản cũ; bài nạp chỉ xong khi dữ liệu đã nằm trên đĩa.
    TEST_RUNNER_DUOBROWSE_UPGRADE_STEP=seed run_xcodebuild "$OUT/upgrade-seed.log" test-without-building \
        -project "$old_src/DuoBrowse.xcodeproj" -scheme "$SCHEME" -destination "platform=iOS Simulator,id=$upgraded" \
        -derivedDataPath "$old_dd" -only-testing:DuoBrowseTests/UpgradeCheckTests/testSeedSampleData \
        -resultBundlePath "$OUT/upgrade-seed.xcresult" || status=1
    note "  nạp dữ liệu mẫu bằng $BASE:"
    count_results "$OUT/upgrade-seed.xcresult" || status=1
    note "    dữ liệu sau khi nạp: $(app_state "$upgraded")"
    local before
    before=$(app_defaults "$upgraded")
    if [ "$(printf '%s\n' "$before" | grep -c -E '^duobrowse\.(profile\.[AB]|layout\.first|layout\.firstFraction)=')" -ne 4 ]; then
        note "    UserDefaults sau khi nạp thiếu UUID hoặc bố cục"; status=1
    fi
    if [ -n "$first_ids" ] && [ "$first_ids" != "$(printf '%s\n' "$before" | grep '^duobrowse\.profile\.')" ]; then
        note "    UUID hồ sơ đổi trong lúc nạp"; status=1
    fi

    # Cài đè bản hiện tại: cùng Bundle ID, không gỡ app, giữ thư mục dữ liệu.
    xcrun simctl install "$upgraded" "$new_app"
    note "  sau khi cài đè bản hiện tại: $(app_state "$upgraded")"
    TEST_RUNNER_DUOBROWSE_INSTALL_CHECK=upgraded run_xcodebuild "$OUT/upgrade-first-screen.log" test-without-building \
        -project "$PROJECT" -scheme "$SCHEME" -destination "platform=iOS Simulator,id=$upgraded" -derivedDataPath "$DD" \
        -only-testing:DuoBrowseUITests/QA06UITests/testQA06_01_FirstScreenAfterInstall \
        -resultBundlePath "$OUT/upgrade-first-screen.xcresult" || status=1
    note "  màn hình đầu sau khi cài đè:"
    count_results "$OUT/upgrade-first-screen.xcresult" || status=1
    note "    dữ liệu sau lần mở đầu của bản mới: $(app_state "$upgraded")"
    TEST_RUNNER_DUOBROWSE_UPGRADE_STEP=verify run_xcodebuild "$OUT/upgrade-verify.log" test-without-building \
        -project "$PROJECT" -scheme "$SCHEME" -destination "platform=iOS Simulator,id=$upgraded" -derivedDataPath "$DD" \
        -only-testing:DuoBrowseTests/UpgradeCheckTests/testVerifySampleData \
        -resultBundlePath "$OUT/upgrade-verify.xcresult" || status=1
    note "  đọc lại bằng bản hiện tại:"
    count_results "$OUT/upgrade-verify.xcresult" || status=1

    # Mọi khóa của bản cũ phải còn nguyên giá trị (bản mới được thêm khóa, không được đổi hay xóa khóa cũ).
    local after missing
    after=$(app_defaults "$upgraded")
    missing=$(comm -23 <(printf '%s\n' "$before" | LC_ALL=C sort) <(printf '%s\n' "$after" | LC_ALL=C sort) | grep -c . || true)
    if [ -n "$before" ] && [ "$missing" -eq 0 ]; then
        note "  UserDefaults: $(printf '%s\n' "$before" | grep -c .) khóa của bản cũ còn nguyên giá trị sau khi cài đè và mở bản mới"
    else
        note "  UserDefaults: $missing khóa của bản cũ bị đổi hoặc mất sau khi cài đè"; status=1
    fi

    remove_temporary_sims "$fresh" "$upgraded"
    [ "$KEEP" -eq 1 ] || rm -rf "$old_src" "$old_dd"
    return "$status"
}

for group in "${GROUPS_TO_RUN[@]}"; do
    note ""
    note "== $group (bắt đầu $(date '+%H:%M:%S'), tải $(uptime | sed 's/.*load averages*: //'))"
    group_status=0
    case "$group" in
        regression) group_regression || group_status=$? ;;
        perf) group_perf || group_status=$? ;;
        qa03-loop) group_qa03_loop || group_status=$? ;;
        release) group_release || group_status=$? ;;
        upgrade) group_upgrade || group_status=$? ;;
        screenshots) group_screenshots || group_status=$? ;;
    esac
    if [ "$group_status" -eq 0 ]; then
        note "== $group: ĐẠT"
    else
        note "== $group: TRƯỢT (mã $group_status), xem log trong $OUT"
        FAILED=1
    fi
done

# DerivedData riêng của lần chạy chỉ dùng để build; .xcresult và log được giữ.
[ "$KEEP" -eq 1 ] || rm -rf "$DD"

note ""
note "Kết quả: $( [ "$FAILED" -eq 0 ] && echo 'mọi nhóm đã chọn đều đạt' || echo 'có nhóm trượt')"
note "Thư mục kết quả: $OUT"
exit "$FAILED"
