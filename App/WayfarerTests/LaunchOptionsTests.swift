import Testing
@testable import Wayfarer

struct LaunchOptionsTests {
    @Test func parsesEveryArgument() {
        let o = LaunchOptions.parse(["Wayfarer", "-WFPasscode", "000000", "-WFInstallPack", "oslo-dev",
                                     "-WFAutoSim", "A-out", "5", "-WFRunSpike", "flyover"])
        #expect(o.passcode == "000000")
        #expect(o.installPack == "oslo-dev")
        #expect(o.autoSim == LaunchOptions.AutoSim(routeLeg: "A-out", speed: 5))
        #expect(o.runSpike == "flyover")
        #expect(o.problems.isEmpty)
    }

    @Test func parsesTheSimulationPlan() {
        let o = LaunchOptions.parse(["-WFAutoSim", "A-out", "5", "-WFSimLine", "alt-park", "-WFSimLeave", "3", "20"])
        #expect(o.simLine == "alt-park")
        #expect(o.simLeave == LaunchOptions.SimLeave(decisionPoint: 3, distance_m: 20))
        #expect(o.problems.isEmpty)
        let bad = LaunchOptions.parse(["-WFSimLeave", "0", "20", "-WFSimLine"])
        #expect(bad.simLeave == nil)
        #expect(bad.simLine == nil)
        #expect(bad.problems.count == 2)
    }

    @Test func parsesTheRenderer() {
        #expect(LaunchOptions.parse(["-WFRenderer", "plain"]).renderer == .plain)
        #expect(LaunchOptions.parse(["-WFRenderer", "basemap"]).renderer == .baseMap)
        #expect(LaunchOptions.parse(["-WFRenderer", "satellite", "-WFRenderImages"]).renderer == .satellite)
        #expect(LaunchOptions.parse(["-WFRenderer", "mapbox"]).renderer == .satellite)
        #expect(LaunchOptions.parse(["-WFRenderImages"]).renderImages)
        let bad = LaunchOptions.parse(["-WFRenderer", "google"])
        #expect(bad.renderer == nil)
        #expect(bad.problems.count == 1)
    }

    @Test func ignoresBadValues() {
        let o = LaunchOptions.parse(["-WFPasscode", "12345", "-WFAutoSim", "A-out", "3", "-WFInstallPack"])
        #expect(o.passcode == nil)
        #expect(o.autoSim == nil)
        #expect(o.installPack == nil)
        #expect(o.problems.count == 3)
    }

    @Test func doesNotSwallowTheNextFlag() {
        let o = LaunchOptions.parse(["-WFInstallPack", "-WFPasscode", "123456"])
        #expect(o.installPack == nil)
        #expect(o.passcode == "123456")
    }

    @Test func noArgumentsMeansNothingSet() {
        #expect(LaunchOptions.parse(["Wayfarer"]) == LaunchOptions())
    }
}

struct PasscodeStoreTests {
    let store = PasscodeStore(service: "wayfarer.tests", account: "passcode")

    @Test func setVerifyClear() throws {
        store.clear()
        #expect(!store.isSet)
        try store.set("482915")
        #expect(store.isSet)
        #expect(store.verify("482915"))
        #expect(!store.verify("482916"))
        #expect(!store.verify(""))
        store.clear()
        #expect(!store.isSet)
    }

    @Test func rejectsCodesThatAreNotSixDigits() {
        #expect(throws: PasscodeError.self) { try store.set("12a456") }
        #expect(throws: PasscodeError.self) { try store.set("1234567") }
        #expect(!PasscodeStore.isValid("１２３４５６"))
    }
}

@MainActor
struct SpikeCheckTests {
    @Test func launchNamesRoundTrip() {
        for check in SpikeCheck.allCases {
            #expect(SpikeCheck(launchName: check.launchName) == check)
            #expect(SpikeCheck(launchName: String(check.rawValue)) == check)
        }
        #expect(SpikeCheck(launchName: "nope") == nil)
    }

    @Test func logIDsAreNumbered() {
        #expect(SpikeCheck.flyover.logID == "5-flyover")
        #expect(SpikeCheck.mapboxOffline.logID == "9-mapbox")
    }
}
