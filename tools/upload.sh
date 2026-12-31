#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Build the source package for each recipe whose debian/changelog has a version
# that the PPA does not have yet. Uploads it if LP_SIGNING_KEY is set.
# Usage: tools/upload.sh packages/24.04/<source> ...
# A new upstream version is fetched with uscan, following debian/watch.
set -euo pipefail
PPA=ppa:smech-loves-linux/smech-kde
root=$PWD
out=$root/out
# Versions already uploaded, so a second push before the next sync is a no-op.
log=${UPLOADED_LOG:-$out/uploaded.log}
mkdir -p "$out" "$(dirname "$log")"
touch "$log"

fpr=""
if [ -n "${LP_SIGNING_KEY:-}" ]; then
    export GNUPGHOME
    GNUPGHOME=$(mktemp -d)
    trap 'rm -rf "$GNUPGHOME"' EXIT
    gpg --batch --quiet --import <<<"$LP_SIGNING_KEY"
    fpr=$(gpg --list-secret-keys --with-colons | awk -F: '$1=="fpr"{print $10; exit}')
fi

upstream() { local v=${1#*:}; echo "${v%-*}"; }

failed=""
for dir in "$@"; do
    dir=${dir%/}
    [ -f "$dir/source.txt" ] || { echo "== $dir: no source.txt, skipping"; continue; }
    name=$(sed -n 's/^Source: //p' "$dir/source.txt")
    old=$(sed -n 's/^Version: //p' "$dir/source.txt")
    new=$(dpkg-parsechangelog -l "$dir/debian/changelog" -S Version)
    if [ "$old" = "$new" ] || grep -qxF "$name $new" "$log"; then
        echo "== $dir: $new is already in the PPA (add a changelog entry to rebuild)"
        continue
    fi
    echo "== $dir: $old -> $new"
    work=$(mktemp -d)
    set +e
    (
        set -e
        cd "$work"
        native=0
        case ${old#*:} in *-*) ;; *) native=1 ;; esac
        orig=-sd
        if [ $native = 1 ] && ! grep -q '^ https:' "$root/$dir/source.txt"; then
            # A new native package: debian/ is all there is.
            mkdir tree
            cp -a "$root/$dir/debian" tree/debian
        elif [ $native = 1 ] || [ "$(upstream "$old")" = "$(upstream "$new")" ]; then
            sed -n 's/^ \(https:.*\)$/\1/p' "$root/$dir/source.txt" | while read -r url; do
                file=${url##*/}
                curl -fsSL --retry 5 -o "${file//%2B/+}" "$url"
            done
            dpkg-source --no-check --skip-patches -x ./*.dsc tree
        else
            orig=-sa
            version=$(upstream "$new")
            mkdir tree
            cp -a "$root/$dir/debian" tree/debian
            # uscan only looks in the newest release folder, so if the wanted
            # version is not there, name its folder (6.6.8 or 6.24) in the watch file.
            found=0
            for folder in @ANY_VERSION@ "$version" "${version%.*}"; do
                cp "$root/$dir/debian/watch" tree/debian/watch
                sed -i "/^Source:/s|@ANY_VERSION@|$folder|" tree/debian/watch
                (cd tree && uscan --download-current-version --destdir="$work") || true
                if ls "${name}_${version}".orig.tar.* >/dev/null 2>&1; then found=1; break; fi
            done
            [ $found = 1 ] || { echo "cannot download upstream $version"; exit 1; }
            main=$(ls "${name}_${version}".orig.tar.[gxb]z* | grep -v '\.asc$' | head -1)
            tar -xf "$main" -C tree --strip-components=1
            for part in "${name}_${version}".orig-*.tar.*; do
                [ -e "$part" ] && [ "${part%.asc}" = "$part" ] || continue
                component=${part#"${name}_${version}".orig-}
                component=${component%.tar.*}
                rm -rf "tree/$component"
                mkdir "tree/$component"
                tar -xf "$part" -C "tree/$component" --strip-components=1
            done
        fi
        rm -rf tree/debian
        cp -a "$root/$dir/debian" tree/debian
        cd tree
        dpkg-buildpackage -S -d -nc -us -uc "$orig"
        cd ..
        changes=$(ls ./*_source.changes)
        lintian "$changes" || true
        if [ -n "$fpr" ]; then
            debsign --no-re-sign -k"$fpr" "$changes"
            dput "$PPA" "$changes"
            echo "$name $new" >>"$log"
        else
            echo "no LP_SIGNING_KEY: built but not uploaded"
        fi
        for f in $(sed -n '/^Files:/,$ s/^ [0-9a-f]\{32\} [0-9]* [^ ]* [^ ]* //p' "$changes") "${changes#./}"; do
            case $f in *.orig*) ;; *) cp "$f" "$out/" ;; esac
        done
    )
    rc=$?
    set -e
    if [ $rc != 0 ]; then
        failed="$failed $dir"
    fi
    rm -rf "$work"
done

[ -z "$failed" ] || { echo "FAILED:$failed"; exit 1; }
