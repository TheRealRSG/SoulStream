import Testing
@testable import SoulStream

@MainActor struct NavigationTabsTests {
    @Test func bothIntegrationsFitOnTheDefaultBar() {
        let tabs = NavigationTabs(preference: "", lidarr: true, aurral: true)
        #expect(tabs.visible == [.home, .library, .requests, .aurral, .search])
        #expect(NavigationTabs(preference: "", lidarr: true, aurral: true, compact: false).visible == MainTab.allCases)
        #expect(NavigationTabs(preference: "", lidarr: false, aurral: false).visible == [.home, .discover, .library, .search])
        #expect(NavigationTabs(preference: "", lidarr: false, aurral: false, soulSync: true).visible == [.home, .discover, .library, .requests, .search])
        #expect(NavigationTabs(preference: "lidarr,search", lidarr: true, aurral: false).visible == [.requests, .search])
    }

    @Test func choicesSurviveRelaunchAndTemporarilyUnavailableServices() {
        let tabs = NavigationTabs(preference: "lidarr,aurral,search", lidarr: true, aurral: false)
        #expect(tabs.visible == [.requests, .search])
        let updated = tabs.setting(.library, visible: true)
        #expect(NavigationTabs(preference: updated, lidarr: true, aurral: true).visible == [.library, .requests, .aurral, .search])
    }

    @Test func lastTabAndUnavailableSelectionAlwaysLeaveAReachableRoot() {
        let tabs = NavigationTabs(preference: "aurral", lidarr: false, aurral: true)
        #expect(tabs.setting(.aurral, visible: false) == "aurral")
        #expect(NavigationTabs(preference: "aurral", lidarr: false, aurral: false).visible == [.home])
    }
}
