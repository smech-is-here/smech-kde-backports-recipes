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
  GitHub calls a webhook service (`hook/`), which builds the source package, runs lintian and uploads it at once.
  Launchpad then rebuilds it. GitHub Actions builds the same push as a check; a manual run there also uploads.

A new upstream version works the same way: its tarball is fetched with `uscan`, following `debian/watch`.

## Turning on uploads

Uploads need a key used for nothing else, added to the Launchpad account that owns the PPA:
on the webhook server as `key/lp.asc`, and optionally as the Actions secret `LP_SIGNING_KEY`.
It must have no passphrase. Without it, both only build.

Anyone holding that key can upload to every PPA of that account. Revoke it on Launchpad if in doubt.
