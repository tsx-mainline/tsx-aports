# Sourced by the tests that walk the recipes. The caller sets REPO.
# FAMILIES: each top folder that holds a recipe (<family>/<package>/APKBUILD),
# common included. A folder that looks like a family but has no recipe gets a
# NOTE line, so the gap shows in the log.
FAMILIES=$(cd "$REPO" && for f in */*/APKBUILD; do [ -f "$f" ] && echo "${f%%/*}"; done | LC_ALL=C sort -u | tr '\n' ' ')
for f in "$REPO"/*/; do
	f=$(basename "$f")
	case $f in keep|packages|repo|scripts|work) continue;; esac
	case " $FAMILIES " in *" $f "*) ;; *) echo "  NOTE: the folder $f has no recipe on this branch, so no recipe check runs for it";; esac
done
