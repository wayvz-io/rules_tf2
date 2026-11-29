"""Tests for provider archive facts."""

load("@bazel_skylib//lib:unittest.bzl", "asserts", "unittest")
load("//tf2/providers/download:provider_facts.bzl", "PROVIDER_PLATFORMS", "provider_download_attributes", "provider_facts_complete", "resolve_provider_downloads", "resolve_provider_facts")

def _metadata_download(url, output):
    if not output.endswith(".json"):
        fail("Expected a registry metadata file")
    if not url.startswith("https://registry.terraform.io/v1/providers/cloudflare/cloudflare/5.28.1/download/"):
        fail("Unexpected registry URL: " + url)

def _metadata_read(output):
    platform = output.removesuffix(".json").split("_")[-2:]
    return json.encode({
        "shasum": "a" * 64,
        "download_url": "https://example.com/{}.zip".format("_".join(platform)),
    })

def _unexpected_generation(_module_ctx, _provider_source, _version, _terraform_version, _new_facts):
    fail("Complete facts must not run Terraform or resolve registry metadata")

def _facts_test_impl(ctx):
    env = unittest.begin(ctx)
    downloads = resolve_provider_downloads(
        struct(download = _metadata_download, read = _metadata_read),
        "cloudflare/cloudflare",
        "5.28.1",
        ["a" * 64],
    )
    record = {"h1": ["lock-hash"], "zh": ["a" * 64], "downloads": downloads}
    asserts.true(env, provider_facts_complete(record))
    asserts.equals(env, record, resolve_provider_facts(
        struct(),
        record,
        "cloudflare/cloudflare",
        "5.28.1",
        "1.14.2",
        {},
        _unexpected_generation,
    ))
    for platform in PROVIDER_PLATFORMS:
        asserts.equals(env, {"url": "https://example.com/{}.zip".format(platform), "sha256": "a" * 64}, downloads[platform])
        attrs = provider_download_attributes("cloudflare/cloudflare", "5.28.1", platform, record)
        asserts.equals(env, downloads[platform]["url"], attrs["url"])
        asserts.equals(env, downloads[platform]["sha256"], attrs["sha256"])
        asserts.equals(env, platform, attrs["os_name"] + "_" + attrs["arch"])
    asserts.false(env, provider_facts_complete({"h1": ["lock-hash"], "zh": ["a" * 64]}))
    asserts.false(env, provider_facts_complete(["h1:lock-hash", "zh:" + "a" * 64]))
    downloads["linux_arm64"] = {"url": "https://example.com/wrong.zip", "sha256": "b" * 64}
    asserts.false(env, provider_facts_complete(record))
    return unittest.end(env)

provider_facts_test = unittest.make(_facts_test_impl)
