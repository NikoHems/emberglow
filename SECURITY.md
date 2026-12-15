# Security policy

## Supported versions

Security fixes go into the latest release and the `main` branch.

## Reporting a vulnerability

Please do not open a public issue for a security problem.

Report it privately through GitHub: open the repository's **Security** tab and choose **Report a vulnerability**, or go straight to
<https://github.com/NikoHems/emberglow/security/advisories/new>.

Include the Emberglow version or commit, your macOS version, and the steps that show the problem.

## What is in scope

Emberglow runs without elevated privileges, makes no network connections and stores only its own preferences. Reports are most useful when they show Emberglow doing something outside that description, such as reading data it should not, writing outside its preferences, or being used by another process to do so.
