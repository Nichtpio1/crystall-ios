#!/usr/bin/env bash
# Runs before every release: stops it when the repository holds something that must not be published.
# Checks the tracked files only (what is public and what the app is built from).
set -u
fail=0
problem() { echo "::error::Release blocked: $1"; fail=1; }

files=$(git ls-files)

# Logs, crash reports and game folders (they can hold account names, paths and tokens)
bad=$(echo "$files" | grep -iE '(^|/)logs/|\.log$|latestlog|crash-reports/|(^|/)saves/|launcher_accounts|accounts\.json' || true)
[ -n "$bad" ] && problem "log or account files are tracked: $(echo $bad | head -c 300)"

# Signing material and secrets files
bad=$(echo "$files" | grep -iE '\.(p12|pfx|mobileprovision|pem|key|keystore|jks)$|(^|/)\.env(\.|$)|credentials' || true)
[ -n "$bad" ] && problem "signing or secret files are tracked: $(echo $bad | head -c 300)"

# Mod jars do not belong in the app or the repository (only Crystall's own mcef and Metal mods and the libraries)
bad=$(echo "$files" | grep -iE '\.jar(\.disabled)?$' | grep -viE '^JavaApp/libs/|^Natives/resources/mcef/mcef-modern-crystall-ios\.jar$|^Natives/resources/metal/(crystall-metal(-agent|-1\.21\.(8|10))?|crystall-bench(-1\.21\.(8|10))?)\.jar$|^Natives/resources/mod/crystall-[0-9.]+\.jar$|^mods/crystall-mcef/libs/jcef-api\.jar$' || true)
[ -n "$bad" ] && problem "unexpected jar files: $(echo $bad | head -c 300)"
bad=$(echo "$files" | grep -iE 'anubis[^/]*\.(jar|zip)' || true)
[ -n "$bad" ] && problem "Anubis files are tracked: $bad"

# Keys and tokens written into text files
if git grep -n -I -E 'ghp_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----|xox[abp]-[A-Za-z0-9-]{20,}|sk-[A-Za-z0-9]{32,}' -- . ':!scripts/release_safety_check.sh' >/dev/null; then
    problem "something that looks like a key or token is in the code: $(git grep -l -I -E 'ghp_[A-Za-z0-9]{30,}|github_pat_|AKIA[0-9A-Z]{16}|PRIVATE KEY-----|xox[abp]-|sk-[A-Za-z0-9]{32,}' -- . ':!scripts/release_safety_check.sh' | head -5 | tr '\n' ' ')"
fi

# Microsoft / Minecraft access tokens pasted into files
if git grep -n -I -E '"accessToken"\s*:\s*"[A-Za-z0-9._-]{40,}"|eyJ[A-Za-z0-9_-]{20,}\.eyJ[A-Za-z0-9_-]{20,}\.' -- . ':!scripts/release_safety_check.sh' >/dev/null; then
    problem "an account access token is in the code"
fi

# A Localizable.strings line iOS cannot read drops the whole language (every label shows its key)
bad=$(python3 scripts/check_strings.py Natives/resources/*.lproj/Localizable.strings 2>&1) || problem "a Localizable.strings line is broken: $(echo "$bad" | head -c 300)"

[ $fail -eq 0 ] && echo "Release safety check passed"
exit $fail
