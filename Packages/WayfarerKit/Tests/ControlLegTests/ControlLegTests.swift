import Foundation
import Testing
@testable import ControlLeg
import StudyLog

struct ControlLegTests {
    @Test func navigationLinkMatchesTheSpec() {
        let url = ControlLeg.navigationURL(lat: 59.909404, lon: 10.742922)
        #expect(url.absoluteString == "https://www.google.com/maps/dir/?api=1&destination=59.909404,10.742922&travelmode=walking&dir_action=navigate")
    }

    @Test func handOffIsLogged() {
        let url = ControlLeg.navigationURL(lat: 1, lon: 2)
        #expect(ControlLeg.handOff(url: url, opened: false) == .gmapsOpen(url: url.absoluteString, ok: false))
    }
}
