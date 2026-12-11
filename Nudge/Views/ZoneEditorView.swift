import SwiftUI
import MapKit
import NudgeCore

struct ZoneEditorView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var symbol: String
    @State private var coordinate: CLLocationCoordinate2D
    @State private var radiusMeters: Double
    @State private var cameraPosition: MapCameraPosition

    private let existingID: UUID?
    private let onSave: ((UUID) -> Void)?
    @State private var hasPosition: Bool
    @State private var awaitingLocation = false
    @State private var deleting = false

    private let symbols = [
        ("house.fill", "Zuhause"),
        ("briefcase.fill", "Arbeit"),
        ("building.2.fill", "Büro"),
        ("cup.and.saucer.fill", "Café"),
        ("bed.double.fill", "Schlafzimmer"),
        ("mappin.circle.fill", "Ort")
    ]

    init(zone: LocationZone?, defaultLocation: CLLocation?, onSave: ((UUID) -> Void)? = nil) {
        self.onSave = onSave
        _hasPosition = State(initialValue: zone != nil || defaultLocation != nil)
        self.existingID = zone?.id
        self._name = State(initialValue: zone?.name ?? "Zuhause")
        self._symbol = State(initialValue: zone?.symbol ?? "house.fill")
        let initialCoord: CLLocationCoordinate2D
        if let zone {
            initialCoord = CLLocationCoordinate2D(latitude: zone.latitude, longitude: zone.longitude)
        } else if let defaultLocation {
            initialCoord = defaultLocation.coordinate
        } else {
            // Sensible default (Germany) until user taps "Aktuellen Standort"
            initialCoord = CLLocationCoordinate2D(latitude: 52.5200, longitude: 13.4050)
        }
        self._coordinate = State(initialValue: initialCoord)
        self._radiusMeters = State(initialValue: zone?.radiusMeters ?? 150)
        self._cameraPosition = State(
            initialValue: .region(
                MKCoordinateRegion(
                    center: initialCoord,
                    latitudinalMeters: 600,
                    longitudinalMeters: 600
                )
            )
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name & Symbol") {
                    TextField("z. B. Zuhause oder Arbeit", text: $name)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(symbols, id: \.0) { sym, label in
                                Button {
                                    symbol = sym
                                    if name.isEmpty || symbols.map(\.1).contains(name) {
                                        name = label
                                    }
                                } label: {
                                    VStack(spacing: 4) {
                                        Image(systemName: sym)
                                            .font(.title3)
                                        Text(label)
                                            .font(.caption2)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(
                                        symbol == sym ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08),
                                        in: RoundedRectangle(cornerRadius: 10)
                                    )
                                    .foregroundStyle(symbol == sym ? Color.accentColor : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section {
                    MapReader { proxy in
                        Map(position: $cameraPosition) {
                            Annotation(name.isEmpty ? "Ort" : name, coordinate: coordinate) {
                                Image(systemName: symbol)
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                    .padding(8)
                                    .background(Color.accentColor, in: Circle())
                                    .shadow(radius: 3)
                            }
                            MapCircle(center: coordinate, radius: radiusMeters)
                                .foregroundStyle(Color.accentColor.opacity(0.18))
                                .stroke(Color.accentColor, lineWidth: 2)
                        }
                        .frame(height: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .onTapGesture { point in
                            if let tapped = proxy.convert(point, from: .local) {
                                coordinate = tapped
                                hasPosition = true
                                awaitingLocation = false
                            }
                        }
                    }

                    Button {
                        awaitingLocation = true
                        appState.locationManager.requestOneTimeLocation()
                        if appState.locationManager.locationError != nil { awaitingLocation = false }
                    } label: {
                        Label(awaitingLocation ? "Standort wird gesucht …" : "Aktuellen Standort verwenden", systemImage: "location.fill")
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Radius")
                            Spacer()
                            Text("\(Int(radiusMeters)) m")
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $radiusMeters, in: 100...500, step: 25)
                    }
                } header: {
                    Text("Position auf der Karte")
                } footer: {
                    Text(appState.locationManager.locationError ?? "Tippe auf die Karte oder nutze deinen aktuellen Standort.")
                }

                if let existingID,
                   let existing = appState.config.zones.first(where: { $0.id == existingID }) {
                    Section {
                        Button("Ort löschen", role: .destructive) { deleting = true }
                        .confirmationDialog("Ort löschen? Verknüpfte Regeln und Budgets gelten danach überall.", isPresented: $deleting, titleVisibility: .visible) {
                            Button("Ort löschen", role: .destructive) {
                                appState.deleteZone(existing)
                                dismiss()
                            }
                        }
                    }
                }
            }
            .nudgeForm()
            .onChange(of: appState.locationManager.lastLocation) { _, location in
                guard awaitingLocation, let location else { return }
                awaitingLocation = false
                hasPosition = true
                coordinate = location.coordinate
                let span = max(400, radiusMeters * 3.5)
                cameraPosition = .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: span, longitudinalMeters: span))
            }
            .onChange(of: appState.locationManager.locationError) { _, error in
                if error != nil { awaitingLocation = false }
            }
            .navigationTitle(existingID == nil ? "Neuer Ort" : "Ort bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let zone = LocationZone(
                            id: existingID ?? UUID(),
                            name: cleaned.isEmpty ? "Mein Ort" : cleaned,
                            latitude: coordinate.latitude,
                            longitude: coordinate.longitude,
                            radiusMeters: radiusMeters,
                            symbol: symbol
                        )
                        appState.upsertZone(zone)
                        onSave?(zone.id)
                        dismiss()
                    }
                    .fontWeight(.semibold).disabled(!hasPosition || awaitingLocation)
                }
            }
        }
    }
}
