import SwiftUI

@main
enum Main {
    @MainActor static func main() {
        #if DEBUG
        if Snapshots.requested {
            Snapshots.run {
                if CommandLine.arguments.contains("-walk") { return [CustomerWalk.screen()] }
                return SnapshotScreens.all
            }
        }
        if Headless.isRequested { Headless.run() }
        #endif
        PocketdMacApp.main()
    }
}
