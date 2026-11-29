#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

submodule_name='rio-kernel'
submodule_path='third_party/rio-kernel'
expected_url='https://github.com/utkustnr/android_kernel_samsung_sm7325_old.git'
expected_branch='rio'
expected_commit='176ef0d6a6e865bc40e9ae656828c8e557b8d141'

actual_url="$(git config -f .gitmodules --get "submodule.${submodule_name}.url")"
actual_path="$(git config -f .gitmodules --get "submodule.${submodule_name}.path")"
actual_branch="$(git config -f .gitmodules --get "submodule.${submodule_name}.branch")"
[[ "$actual_url" == "$expected_url" ]] || { echo "Unexpected Rio source URL: $actual_url" >&2; exit 1; }
[[ "$actual_path" == "$submodule_path" ]] || { echo "Unexpected Rio submodule path: $actual_path" >&2; exit 1; }
[[ "$actual_branch" == "$expected_branch" ]] || { echo "Unexpected Rio source branch: $actual_branch" >&2; exit 1; }

entry="$(git ls-files --stage -- "$submodule_path")"
[[ -n "$entry" ]] || { echo "Rio kernel gitlink is missing from the index." >&2; exit 1; }
read -r mode commit stage _ <<< "$entry"
[[ "$mode" == '160000' ]] || { echo "Rio source is not represented as a Git submodule (mode=$mode)." >&2; exit 1; }
[[ "$commit" == "$expected_commit" ]] || { echo "Rio source commit drifted: $commit" >&2; exit 1; }
[[ "$stage" == '0' ]] || { echo "Rio gitlink has an unresolved index stage: $stage" >&2; exit 1; }

echo "PASS: Zen Kernel's A52s branding uses upstream Rio source $expected_commit from branch $expected_branch at $submodule_path."
echo "Source checkout is opt-in; no boot/vendor image is produced or selected by this pin."
