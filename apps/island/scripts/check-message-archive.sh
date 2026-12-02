#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
sources="$root/Sources/IslandShell/Feishu"
build="$root/.build/message-archive-check"
mkdir -p "$build"
sdk="${ISLAND_SDK:-$(xcrun --sdk macosx --show-sdk-path)}"

# Compile the original build118 writer alongside today's writer, each with its real schema.
# Renaming only types allows identical fixtures, filesystem, toolchain and process.
baseline=b9a9bf63254e6779c9da4335877cbd8b96427a98
git -C "$root" show "$baseline:apps/island/Sources/IslandShell/Feishu/MessageArchive.swift" |
    sed -e 's/MessageArchive/LegacyMessageArchive/g' -e 's/MessageRetention/LegacyMessageRetention/g' > "$build/LegacyMessageArchive.swift"

# Include the production, account-independent parsers needed by FeishuMessage,
# without linking or initializing the account reader, network transports, or application.
{
    echo 'import Foundation'
    sed -n '/^func accountMessageDate(/,$p' "$sources/AccountReader.swift"
    sed -n '/^func validFeishuImageKey(/,/^enum FeishuImageResources {/p' "$sources/FeishuImageResources.swift" |
        sed '/^enum FeishuImageResources {/d'
} > "$build/MessageParsers.swift"

cp "$sources/FeishuMessage.swift" "$sources/MessageArchive.swift" "$build/"
swiftc -O -sdk "$sdk" "$build/FeishuMessage.swift" "$build/MessageArchive.swift" \
    "$build/MessageParsers.swift" "$build/LegacyMessageArchive.swift" "$root/Tests/MessageArchiveChecks/main.swift" -o "$build/check"
"$build/check" "$@"
