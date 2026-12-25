import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settingsStore: SettingsStore
    @EnvironmentObject private var micStore: MicStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PortField(title: "Control port (TCP)", value: $settingsStore.settings.controlPort)
                    PortField(title: "Media port (UDP)", value: $settingsStore.settings.mediaPort)
                } header: { Text("Network") } footer: {
                    Text("Match these to the PC client. The current WO Mic client uses 8125 and 60000; older clients used 1488 and 49152.")
                }

                Section("Audio") {
                    Picker("Bit rate", selection: $settingsStore.settings.bitRate) {
                        ForEach(MicSettings.bitRates, id: \.self) { Text("\($0 / 1000) kbps").tag($0) }
                    }
                    VStack(alignment: .leading) {
                        Text("Gain: \(SettingsLogic.gainLabel(settingsStore.settings.gainDecibels))")
                        Slider(value: $settingsStore.settings.gainDecibels, in: MicSettings.gainRange, step: 1)
                    }
                    Toggle("Noise suppression & echo cancel", isOn: $settingsStore.settings.voiceProcessing)
                }

                Section {
                    Toggle("Keep screen awake while on", isOn: $settingsStore.settings.keepAwake)
                    Toggle("Start listening when app opens", isOn: $settingsStore.settings.startOnLaunch)
                } footer: {
                    Text(micStore.phase.isActive ? "Gain applies immediately; other changes apply the next time you press Start." : "")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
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
