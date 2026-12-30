#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Build the source package for each recipe whose debian/changelog has a version
# that the PPA does not have yet. Uploads it if LP_SIGNING_KEY is set.
# Usage: tools/upload.sh packages/24.04/<source> ...
set -euo pipefail
PPA=ppa:smech-loves-linux/smech-kde
root=$PWD
out=$root/out
mkdir -p "$out"

fpr=""
if [ -n "${LP_SIGNING_KEY:-}" ]; then
    export GNUPGHOME
    GNUPGHOME=$(mktemp -d)
    trap 'rm -rf "$GNUPGHOME"' EXIT
    gpg --batch --quiet --import <<<"$LP_SIGNING_KEY"
    fpr=$(gpg --list-secret-keys --with-colons | awk -F: '$1=="fpr"{print $10; exit}')
fi

failed=""
for dir in "$@"; do
    dir=${dir%/}
    [ -f "$dir/source.txt" ] || { echo "== $dir: no source.txt, skipping"; continue; }
    old=$(sed -n 's/^Version: //p' "$dir/source.txt")
    new=$(dpkg-parsechangelog -l "$dir/debian/changelog" -S Version)
    if [ "$old" = "$new" ]; then
        echo "== $dir: $new is already in the PPA (add a changelog entry to rebuild)"
        continue
    fi
    echo "== $dir: $old -> $new"
    work=$(mktemp -d)
    if ! (
        cd "$work"
        sed -n 's/^ \(https:.*\)$/\1/p' "$root/$dir/source.txt" | while read -r url; do
            file=${url##*/}
            curl -fsSL --retry 5 -o "${file//%2B/+}" "$url"
        done
        dpkg-source --no-check --skip-patches -x ./*.dsc tree
        rm -rf tree/debian
        cp -a "$root/$dir/debian" tree/debian
        upstream() { local v=${1#*:}; echo "${v%-*}"; }
        # The PPA already has the original tarball unless the upstream version changed.
        orig=-sd
        [ "$(upstream "$old")" = "$(upstream "$new")" ] || orig=-sa
        cd tree
        dpkg-buildpackage -S -d -nc -us -uc "$orig"
        cd ..
        changes=$(ls ./*_source.changes)
        lintian "$changes" || true
        if [ -n "$fpr" ]; then
            debsign --no-re-sign -k"$fpr" "$changes"
            dput "$PPA" "$changes"
        else
            echo "no LP_SIGNING_KEY: built but not uploaded"
        fi
        for f in $(sed -n '/^Files:/,$ s/^ [0-9a-f]\{32\} [0-9]* [^ ]* [^ ]* //p' "$changes") "${changes#./}"; do
            case $f in *.orig*) ;; *) cp "$f" "$out/" ;; esac
        done
    ); then
        failed="$failed $dir"
    fi
    rm -rf "$work"
done

[ -z "$failed" ] || { echo "FAILED:$failed"; exit 1; }
