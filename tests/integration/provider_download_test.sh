#!/usr/bin/env bash
# Run with BAZEL set to a Bazel executable available outside a container shim.
set -euo pipefail
repo_root="$(cd "$(dirname "$0")/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/rules" "$work/workspace"
cp "$repo_root/tf2/providers/download/provider_download_repository.bzl" "$work/rules/"
printf 'module(name = "provider_rules")\n' > "$work/rules/MODULE.bazel"
printf 'exports_files(["provider_download_repository.bzl"])\n' > "$work/rules/BUILD.bazel"
printf 'provider fixture\n' > "$work/terraform-provider-cloudflare_v5.28.1"
python3 - "$work" <<'PYTHON'
import pathlib
import sys
import zipfile
root = pathlib.Path(sys.argv[1])
with zipfile.ZipFile(root / "provider.zip", "w") as archive:
    archive.write(root / "terraform-provider-cloudflare_v5.28.1", "terraform-provider-cloudflare_v5.28.1")
PYTHON
digest="$(sha256sum "$work/provider.zip" | cut -d ' ' -f 1)"
cat > "$work/workspace/MODULE.bazel" <<MODULE
module(name = "provider_download_test")
bazel_dep(name = "provider_rules", version = "0.0.0")
local_path_override(module_name = "provider_rules", path = "$work/rules")
provider = use_repo_rule("@provider_rules//:provider_download_repository.bzl", "provider_download_repository")
provider(name = "good", provider_source = "cloudflare/cloudflare", version = "5.28.1", os_name = "linux", arch = "amd64", url = "file://$work/provider.zip", sha256 = "$digest")
provider(name = "bad", provider_source = "cloudflare/cloudflare", version = "5.28.1", os_name = "linux", arch = "amd64", url = "file://$work/provider.zip", sha256 = "0000000000000000000000000000000000000000000000000000000000000000")
MODULE
printf '' > "$work/workspace/BUILD.bazel"
cd "$work/workspace"
bazel_cmd="${BAZEL:-bazel}"
"$bazel_cmd" --batch --ignore_all_rc_files --output_base="$work/output" build @good//:all
if "$bazel_cmd" --batch --ignore_all_rc_files --output_base="$work/output" build @bad//:all > "$work/error.log" 2>&1; then
    echo 'Mismatched checksum unexpectedly succeeded' >&2
    exit 1
fi
cat "$work/error.log"
if ! grep -Ei 'Checksum.*(was|does|mismatch)|does not match expected|SHA-256.*(was|match)' "$work/error.log" > /dev/null; then
    echo 'Expected a checksum failure' >&2
    exit 1
fi
echo 'Provider URL bypass and checksum mismatch checks passed'
