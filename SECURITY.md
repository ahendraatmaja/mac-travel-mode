# Security

Travel Mode runs one command as administrator, `pmset -a disablesleep 1` or `0`, through the
standard macOS password dialog. Everything else runs as you. The app goes online only when you click
**Check for Updates** (one request to `api.github.com`).

If you save a hotspot, its Wi-Fi password is kept in your login keychain, in an item only the
bundled `hotspot` helper may read. The password reaches the helper on standard input and goes from
there to macOS's Wi-Fi framework. It is never a command-line argument and is never written to a
file or a log. The helper is built with the hardened runtime, so other programs can't load code
into it. See "How joining works" in the README.

## Reporting a problem

Please report security issues privately: on this repository's **Security** tab, choose
**Report a vulnerability**. Don't open a public issue for them. You'll get an answer within a week.

## Checking a download

Each release lists the SHA-256 of its disk image. Compare it with:

```bash
shasum -a 256 ~/Downloads/Travel-Mode-<version>.dmg
```
