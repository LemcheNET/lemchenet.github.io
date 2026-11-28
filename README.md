# products.lemche.net

The Lemche.NET products site, served by GitHub Pages at <https://products.lemche.net>.

- `site/` is the website; it is deployed by `.github/workflows/pages.yml` on every
  push to `main`.
- `apt/` builds the LemcheNET apt repository, served at <https://products.lemche.net/apt>
  (see below).
- Project sites of other Lemche.NET repositories appear under this address too,
  for example <https://products.lemche.net/msol/>.
- `main` is protected: changes go in through pull requests.

## The apt repository

One signed apt repository holds the `.deb` of every packaged product, so users add one
source and one key, with the `lemchenet-archive-keyring` package:

```bash
curl -fsSLo /tmp/lemchenet-archive-keyring.deb https://products.lemche.net/apt/lemchenet-archive-keyring.deb
sudo apt install /tmp/lemchenet-archive-keyring.deb
sudo apt update
```

The repository is signed with the key
`421F 29A6 EE6F EFAE CF33  830D AE48 48F6 C2CB 503A` ("LemcheNET apt repository",
expires 2031-11-27), published in `apt/lemchenet-archive-keyring.asc`.

How it is built:

- `apt/products.conf` lists the product repositories, the release asset to take from
  each, and how many releases to keep.
- The Pages workflow downloads those `.deb` files from the GitHub releases, and
  `apt/build-repo.sh` builds the repository from them, together with the
  `lemchenet-archive-keyring` package (its version is in `apt/keyring/VERSION`; raise it
  when the key or the source changes). The workflow then installs the keyring package on
  the runner, runs `apt update` against the new repository and fails on any warning, and
  deploys it with the site.
- A product's release workflow starts the build with a `repository_dispatch` of type
  `apt-release`, so a release reaches apt within minutes. A nightly run catches a
  dispatch that failed.

To add a product: add a line to `apt/products.conf`, and give the product's release
workflow the dispatch step of `LemcheNET/msol` (`Add the release to the LemcheNET apt
repository`).

### Setup

1. Make the signing key (once, on a trusted machine), without a passphrase, since CI uses it:

   ```bash
   export GNUPGHOME=$(mktemp -d)
   gpg --batch --passphrase '' --quick-gen-key 'LemcheNET apt repository' ed25519 sign 5y
   gpg --armor --export > apt/lemchenet-archive-keyring.asc
   gpg --armor --export-secret-keys | gh secret set APT_SIGNING_KEY --repo LemcheNET/lemchenet.github.io
   gpg --fingerprint
   ```

   Commit `apt/lemchenet-archive-keyring.asc`. The build refuses a signing key that is not
   this one. Keep an offline copy of the secret key, then remove `$GNUPGHOME`.

2. Make a fine-grained personal access token with **Contents: read and write** on
   `LemcheNET/lemchenet.github.io` only, and store it as the organization secret
   `LEMCHENET_APT_DISPATCH_TOKEN`, available to the product repositories. Without it,
   releases still reach apt at the nightly run.
