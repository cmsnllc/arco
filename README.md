# Arco

A spiritual successor to the Arc browser, built on [Ladybird](https://ladybird.org/). Tabs belong to a Space, not to a window, and each Space can have its own profile.

```sh
git clone --recurse-submodules --shallow-submodules https://github.com/cmsnllc/arco.git
cd arco
scripts/apply-patches.sh
scripts/build.sh
open ladybird/Build/release/bin/Ladybird.app
```

詳細は [AGENTS.md](AGENTS.md)。
