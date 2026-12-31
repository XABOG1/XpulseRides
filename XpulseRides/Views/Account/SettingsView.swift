import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState

    @State private var requireDashboard = true
    @State private var autoRecord = true
    @State private var voiceEnabled = true
    @State private var autoReroute = true
    @State private var showStraightWhenFar = true
    @State private var showLockScreenNav = true
    @State private var forwardWhatsApp = true
    @State private var forwardWhatsAppBusiness = true
    @State private var mapStyle: OSMMapStyle = .standard
    @State private var efficiencyText = "35.0"
    @State private var priceText = ""
    @State private var currencySymbol = "$"

    var body: some View {
        NavigationStack {
            Form {
                Section("Navegación y tablero") {
                    Toggle("Exigir tablero conectado para iniciar ruta", isOn: $requireDashboard)
                    Toggle("Grabar trayectos libres automáticamente al conectar", isOn: $autoRecord)
                    Toggle("Indicaciones de voz en español", isOn: $voiceEnabled)
                    Toggle("Recálculo automático si salgo de la ruta", isOn: $autoReroute)
                    Toggle("Mostrar \"Recto\" en tramos largos (> 250 m)", isOn: $showStraightWhenFar)
                    Toggle("Seguimiento en pantalla bloqueada", isOn: $showLockScreenNav)
                    Picker("Mapa OpenStreetMap", selection: $mapStyle) {
                        ForEach(OSMMapStyle.allCases) { style in
                            Label(style.displayName, systemImage: style.systemImage)
                                .tag(style)
                        }
                    }
                }

                Section {
                    Toggle("Alertas de WhatsApp", isOn: $forwardWhatsApp)
                    Toggle("Alertas de WhatsApp Business", isOn: $forwardWhatsAppBusiness)
                } header: {
                    Text("Notificaciones en tablero")
                } footer: {
                    Text("Por restricciones de seguridad de iOS, ninguna app externa puede leer mensajes de WhatsApp directamente. Para el tablero real de la Xpulse 200 activa \"Compartir notificaciones del sistema\" (ANCS) en Ajustes del iPhone → Bluetooth → [Tu moto]. Los interruptores de arriba controlan las alertas enviadas mediante protocolo XN / enlace xpulserides://notify.")
                }

                Section("Estimación de combustible") {
                    HStack {
                        Text("Rendimiento (km/L)")
                        Spacer()
                        TextField("35.0", text: $efficiencyText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                    }
                    HStack {
                        Text("Precio por litro (opcional)")
                        Spacer()
                        TextField("Ej. 4100", text: $priceText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                    }
                    HStack {
                        Text("Símbolo de moneda")
                        Spacer()
                        TextField("$", text: $currencySymbol)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 60)
                    }
                }

                Section("Acerca de") {
                    LabeledContent("Aplicación", value: AppConfig.appDisplayName)
                    LabeledContent("Versión", value: AppConfig.appVersion)
                }
            }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        var updated = appState.settings
                        updated.requireDashboardToStartRoute = requireDashboard
                        updated.autoRecordFreeRideWhenConnected = autoRecord
                        updated.voiceGuidanceEnabled = voiceEnabled
                        updated.autoRerouteEnabled = autoReroute
                        updated.showStraightWhenFar = showStraightWhenFar
                        updated.showLockScreenNavigation = showLockScreenNav
                        updated.forwardWhatsAppNotifications = forwardWhatsApp
                        updated.forwardWhatsAppBusinessNotifications = forwardWhatsAppBusiness
                        updated.mapStyle = mapStyle
                        let parsedEfficiency = Double(efficiencyText.replacingOccurrences(of: ",", with: ".")) ?? 35.0
                        updated.fuelEfficiencyKmPerLiter = max(1.0, parsedEfficiency)
                        let trimmedPrice = priceText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmedPrice.isEmpty {
                            updated.fuelPricePerLiter = nil
                        } else if let parsedPrice = Double(trimmedPrice.replacingOccurrences(of: ",", with: ".")), parsedPrice > 0 {
                            updated.fuelPricePerLiter = parsedPrice
                        } else {
                            updated.fuelPricePerLiter = nil
                        }
                        updated.currencySymbol = currencySymbol.isEmpty ? "$" : currencySymbol
                        appState.updateSettings(updated)
                        appState.showToast("Ajustes guardados")
                        dismiss()
                    }
                }
            }
            .onAppear {
                let s = appState.settings
                requireDashboard = s.requireDashboardToStartRoute
                autoRecord = s.autoRecordFreeRideWhenConnected
                voiceEnabled = s.voiceGuidanceEnabled
                autoReroute = s.autoRerouteEnabled
                showStraightWhenFar = s.showStraightWhenFar
                showLockScreenNav = s.showLockScreenNavigation
                forwardWhatsApp = s.forwardWhatsAppNotifications
                forwardWhatsAppBusiness = s.forwardWhatsAppBusinessNotifications
                mapStyle = s.mapStyle
                efficiencyText = String(format: "%.1f", s.fuelEfficiencyKmPerLiter)
                priceText = s.fuelPricePerLiter.map { String(format: "%.0f", $0) } ?? ""
                currencySymbol = s.currencySymbol
            }
        }
    }
}
