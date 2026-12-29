import ConnectIQ
import Foundation
import LoopKit
import Testing

@testable import GarminSmartwatchKit

/// Waits for what the manager sends from its tasks; a busy test runner can take seconds.
/// The `#expect` after it reports a timeout.
@MainActor private func waitUntil(timeout: TimeInterval = 5, _ condition: () -> Bool) async {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition(), Date() < deadline {
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
}

@Suite("Garmin command app") struct GarminCommandAppTests {
    private func settings(_ watchApp: GarminWatchApp?, commands: Bool = true) -> GarminWatchSettings {
        var settings = GarminWatchSettings()
        if let watchApp { settings.watchApp = watchApp }
        settings.isWatchAppEnabled = watchApp != nil
        settings.isCommandControlEnabled = commands
        return settings
    }

    @Test("The command app is the chosen watch app, whatever the watchface and with commands on or off; with none there is none",
          arguments: [GarminWatchApp.complication, .watchControls])
    func fromSettings(watchApp: GarminWatchApp) {
        for commands in [true, false] {
            for watchface in GarminWatchface.allCases {
                for isWatchfaceDataEnabled in [true, false] {
                    func with(_ app: GarminWatchApp?) -> GarminWatchSettings {
                        var settings = settings(app, commands: commands)
                        settings.watchface = watchface
                        settings.isWatchfaceDataEnabled = isWatchfaceDataEnabled
                        return settings
                    }
                    #expect(GarminCommandApp(with(watchApp)).appUUID == watchApp.appUUID)
                    #expect(GarminCommandApp(with(nil)) == .none)
                }
            }
        }
    }

    @Test("Every watch app has a command app of the same raw value") func everyWatchApp() {
        for watchApp in GarminWatchApp.allCases {
            #expect(GarminCommandApp(rawValue: watchApp.rawValue)?.appUUID == watchApp.appUUID)
        }
    }

    @Test("Each command app has its app UUID; none has no UUID") func appUUIDs() {
        #expect(GarminCommandApp.complication.appUUID == GarminWatchApp.complication.appUUID)
        #expect(GarminCommandApp.watchControls.appUUID == UUID(uuidString: "d504737e-8315-48d4-b07e-4c421ffb6f54"))
        #expect(GarminCommandApp.none.appUUID == nil)
        #expect(GarminCommandApp.trioApp.appUUID == UUID(uuidString: "fbab5ed8-4aa6-4f53-8fb5-732660aa2e34"))
        #expect(GarminCommandApp.loopApp.appUUID == UUID(uuidString: "9004da04-2458-4440-820d-cb3b073160a0"))
        #expect(GarminCommandApp.appUUIDs == Set(GarminWatchApp.allCases.compactMap(\.appUUID)))
    }

    @Test("Trio WatchAID and Loop WatchAID are the command app only on their own host, or either on an unknown one")
    func hostApps() {
        for (watchApp, expected, fitting, other) in [
            (GarminWatchApp.trioApp, GarminCommandApp.trioApp, GarminHost.trio, GarminHost.loop),
            (.loopApp, .loopApp, .loop, .trio)
        ] {
            let settings = settings(watchApp)
            #expect(GarminCommandApp(settings, host: fitting) == expected)
            #expect(GarminCommandApp(settings, host: .unknown) == expected, "The user's choice")
            #expect(GarminCommandApp(settings, host: other) == .none, "The other host's app")
        }
    }

    @Test("The owner the watch reads is the raw value") func rawValues() {
        #expect(GarminCommandApp.complication.rawValue == "complication")
        #expect(GarminCommandApp.watchControls.rawValue == "watchControls")
        #expect(GarminCommandApp.none.rawValue == "none")
        #expect(GarminCommandApp.watchControls.displayName == "Trio-WatchControls")
        #expect(GarminCommandApp.complication.displayName == GarminWatchApp.complication.displayName)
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

// MARK: - The phone side of commands

/// The manager as the processor's host, and what the command app is sent.
@MainActor @Suite("Garmin commands in the manager", .serialized) struct GarminCommandManagerTests {
    private let manager = GarminSmartwatchManager()
    private let spy = SpyConnectIQClient()
    /// The manager holds its delegate weakly.
    private let host = RecordingHost()
    private let deviceA = IQDevice(id: UUID(), modelName: "fenix 9 Pro", friendlyName: "A")!
    private let deviceB = IQDevice(id: UUID(), modelName: "Enduro 3", friendlyName: "B")!
    private let watchControlsUUID = GarminWatchApp.watchControls.appUUID!
    private let complicationUUID = GarminWatchApp.complication.appUUID!

    init() {
        manager.connectIQClient = spy
        manager.sendRetryDelay = 0.05
        manager.smartwatchManagerDelegate = host
    }

    /// Both watches chosen, A the command watch, the Trio watchface, `watchApp` (`nil` for None) and no datafield.
    private func start(_ watchApp: GarminWatchApp? = .watchControls, commands: Bool = true) async {
        change {
            $0.watchface = .trio
            if let watchApp { $0.watchApp = watchApp }
            $0.isWatchAppEnabled = watchApp != nil
            $0.datafield = .none
        }
        manager.updateDeviceList([deviceA, deviceB])
        change {
            $0.isCommandControlEnabled = commands
            $0.commandWatchID = deviceA.uuid
        }
        if commands, let appUUID = GarminCommandApp(manager.settings).appUUID {
            await waitUntil { !presetSends(to: appUUID).isEmpty }
        }
        await settle()
    }

    private func change(_ change: (inout GarminWatchSettings) -> Void) {
        var settings = manager.settings
        change(&settings)
        manager.settings = settings
    }

    private func settle(_ seconds: Double = 0.15) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    /// The watches whose `appUUID` was sent a preset list with commands on, oldest first.
    private func presetSends(to appUUID: UUID) -> [UUID] { presetLists(to: appUUID, commandsOn: true) }

    /// The watches whose `appUUID` was told that commands are off, oldest first.
    private func offSends(to appUUID: UUID) -> [UUID] { presetLists(to: appUUID, commandsOn: false) }

    private func presetLists(to appUUID: UUID, commandsOn: Bool) -> [UUID] {
        spy.sent.filter {
            guard $0.appUUID == appUUID, let message = $0.message as? [String: Any] else { return false }
            return message["req"] as? String == "presets" && message["isCommandControlEnabled"] as? Bool == commandsOn
        }
        .map(\.deviceUUID)
    }

    private var allOffSends: Int {
        offSends(to: watchControlsUUID).count + offSends(to: complicationUUID).count
    }

    private var allPresetSends: Int {
        presetSends(to: watchControlsUUID).count + presetSends(to: complicationUUID).count
    }

    private func registrations(of appUUID: UUID) -> [UUID] {
        spy.registeredApps.filter { $0.appUUID == appUUID }.map(\.deviceUUID)
    }

    private func request(_ command: GarminWatchCommand, from watchID: UUID, app: UUID? = nil) -> GarminWatchCommandRequest {
        GarminWatchCommandRequest(requestID: UUID(), appUUID: app ?? watchControlsUUID, watchID: watchID, date: Date(), command: command)
    }

    // MARK: - Registration

    @Test("The watch app is registered on every watch only while it is chosen, with commands on or off")
    func watchAppRegistered() async {
        await start(nil, commands: false)
        #expect(registrations(of: watchControlsUUID).isEmpty)
        #expect(manager.chosenApp(for: watchControlsUUID) == nil)

        change {
            $0.watchApp = .watchControls
            $0.isWatchAppEnabled = true
        }
        #expect(registrations(of: watchControlsUUID) == [deviceA.uuid, deviceB.uuid])
        #expect(manager.chosenApp(for: watchControlsUUID) == .watchApp(.watchControls))

        change { $0.watchApp = .complication }
        #expect(registrations(of: watchControlsUUID).count == 2, "Not registered again")
        #expect(registrations(of: complicationUUID) == [deviceA.uuid, deviceB.uuid])
        #expect(manager.chosenApp(for: watchControlsUUID) == nil)
    }

    @Test("WatchControls gets the newest reading with the values its glance shows, and nothing else")
    func watchControlsPayload() async throws {
        await start()
        let state = try JSONSerialization.data(withJSONObject: [
            [
                "sgv": 120, "displayPrimaryAttributeChoice": "cob", "displaySecondaryAttributeChoice": "tbr",
                "glucoseColorScheme": "dynamic", "forecastLow": [100], "forecastHigh": [140], "tirInRange": 80
            ],
            ["sgv": 125, "date": 1_799_999_700_000]
        ])
        manager.broadcastWatchStateData(state)

        let payload = try #require(spy.sent.last { $0.appUUID == watchControlsUUID }?.message as? [[String: Any]])
        #expect(payload.count == 1)
        #expect(Set(payload[0].keys) == ["sgv", "displayPrimaryAttributeChoice", "displaySecondaryAttributeChoice", "glucoseColorScheme"])
    }

    // MARK: - The host

    @Test("Carbs reach the host with the watch's request ID and time, and the host's own absorption time")
    func carbs() async throws {
        let request = request(.carbs(20), from: deviceA.uuid)
        let added = try await manager.addCarbEntry(20, date: request.date, request: request)

        #expect(added == 20)
        #expect(host.calls == [.carbs(20, absorptionTime: nil, date: request.date)])
        let remote = try #require(host.remoteRequests.first)
        #expect(remote.serviceIdentifier == GarminSmartwatchManager.pluginIdentifier)
        #expect(remote.requestId == request.requestID.uuidString)
        #expect(remote.requester == GarminSmartwatchManager.localizedTitle)
        #expect(remote.requestedAt == request.date)
    }

    @Test("Overrides and temp targets are started and stopped in the host")
    func adjustments() async throws {
        try await manager.enactOverride("a")
        try await manager.enactOverride(nil)
        try await manager.enactTempTarget("b")
        try await manager.enactTempTarget(nil)
        #expect(host.calls == [.override("a"), .override(nil), .tempTarget("b"), .tempTarget(nil)])
    }

    @Test("Without a host every action is refused and every read is empty")
    func noHost() async {
        manager.smartwatchManagerDelegate = nil
        let request = request(.carbs(20), from: deviceA.uuid)

        await #expect(throws: SmartwatchActionError.self) {
            _ = try await manager.addCarbEntry(20, date: request.date, request: request)
        }
        await #expect(throws: SmartwatchActionError.self) { try await manager.enactOverride(nil) }
        await #expect(throws: SmartwatchActionError.self) { try await manager.enactTempTarget(nil) }
        #expect(await manager.overridePresets().isEmpty)
        #expect(await manager.tempTargetPresets() == nil)
        #expect(await manager.maximumCarbEntry() == nil)
        #expect(host.calls.isEmpty)
    }

    @Test("Through the manager's own settings, the same command runs from the command app on the command watch only")
    func onlyCommandAppOnCommandWatch() async {
        await start()
        let processor = GarminCommandProcessor(
            host: manager,
            authorization: manager.commandAuthorization,
            store: GarminCommandMemoryStore()
        )

        #expect(await !processor.process(request(.carbs(10), from: deviceB.uuid)).acknowledged)
        #expect(await !processor.process(request(.carbs(10), from: deviceA.uuid, app: complicationUUID)).acknowledged)
        #expect(host.calls.isEmpty)

        #expect(await processor.process(request(.carbs(10), from: deviceA.uuid)).acknowledged)
        #expect(host.calls.count == 1)

        manager.updateDeviceList([deviceB])
        #expect(await !processor.process(request(.carbs(10), from: deviceA.uuid)).acknowledged)
        #expect(await !processor.process(request(.carbs(10), from: deviceB.uuid)).acknowledged)
        #expect(host.calls.count == 1)
    }

    // MARK: - Messages from the watch

    private func command(_ name: String = "carbs", _ payload: [String: Any] = ["carbs": 10], age: TimeInterval = 0) -> [String: Any] {
        [
            "v": 1, "req": "command", "requestId": UUID().uuidString.lowercased(),
            "date": NSNumber(value: UInt64((Date().timeIntervalSince1970 - age) * 1000)),
            "command": name, "payload": payload
        ]
    }

    /// Waits for the answer, or only briefly when none is expected.
    private func receive(_ message: Any, from appUUID: UUID, on device: IQDevice, isAnswered: Bool = true) async {
        let sent = spy.sent.count
        manager.receivedMessage(message, from: IQApp(uuid: appUUID, store: UUID(), device: device)!)
        if isAnswered { await waitUntil { spy.sent.count > sent } }
        await settle()
    }

    private struct Ack: Equatable {
        let appUUID: UUID
        let deviceUUID: UUID
        let requestID: String?
        let isAcknowledged: Bool?
    }

    private var acks: [Ack] {
        spy.sent.compactMap {
            guard let message = $0.message as? [String: Any], message["req"] as? String == "ack" else { return nil }
            return Ack(
                appUUID: $0.appUUID,
                deviceUUID: $0.deviceUUID,
                requestID: message["requestId"] as? String,
                isAcknowledged: message["acknowledged"] as? Bool
            )
        }
    }

    @Test("A command from the command app on the command watch runs once and is answered there, also when it is sent again")
    func commandRuns() async {
        await start()
        let message = command()
        let ack = Ack(
            appUUID: watchControlsUUID, deviceUUID: deviceA.uuid, requestID: message["requestId"] as? String, isAcknowledged: true
        )

        await receive(message, from: watchControlsUUID, on: deviceA)
        #expect(host.calls.count == 1)
        #expect(acks == [ack])

        await receive(message, from: watchControlsUUID, on: deviceA)
        #expect(host.calls.count == 1)
        #expect(acks == [ack, ack])
    }

    @Test("A command from another watch, another app, or one that is too old is refused and answered")
    func commandRefused() async {
        await start()
        await receive(command(), from: watchControlsUUID, on: deviceB)
        await receive(command(), from: complicationUUID, on: deviceA)
        await receive(command(age: GarminCommandProcessor.maximumCommandAge + 5), from: watchControlsUUID, on: deviceA)
        await receive(command("bolus", ["bolus": 1]), from: watchControlsUUID, on: deviceA)

        #expect(host.calls.isEmpty)
        #expect(acks.map(\.isAcknowledged) == [false, false, false, false])
        #expect(acks.map(\.deviceUUID) == [deviceB.uuid, deviceA.uuid, deviceA.uuid, deviceA.uuid])
    }

    @Test("No command runs while commands are off or no command watch is picked", arguments: [GarminWatchApp.watchControls, .complication])
    func commandWhileOff(watchApp: GarminWatchApp) async {
        await start(watchApp, commands: false)
        for appUUID in [watchControlsUUID, complicationUUID] {
            await receive(command(), from: appUUID, on: deviceA)
        }
        change { $0.commandWatchID = nil }
        change { $0.isCommandControlEnabled = true }
        for appUUID in [watchControlsUUID, complicationUUID] {
            await receive(command(), from: appUUID, on: deviceA)
        }
        #expect(host.calls.isEmpty)
        #expect(acks.map(\.isAcknowledged) == [false, false, false, false])
    }

    @Test("A watch that isn't chosen gets no answer, nor does anything after the plugin is deleted")
    func commandIgnored() async {
        await start()
        let stranger = IQDevice(id: UUID(), modelName: "fenix 8", friendlyName: "Stranger")!
        await receive(command(), from: watchControlsUUID, on: stranger, isAnswered: false)
        await manager.delete()
        await receive(command(), from: watchControlsUUID, on: deviceA, isAnswered: false)
        #expect(host.calls.isEmpty)
        #expect(acks.isEmpty)
    }

    @Test("Stopping an override from the watch reaches the host, and the command app gets the new preset list")
    func presetCommand() async {
        await start()
        let before = allPresetSends
        await receive(command("cancelOverride", [:]), from: watchControlsUUID, on: deviceA)
        await waitUntil { allPresetSends == before + 1 }
        #expect(host.calls == [.override(nil)])
        #expect(acks.map(\.isAcknowledged) == [true])
        #expect(allPresetSends == before + 1)
        #expect(presetSends(to: watchControlsUUID).last == deviceA.uuid)
    }

    @Test("A preset request is answered with the list only to the command app on the command watch; on another watch commands are off")
    func presetRequest() async {
        await start()
        let before = allPresetSends
        let request: [String: Any] = ["v": 1, "req": "presets"]

        await receive(request, from: watchControlsUUID, on: deviceA)
        #expect(allPresetSends == before + 1)
        #expect(allOffSends == 0)

        await receive(request, from: watchControlsUUID, on: deviceB)
        #expect(allPresetSends == before + 1)
        #expect(offSends(to: watchControlsUUID) == [deviceB.uuid])
        #expect(manager.toldCommandsOn.count == 1)

        let sent = spy.sent.count
        await receive(request, from: GarminWatchface.trio.watchfaceUUID!, on: deviceA, isAnswered: false)
        #expect(spy.sent.count == sent, "Not a command app")
    }

    @Test("With commands off, a command app that asks for presets is told so")
    func presetRequestWhileOff() async {
        await start(.complication, commands: false)
        await receive(["v": 1, "req": "presets"] as [String: Any], from: complicationUUID, on: deviceA)
        #expect(offSends(to: complicationUUID) == [deviceA.uuid])
        #expect(allPresetSends == 0)
        #expect(manager.toldCommandsOn.isEmpty)
    }

    // MARK: - Revoking

    @Test("Turning commands off, changing the command app or watch, or removing the watch revokes pending commands")
    func revokes() async {
        await start()
        let authorization = manager.commandAuthorization
        var epoch = authorization.current
        func revoked() -> Bool {
            defer { epoch = authorization.current }
            return authorization.current != epoch
        }

        change { $0.primaryAttributeChoice = .isf }
        #expect(!revoked(), "A display choice revokes nothing")
        change { $0.watchApp = .complication }
        #expect(revoked())
        change { $0.commandWatchID = deviceB.uuid }
        #expect(revoked())
        manager.updateDeviceList([deviceB])
        #expect(!revoked(), "Another watch was removed")
        change { $0.isCommandControlEnabled = false }
        #expect(revoked())
        change { $0.isCommandControlEnabled = true }
        #expect(!revoked())
        manager.updateDeviceList([deviceA])
        #expect(revoked())
    }

    @Test("Deleting the plugin revokes pending commands and sends no more presets")
    func deletion() async {
        await start()
        let epoch = manager.commandAuthorization.current
        let before = allPresetSends

        await manager.delete()
        #expect(manager.commandAuthorization.current != epoch)
        manager.hostDataDidChange(.presets)
        manager.pushPresets(triggeredBy: "Test")
        await settle()
        #expect(allPresetSends == before)
    }

    // MARK: - Presets

    @Test("Presets go only to the command app on the command watch", arguments: [GarminWatchApp.watchControls, .complication])
    func presetsTarget(watchApp: GarminWatchApp) async {
        await start(watchApp)
        let commandApp = watchApp.appUUID!
        #expect(Set(presetSends(to: commandApp)) == [deviceA.uuid])
        #expect(allPresetSends == presetSends(to: commandApp).count)

        let before = allPresetSends
        manager.hostDataDidChange(.presets)
        await waitUntil { allPresetSends == before + 1 }
        #expect(allPresetSends == before + 1)
        #expect(presetSends(to: commandApp).last == deviceA.uuid)

        change { $0.commandWatchID = deviceB.uuid }
        await waitUntil { presetSends(to: commandApp).last == deviceB.uuid }
        #expect(presetSends(to: commandApp).last == deviceB.uuid, "The new command watch gets them")
    }

    @Test("No presets while commands are off or no command watch is picked", arguments: [GarminWatchApp.watchControls, .complication])
    func noPresets(watchApp: GarminWatchApp) async {
        await start(watchApp, commands: false)
        manager.hostDataDidChange(.presets)
        await settle()
        #expect(allPresetSends == 0)

        change { $0.commandWatchID = nil }
        change { $0.isCommandControlEnabled = true }
        manager.hostDataDidChange(.presets)
        await settle()
        #expect(allPresetSends == 0)
    }

    @Test("Presets read while commands are turned off aren't sent")
    func turnedOffWhileReading() async {
        await start()
        let before = allPresetSends
        let gate = GarminTestGate()
        host.presetsGate = gate

        manager.pushPresets(triggeredBy: "Test")
        await gate.waitForArrivals()
        change { $0.isCommandControlEnabled = false }
        gate.open()
        await settle()
        #expect(allPresetSends == before)
    }

    @Test("Presets for a disconnected watch stay owed and go out once when it is back")
    func owedPresets() async throws {
        await start()
        let app = IQApp(uuid: watchControlsUUID, store: UUID(), device: deviceA)!
        let key = try #require(manager.deliveryKey(for: app))
        let before = allPresetSends
        manager.deviceStatusChanged(deviceA, status: .notConnected)
        manager.hostDataDidChange(.presets)
        await settle()
        #expect(allPresetSends == before)
        #expect(manager.owedDeliveries[key]?.presets == true)

        manager.deviceCharacteristicsDiscovered(deviceA)
        await waitUntil { allPresetSends == before + 1 }
        #expect(allPresetSends == before + 1)
        #expect(manager.owedDeliveries[key] == nil)
        manager.deviceCharacteristicsDiscovered(deviceA)
        await settle()
        #expect(allPresetSends == before + 1)
    }

    @Test("A failed preset list isn't sent again once commands were turned off")
    func noResendAfterTurningOff() async {
        await start(.complication)
        manager.sendRetryDelay = 0.6
        spy.setResult(.failure_Timeout, for: complicationUUID, on: deviceA.uuid)
        let before = allPresetSends

        manager.pushPresets(triggeredBy: "Test")
        await waitUntil { allPresetSends == before + 1 }
        #expect(allPresetSends == before + 1)
        change { $0.isCommandControlEnabled = false }
        await settle(0.9)
        #expect(allPresetSends == before + 1)
    }

    // MARK: - Commands off

    @Test("Turning commands off tells the app that had them, once", arguments: [GarminWatchApp.watchControls, .complication])
    func offWhenTurnedOff(watchApp: GarminWatchApp) async {
        await start(watchApp)
        #expect(allOffSends == 0)

        change { $0.isCommandControlEnabled = false }
        #expect(offSends(to: watchApp.appUUID!) == [deviceA.uuid])
        #expect(allOffSends == 1)
        #expect(manager.toldCommandsOn.isEmpty)

        manager.deviceCharacteristicsDiscovered(deviceA)
        manager.broadcastWatchStateData(state)
        #expect(allOffSends == 1)
    }

    @Test("An app that was never told commands are on isn't told they are off")
    func noOffWithoutOn() async {
        await start(.complication, commands: false)
        manager.broadcastWatchStateData(state)
        manager.deviceCharacteristicsDiscovered(deviceA)
        change { $0.watchApp = .watchControls }
        await manager.delete()
        #expect(allOffSends == 0)
        #expect(allPresetSends == 0)
    }

    @Test("The app or watch that commands moved away from is told they are off; the new one gets the list")
    func offWhenMoved() async {
        await start()
        change { $0.watchApp = .complication }
        await waitUntil { presetSends(to: complicationUUID) == [deviceA.uuid] }
        #expect(offSends(to: watchControlsUUID) == [deviceA.uuid])
        #expect(presetSends(to: complicationUUID) == [deviceA.uuid])

        change { $0.commandWatchID = deviceB.uuid }
        await waitUntil { presetSends(to: complicationUUID).last == deviceB.uuid }
        #expect(offSends(to: complicationUUID) == [deviceA.uuid])
        #expect(presetSends(to: complicationUUID).last == deviceB.uuid)
        #expect(allOffSends == 2)
        #expect(manager.toldCommandsOn.count == 1)
    }

    @Test("Removing the command watch tells it that commands are off; removing another doesn't")
    func offWhenRemoved() async {
        await start()
        manager.updateDeviceList([deviceA])
        #expect(allOffSends == 0)
        manager.updateDeviceList([deviceB])
        #expect(offSends(to: watchControlsUUID) == [deviceA.uuid])
    }

    @Test("A command watch out of range is told once when it is back, even after a relaunch", arguments: [false, true])
    func offStaysOwed(isRelaunched: Bool) async throws {
        await start()
        manager.deviceStatusChanged(deviceA, status: .notConnected)
        change { $0.isCommandControlEnabled = false }
        #expect(allOffSends == 0)
        #expect(manager.toldCommandsOn.count == 1)

        var current = manager
        if isRelaunched {
            current = try #require(GarminSmartwatchManager(rawState: manager.rawState))
            current.connectIQClient = spy
        }
        current.deviceCharacteristicsDiscovered(deviceA)
        #expect(offSends(to: watchControlsUUID) == [deviceA.uuid])
        current.deviceCharacteristicsDiscovered(deviceA)
        #expect(allOffSends == 1)
        #expect(current.toldCommandsOn.isEmpty)
    }

    @Test("A watch that missed it and was removed is told when it is chosen again")
    func offAfterChosenAgain() async {
        await start()
        manager.deviceStatusChanged(deviceA, status: .notConnected)
        manager.updateDeviceList([deviceB])
        manager.deviceCharacteristicsDiscovered(deviceB)
        #expect(allOffSends == 0)

        manager.updateDeviceList([deviceA, deviceB])
        manager.deviceCharacteristicsDiscovered(deviceA)
        #expect(offSends(to: watchControlsUUID) == [deviceA.uuid])
    }

    @Test("Commands off that fails is sent again with the next state, or after a reconnect if the app wasn't found")
    func offFails() async {
        await start()
        spy.script([.failure_Timeout, .failure_AppNotFound], for: watchControlsUUID, on: deviceA.uuid)
        change { $0.isCommandControlEnabled = false }
        #expect(allOffSends == 1)
        manager.broadcastWatchStateData(state)
        #expect(allOffSends == 2)
        manager.broadcastWatchStateData(state)
        #expect(allOffSends == 2, "Not installed: skipped")

        manager.deviceCharacteristicsDiscovered(deviceA)
        #expect(allOffSends == 3)
        #expect(manager.toldCommandsOn.isEmpty)
    }

    @Test("An off confirmed only after commands were turned on again doesn't hide that the app was told they are on")
    func offConfirmedLate() async {
        await start()
        spy.holdsCompletions = true
        change { $0.isCommandControlEnabled = false }
        manager.broadcastWatchStateData(state)
        #expect(allOffSends == 1, "Not twice while it is on its way")

        change { $0.isCommandControlEnabled = true }
        await settle()
        spy.holdsCompletions = false
        spy.completePending()
        #expect(manager.toldCommandsOn.count == 1)

        change { $0.isCommandControlEnabled = false }
        #expect(allOffSends == 2)
        #expect(manager.toldCommandsOn.isEmpty)
    }

    @Test("Deleting the plugin tells the command app that commands are off")
    func offWhenDeleted() async {
        await start()
        await manager.delete()
        #expect(offSends(to: watchControlsUUID) == [deviceA.uuid])
        #expect(allOffSends == 1)
    }

    // MARK: - Waking

    @Test("The command app is woken once on every watch, before it gets state, with commands on or off", arguments: [false, true])
    func wakesCommandApp(commands: Bool) async {
        await start(.complication, commands: commands)
        manager.broadcastWatchStateData(state)
        manager.broadcastWatchStateData(state)
        #expect(spy.notices.count == 2)
        #expect(Set(spy.notices.map(\.deviceUUID)) == [deviceA.uuid, deviceB.uuid])
        #expect(spy.notices.allSatisfy { $0.appUUID == complicationUUID })
    }

    @Test("No other app is woken") func wakesNoOtherApp() async {
        await start(nil, commands: false)
        manager.broadcastWatchStateData(state)
        #expect(spy.notices.isEmpty)
    }

    @Test("A wake-up that fails, or for a watch out of range, goes out with a later state")
    func wakesLater() async {
        await start(.complication, commands: false)
        manager.deviceStatusChanged(deviceB, status: .notConnected)
        spy.noticeResult = .failure_Timeout
        manager.broadcastWatchStateData(state)
        #expect(spy.notices.map(\.deviceUUID) == [deviceA.uuid])

        spy.noticeResult = .success
        manager.deviceStatusChanged(deviceB, status: .connected)
        manager.broadcastWatchStateData(state)
        #expect(spy.notices.map(\.deviceUUID) == [deviceA.uuid, deviceA.uuid, deviceB.uuid])
    }

    @Test("No app is ever told to stand down, as that would freeze its glucose")
    func neverStandsDown() async {
        await start()
        manager.broadcastWatchStateData(state)
        change { $0.watchApp = .complication }
        manager.broadcastWatchStateData(state)
        change { $0.commandWatchID = deviceB.uuid }
        await settle()
        change { $0.isCommandControlEnabled = false }
        manager.broadcastWatchStateData(state)
        await manager.delete()

        #expect(!spy.notices.isEmpty)
        #expect(spy.notices.allSatisfy { ($0.message as? [String: Any])?["active"] as? Bool == true })
    }

    private var state: Data { Data(#"[{"sgv":120,"direction":"Flat"}]"#.utf8) }
}

// MARK: - Trio WatchAID and Loop WatchAID

/// Trio WatchAID in Trio and Loop WatchAID in Loop as the command app, on one watch.
@MainActor @Suite("Garmin commands from Trio WatchAID and Loop WatchAID", .serialized) struct GarminWatchAppCommandTests {
    @MainActor private struct Rig {
        let manager: GarminSmartwatchManager
        let spy = SpyConnectIQClient()
        /// The manager holds its delegate weakly.
        let host = RecordingHost()
        let device = IQDevice(id: UUID(), modelName: "fenix 9 Pro", friendlyName: "A")!
        let watchApp: GarminWatchApp

        var appUUID: UUID { watchApp.appUUID! }
        var otherHostsAppUUID: UUID { (watchApp == .trioApp ? GarminWatchApp.loopApp : .trioApp).appUUID! }
    }

    private let complicationUUID = GarminWatchApp.complication.appUUID!
    private let watchControlsUUID = GarminWatchApp.watchControls.appUUID!

    /// The host's own watch app on, commands on and no datafield.
    private func start(_ host: GarminHost) async throws -> Rig {
        let manager = try #require(GarminSmartwatchManager(rawState: [:], host: host, connectIQClient: nil))
        let rig = Rig(manager: manager, watchApp: GarminWatchApp.trioApp.fitting(host))
        manager.connectIQClient = rig.spy
        manager.sendRetryDelay = 0.05
        manager.smartwatchManagerDelegate = rig.host
        #expect(manager.settings.watchApp == rig.watchApp)
        manager.updateDeviceList([rig.device])
        change(rig) {
            $0.datafield = .none
            $0.isWatchAppEnabled = true
            $0.isCommandControlEnabled = true
        }
        await waitUntil { lists(rig, to: rig.appUUID).last == true }
        await settle()
        return rig
    }

    private func change(_ rig: Rig, _ change: (inout GarminWatchSettings) -> Void) {
        var settings = rig.manager.settings
        change(&settings)
        rig.manager.settings = settings
    }

    private func settle(_ seconds: Double = 0.2) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    /// Whether each preset list sent to `appUUID` had commands on, oldest first.
    private func lists(_ rig: Rig, to appUUID: UUID) -> [Bool] {
        rig.spy.sent.filter { $0.appUUID == appUUID }.compactMap {
            guard let message = $0.message as? [String: Any], message["req"] as? String == "presets" else { return nil }
            return message["isCommandControlEnabled"] as? Bool
        }
    }

    private func sendCarbs(_ rig: Rig, from appUUID: UUID) async {
        // As Trio WatchAID and Loop WatchAID send it: lowercase ID, and the time in whole seconds.
        let message: [String: Any] = [
            "v": 1, "req": "command", "requestId": UUID().uuidString.lowercased(),
            "date": NSNumber(value: Int64(Date().timeIntervalSince1970) * 1000),
            "command": "carbs", "payload": ["carbs": 1]
        ]
        let answered = acks(rig, to: appUUID).count
        rig.manager.receivedMessage(message, from: IQApp(uuid: appUUID, store: UUID(), device: rig.device)!)
        await waitUntil { acks(rig, to: appUUID).count > answered }
    }

    private func acks(_ rig: Rig, to appUUID: UUID) -> [Bool] {
        rig.spy.sent.filter { $0.appUUID == appUUID }.compactMap {
            guard let message = $0.message as? [String: Any], message["req"] as? String == "ack" else { return nil }
            return message["acknowledged"] as? Bool
        }
    }

    @Test("The host's own app gets the list and its command runs; every other command app is refused", arguments: [GarminHost.trio, .loop])
    func onlyHostsApp(host: GarminHost) async throws {
        let rig = try await start(host)
        #expect(lists(rig, to: rig.appUUID).last == true)
        #expect(lists(rig, to: rig.otherHostsAppUUID).isEmpty)

        for appUUID in [rig.otherHostsAppUUID, complicationUUID, watchControlsUUID] {
            await sendCarbs(rig, from: appUUID)
            #expect(acks(rig, to: appUUID) == [false])
        }
        #expect(rig.host.calls.isEmpty)

        await sendCarbs(rig, from: rig.appUUID)
        #expect(acks(rig, to: rig.appUUID) == [true])
        #expect(rig.host.calls.count == 1)
    }

    @Test("Turning commands off tells the app so", arguments: [GarminHost.trio, .loop])
    func offWhenTurnedOff(host: GarminHost) async throws {
        let rig = try await start(host)
        change(rig) { $0.isCommandControlEnabled = false }
        #expect(lists(rig, to: rig.appUUID).last == false)
        #expect(rig.manager.toldCommandsOn.isEmpty)

        await sendCarbs(rig, from: rig.appUUID)
        #expect(rig.host.calls.isEmpty)
    }

    @Test("Choosing Complication moves commands there, revokes and tells the app", arguments: [GarminHost.trio, .loop])
    func offWhenWatchAppChanged(host: GarminHost) async throws {
        let rig = try await start(host)
        let epoch = rig.manager.commandAuthorization.current
        change(rig) { $0.watchApp = .complication }
        await waitUntil { lists(rig, to: complicationUUID).last == true }
        #expect(rig.manager.commandAuthorization.current != epoch)
        #expect(lists(rig, to: rig.appUUID).last == false)
        #expect(lists(rig, to: complicationUUID).last == true)

        await sendCarbs(rig, from: rig.appUUID)
        #expect(rig.host.calls.isEmpty)
        await sendCarbs(rig, from: complicationUUID)
        #expect(rig.host.calls.count == 1)

        change(rig) { $0.watchApp = rig.watchApp }
        await waitUntil { lists(rig, to: rig.appUUID).last == true }
        #expect(lists(rig, to: complicationUUID).last == false)
        #expect(lists(rig, to: rig.appUUID).last == true)
    }

    @Test("Watch App None leaves no command app: the app is told and nothing runs", arguments: [GarminHost.trio, .loop])
    func offWhenWatchAppNone(host: GarminHost) async throws {
        let rig = try await start(host)
        let epoch = rig.manager.commandAuthorization.current
        change(rig) { $0.isWatchAppEnabled = false }
        #expect(rig.manager.commandAuthorization.current != epoch)
        #expect(lists(rig, to: rig.appUUID).last == false)

        for appUUID in [rig.appUUID, complicationUUID, watchControlsUUID] {
            await sendCarbs(rig, from: appUUID)
            #expect(acks(rig, to: appUUID).last == false)
        }
        #expect(rig.host.calls.isEmpty)
    }

    @Test("With commands off, the app that asks for presets is told so, and still gets glucose")
    func askedWhileOff() async throws {
        let rig = try await start(.trio)
        change(rig) { $0.isCommandControlEnabled = false }
        let before = lists(rig, to: rig.appUUID).count
        let app = IQApp(uuid: rig.appUUID, store: UUID(), device: rig.device)!
        rig.manager.receivedMessage(["v": 1, "req": "presets"] as [String: Any], from: app)
        await waitUntil { lists(rig, to: rig.appUUID).count == before + 1 }
        #expect(lists(rig, to: rig.appUUID).count == before + 1)
        #expect(lists(rig, to: rig.appUUID).last == false)

        rig.manager.broadcastWatchStateData(Data(#"[{"sgv":120,"direction":"Flat"}]"#.utf8))
        #expect(rig.spy.sent.contains { $0.appUUID == rig.appUUID && $0.message is [[String: Any]] })
    }

    @Test("Trio WatchAID and Loop WatchAID are never woken: they never stand down", arguments: [GarminHost.trio, .loop])
    func noWakeUp(host: GarminHost) async throws {
        let rig = try await start(host)
        rig.manager.broadcastWatchStateData(Data(#"[{"sgv":120,"direction":"Flat"}]"#.utf8))
        #expect(rig.spy.notices.isEmpty)
    }
}

/// A host that records the actions it is asked for and answers its reads with nothing.
private final class RecordingHost: SmartwatchManagerDelegate {
    enum Call: Equatable {
        case carbs(Double, absorptionTime: TimeInterval?, date: Date)
        case override(String?)
        case tempTarget(String?)
    }

    private(set) var calls: [Call] = []
    private(set) var remoteRequests: [RemoteRequest] = []
    /// Parks the read of the override presets.
    var presetsGate: GarminTestGate?

    func smartwatchManager(_: SmartwatchManager, addCarbEntry grams: Double, absorptionTime: TimeInterval?, date: Date, request: RemoteRequest?) async throws -> Double {
        calls.append(.carbs(grams, absorptionTime: absorptionTime, date: date))
        if let request { remoteRequests.append(request) }
        return grams
    }
    func smartwatchManager(_: SmartwatchManager, enactOverride presetID: String?) async throws { calls.append(.override(presetID)) }
    func smartwatchManager(_: SmartwatchManager, enactTempTarget presetID: String?) async throws { calls.append(.tempTarget(presetID)) }
    func smartwatchManagerOverridePresets(_: SmartwatchManager) async -> [TemporaryPreset] {
        await presetsGate?.pass()
        return []
    }

    func smartwatchManagerDidUpdateState(_: SmartwatchManager) {}
    func smartwatchManagerWantsDeletion(_: SmartwatchManager) async {}
    func deviceManager(_: DeviceManager, logEventForDeviceIdentifier _: String?, type _: DeviceLogEntryType, message _: String, completion _: ((Error?) -> Void)?) {}
    func issueAlert(_: Alert) async {}
    func retractAlert(identifier _: Alert.Identifier) async {}
    func doesIssuedAlertExist(identifier _: Alert.Identifier) async throws -> Bool { false }
    func lookupAllUnretracted(managerIdentifier _: String) async throws -> [PersistedAlert] { [] }
    func lookupAllUnacknowledgedUnretracted(managerIdentifier _: String) async throws -> [PersistedAlert] { [] }
    func recordRetractedAlert(_: Alert, at _: Date) async throws {}
    func smartwatchManagerGlucoseDisplayUnit(_: SmartwatchManager) async -> LoopUnit { .milligramsPerDeciliter }
    func smartwatchManager(_: SmartwatchManager, glucoseSamplesSince _: Date) async throws -> [StoredGlucoseSample] { [] }
    func smartwatchManagerLoopState(_: SmartwatchManager) async -> SmartwatchLoopState {
        SmartwatchLoopState(lastLoopCompleted: nil, isClosedLoop: false)
    }
    func smartwatchManagerScheduledBasalRate(_: SmartwatchManager) async -> LoopQuantity? { nil }
    func smartwatchManagerTempBasal(_: SmartwatchManager) async -> DoseEntry? { nil }
    func smartwatchManagerInsulinSensitivity(_: SmartwatchManager) async -> LoopQuantity? { nil }
    func smartwatchManagerCorrectionRange(_: SmartwatchManager) async -> ClosedRange<LoopQuantity>? { nil }
    func smartwatchManagerActiveOverride(_: SmartwatchManager) async -> TemporaryScheduleOverride? { nil }
    func smartwatchManagerAlertMuteEnd(_: SmartwatchManager) async -> Date? { nil }
    func smartwatchManagerMaximumBolus(_: SmartwatchManager) async -> Double? { nil }
    func smartwatchManagerMaximumCarbEntry(_: SmartwatchManager) async -> Double? { nil }
    func smartwatchManagerSupportedBolusVolumes(_: SmartwatchManager) async -> [Double] { [] }
}
