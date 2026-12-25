import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var micStore: MicStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                audio
                network
                Section {
                    Toggle("Monitor in headphones", isOn: $settingsStore.settings.monitoring)
                    if micStore.monitoringBlocked {
                        Text("Connect headphones to hear yourself; the speaker would feed back into the mic.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    Toggle("Keep a backup recording while streaming", isOn: $settingsStore.settings.backupRecording)
                    if settingsStore.settings.backupRecording {
                        Text("WAV files land in Files → On My iPhone → Remote Mic → Recordings.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } header: { Text("Monitoring & backup") }

                Section {
                    Toggle("Push to talk (hold to speak)", isOn: $settingsStore.settings.pushToTalk)
                    Toggle("Keep screen awake while on", isOn: $settingsStore.settings.keepAwake)
                    Toggle("Start listening when app opens", isOn: $settingsStore.settings.startOnLaunch)
                } footer: {
                    Text(micStore.phase.isActive ? "Gain, gate, AGC and mute apply immediately; ports, mode, bit rate and frame size apply the next time you press Start." : "")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .onAppear { micStore.refreshInputs() }
        }
    }

    private var audio: some View {
        Section("Audio") {
            Picker("Mode", selection: Binding(
                get: { settingsStore.settings.mode },
                set: { settingsStore.settings.select(mode: $0) })) {
                ForEach(MicSettings.Mode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Microphone", selection: $settingsStore.settings.preferredInputUID) {
                Text("Automatic").tag(String?.none)
                ForEach(micStore.inputs) { Text("\($0.name) · \($0.kindLabel)").tag(Optional($0.id)) }
            }
            VStack(alignment: .leading) {
                Text("Gain: \(SettingsLogic.gainLabel(settingsStore.settings.gainDecibels))")
                Slider(value: $settingsStore.settings.gainDecibels, in: MicSettings.gainRange, step: 1)
            }
            if settingsStore.settings.mode == .voice {
                Toggle("Noise gate", isOn: $settingsStore.settings.noiseGate)
                if settingsStore.settings.noiseGate {
                    VStack(alignment: .leading) {
                        Text("Sensitivity: cut below \(Int(settingsStore.settings.gateThresholdDecibels)) dB")
                        Slider(value: $settingsStore.settings.gateThresholdDecibels, in: MicSettings.gateRange, step: 1)
                    }
                }
                Toggle("Auto gain (keep speech level steady)", isOn: $settingsStore.settings.autoGain)
            }
            Picker("Bit rate", selection: $settingsStore.settings.bitRate) {
                ForEach(MicSettings.bitRates, id: \.self) { Text("\($0 / 1000) kbps").tag($0) }
            }
            Picker("Frame size", selection: $settingsStore.settings.frameMs) {
                ForEach(MicSettings.frameOptions, id: \.self) { Text($0 == 10 ? "10 ms (low latency)" : "20 ms (standard)").tag($0) }
            }
        }
    }

    private var network: some View {
        Section {
            PortField(title: "Control port (TCP)", value: $settingsStore.settings.controlPort)
            PortField(title: "Media port (UDP)", value: $settingsStore.settings.mediaPort)
        } header: { Text("Network") } footer: {
            Text("Match these to the PC client. The current WO Mic client uses 8125 and 60000; older clients used 1488 and 49152.")
        }
    }
}

struct PortField: View {
    let title: String
    @Binding var value: UInt16
    @State private var text = ""

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField("Port", text: $text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 90)
                .onAppear { text = String(value) }
                .onChange(of: text) { _, newValue in
                    if let port = SettingsLogic.port(from: newValue) { value = port }
                }
        }
    }
}

/// Pure parsing/formatting for the settings screen.
enum SettingsLogic {
    static func port(from text: String) -> UInt16? {
        guard let number = Int(text.trimmingCharacters(in: .whitespaces)), (1024 ... 65535).contains(number) else { return nil }
        return UInt16(number)
    }

    static func gainLabel(_ decibels: Float) -> String {
        decibels == 0 ? "0 dB" : String(format: "%+.0f dB", decibels)
    }
}
