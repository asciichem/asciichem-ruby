# Security Policy

## Reporting a vulnerability

Please report suspected security vulnerabilities **privately** through
GitHub's private vulnerability reporting:

https://github.com/asciichem/asciichem-ruby/security/advisories/new

Do not open a public issue for a security problem. We aim to acknowledge
reports within a few business days and to ship a fix (or a documented
mitigation) in a patch release once the impact is confirmed.

## Supported versions

Security fixes are released as patch versions of the current line (the
latest `asciichem` gem on RubyGems). Older releases do not receive
backports.

## Scope

In scope: the `asciichem` gem (parser, formatters, CML/XML handling, the
CLI), its release pipeline, and the GitHub Actions workflows in this
repository.

Out of scope: vulnerabilities in third-party dependencies — report those
to the upstream project (a dependency issue that affects asciichem is
still welcome here). A malformed input that only raises
`AsciiChem::ParseError` is not a security issue.
