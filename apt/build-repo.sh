#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Builds the LemcheNET apt repository from .deb files.
#
#   apt/build-repo.sh <dir with .deb files> <output dir>
#
# Every package of every LemcheNET product goes into one repository, so users add one source
# and one key, by installing the lemchenet-archive-keyring package that this script also builds:
#
#   pool/main/<l>/<package>/<package>_<version>_<arch>.deb
#   dists/stable/main/binary-<arch>/Packages(.gz)
#   dists/stable/{Release,Release.gpg,InRelease}
#   lemchenet-archive-keyring.deb   (the keyring package, also in the pool)
#   lemchenet-archive-keyring.gpg   (binary public key, for /usr/share/keyrings)
#   lemchenet-archive-keyring.asc   (the same key, armored)
#   lemchenet.sources               (deb822 sources file, for /etc/apt/sources.list.d)
#
# The public key is apt/lemchenet-archive-keyring.asc (or APT_PUBLIC_KEY). Set APT_SIGNING_KEY_ID
# to the matching secret key in your GnuPG keyring to sign; the script refuses a different key.
# Without APT_SIGNING_KEY_ID the repository is unsigned, which is only for a local test.
#
# Set APT_REPO_URL to change the URL that goes into lemchenet.sources.
# Needs dpkg-deb and dpkg-scanpackages (dpkg-dev), apt-ftparchive (apt-utils) and gpg.
set -euo pipefail

if [ $# -ne 2 ]; then
    echo "usage: $0 <dir with .deb files> <output dir>" >&2
    exit 2
fi

here=$(cd "$(dirname "$0")" && pwd)
debs=$(cd "$1" && pwd)
mkdir -p "$2"
out=$(cd "$2" && pwd)

suite=stable
component=main
url=${APT_REPO_URL:-https://products.lemche.net/apt}
key_asc=${APT_PUBLIC_KEY:-$here/lemchenet-archive-keyring.asc}
keyring_version=$(cat "$here/keyring/VERSION")

if [ ! -f "$key_asc" ]; then
    echo "The public key $key_asc is missing. See README.md#the-apt-repository." >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GNUPGHOME=${GNUPGHOME:-$work/gnupg}
mkdir -p -m 700 "$GNUPGHOME"

key_fpr=$(gpg --batch --with-colons --show-keys "$key_asc" | awk -F: '/^fpr:/ {print $10; exit}')
if [ -n "${APT_SIGNING_KEY_ID:-}" ]; then
    sign_fpr=$(gpg --batch --with-colons --list-secret-keys "$APT_SIGNING_KEY_ID" | awk -F: '/^fpr:/ {print $10; exit}')
    if [ "$sign_fpr" != "$key_fpr" ]; then
        echo "The signing key $sign_fpr is not the published key $key_fpr ($key_asc)." >&2
        exit 1
    fi
fi

# Architecture: all packages go into the index of every other architecture.
shopt -s nullglob
archs=$(for deb in "$debs"/*.deb; do dpkg-deb -f "$deb" Architecture; done | sort -u | grep -vx all || true)
archs=$(echo ${archs:-amd64})

# The source and the key, as files and as the lemchenet-archive-keyring package.
# Architectures keeps apt from asking for indexes the repository does not have, such as i386
# on a machine with i386 enabled for Steam or Wine.
cp "$key_asc" "$out/lemchenet-archive-keyring.asc"
gpg --batch --yes --dearmor --output "$out/lemchenet-archive-keyring.gpg" "$key_asc"
cat > "$out/lemchenet.sources" <<EOF
# LemcheNET apt repository: https://products.lemche.net/
Types: deb
URIs: $url
Suites: $suite
Components: $component
Architectures: $archs
Signed-By: /usr/share/keyrings/lemchenet-archive-keyring.gpg
EOF

pkg="$work/keyring"
install -D -m 644 "$out/lemchenet-archive-keyring.gpg" "$pkg/usr/share/keyrings/lemchenet-archive-keyring.gpg"
install -D -m 644 "$out/lemchenet.sources" "$pkg/etc/apt/sources.list.d/lemchenet.sources"
mkdir -p "$pkg/DEBIAN"
echo /etc/apt/sources.list.d/lemchenet.sources > "$pkg/DEBIAN/conffiles"
cat > "$pkg/DEBIAN/control" <<EOF
Package: lemchenet-archive-keyring
Version: $keyring_version
Architecture: all
Maintainer: LemcheNET <https://github.com/LemcheNET>
Section: misc
Priority: optional
Homepage: https://products.lemche.net/
Description: LemcheNET apt repository and its signing key
 Adds the LemcheNET apt repository (https://products.lemche.net/apt) and the key
 that signs it, so apt installs and updates the LemcheNET products: msol,
 Clauds for KDE Plasma, Microphone Indicator, git-ai and git-dco.
 .
 Key fingerprint: $key_fpr
EOF
keyring_deb="$work/lemchenet-archive-keyring_${keyring_version}_all.deb"
dpkg-deb --root-owner-group -Zxz --build "$pkg" "$keyring_deb" > /dev/null
cp "$keyring_deb" "$out/lemchenet-archive-keyring.deb"

# The pool, one folder per package.
rm -rf "$out/pool" "$out/dists"
for deb in "$debs"/*.deb "$keyring_deb"; do
    name=$(dpkg-deb -f "$deb" Package)
    dir="$out/pool/$component/${name:0:1}/$name"
    mkdir -p "$dir"
    cp -f "$deb" "$dir/"
done

cd "$out"
for arch in $archs; do
    dir="dists/$suite/$component/binary-$arch"
    mkdir -p "$dir"
    # --multiversion keeps every version in the index, so apt can also go back to an older one.
    dpkg-scanpackages --multiversion --arch "$arch" pool /dev/null 2> /dev/null > "$dir/Packages"
    gzip -9nkf "$dir/Packages"
done

apt-ftparchive \
    -o APT::FTPArchive::Release::Origin=LemcheNET \
    -o APT::FTPArchive::Release::Label=LemcheNET \
    -o APT::FTPArchive::Release::Suite="$suite" \
    -o APT::FTPArchive::Release::Codename="$suite" \
    -o APT::FTPArchive::Release::Components="$component" \
    -o APT::FTPArchive::Release::Architectures="$archs" \
    -o APT::FTPArchive::Release::Description="LemcheNET products" \
    release "dists/$suite" > "$work/Release"
mv "$work/Release" "dists/$suite/Release"

if [ -n "${APT_SIGNING_KEY_ID:-}" ]; then
    gpg --batch --yes --local-user "$APT_SIGNING_KEY_ID" --armor --detach-sign \
        --output "dists/$suite/Release.gpg" "dists/$suite/Release"
    gpg --batch --yes --local-user "$APT_SIGNING_KEY_ID" --clearsign \
        --output "dists/$suite/InRelease" "dists/$suite/Release"
    echo "Signed with $key_fpr"
else
    echo "APT_SIGNING_KEY_ID is not set: the repository is NOT signed (local test only)." >&2
fi

echo "apt repository written to $out:"
for f in dists/"$suite"/"$component"/binary-*/Packages; do
    echo "  $f: $(grep -c '^Package:' "$f") package versions"
done
