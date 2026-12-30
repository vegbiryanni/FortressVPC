#!/usr/bin/env bash
# Each scanner runs inside the terminal being captured. Keep raw reports outside the tree.
set -euo pipefail
export LANG=C.UTF-8
out="$RUNNER_TEMP/results"
if [[ $# == 0 ]]; then
  trap 'test ! -e "$RUNNER_TEMP/problem" || cat "$RUNNER_TEMP/problem"' EXIT
  for spec in checkov:23 tflint:17 trivy:27; do
    tool=${spec%:*}
    echo "Running $tool"
    xterm -xrm 'XTerm*color4: #8fbfff' -xrm 'XTerm*color12: #a0c4ff' -fa 'DejaVu Sans Mono' -fs 14 -geometry "108x${spec#*:}" -b 20 \
      -bg '#101822' -fg '#e4edf5' -xrm 'XTerm*allowTitleOps: false' \
      -e bash "$0" "$tool"
    test -s "$out/$tool.png"
    test -s "$out/$tool.json"
    cat "$out/$tool.json"
  done
  exit 0
fi

tool=$1
raw="$RUNNER_TEMP/$tool.raw.json"
result="$out/$tool.json"
set -E
trap 'echo "Failed: $tool at line $LINENO" > "$RUNNER_TEMP/problem"' ERR
run() {
  printf '\033[1;36m$ %s\033[0m\n' "$*" | fold -sw 104 >&2
  "$@"
}
printf '\033[1;37m%s\033[0m   %s   %s UTC\n\n' "$(basename "$PWD")" "$(git rev-parse --short=12 HEAD)" "$(date -u '+%Y-%m-%d %H:%M:%S')"
case "$tool" in
  checkov)
    run checkov --version
    run checkov -d . --framework terraform --config-file .checkov.yaml --skip-download -o cli -o json \
      --output-file-path "console,$raw"
    jq -e '.summary | select(.resource_count > 0 and .failed == 0 and .parsing_errors == 0)' "$raw" > "$result"
    jq -C . "$result"
    ;;
  tflint)
    run tflint --version
    run tflint --recursive --config="$PWD/.tflint.hcl" --format=json | tee "$result"
    echo
    jq -Ce '{issues: (.issues | length), errors: (.errors | length)}' "$result"
    jq -e '.issues == [] and .errors == []' "$result" >/dev/null
    ;;
  trivy*)
    run trivy --version | sed -n '1,2p'
    scanners=misconfig
    args=(config --ignorefile .trivyignore.yaml --skip-dirs .terraform)
    target=.
    run trivy "${args[@]}" --severity HIGH,CRITICAL --exit-code 1 --quiet --format json --output "$raw" "$target"
    run trivy convert --table-mode summary --scanners "$scanners" "$raw"
    jq -e 'select((.Results | length) > 0) |
      {Trivy, CreatedAt, ArtifactName, image: .Metadata.ImageID,
       targets: [.Results[] | {Target, Type, Class, MisconfSummary,
       findings: ([.Vulnerabilities[]?, .Misconfigurations[]?, .Secrets[]?] | length)}]}' \
      "$raw" > "$result"
    jq -e 'all(.targets[]; .findings == 0)' "$result" >/dev/null
    ;;
  *) exit 2 ;;
esac
printf '\n\033[1;32mScan completed successfully (exit 0)\033[0m\n'
sleep 1
import -silent -window "$WINDOWID" "$out/$tool.png"
