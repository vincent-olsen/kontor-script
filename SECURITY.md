# Security policy

## Reporting a vulnerability

Report it privately through [GitHub's private vulnerability reporting](https://github.com/vincent-olsen/kontor-script/security/advisories/new) (the repository's Security tab, then "Report a vulnerability"). Please don't open a public issue for it.

Include:

- what an attacker can do, and what they need first (e.g. a crafted profile, a web page with a crafted title, a position between you and GitHub)
- the steps or a profile that reproduce it
- your macOS version and `kontor version`

Reports get an answer as soon as possible. When a fix is released, the release notes credit you, unless you'd rather not be named.

## Supported versions

Security fixes go into `main` and the next release. Only the latest release is supported.

## Scope

kontor runs with the Accessibility and Automation permissions of your terminal app, and the installer is meant to be piped into `bash`. Hence, these matter most:

- **`install.sh`:** anything that makes it install or run something other than the `kontor` it downloaded from this repository, write anywhere but the install directory, `~/.config/kontor` and your shell startup file, or skip the `KONTOR_SHA256` check.
- **`kontor`:** a profile, window title or app name that gets code run through AppleScript, JavaScript for Automation or the shell. Profiles are plain JSON in `~/.config/kontor`, and window titles come from whatever is open, e.g. the title of a web page.
- **The release workflow:** anything that lets someone other than the maintainer publish a release or change its files.

Out of scope:

- Anything that needs someone who can already run commands as you. They don't need kontor for that.
- Windows that end up in the wrong place. That's a bug: open an [issue](https://github.com/vincent-olsen/kontor-script/issues).

## Verifying what you install

Each release lists the SHA-256 checksum of `kontor` and an install command that refuses anything else. See [Install a fixed release](README.md#install-a-fixed-release).
