import Foundation
import IOKit.pwr_mgt

@MainActor final class SleepAssertionService: ObservableObject {
    private var assertionID: IOPMAssertionID = 0
    @Published private(set) var isPreventingSleep = false

    func setPreventSleep(_ enabled: Bool) {
        if enabled {
            guard !isPreventingSleep else { return }
            let reason = "Pulse Prevent Sleep"
            let result = IOPMAssertionCreateWithName(kIOPMAssertionTypeNoDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), reason as CFString, &assertionID)
            isPreventingSleep = result == kIOReturnSuccess
        } else if isPreventingSleep {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
            isPreventingSleep = false
        }
    }

    deinit {
        if assertionID != 0 { IOPMAssertionRelease(assertionID) }
    }

}

typealias PowerManagementService = SleepAssertionService
