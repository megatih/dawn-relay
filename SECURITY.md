# Security

Please report a potential vulnerability through [GitHub's private reporting form](https://github.com/megatih/dawn-relay/security/advisories/new). Include the version or commit, macOS version, steps to reproduce and potential impact. Remove personal details, saved games and credentials from attachments.

Keep sensitive details out of public issues. If the form is unavailable, open a general issue asking the maintainer for a private reporting channel without describing the vulnerability.

For release downloads, check the ZIP against the accompanying SHA-256 manifest. The 4.3.0 and 4.4.0 apps use local ad hoc signatures and have no Apple notarization. The checksum verifies a file against the published manifest. It does not establish the publisher's identity. See [Apple's guidance](https://support.apple.com/en-us/102445) and the [source build instructions](docs/development.md).
