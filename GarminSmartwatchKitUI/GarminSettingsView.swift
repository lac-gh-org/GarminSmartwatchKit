//
//  GarminSettingsView.swift
//  GarminSmartwatchKitUI
//
//  The settings from Trio's Garmin screens (Trio contributors, MIT), for the plugin.
//

import Combine
import ConnectIQ
import GarminSmartwatchKit
import LoopKitUI
import SwiftUI

@MainActor
final class GarminSettingsModel: ObservableObject {
    let manager: GarminSmartwatchManager
    @Published private(set) var devices: [IQDevice] = []
    @Published private(set) var isConnectMobileMissing = false
    @Published var settings: GarminWatchSettings {
        didSet { manager.settings = settings }
    }

    private var cancellables = Set<AnyCancellable>()

    init(manager: GarminSmartwatchManager) {
        self.manager = manager
        settings = manager.settings
        refresh()
        manager.stateDidChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.refresh() }
            .store(in: &cancellables)
    }

    private func refresh() {
        devices = manager.devices
        isConnectMobileMissing = manager.isConnectMobileMissing
        if settings != manager.settings { settings = manager.settings }
    }

    /// Opens Garmin Connect to choose the watches.
    func addDevices() {
        manager.selectDevices()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)
    }

    func removeDevices(at offsets: IndexSet) {
        var remaining = manager.devices
        remaining.remove(atOffsets: offsets)
        manager.updateDeviceList(remaining)
    }

    func removeDevice(_ device: IQDevice) {
        manager.updateDeviceList(manager.devices.filter { $0.uuid != device.uuid })
    }
}

/// An info button's sheet: one card of short paragraphs.
private struct GarminHelpView: View {
    let title: String
    let paragraphs: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(paragraphs, id: \.self) { Text($0) }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(LocalizedString("Done", comment: "Garmin help: close")) { dismiss() }
            }
        }
    }
}

struct GarminSettingsView: View {
    @ObservedObject var model: GarminSettingsModel
    /// The host's (`SmartwatchManagerUI`): closes the settings.
    @Environment(\.dismissAction) var done

    @State private var confirmingRemoval = false
    @State private var confirmingWatchfaceSwitch = false
    @State private var editMode: EditMode = .inactive

    var body: some View {
        List {
            Section {
                Text(LocalizedString("Experimental. The chosen Garmin watch apps show glucose, loop status and therapy values. The watch can send commands only if you turn them on below.", comment: "Garmin settings: what the plugin does"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if model.isConnectMobileMissing {
                Section {
                    Text(LocalizedString("Garmin Connect isn't installed. It's needed to choose watches and send to them.", comment: "Garmin settings: Garmin Connect missing"))
                        .foregroundStyle(.red)
                    Button(LocalizedString("Get Garmin Connect", comment: "Garmin settings: open the App Store")) {
                        model.manager.showAppStoreForConnectMobile()
                    }
                }
            }

            devicesSection
            watchfaceSection
            datafieldSection
            // Right above Commands: the chosen watch app is the one that sends them.
            watchAppSection
            commandsSection
            // Only what the chosen watchface, watch app and datafields read.
            if !content.isDisjoint(with: .attributes) || showsGlucoseColors {
                displaySection
            }
            if content.contains(.timeInRange) {
                timeInRangeSection
            }

            Section {
                Button(LocalizedString("Delete Garmin", comment: "Garmin settings: remove the plugin"), role: .destructive) {
                    confirmingRemoval = true
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .navigationTitle(GarminSmartwatchManager.localizedTitle)
        .environment(\.editMode, $editMode)
        .onChange(of: model.devices.isEmpty) { _, isEmpty in
            if isEmpty { editMode = .inactive }
        }
        .toolbar {
            // Edit shows the delete control on each watch; while editing, its Done is the only one.
            ToolbarItem(placement: .topBarLeading) {
                if editMode.isEditing {
                    Button(LocalizedString("Done", comment: "Garmin settings: stop editing the watches")) {
                        withAnimation { editMode = .inactive }
                    }
                } else if !model.devices.isEmpty {
                    Button(LocalizedString("Edit", comment: "Garmin settings: edit the watches")) {
                        withAnimation { editMode = .active }
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                if !editMode.isEditing {
                    Button(LocalizedString("Done", comment: "Garmin settings: close"), action: done)
                }
            }
        }
        .confirmationDialog(LocalizedString("Delete Garmin?", comment: "Garmin settings: confirm removal"), isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button(LocalizedString("Delete", comment: "Garmin settings: confirm removal button"), role: .destructive) {
                Task {
                    await model.manager.delete()
                    done()
                }
            }
        }
        .alert(LocalizedString("Switch the watchface on the watch", comment: "Garmin settings: watchface switch title"), isPresented: $confirmingWatchfaceSwitch) {
            Button(LocalizedString("I've switched it", comment: "Garmin settings: watchface switched")) {
                model.settings.isWatchfaceDataEnabled = true
            }
            Button(LocalizedString("Later", comment: "Garmin settings: switch later"), role: .cancel) {}
        } message: {
            Text(LocalizedString("Sending to the watchface is paused until the new one runs on the watch.", comment: "Garmin settings: watchface switch message"))
        }
    }

    private var devicesSection: some View {
        Section {
            ForEach(model.devices, id: \.uuid) { device in
                // One text view: the swipe has less layout to get out of step with.
                deviceLabel(device)
                    .contextMenu {
                        Button(role: .destructive) {
                            model.removeDevice(device)
                        } label: {
                            Label(LocalizedString("Remove", comment: "Garmin settings: remove a watch"), systemImage: "trash")
                        }
                    }
            }
            .onDelete(perform: model.removeDevices)
            Button(LocalizedString("Add Garmin Watch", comment: "Garmin settings: choose watches in Garmin Connect"), action: model.addDevices)
        } header: {
            Text(LocalizedString("Watches", comment: "Garmin settings: devices section"))
        } footer: {
            Text(LocalizedString("Garmin Connect opens to choose the watches. Swipe, or tap Edit, to remove one.", comment: "Garmin settings: devices footer"))
        }
    }

    /// The model on a second line, only when the watch's name isn't the model already.
    private func deviceLabel(_ device: IQDevice) -> Text {
        let name = device.friendlyName ?? device.modelName ?? ""
        guard let model = device.modelName, !model.isEmpty, model != name else {
            return Text(verbatim: name)
        }
        return Text("\(name)\n\(Text(verbatim: model).font(.footnote).foregroundStyle(.secondary))")
    }

    private var watchfaceSection: some View {
        Section {
            Picker(LocalizedString("Watchface", comment: "Garmin settings: watchface picker"), selection: $model.settings.watchface) {
                Text(LocalizedString("None", comment: "Garmin settings: no watchface")).tag(GarminWatchface.none)
                ForEach(GarminWatchface.selectableCases) { Text($0.displayName).tag($0) }
            }
            .onChange(of: model.settings.watchface) { oldValue, newValue in
                guard oldValue != newValue else { return }
                model.settings.isWatchfaceDataEnabled = false
                confirmingWatchfaceSwitch = newValue != .none
            }
            if model.settings.watchface != .none {
                Toggle(LocalizedString("Send to Watchface", comment: "Garmin settings: watchface data toggle"), isOn: $model.settings.isWatchfaceDataEnabled)
            }
            SettingDescription(text: Text(LocalizedString("The watchface that shows your glucose. Choose None if you use a different one.", comment: "Garmin settings: watchface description"))) {
                GarminHelpView(
                    title: LocalizedString("Watchface", comment: "Garmin watchface help: title"),
                    paragraphs: [
                        LocalizedString("Install Trio or Swissalpine from the Connect IQ store first. Both show your glucose and the values chosen under Display.", comment: "Garmin watchface help: the two watchfaces"),
                        LocalizedString("After choosing another one here, switch the watchface on the watch too. Sending waits until you say it's done.", comment: "Garmin watchface help: switching"),
                        LocalizedString("To see glucose on another watchface, choose Trio Complication under Watch App.", comment: "Garmin watchface help: another watchface")
                    ]
                )
            }
        } header: {
            Text(LocalizedString("Watchface", comment: "Garmin settings: watchface section"))
        }
    }

    /// The watch app that gets data, `nil` for none: the picker's choice on an unknown host.
    private var chosenWatchApp: Binding<GarminWatchApp?> {
        Binding(
            get: { model.settings.isWatchAppEnabled ? model.settings.watchApp : nil },
            set: { app in
                // One change, so the apps are registered again only once.
                var settings = model.settings
                if let app { settings.watchApp = app }
                settings.isWatchAppEnabled = app != nil
                model.settings = settings
            }
        )
    }

    /// One watch app, whatever the watchface is, or none. Trio WatchAID and Loop WatchAID only on their own host.
    private var watchAppSection: some View {
        let apps = GarminWatchApp.selectableCases(on: GarminSmartwatchManager.host)
        return Section {
            Picker(LocalizedString("Watch App", comment: "Garmin settings: watch app picker"), selection: chosenWatchApp) {
                Text(LocalizedString("None", comment: "Garmin settings: no watch app")).tag(GarminWatchApp?.none)
                ForEach(apps) { Text($0.displayName).tag(GarminWatchApp?.some($0)) }
            }
            SettingDescription(text: Text(LocalizedString("One app at a time, alongside any watchface.", comment: "Garmin settings: watch app description"))) {
                GarminHelpView(title: LocalizedString("Watch App", comment: "Garmin watch app help: title"), paragraphs: watchAppHelp(apps))
            }
        } header: {
            Text(LocalizedString("Watch App", comment: "Garmin settings: watch app section"))
        }
    }

    /// Trio WatchAID and Loop WatchAID are described only on the host that offers them.
    private func watchAppHelp(_ apps: [GarminWatchApp]) -> [String] {
        var paragraphs: [String] = []
        let hostApps = apps.filter { $0 == .trioApp || $0 == .loopApp }
        if hostApps.count > 1 {
            paragraphs.append(LocalizedString("Trio WatchAID and Loop WatchAID have a graph, a glance and complications, and can send commands. They aren't in the Connect IQ store. You sideload the one you use onto your watch.", comment: "Garmin watch app help: when either app can be chosen"))
        } else if let hostApp = hostApps.first {
            paragraphs.append(String(
                format: LocalizedString("%@ has a graph, a glance and complications, and can send commands. It isn't in the Connect IQ store. You sideload it onto your watch.", comment: "Garmin watch app help: the host's own app (its name)"),
                hostApp.displayName
            ))
        }
        paragraphs += [
            LocalizedString("Trio Complication shows glucose in a complication, a small data spot on your watchface.", comment: "Garmin watch app help: what Complication does"),
            LocalizedString("Install it from the Connect IQ store, then add it to your watchface on the watch. Not every watchface allows this.", comment: "Garmin watch app help: setting up Complication"),
            LocalizedString("Trio-WatchControls has a glance.", comment: "Garmin watch app help: Trio-WatchControls"),
            String(format: LocalizedString("Only the app chosen here can send commands to %@. Sending to a watchface as well may use more battery.", comment: "Garmin watch app help: commands and battery (the app's name)"), GarminSmartwatchManager.hostName)
        ]
        return paragraphs
    }

    /// Only Trio's look on the watch uses the glucose colour setting; for a Loop host
    /// the watch draws Loop's own colours. Nothing exposes the host's look,
    /// so the name decides; unknown or renamed hosts keep the picker.
    private var isLoopHost: Bool {
        GarminSmartwatchManager.host == .loop
    }

    private var datafieldSection: some View {
        Section {
            Picker(LocalizedString("Datafield", comment: "Garmin settings: datafield picker"), selection: $model.settings.datafield) {
                Text(LocalizedString("None", comment: "Garmin settings: no datafield")).tag(GarminDatafield.none)
                ForEach(GarminDatafield.selectableCases) { Text($0.displayName).tag($0) }
            }
            SettingDescription(text: Text(model.settings.datafield == .loopgraph
                ? LocalizedString("LoopGraph isn't in the Connect IQ store. You build and install it yourself.", comment: "Garmin settings: datafield description, LoopGraph")
                : LocalizedString("The datafield you use in activities.", comment: "Garmin settings: datafield description"))) {
                GarminHelpView(
                    title: LocalizedString("Datafield", comment: "Garmin datafield help: title"),
                    paragraphs: [
                        LocalizedString("Install Trio or Swissalpine from the Connect IQ store, then add it to an activity's data screens on the watch.", comment: "Garmin datafield help: installing")
                    ]
                )
            }
        } header: {
            Text(LocalizedString("Datafield", comment: "Garmin settings: datafield section"))
        }
    }

    private var commandsSection: some View {
        Section {
            Toggle(LocalizedString("Enable Watch Commands", comment: "Garmin settings: commands toggle"), isOn: $model.settings.isCommandControlEnabled)
            if model.settings.isCommandControlEnabled, model.devices.isEmpty {
                Text(LocalizedString("Add a Garmin watch above to use commands.", comment: "Garmin settings: commands on without a watch"))
                    .font(.footnote)
                    .foregroundStyle(.red)
            } else if model.settings.isCommandControlEnabled {
                // The nil tag is there only while no watch is picked, so "Choose…" can't be picked back.
                Picker(LocalizedString("Command Watch", comment: "Garmin settings: the one watch that may send commands"), selection: $model.settings.commandWatchID) {
                    if model.settings.commandWatchID == nil {
                        Text(LocalizedString("Choose…", comment: "Garmin settings: no command watch picked yet")).tag(UUID?.none)
                    }
                    ForEach(model.devices, id: \.uuid) { device in
                        Text(device.friendlyName ?? device.modelName ?? "").tag(device.uuid as UUID?)
                    }
                }
                if model.settings.commandWatchID == nil {
                    Text(LocalizedString("No watch can send commands until you pick one.", comment: "Garmin settings: no command watch picked"))
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                if GarminCommandApp(model.settings) == .none {
                    Text(LocalizedString("No app can send commands until you choose a Watch App above.", comment: "Garmin settings: no command app"))
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
            SettingDescription(text: Text(LocalizedString("Log carbs and start or stop presets from one Garmin watch.", comment: "Garmin settings: commands description"))) {
                GarminHelpView(
                    title: LocalizedString("Watch Commands", comment: "Garmin commands help: title"),
                    paragraphs: [
                        LocalizedString("The watch can log carbs and start or stop presets. It can never give a bolus.", comment: "Garmin commands help: what it can do"),
                        LocalizedString("Only the Command Watch can send commands, from the Watch App chosen above. Anyone wearing that watch can use them. Your other watches still show glucose.", comment: "Garmin commands help: the command watch and app"),
                        String(format: LocalizedString("%@'s own limits still apply, such as the maximum carb entry.", comment: "Garmin commands help: limits (the app's name)"), GarminSmartwatchManager.hostName)
                    ]
                )
            }
        } header: {
            Text(LocalizedString("Commands", comment: "Garmin settings: commands section"))
        } footer: {
            Text(LocalizedString("Only turn this on in the app that runs your pump.", comment: "Garmin settings: commands warning")).bold()
        }
    }

    /// What the chosen watchface, watch app and datafields read. The watchface counts even while
    /// Send to Watchface is off, so the settings don't vanish during a switch.
    private var content: GarminPayloadContent { model.settings.payloadContent }

    /// Glucose Colors: a chosen app reads it and the host isn't Loop.
    private var showsGlucoseColors: Bool { content.contains(.colorScheme) && !isLoopHost }

    /// Each setting shows only when a chosen app reads it; a hidden one keeps its value.
    private var displaySection: some View {
        Section {
            if content.contains(.primaryAttribute) {
                Picker(LocalizedString("Primary Value", comment: "Garmin settings: primary attribute"), selection: $model.settings.primaryAttributeChoice) {
                    ForEach(GarminPrimaryAttributeChoice.allCases) { Text($0.displayName).tag($0) }
                }
            }
            if content.contains(.secondaryAttribute) {
                Picker(LocalizedString("Secondary Value", comment: "Garmin settings: secondary attribute"), selection: $model.settings.secondaryAttributeChoice) {
                    ForEach(GarminSecondaryAttributeChoice.allCases) { Text($0.displayName).tag($0) }
                }
            }
            if showsGlucoseColors {
                Picker(LocalizedString("Glucose Colors", comment: "Garmin settings: glucose colour scheme"), selection: $model.settings.glucoseColorScheme) {
                    ForEach(GarminGlucoseColorScheme.allCases) { Text($0.displayName).tag($0) }
                }
            }
            SettingDescription(text: Text(showsGlucoseColors
                ? LocalizedString("The extra values and glucose colors your watch shows.", comment: "Garmin settings: display description")
                : LocalizedString("The extra values your watch shows.", comment: "Garmin settings: display description, no glucose colors"))) {
                GarminHelpView(title: LocalizedString("Display", comment: "Garmin display help: title"), paragraphs: displayHelp)
            }
        } header: {
            Text(LocalizedString("Display", comment: "Garmin settings: display section"))
        }
    }

    /// Names only the chosen apps that read these settings.
    private var displayHelp: [String] {
        var paragraphs: [String] = []
        if model.settings.isWatchAppEnabled, model.settings.watchApp == .trioApp {
            paragraphs.append(LocalizedString("Trio WatchAID shows Primary Value next to IOB on its main screen, and below IOB in its glance. It doesn't use Secondary Value.", comment: "Garmin display help: Trio WatchAID"))
        }
        let primary = ListFormatter.localizedString(byJoining: apps(showing: .primaryAttribute))
        let secondary = ListFormatter.localizedString(byJoining: apps(showing: .secondaryAttribute))
        if primary == secondary, !primary.isEmpty {
            paragraphs.append(String(format: LocalizedString("Primary and Secondary Value show on %@.", comment: "Garmin display help: the watch apps that show them"), primary))
        } else {
            var lines: [String] = []
            if !primary.isEmpty {
                lines.append(String(format: LocalizedString("Primary Value shows on %@.", comment: "Garmin display help: the watch apps that show the primary value"), primary))
            }
            if !secondary.isEmpty {
                lines.append(String(format: LocalizedString("Secondary Value shows on %@.", comment: "Garmin display help: the watch apps that show the secondary value"), secondary))
            }
            if !lines.isEmpty { paragraphs.append(lines.joined(separator: " ")) }
        }
        if showsGlucoseColors {
            paragraphs.append(LocalizedString("For Glucose Colors, Static uses one color each for low, in range and high. Dynamic shades glucose gradually from low, through your target, to high.", comment: "Garmin display help: glucose colors"))
        }
        return paragraphs
    }

    /// The chosen apps that get data and read `part`. Trio WatchAID has its own sentence.
    private func apps(showing part: GarminPayloadContent) -> [String] {
        var apps: [String] = []
        let watchface = model.settings.watchface
        if model.settings.isWatchfaceDataEnabled, watchface.payloadContent.contains(part) {
            apps.append(String(format: LocalizedString("%@ (watchface)", comment: "Garmin settings: a watchface in the display help"), watchface.displayName))
        }
        let watchApp = model.settings.watchApp
        if model.settings.isWatchAppEnabled, watchApp != .trioApp, watchApp.payloadContent.contains(part) {
            apps.append(String(format: LocalizedString("%@ (watch app)", comment: "Garmin settings: a watch app in the display help"), watchApp.displayName))
        }
        let datafield = model.settings.datafield
        if datafield.payloadContent.contains(part) {
            apps.append(String(format: LocalizedString("%@ (datafield)", comment: "Garmin settings: a datafield in the display help"), datafield.displayName))
        }
        return apps
    }

    /// Its own section: one feature, its settings and its own help, shown only when a
    /// chosen app reads the time in range. Period and Range show only while it's on.
    private var timeInRangeSection: some View {
        Section {
            Toggle(LocalizedString("Show on Watch", comment: "Garmin settings: time in range on or off"), isOn: $model.settings.isTimeInRangeEnabled)
            if model.settings.isTimeInRangeEnabled {
                Picker(LocalizedString("Period", comment: "Garmin settings: time in range period"), selection: $model.settings.timeInRangePeriod) {
                    ForEach(GarminTimeInRangePeriod.allCases) { Text($0.displayName).tag($0) }
                }
                Picker(LocalizedString("Range", comment: "Garmin settings: time in range bounds"), selection: $model.settings.timeInRangeTarget) {
                    ForEach(GarminTimeInRangeTarget.allCases) {
                        Text($0.displayName(isMillimolesPerLiter: model.manager.isMillimolesPerLiterHost)).tag($0)
                    }
                }
            }
            SettingDescription(text: Text(LocalizedString("How much of the time your glucose was in range.", comment: "Garmin settings: time in range description"))) {
                GarminHelpView(title: LocalizedString("Time in Range", comment: "Garmin time in range help: title"), paragraphs: timeInRangeHelp)
            }
        } header: {
            Text(LocalizedString("Time in Range", comment: "Garmin settings: time in range section"))
        }
    }

    private var timeInRangeHelp: [String] {
        var paragraphs = [
            LocalizedString("The watch shows the share of readings below, in and above the range.", comment: "Garmin time in range help: what it shows"),
            LocalizedString("Today starts at midnight. Past 24 Hours covers the last 24 hours. The Extended range has a lower low limit than Standard.", comment: "Garmin time in range help: period and range")
        ]
        // Only Trio WatchAID and Loop WatchAID read it, on their graph screen.
        let watchApp = model.settings.watchApp
        if model.settings.isWatchAppEnabled, watchApp.payloadContent.contains(.timeInRange) {
            paragraphs.append(String(format: LocalizedString("%@ shows it along the bottom of its graph screen.", comment: "Garmin time in range help: where it shows (the watch app's name)"), watchApp.displayName))
        }
        return paragraphs
    }
}
