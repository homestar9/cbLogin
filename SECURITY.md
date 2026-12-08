# Security policy

cbLogin handles authentication, so security reports get priority.

## Report a vulnerability

Please do not open a public issue for a security problem.

Report it privately through GitHub: open the repository's **Security** tab and
choose **Report a vulnerability**
(<https://github.com/homestar9/cbLogin/security/advisories/new>).

Include the version you tested, the steps to reproduce the problem, and what
an attacker could do with it. You should get a first reply within 7 days.

## Supported versions

| Version | Supported |
| --- | --- |
| 4.x | Yes |
| Older | No |

## Scope

Some protections are deliberately left to the host application or to the
separate OriginGuard module, such as cross-origin checks, `_method` spoofing
protection and a Content-Security-Policy. The README explains each one. A
report that one of these is missing in cbLogin itself is not a vulnerability,
but a report that cbLogin breaks them when a host has set them up is.
