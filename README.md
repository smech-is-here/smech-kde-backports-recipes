# smech-kde-backports-recipes

Packaging for [ppa:smech-loves-linux/smech-kde](https://launchpad.net/~smech-loves-linux/+archive/ubuntu/smech-kde):
KDE Plasma 6.6 and what it needs, backported to Ubuntu 24.04.

```
packages/24.04/<source package>/
    debian/       the packaging
    source.txt    version in the PPA and where its source files are
```

Each package keeps its own license; see its `debian/copyright`.

## Syncing

- **PPA to here:** a workflow runs every six hours and updates packages whose PPA version changed.
- **Here to the PPA:** edit `debian/`, add a changelog entry with a new version, and push to `main`.
  The workflow builds the source package, runs lintian and uploads it, and Launchpad rebuilds it.

A new upstream release also needs new tarball URLs in `source.txt`.

## Turning on uploads

Without a key the workflow only builds, and attaches the unsigned source package to the run.
To upload, the repository owner:

1. Creates a key used for nothing else.
2. Adds its public half to the Launchpad account that owns the PPA.
3. Saves the private half as the Actions secret `LP_SIGNING_KEY`. It must have no passphrase.

Anyone holding that key can upload to every PPA of that account. Revoke it on Launchpad if in doubt.
