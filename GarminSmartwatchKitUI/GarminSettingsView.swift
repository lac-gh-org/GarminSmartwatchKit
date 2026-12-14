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

/// The info button's sheet in the commands section.
private struct GarminCommandsHelpView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                Text(LocalizedString("Off by default. The watch can log carbs and start or stop presets. It can never give a bolus.", comment: "Garmin commands help: what it can do"))
            }
            Section(LocalizedString("One app", comment: "Garmin commands help: heading")) {
                Text(LocalizedString("Complication sends the commands while it is the watchface and Send to Watchface is on. Otherwise Trio-WatchControls does.", comment: "Garmin commands help: the command app"))
            }
            Section(LocalizedString("One watch", comment: "Garmin commands help: heading")) {
                Text(LocalizedString("Only the Command Watch can send commands. Your other watches still get glucose. Anyone using the Command Watch can send commands. If you remove the Command Watch, commands stop until you pick another.", comment: "Garmin commands help: the command watch"))
            }
            Section(LocalizedString("Limits", comment: "Garmin commands help: heading")) {
                Text(String(format: LocalizedString("A command must reach the phone within %1$d seconds of being confirmed on the watch. %2$@'s own limits still apply, such as the maximum carb entry.", comment: "Garmin commands help: limits (1: seconds, 2: app name)"), Int(GarminSmartwatchManager.maximumCommandAge), GarminSmartwatchManager.hostName))
            }
        }
        .navigationTitle(LocalizedString("Watch Commands", comment: "Garmin commands help: title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(LocalizedString("Done", comment: "Garmin commands help: close")) { dismiss() }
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
            watchAppSection
            datafieldsSection
            commandsSection
            // Only what the chosen watchface and datafields read.
            if !content.isDisjoint(with: [.attributes, .colorScheme]) {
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
                Text("\(device.friendlyName ?? "")\n\(Text(device.modelName ?? "").font(.footnote).foregroundStyle(.secondary))")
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

    private var watchAppSection: some View {
        Section {
            Picker(LocalizedString("Watchface", comment: "Garmin settings: watchface picker"), selection: $model.settings.watchface) {
                ForEach(GarminWatchface.allCases) { Text($0.displayName).tag($0) }
            }
            .onChange(of: model.settings.watchface) { oldValue, newValue in
                guard oldValue != newValue else { return }
                model.settings.isWatchfaceDataEnabled = false
                confirmingWatchfaceSwitch = true
            }
            Toggle(LocalizedString("Send to Watchface", comment: "Garmin settings: watchface data toggle"), isOn: $model.settings.isWatchfaceDataEnabled)
        } header: {
            Text(LocalizedString("Watch Apps", comment: "Garmin settings: watch apps section"))
        } footer: {
            Text(LocalizedString("Turn off Send to Watchface to use only datafields. Complication is a watch app that puts the values in any watchface's complications.", comment: "Garmin settings: watch apps footer"))
        }
    }

    /// A checkmark row per datafield: any of them, or none.
    private var datafieldsSection: some View {
        Section {
            ForEach(GarminDatafield.selectableCases) { datafield in
                let isChosen = model.settings.datafields.contains(datafield)
                Button {
                    model.settings.toggleDatafield(datafield)
                } label: {
                    HStack {
                        Text(datafield.displayName)
                            .foregroundStyle(Color.primary)
                        Spacer()
                        if isChosen {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        } header: {
            Text(LocalizedString("Datafields", comment: "Garmin settings: datafields section"))
        } footer: {
            Text(LocalizedString("Choose the datafields you use in activities on the watch, or none. LoopGraph isn't in the Connect IQ store: build it from its source and install it on the watch yourself.", comment: "Garmin settings: datafields footer"))
        }
    }

    private var commandsSection: some View {
        Section {
            Toggle(LocalizedString("Enable Watch Commands", comment: "Garmin settings: commands toggle"), isOn: $model.settings.isCommandControlEnabled)
            SettingDescription(text: Text(LocalizedString("Log carbs and start or stop presets from one Garmin watch.", comment: "Garmin settings: commands description"))) {
                GarminCommandsHelpView()
            }
            if model.settings.isCommandControlEnabled, model.devices.isEmpty {
                Text(LocalizedString("Add a Garmin watch above to use commands.", comment: "Garmin settings: commands on without a watch"))
                    .font(.footnote)
                    .foregroundStyle(.red)
            } else if model.settings.isCommandControlEnabled {
                LabeledContent(
                    LocalizedString("Watch App", comment: "Garmin settings: the one watch app that may send commands"),
                    value: GarminCommandApp(model.settings).displayName
                )
                Picker(LocalizedString("Command Watch", comment: "Garmin settings: the one watch that may send commands"), selection: $model.settings.commandWatchID) {
                    Text(LocalizedString("None", comment: "Garmin settings: no command watch")).tag(UUID?.none)
                    ForEach(model.devices, id: \.uuid) { device in
                        Text(device.friendlyName ?? device.modelName ?? "").tag(device.uuid as UUID?)
                    }
                }
                if model.settings.commandWatchID == nil {
                    Text(LocalizedString("No watch can send commands until you pick one.", comment: "Garmin settings: no command watch picked"))
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        } header: {
            Text(LocalizedString("Commands", comment: "Garmin settings: commands section"))
        } footer: {
            Text(LocalizedString("Only turn this on in the app that runs your pump.", comment: "Garmin settings: commands warning")).bold()
        }
    }

    /// What the chosen watchface and datafields read. The watchface counts even while
    /// Send to Watchface is off, so the settings don't vanish during a switch.
    private var content: GarminPayloadContent { model.settings.payloadContent }

    /// Each setting shows only when a chosen app reads it; a hidden one keeps its value.
    private var displaySection: some View {
        Section {
            if content.contains(.attributes) {
                Picker(LocalizedString("Primary Value", comment: "Garmin settings: primary attribute"), selection: $model.settings.primaryAttributeChoice) {
                    ForEach(GarminPrimaryAttributeChoice.allCases) { Text($0.displayName).tag($0) }
                }
                Picker(LocalizedString("Secondary Value", comment: "Garmin settings: secondary attribute"), selection: $model.settings.secondaryAttributeChoice) {
                    ForEach(GarminSecondaryAttributeChoice.allCases) { Text($0.displayName).tag($0) }
                }
            }
            if content.contains(.colorScheme) {
                Picker(LocalizedString("Glucose Colors", comment: "Garmin settings: glucose colour scheme"), selection: $model.settings.glucoseColorScheme) {
                    ForEach(GarminGlucoseColorScheme.allCases) { Text($0.displayName).tag($0) }
                }
            }
        } header: {
            Text(LocalizedString("Display", comment: "Garmin settings: display section"))
        } footer: {
            if content.contains(.attributes) {
                Text(String(
                    format: LocalizedString("Primary and Secondary Value show on %@.", comment: "Garmin settings: display footer, the watch apps that show them"),
                    ListFormatter.localizedString(byJoining: attributeApps)
                ))
            }
        }
    }

    /// The chosen watchface and datafields, and the command app, that show the Primary and Secondary Value.
    private var attributeApps: [String] {
        var apps: [String] = []
        let watchface = model.settings.watchface
        if watchface.payloadContent.contains(.attributes) {
            apps.append(String(format: LocalizedString("%@ (watchface)", comment: "Garmin settings: a watchface in the display footer"), watchface.displayName))
        }
        for datafield in model.settings.datafields where datafield.payloadContent.contains(.attributes) {
            apps.append(String(format: LocalizedString("%@ (datafield)", comment: "Garmin settings: a datafield in the display footer"), datafield.displayName))
        }
        if GarminCommandApp(model.settings) == .watchControls {
            apps.append(GarminWatchControls.displayName)
        }
        return apps
    }

    /// Its own section: one feature, its settings and its own note, shown only when a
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
        } header: {
            Text(LocalizedString("Time in Range", comment: "Garmin settings: time in range section"))
        } footer: {
            Text(LocalizedString("The share of glucose readings below, in and above the range.", comment: "Garmin settings: time in range footer"))
        }
    }
}
