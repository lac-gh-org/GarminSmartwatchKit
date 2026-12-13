import ConnectIQ
import Foundation
import Testing

@testable import GarminSmartwatchKit

@Suite("Garmin command app") struct GarminCommandAppTests {
    private func settings(_ watchface: GarminWatchface, commands: Bool, isWatchfaceDataEnabled: Bool = true) -> GarminWatchSettings {
        var settings = GarminWatchSettings()
        settings.watchface = watchface
        settings.isCommandControlEnabled = commands
        settings.isWatchfaceDataEnabled = isWatchfaceDataEnabled
        return settings
    }

    @Test(
        "The watchface decides the command app; commands on pick WatchControls next to any other watchface",
        arguments: [
            (GarminWatchface.complication, true, GarminCommandApp.complication),
            (.complication, false, .complication),
            (.trio, true, .watchControls),
            (.swissalpine, true, .watchControls),
            (.trio, false, .none),
            (.swissalpine, false, .none)
        ]
    ) func fromSettings(watchface: GarminWatchface, commands: Bool, expected: GarminCommandApp) {
        #expect(GarminCommandApp(settings(watchface, commands: commands)) == expected)
        // With Send to Watchface off Complication isn't registered, so it isn't the command app.
        let withoutWatchfaceData: GarminCommandApp = watchface == .complication
            ? (commands ? .watchControls : .none) : expected
        #expect(GarminCommandApp(settings(watchface, commands: commands, isWatchfaceDataEnabled: false)) == withoutWatchfaceData)
    }

    @Test("Each command app has its app UUID; none has no UUID") func appUUIDs() {
        #expect(GarminCommandApp.complication.appUUID == GarminWatchface.complication.watchfaceUUID)
        #expect(GarminCommandApp.watchControls.appUUID == GarminWatchControls.appUUID)
        #expect(GarminCommandApp.none.appUUID == nil)
        #expect(GarminWatchControls.appUUID == UUID(uuidString: "d504737e-8315-48d4-b07e-4c421ffb6f54"))
        #expect(GarminCommandApp.appUUIDs == [GarminWatchface.complication.watchfaceUUID!, GarminWatchControls.appUUID!])
    }

    @Test("The owner the watch reads is the raw value") func rawValues() {
        #expect(GarminCommandApp.complication.rawValue == "complication")
        #expect(GarminCommandApp.watchControls.rawValue == "watchControls")
        #expect(GarminCommandApp.none.rawValue == "none")
        #expect(GarminCommandApp.watchControls.displayName == "Trio-WatchControls")
        #expect(GarminCommandApp.complication.displayName == GarminWatchface.complication.displayName)
    }
}

// MARK: - Command watch

/// Which of the chosen watches the manager lets send commands.
@MainActor @Suite("Garmin command watch in the manager") struct GarminCommandWatchTests {
    private let manager = GarminSmartwatchManager()
    private let spy = SpyConnectIQClient()
    private let deviceA = IQDevice(id: UUID(), modelName: "fenix 9 Pro", friendlyName: "A")!
    private let deviceB = IQDevice(id: UUID(), modelName: "Enduro 3", friendlyName: "B")!

    init() {
        manager.connectIQClient = spy
    }

    private var commandWatchID: UUID? { manager.settings.commandWatchID }

    @Test("Turning commands on with one watch chosen picks it") func singleWatch() {
        manager.updateDeviceList([deviceA])
        #expect(commandWatchID == nil)

        manager.settings.isCommandControlEnabled = true
        #expect(commandWatchID == deviceA.uuid)
    }

    @Test("Turning commands on with several watches picks none; the user's pick stays") func severalWatches() {
        manager.updateDeviceList([deviceA, deviceB])
        manager.settings.isCommandControlEnabled = true
        #expect(commandWatchID == nil)

        manager.settings.commandWatchID = deviceB.uuid
        #expect(commandWatchID == deviceB.uuid)
        manager.settings.isCommandControlEnabled = false
        manager.settings.isCommandControlEnabled = true
        #expect(commandWatchID == deviceB.uuid)
    }

    @Test("Adding a watch never moves the command watch") func addingWatch() {
        manager.updateDeviceList([deviceA])
        manager.settings.isCommandControlEnabled = true

        manager.updateDeviceList([deviceB, deviceA])
        #expect(commandWatchID == deviceA.uuid)
        manager.updateDeviceList([deviceA])
        #expect(commandWatchID == deviceA.uuid, "Removing another watch leaves it")
    }

    @Test("Removing the command watch clears it, and the one left doesn't take over") func removingCommandWatch() {
        manager.updateDeviceList([deviceA])
        manager.settings.isCommandControlEnabled = true
        manager.updateDeviceList([deviceA, deviceB])

        manager.updateDeviceList([deviceB])
        #expect(commandWatchID == nil)
        #expect(manager.settings.isCommandControlEnabled)
        manager.settings.watchface = .swissalpine
        #expect(commandWatchID == nil, "Nor with the next settings change")

        manager.updateDeviceList([deviceA, deviceB])
        #expect(commandWatchID == nil, "Nor is it picked again when it is back")
    }

    @Test("Replacing the watches in one go, or over an empty list, never moves commands", arguments: [false, true])
    func replacingWatch(overEmptyList: Bool) {
        manager.updateDeviceList([deviceA])
        manager.settings.isCommandControlEnabled = true

        if overEmptyList { manager.updateDeviceList([]) }
        manager.updateDeviceList([deviceB])
        #expect(commandWatchID == nil)
    }

    @Test("A watch that isn't chosen can't be the command watch") func unknownWatch() {
        manager.updateDeviceList([deviceA, deviceB])
        manager.settings.isCommandControlEnabled = true
        manager.settings.commandWatchID = UUID()
        #expect(commandWatchID == nil)
    }

    @Test("The command watch survives a relaunch; commands saved as on without one leave it unpicked", arguments: [false, true])
    func relaunch(isPicked: Bool) throws {
        manager.updateDeviceList([deviceA])
        manager.settings.isCommandControlEnabled = true
        if !isPicked { manager.settings.commandWatchID = nil }

        let relaunched = try #require(GarminSmartwatchManager(rawState: manager.rawState))
        #expect(relaunched.settings.isCommandControlEnabled)
        #expect(relaunched.settings.commandWatchID == (isPicked ? deviceA.uuid : nil))
    }
}
