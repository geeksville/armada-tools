#!/usr/bin/env bash
# Inside the build container (asterwake-lib.sh): build the translator as a shared library
# (upstream linux-pack.sh lib) for this tree. With it (and SPIRV-Tools' shared library) the
# packer's shader build runs one worker interpreter per core instead of one for its Python
# half. The .NET SDK is the image's pinned one (/opt/dotnet), not a second download.
set -euo pipefail
PE=${NX_PACK_ENV:-$HOME/.local/share/asterwake/packer}
[ -x "$PE/sdk/dotnet" ] || ln -s /opt/dotnet "$PE/sdk"
cd /w/src
NX_PACK_ENV="$PE" linux/tools/linux-pack.sh lib
