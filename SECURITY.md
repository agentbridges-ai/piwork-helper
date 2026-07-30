# Security model

Piwork Helper is a user-level, headless macOS application. It is not an Agent
runtime and does not expose a general automation language.

- The Unix socket is private to the current user.
- Only files below `~/.piwork/helper/staging/` are accepted.
- Piwork creates operation directories as `0700` and files as `0600`.
- Browser and Agent clients see logical paths and operation ids, never managed
  host paths.
- Each operation is a fixed typed capability.
- Native editing uses a managed copy and explicit reclaim. Piwork compares the
  original and current SHA-256 digests before writing back.
- Release archives are checksum-verified, code-signature-verified, and tagged
  distribution builds fail closed unless Developer ID signing and notarization
  are configured.

The helper deliberately excludes arbitrary shell commands, AppleScript,
Accessibility control, background clipboard monitoring, and unrestricted file
enumeration.

Please report vulnerabilities privately to the repository maintainers rather
than opening a public issue.
