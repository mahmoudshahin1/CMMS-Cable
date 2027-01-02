#!/usr/bin/env bash
# Makes the zip for the Claude Code on the factory server out of the committed state:
#   deploy/windows/package/make-package.sh <out.zip> [commit]
# In it: CLAUDE.md (what to do), prepare.ps1, update.ps1 and project/ (what the build and the update need).
# Left out: the list of people and the scripts that make accounts, what wipes the factory's data, old app and test files, documents.
set -euo pipefail
out="$(realpath -m "$1")"; commit="${2:-HEAD}"; repo="$(git rev-parse --show-toplevel)"; cd "$repo"
[ ! -e "$out" ] || { echo "$out is there already" >&2; exit 1; }
work="$(mktemp -d)"; trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/pkg/project"
git archive "$commit" -- deploy mobile supabase web \
  ':(exclude)web/public/downloads' ':(exclude)supabase/legacy' ':(exclude)supabase/proposals' ':(exclude)supabase/seed_demo.sql' ':(exclude)supabase/apply_complete_schema.sql' ':(exclude)supabase/fix_technicians_and_rls.sql' ':(exclude)supabase/PRODUCTION_BASELINE.md' \
  ':(exclude)deploy/factory/launch-users.json' ':(exclude)deploy/factory/build_people.py' ':(exclude)deploy/factory/seed-launch-users.sh' ':(exclude)deploy/factory/seed-dept-supervisors.sh' ':(exclude)deploy/factory/demo_data.py' \
  ':(exclude)deploy/factory/reset-for-launch.sh' ':(exclude)deploy/factory/tests' ':(exclude)deploy/factory/cleanup-e2e.sh' ':(exclude,glob)deploy/volumes/storage.*/**' ':(exclude)deploy/telecom' ':(exclude)deploy/windows/start-fresh.ps1' ':(exclude)deploy/windows/start-fresh.sql' ':(exclude)deploy/windows/undo-start-fresh.sql' \
  ':(exclude)deploy/windows/tests' ':(exclude)deploy/windows/package' ':(exclude)mobile/ios' ':(exclude)mobile/macos' ':(exclude)mobile/linux' ':(exclude)mobile/windows' | tar -x -C "$work/pkg/project"
for f in prepare.ps1 update.ps1 package/CLAUDE.md package/اقرأني-الأول.txt; do git show "$commit:deploy/windows/$f" > "$work/pkg/$(basename "$f")"; done
git rev-parse "$commit" > "$work/pkg/VERSION.txt"
# Nothing that belongs to somebody, and no key.
bad="$(cd "$work/pkg" && find . -type f \( -name '.env' -o -name '*.jks' -o -name '*.keystore' -o -name 'key.properties' -o -name '*.apk' -o -name '*launch-users*' -o -name '*.pfx' -o -name '*.p12' -o -name 'accounts.json' \) )"
[ -z "$bad" ] || { echo "not for the package: $bad" >&2; exit 1; }
(cd "$work" && mv pkg cmms-update; [ "$(find cmms-update | awk '{ print length }' | sort -n | tail -n1)" -le 160 ] || { echo 'a path is too long for Windows' >&2; exit 1; }
 python3 -I - "$out" <<'PY'
import os, sys, zipfile
with zipfile.ZipFile(sys.argv[1], 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for d, _, names in sorted(os.walk('cmms-update')):
        for n in sorted(names): z.write(os.path.join(d, n))
PY
)
echo "$out"
