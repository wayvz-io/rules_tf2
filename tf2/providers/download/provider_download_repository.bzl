"""Repository rule for downloading individual Terraform provider binaries"""

def _provider_download_repository_impl(repository_ctx):
    """Implementation of provider download repository rule.

    This downloads a single provider binary for a specific platform during the loading phase.
    """
    provider_source = repository_ctx.attr.provider_source
    version = repository_ctx.attr.version
    os_name = repository_ctx.attr.os_name
    arch = repository_ctx.attr.arch
    sha256 = repository_ctx.attr.sha256
    if len(sha256) != 64 or any([c not in "0123456789abcdef" for c in sha256.elems()]):
        fail("Provider sha256 must be one lowercase hexadecimal SHA256 digest")

    _, name = provider_source.split("/")
    platform = "{}_{}".format(os_name, arch)

    download_url = repository_ctx.attr.url

    # Expected binary name
    binary_name = "terraform-provider-{}_v{}".format(name, version)
    if os_name == "windows":
        binary_name += ".exe"

    # The packed archive is also used by filesystem_mirror.
    zip_filename = "terraform-provider-{}_{}_{}_{}.zip".format(name, version, os_name, arch)
    repository_ctx.download(
        url = download_url,
        output = zip_filename,
        sha256 = sha256,
    )

    # Extract the ZIP to get the binary for running Terraform
    repository_ctx.extract(
        archive = zip_filename,
    )
    # Keep the zip file - it's needed for filesystem_mirror packed layout

    # The binary name pattern varies, so we look for files matching terraform-provider-*
    # Use find command to locate the binary (more reliable than ls with globs)
    # Exclude zip files since we keep those for the filesystem_mirror
    result = repository_ctx.execute(["find", ".", "-name", "terraform-provider-*", "-type", "f", "!", "-name", "*.zip"])

    if result.return_code == 0 and result.stdout.strip():
        # Get the first matching file (strip ./ prefix if present)
        found_binary = result.stdout.strip().split("\n")[0]
        if found_binary.startswith("./"):
            found_binary = found_binary[2:]
        if found_binary:
            binary_name = found_binary

    # Make binary executable
    result = repository_ctx.execute(["chmod", "+x", binary_name])
    if result.return_code != 0:
        fail("Failed to make provider binary executable: {}".format(result.stderr))

    # Create BUILD file that exports the provider binary, zip, and metadata
    build_content = '''package(default_visibility = ["//visibility:public"])

exports_files(["{binary_name}", "{zip_filename}", "metadata.json"])

# Alias for consistent access
alias(
    name = "provider",
    actual = ":{binary_name}",
)

# Binary for running Terraform directly
filegroup(
    name = "files",
    srcs = ["{binary_name}"],
)

# ZIP file for filesystem_mirror packed layout
filegroup(
    name = "zip",
    srcs = ["{zip_filename}"],
)

# Both binary and zip - used by filesystem_mirror
filegroup(
    name = "all",
    srcs = ["{binary_name}", "{zip_filename}"],
)

# Metadata for filesystem_mirror to read provider source
filegroup(
    name = "metadata",
    srcs = ["metadata.json"],
)
'''.format(binary_name = binary_name, zip_filename = zip_filename)

    repository_ctx.file("BUILD.bazel", build_content)

    # Create metadata file
    metadata = """{{
  "provider": "{provider_source}",
  "version": "{version}",
  "platform": "{platform}",
  "binary": "{binary_name}"
}}""".format(
        provider_source = provider_source,
        version = version,
        platform = platform,
        binary_name = binary_name,
    )
    repository_ctx.file("metadata.json", metadata)

    return repository_ctx.repo_metadata(reproducible = True)

provider_download_repository = repository_rule(
    implementation = _provider_download_repository_impl,
    attrs = {
        "provider_source": attr.string(
            mandatory = True,
            doc = "Provider source (e.g., 'hashicorp/aws')",
        ),
        "version": attr.string(
            mandatory = True,
            doc = "Provider version (e.g., '6.12.0')",
        ),
        "os_name": attr.string(
            mandatory = True,
            doc = "Operating system: linux, darwin, windows",
        ),
        "arch": attr.string(
            mandatory = True,
            doc = "Architecture: amd64, arm64",
        ),
        "url": attr.string(mandatory = True, doc = "Resolved provider archive URL"),
        "sha256": attr.string(mandatory = True, doc = "Expected platform archive SHA256 in hex"),
    },
    doc = """Downloads a Terraform provider binary using Bazel's repository rule.

    This rule downloads a provider binary during the loading phase (not execution phase),
    which means it works seamlessly with RBE and Bazel's repository cache.

    Example:
        provider_download_repository(
            name = "tf_provider_aws_6_12_0_linux_arm64",
            provider_source = "hashicorp/aws",
            version = "6.12.0",
            os_name = "linux",
            arch = "arm64",
            url = "https://example.com/provider.zip",
            sha256 = "abc123...",
        )
    """,
)
