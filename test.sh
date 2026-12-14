#!/bin/zsh
set -eu
cd "$(dirname "$0")"
mkdir -p .build/cache
models=(Sources/Language.swift Sources/SyncProtocol.swift Sources/SyncModel.swift Sources/Model.swift Sources/WorkspaceModel.swift Sources/Backups.swift Sources/Planning.swift Sources/Activity.swift Sources/Workflow.swift Sources/TimeTracking.swift Sources/DashboardModel.swift Sources/Productivity.swift Sources/Find.swift Sources/Report.swift Sources/ReportPDF.swift)
if [[ "${1:-}" == --performance ]]; then
    swiftc -O -module-cache-path "$PWD/.build/cache" "${models[@]}" Tests/Performance.swift -o .build/Performance
    .build/Performance
    exit
fi
swiftc -module-cache-path "$PWD/.build/cache" Sources/Language.swift Sources/SyncProtocol.swift Scripts/ProgressCLI.swift -o .build/progressbook-cli-test
swiftc -module-cache-path "$PWD/.build/cache" "${models[@]}" Tests/SyncTests.swift Tests/ReportTests.swift Tests/BackupTests.swift Tests/ProductivityTests.swift Tests/DashboardTests.swift Tests/TimeTests.swift Tests/ModelTests.swift Tests/ActivityTests.swift Tests/WorkflowTests.swift -o .build/ModelTests
.build/ModelTests -AppleLanguages "(zh-Hans)"
.build/ModelTests -AppleLanguages "(en)"
