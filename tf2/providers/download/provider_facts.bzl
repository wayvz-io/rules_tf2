"""Resolve provider archive metadata during fact generation."""

PROVIDER_PLATFORMS = ["linux_amd64", "linux_arm64", "darwin_amd64", "darwin_arm64"]

def provider_facts_complete(record):
    """Return whether facts pin every provider repository archive.

    Args:
        record: Cached provider facts, or None.

    Returns:
        Whether lock hashes and all platform downloads are present.
    """
    if not record or type(record) != "dict" or not record.get("h1") or not record.get("zh"):
        return False
    downloads = record.get("downloads", {})
    return all([downloads.get(p, {}).get("url") and downloads.get(p, {}).get("sha256") in record["zh"] for p in PROVIDER_PLATFORMS])

def provider_download_attributes(provider_source, version, platform, record):
    """Return repository attributes pinned by a platform's archive facts.

    Args:
        provider_source: Registry namespace and provider name.
        version: Provider version.
        platform: Operating system and architecture identifier.
        record: Complete provider facts.

    Returns:
        Attributes for provider_download_repository.
    """
    os_name, arch = platform.split("_")
    download = record["downloads"][platform]
    return {
        "provider_source": provider_source,
        "version": version,
        "os_name": os_name,
        "arch": arch,
        "url": download["url"],
        "sha256": download["sha256"],
    }

def resolve_provider_facts(module_ctx, cached, provider_source, version, terraform_version, new_facts, generate_hashes):
    """Reuse complete facts or resolve lock hashes and platform archive metadata.

    Args:
        module_ctx: Module extension context.
        cached: Previous versioned provider facts, or None.
        provider_source: Registry namespace and provider name.
        version: Provider version.
        terraform_version: Terraform version for lock hash generation.
        new_facts: Facts receiving the hash generation tool checksum.
        generate_hashes: Function returning Terraform h1 and zh hash lists.

    Returns:
        Complete provider facts with lock hashes and platform downloads.
    """
    if provider_facts_complete(cached):
        return cached
    hashes = generate_hashes(module_ctx, provider_source, version, terraform_version, new_facts)
    hashes["downloads"] = resolve_provider_downloads(module_ctx, provider_source, version, hashes["zh"])
    return hashes

def resolve_provider_downloads(module_ctx, provider_source, version, zh_hashes):
    """Resolve platform URLs and match registry checksums to Terraform lock hashes.

    Args:
        module_ctx: Module extension context.
        provider_source: Registry namespace and provider name.
        version: Provider version.
        zh_hashes: Archive digests accepted by Terraform's provider lock.

    Returns:
        Platform identifiers mapped to archive URL and SHA256 records.
    """
    downloads = {}
    for platform in PROVIDER_PLATFORMS:
        os_name, arch = platform.split("_")
        output = "_provider_metadata_{}_{}_{}.json".format(provider_source.replace("/", "_"), version, platform)
        module_ctx.download(
            url = "https://registry.terraform.io/v1/providers/{}/{}/download/{}/{}".format(provider_source, version, os_name, arch),
            output = output,
        )
        metadata = json.decode(module_ctx.read(output))
        digest = metadata["shasum"]
        if digest not in zh_hashes:
            fail("Registry checksum for {} {} {} is absent from Terraform lock hashes".format(provider_source, version, platform))
        downloads[platform] = {"url": metadata["download_url"], "sha256": digest}
    return downloads
