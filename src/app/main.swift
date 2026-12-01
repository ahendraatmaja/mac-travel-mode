// Travel Mode: a small native front end for the `travel-mode` script bundled in Resources/bin.
// Window with the standard close / minimise / zoom buttons, plus an optional menu bar icon.
//
//   TravelMode                          normal launch
//   TravelMode --snapshot out.png [--dark] [--demo]   render the window content to a PNG and exit
//                                                      (--demo uses sample data, for the README;
//                                                      --away: not on the hotspot; --sheet: the
//                                                      hotspot sheet instead of the window)
import AppKit
import SwiftUI

// MARK: - Shell

enum Shell {
    @discardableResult
    static func run(_ path: String, _ args: [String] = [], input: String? = nil) -> (status: Int32, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        let stdin = Pipe()
        if input != nil { p.standardInput = stdin }
        do { try p.run() } catch { return (-1, error.localizedDescription) }
        if let input = input {   // short text only (a name and a password), so this can't fill the pipe
            stdin.fileHandleForWriting.write(Data(input.utf8))
            try? stdin.fileHandleForWriting.close()
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let out = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return (p.terminationStatus, out)
    }
}

// MARK: - Update check

/// Asks GitHub for the latest published release of this app's repository (Info.plist key
/// TMUpdateRepo, "owner/name") and compares it with the running version. It only reads: nothing
/// is downloaded or installed, and the request carries no cookies or identifiers.
enum UpdateCheck {
    enum Result {
        case upToDate(String)
        case available(version: String, page: URL)
        case failed(String)
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static var repo: String? {
        guard let r = Bundle.main.object(forInfoDictionaryKey: "TMUpdateRepo") as? String,
              r.range(of: #"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$"#, options: .regularExpression) != nil
        else { return nil }
        return r
    }

    /// The releases page, built only from the repo name fixed in Info.plist at build time (never from
    /// a network answer), so people can always check for themselves.
    static var releasesPage: URL? {
        repo.flatMap { URL(string: "https://github.com/\($0)/releases") }
    }

    /// "1.10.0" is newer than "1.9.2". A leading "v" and any "-suffix" are ignored.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ v: String) -> [Int] {
            let core = v.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")).split(separator: "-").first ?? ""
            return core.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        }
        let a = parts(candidate), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// Plain-language reasons for the usual ways a check fails on the road.
    static func explain(_ error: Error) -> String {
        let reach = "Couldn't reach GitHub. Check your connection, then try again."
        let e = error as NSError
        guard e.domain == NSURLErrorDomain else { return reach }   // e.g. a firewall app blocked it
        switch e.code {
        case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorDataNotAllowed,
             NSURLErrorInternationalRoamingOff, NSURLErrorCallIsActive:
            return "No internet connection. Connect to Wi-Fi or your hotspot, then try again."
        case NSURLErrorTimedOut:
            return "GitHub didn't answer in time. Check your connection, then try again."
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted,
             NSURLErrorServerCertificateHasBadDate, NSURLErrorServerCertificateHasUnknownRoot,
             NSURLErrorServerCertificateNotYetValid:
            return "Couldn't connect to GitHub securely. On hotel or airport Wi-Fi, sign in to the network first."
        default:
            return reach
        }
    }

    static func explain(status: Int) -> String {
        switch status {
        case 404: return "No published release was found on GitHub."
        case 403, 429: return "GitHub is limiting requests right now. Try again in a few minutes."
        case 500...599: return "GitHub is having trouble right now. Try again later."
        case 200: return "Got a web page instead of GitHub's answer. On hotel or airport Wi-Fi, sign in to the network first."
        default: return "GitHub sent an unexpected answer (HTTP \(status))."
        }
    }

    static func check(completion: @escaping (Result) -> Void) {
        let current = currentVersion
        guard let repo = repo, let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            completion(.failed("This copy of Travel Mode has no update source."))
            return
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("TravelMode/\(current)", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral)
        session.dataTask(with: request) { data, response, error in
            func finish(_ result: Result) {
                session.finishTasksAndInvalidate()
                DispatchQueue.main.async { completion(result) }
            }
            if let error = error { return finish(.failed(explain(error))) }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200, let data = data,
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let tag = json["tag_name"] as? String
            else { return finish(.failed(explain(status: status))) }
            let version = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            guard version.range(of: #"^[0-9][0-9A-Za-z.-]{0,31}$"#, options: .regularExpression) != nil else {
                return finish(.failed("GitHub sent an unexpected version number."))
            }
            guard isNewer(version, than: current) else { return finish(.upToDate(current)) }
            // Only ever open a page of this app's own repository.
            var page = releasesPage!
            if let s = json["html_url"] as? String, let u = URL(string: s),
               s.lowercased().hasPrefix("https://github.com/\(repo.lowercased())/releases/") {
                page = u
            }
            finish(.available(version: version, page: page))
        }.resume()
    }
}

struct AvailableUpdate: Equatable {
    let version: String
    let page: URL
}

// MARK: - Model

final class TravelModel: ObservableObject {
    struct State {
        var isOn = false
        var watching = true             // the lid-lock watcher is running (only checked while on)
        var wifiState = "none"          // hotspot | other | off | none
        var wifiMessage = "Checking…"
        var battery = ""
        var pluggedIn = false
        var hotspot = ""                // name of the saved hotspot, "" = none saved
        var hotspotReadable = true      // false: saved by another version, so its password can't be read
        var hotspotRefused = false      // true: the hotspot refused the saved password at the last join
    }

    @Published private(set) var state = State()
    @Published var busy = false
    @Published var note = ""
    @Published var showInMenuBar: Bool {
        didSet {
            UserDefaults.standard.set(showInMenuBar, forKey: "showInMenuBar")
            onMenuBarChange?(showInMenuBar)
        }
    }

    enum UpdateStatus: Equatable {
        case idle, checking, upToDate
        case available(AvailableUpdate)
        case failed(String)
    }
    /// Changes only when the user clicks Check for Updates: Travel Mode never checks on its own.
    @Published private(set) var updateStatus = UpdateStatus.idle
    var update: AvailableUpdate? {
        if case .available(let u) = updateStatus { return u }
        return nil
    }

    @Published var showingHotspot = false
    let hotspotForm = HotspotForm()

    var onMenuBarChange: ((Bool) -> Void)?
    var onChange: (() -> Void)?

    let tool: String
    /// Keeps the saved hotspot in the login keychain and joins it. The password goes to it on
    /// standard input and never comes back out.
    let hotspotTool: String
    private var timer: Timer?
    private var refreshing = false

    init() {
        tool = Bundle.main.resourceURL!.appendingPathComponent("bin/travel-mode").path
        hotspotTool = Bundle.main.resourceURL!.appendingPathComponent("bin/hotspot").path
        showInMenuBar = UserDefaults.standard.bool(forKey: "showInMenuBar")
    }

    func checkForUpdates() {
        guard updateStatus != .checking else { return }
        updateStatus = .checking
        UpdateCheck.check { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .available(let v, let page): self.updateStatus = .available(AvailableUpdate(version: v, page: page))
            case .upToDate: self.updateStatus = .upToDate
            case .failed(let why): self.updateStatus = .failed(why)
            }
            self.onChange?()
        }
    }

    static func read(tool: String, hotspotTool: String) -> State {
        var s = State()
        let saved = Shell.run(hotspotTool, ["status"])   // 0 = ready, 6 = unreadable, 7 = refused, 3 = none
        if [0, 6, 7].contains(saved.status) {
            s.hotspot = saved.out
            s.hotspotReadable = saved.status != 6
            s.hotspotRefused = saved.status == 7
        }
        s.isOn = Shell.run(tool, ["is-on"]).status == 0
        if s.isOn { s.watching = Shell.run(tool, ["is-watching"]).status == 0 }
        let wifi = Shell.run(tool, ["wifi"]).out.components(separatedBy: "\t")
        s.wifiState = wifi.first ?? "none"
        if wifi.count > 1 { s.wifiMessage = String(wifi[1].drop(while: { !$0.isLetter })) }
        let batt = Shell.run("/usr/bin/pmset", ["-g", "batt"]).out
        if let r = batt.range(of: #"\d+%"#, options: .regularExpression) {
            s.battery = String(batt[r])
        } else {
            s.battery = "No battery"
        }
        s.pluggedIn = batt.contains("AC Power")
        return s
    }

    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        let tool = self.tool, hotspotTool = self.hotspotTool
        DispatchQueue.global(qos: .userInitiated).async {
            let s = TravelModel.read(tool: tool, hotspotTool: hotspotTool)
            DispatchQueue.main.async {
                self.refreshing = false
                self.state = s
                self.onChange?()
            }
        }
    }

    func refreshNow() {
        state = TravelModel.read(tool: tool, hotspotTool: hotspotTool)
        onChange?()
    }

    func loadDemo(away: Bool = false) { // sample data for README screenshots (away: not on the hotspot)
        state = away
            ? State(isOn: true, wifiState: "other", wifiMessage: "On Hotel Guest, not your iPhone hotspot",
                    battery: "82%", pluggedIn: false, hotspot: "My iPhone")
            : State(isOn: true, wifiState: "hotspot", wifiMessage: "On your iPhone hotspot (My iPhone)",
                    battery: "82%", pluggedIn: false, hotspot: "My iPhone")
    }

    func startTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func setOn(_ on: Bool) { perform([on ? "on" : "off"]) }

    // MARK: Saved hotspot

    func joinHotspot() { perform(["join"]) }

    func beginHotspotSetup() {
        hotspotForm.name = suggestedHotspotName
        hotspotForm.password = ""
        hotspotForm.problem = ""
        hotspotForm.working = false
        hotspotForm.showPassword = false
        showingHotspot = true
    }

    /// A name to start the setup sheet with: the saved one, or the hotspot this Mac is on right now.
    var suggestedHotspotName: String {
        if !state.hotspot.isEmpty { return state.hotspot }
        guard onHotspot else { return "" }
        let wifiname = (tool as NSString).deletingLastPathComponent + "/wifiname"
        let r = Shell.run(wifiname)
        return r.status == 0 ? r.out : ""
    }

    /// Hands the name and password to the helper, which checks them and saves them in the keychain.
    /// `done` gets nil, or one line saying what was wrong.
    func saveHotspot(name: String, password: String, done: @escaping (String?) -> Void) {
        let lines = [name, password]
        guard !lines.contains(where: { $0.contains(where: \.isNewline) }) else {
            return done("The name and the password are one line each.")
        }
        let helper = hotspotTool
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Shell.run(helper, ["set"], input: lines.joined(separator: "\n") + "\n")
            DispatchQueue.main.async {
                self.refreshNow()
                done(r.status == 0 ? nil : (r.out.isEmpty ? "Couldn't save the hotspot." : r.out))
            }
        }
    }

    func forgetHotspot(done: @escaping (String?) -> Void) {
        let helper = hotspotTool
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Shell.run(helper, ["forget"])
            DispatchQueue.main.async {
                self.refreshNow()
                done(r.status == 0 ? nil : "Couldn't delete the saved hotspot. Delete \"Travel Mode hotspot\" in Keychain Access.")
            }
        }
    }

    private func perform(_ args: [String]) {
        busy = true
        note = ""
        let tool = self.tool
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Shell.run(tool, args)
            DispatchQueue.main.async {
                self.busy = false
                self.note = r.status == 0 ? "" : (r.out.components(separatedBy: "\n").last ?? "Nothing changed.")
                self.refresh()
            }
        }
    }

    // Presentation helpers
    var onHotspot: Bool { state.wifiState == "hotspot" }
    var hasHotspot: Bool { !state.hotspot.isEmpty }
    /// The saved password can't be used as it is: unreadable here, or the hotspot refused it.
    var hotspotNeedsPassword: Bool { hasHotspot && (!state.hotspotReadable || state.hotspotRefused) }
    /// A hotspot is saved, its password is readable, and we aren't on it already.
    var canJoin: Bool { hasHotspot && state.hotspotReadable && !onHotspot }
    /// Travel Mode can't use a hotspot password that came from iCloud; only the Wi-Fi menu (and
    /// macOS's own auto-join) can. It joins by itself only with a password saved here.
    var joinHint: String? {
        if onHotspot || canJoin { return nil }
        return hasHotspot ? "Join your iPhone hotspot from the Wi-Fi menu in the menu bar."
            : "Join it from the Wi-Fi menu in the menu bar, or save your hotspot below to join from here."
    }
    var hotspotCaption: String {
        if !hasHotspot {
            return "Save your iPhone hotspot's name and password, and Travel Mode can join it and rejoin it after a drop."
        }
        if !state.hotspotReadable { return "This version of Travel Mode can't read the saved password. Enter it again." }
        if state.hotspotRefused {
            return "Your iPhone refused the saved password, so Travel Mode can't join it. Enter it again, exactly as Settings > Personal Hotspot shows it."
        }
        return "While Travel Mode is on, it joins this hotspot when Wi-Fi drops."
    }
    var lidLockBroken: Bool { state.isOn && !state.watching }
    var batterySymbol: String {
        if state.pluggedIn { return "battery.100.bolt" }
        let n = Int(state.battery.prefix { $0.isNumber }) ?? 100
        if n >= 88 { return "battery.100" }
        if n >= 63 { return "battery.75" }
        if n >= 38 { return "battery.50" }
        if n >= 13 { return "battery.25" }
        return "battery.0"
    }
}

// MARK: - Views

struct InfoRow: View {
    let symbol: String
    let tint: Color
    let title: String
    let value: String
    var detail: String? = nil
    var actionTitle: String? = nil
    var action: () -> Void = {}

    var body: some View {
        HStack(alignment: detail == nil && actionTitle == nil ? .center : .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(tint)
                .frame(width: 22)
            Text(title)
                .foregroundColor(.secondary)
                .frame(width: 62, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let actionTitle = actionTitle {
                    Button(actionTitle, action: action)
                        .controlSize(.small)
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 9)
    }
}

struct UpdateStatusLine: View {
    let status: TravelModel.UpdateStatus

    var body: some View {
        switch status {
        case .idle: caption("Connects to GitHub only when you click.")
        case .checking: caption("Checking…")
        case .upToDate: caption("You're up to date.")
        case .failed(let why):
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
                    caption("Couldn't check. \(why)")
                }
                if let page = UpdateCheck.releasesPage {
                    Link("See the latest version on GitHub", destination: page)
                        .padding(.leading, 16)   // line up with the message, past the icon
                }
            }
            .font(.caption)
        case .available(let u):
            HStack(spacing: 4) {
                Text("Version \(u.version) is available.")
                Link("View on GitHub", destination: u.page)
            }
            .font(.caption)
        }
    }

    func caption(_ text: String) -> some View {
        Text(text).font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// What the hotspot sheet is editing. (A plain observable object rather than @State: @State needs
/// a compiler plug-in that the Xcode Command Line Tools don't include.)
final class HotspotForm: ObservableObject {
    @Published var name = ""
    @Published var password = ""
    @Published var problem = ""
    @Published var working = false
    @Published var showPassword = false
}

/// Asks for the hotspot's name and Wi-Fi password. The password leaves this sheet only towards the
/// keychain helper, and is cleared here as soon as it has been handed over.
struct HotspotSheet: View {
    @ObservedObject var model: TravelModel
    @ObservedObject var form: HotspotForm

    private var cleanName: String { form.name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool {
        !cleanName.isEmpty && cleanName.utf8.count <= 32 && (8...63).contains(form.password.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your iPhone hotspot").font(.headline)
            Text("On your iPhone, open Settings > Personal Hotspot. It shows the Wi-Fi password, and the name other devices see.")
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                TextField("Name, for example My iPhone", text: $form.name)
                if form.showPassword {
                    TextField("Wi-Fi password", text: $form.password)
                } else {
                    SecureField("Wi-Fi password", text: $form.password)
                }
                Toggle("Show password", isOn: $form.showPassword)
                    .toggleStyle(.checkbox)
                    .font(.callout)
            }
            .textFieldStyle(.roundedBorder)
            .disableAutocorrection(true)
            Text("Saved in your Mac's keychain, where only Travel Mode can read it. Change it here if you change it on the iPhone.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !form.problem.isEmpty {
                Text(form.problem).font(.callout).foregroundColor(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if model.hasHotspot {
                    Button("Forget Hotspot") {
                        form.working = true
                        model.forgetHotspot { failure in finish(failure) }
                    }
                }
                Spacer()
                if form.working { ProgressView().controlSize(.small) }
                Button("Cancel") { form.password = ""; model.showingHotspot = false }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    form.working = true
                    model.saveHotspot(name: cleanName, password: form.password) { failure in finish(failure) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!valid)
            }
            .disabled(form.working)
        }
        .padding(20)
        .frame(width: 380)
    }

    private func finish(_ failure: String?) {
        form.working = false
        form.password = ""
        if let failure = failure { form.problem = failure } else { model.showingHotspot = false }
    }
}

struct ContentView: View {
    @ObservedObject var model: TravelModel

    var body: some View {
        let s = model.state
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Travel Mode").font(.title2.weight(.semibold))
                    HStack(spacing: 6) {
                        Circle()
                            .fill(s.isOn ? Color.green : Color.secondary.opacity(0.5))
                            .frame(width: 8, height: 8)
                        Text(s.isOn ? "On" : "Off").foregroundColor(.secondary)
                    }
                }
                Spacer()
            }

            VStack(spacing: 0) {
                InfoRow(symbol: model.lidLockBroken ? "exclamationmark.triangle.fill" : "lock.laptopcomputer",
                        tint: model.lidLockBroken ? .orange : (s.isOn ? .accentColor : .secondary),
                        title: "Lid",
                        value: model.lidLockBroken ? "Stays awake, but won't lock. Turn off and on again."
                            : (s.isOn ? "Stays awake, locks when closed" : "Sleeps when closed"))
                Divider().padding(.leading, 34)
                InfoRow(symbol: model.onHotspot ? "personalhotspot" : "wifi.exclamationmark",
                        tint: model.onHotspot ? .green : .orange,
                        title: "Wi-Fi",
                        value: s.wifiMessage,
                        detail: model.joinHint,
                        actionTitle: model.canJoin ? "Join \(s.hotspot)" : nil,
                        action: { model.joinHotspot() })
                    .disabled(model.busy)
                Divider().padding(.leading, 34)
                InfoRow(symbol: model.batterySymbol,
                        tint: .secondary,
                        title: "Battery",
                        value: s.pluggedIn ? "\(s.battery), plugged in" : s.battery)
            }
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(nsColor: .separatorColor), lineWidth: 0.5))

            HStack(spacing: 10) {
                Spacer()
                if model.busy { ProgressView().controlSize(.small) }
                Button(s.isOn ? "Turn Off" : "Turn On") { model.setOn(!s.isOn) }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .disabled(model.busy)

            if !model.note.isEmpty {
                Text(model.note).font(.callout).foregroundColor(.secondary)
            }

            Divider()

            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Show in menu bar")
                    Text("Keeps Travel Mode in the menu bar after you close this window.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle("Show in menu bar", isOn: $model.showInMenuBar)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        if model.hotspotNeedsPassword {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
                        }
                        Text(model.hasHotspot ? "Hotspot: \(s.hotspot)" : "Hotspot")
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Text(model.hotspotCaption)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button(!model.hasHotspot ? "Set Up…" : (model.hotspotNeedsPassword ? "Enter Password…" : "Change…")) {
                    model.beginHotspotSetup()
                }
            }

            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Version \(UpdateCheck.currentVersion)")
                    UpdateStatusLine(status: model.updateStatus)
                }
                Spacer()
                Button("Check for Updates") { model.checkForUpdates() }
                    .disabled(model.updateStatus == .checking)
            }
        }
        .padding(20)
        .frame(minWidth: 380, idealWidth: 400, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .sheet(isPresented: $model.showingHotspot) {
            HotspotSheet(model: model, form: model.hotspotForm)
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    let model = TravelModel()
    var window: NSWindow!
    var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMainMenu()
        buildWindow()
        model.onMenuBarChange = { [weak self] show in self?.setStatusItem(show) }
        model.onChange = { [weak self] in self?.updateStatusIcon() }
        setStatusItem(model.showInMenuBar)
        model.refresh()
        model.startTimer()
        showWindow()
        checkLocation()
        refreshWatcherIfNeeded()
    }

    /// Running from the disk image or a quarantine "translocated" copy, which disappear later.
    var isTemporaryLocation: Bool {
        let path = Bundle.main.bundlePath
        return path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/")
    }

    /// After an update or a move, a running watcher still uses the old copy's script. Restart it
    /// from this copy once (`_rewatch` does nothing while Travel Mode is off).
    func refreshWatcherIfNeeded() {
        guard !isTemporaryLocation else { return }
        let defaults = UserDefaults.standard
        let tool = model.tool, version = UpdateCheck.currentVersion
        guard defaults.string(forKey: "watcherTool") != tool || defaults.string(forKey: "watcherVersion") != version
        else { return }
        DispatchQueue.global(qos: .utility).async {
            guard Shell.run(tool, ["_rewatch"]).status == 0 else { return }
            DispatchQueue.main.async {
                defaults.set(tool, forKey: "watcherTool")
                defaults.set(version, forKey: "watcherVersion")
            }
        }
    }

    /// Opened straight from the disk image (or a quarantine "translocated" copy): the background
    /// watcher would point at a path that disappears, so ask the user to move the app first.
    func checkLocation() {
        guard isTemporaryLocation else { return }
        let alert = NSAlert()
        alert.messageText = "Move Travel Mode to Applications first"
        alert.informativeText = "Travel Mode is running from the disk image or a temporary location, and its background helper needs a permanent home.\n\nQuit, drag Travel Mode into the Applications folder, eject the disk image, then open Travel Mode from Applications."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Continue Anyway")
        if alert.runModal() == .alertFirstButtonReturn { NSApp.terminate(nil) }
    }

    @objc func uninstall() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Uninstall Travel Mode?"
        alert.informativeText = "This turns Travel Mode off so your Mac sleeps normally again, removes its background helper, the saved hotspot and settings, and moves the app to the Trash."
        alert.addButton(withTitle: "Uninstall")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        if Shell.run(model.tool, ["is-on"]).status == 0, Shell.run(model.tool, ["off"]).status != 0 {
            let stop = NSAlert()
            stop.messageText = "Travel Mode is still on"
            stop.informativeText = "Nothing was removed. Turning it off needs your Mac password."
            stop.runModal()
            return
        }
        Shell.run(model.tool, ["_uninstall"])
        window.setFrameAutosaveName("")
        if let id = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: id) }
        NSWorkspace.shared.recycle([Bundle.main.bundleURL]) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !model.showInMenuBar
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func windowWillClose(_ notification: Notification) {
        // With the menu bar icon on, closing the window keeps the app running without a Dock icon.
        if model.showInMenuBar { NSApp.setActivationPolicy(.accessory) }
    }

    @objc func showWindow() {
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        if #available(macOS 14.0, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        model.refresh()
    }

    func buildWindow() {
        let view = ContentView(model: model)
        window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.title = "Travel Mode"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setFrameAutosaveName("TravelModeMainWindow")
        if !window.setFrameUsingName("TravelModeMainWindow") { window.center() }
        // A frame remembered from an older version may be too short for what the window shows now.
        if let content = window.contentView {
            let fit = content.fittingSize, now = window.contentLayoutRect.size
            if now.height < fit.height || now.width < fit.width {
                window.setContentSize(NSSize(width: max(now.width, fit.width), height: max(now.height, fit.height)))
            }
        }
    }

    func buildMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Travel Mode",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        let updateItem = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdatesNow), keyEquivalent: "")
        updateItem.target = self
        appMenu.addItem(updateItem)
        appMenu.addItem(.separator())
        let uninstallItem = NSMenuItem(title: "Uninstall Travel Mode…", action: #selector(uninstall), keyEquivalent: "")
        uninstallItem.target = self
        appMenu.addItem(uninstallItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Travel Mode", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Travel Mode", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu
    }

    // MARK: Menu bar icon

    func setStatusItem(_ show: Bool) {
        if show, statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            let menu = NSMenu()
            menu.autoenablesItems = false
            menu.delegate = self
            item.menu = menu
            statusItem = item
            updateStatusIcon()
        } else if !show, let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        let on = model.state.isOn
        let image = NSImage(systemSymbolName: on ? "suitcase.rolling.fill" : "suitcase.rolling",
                            accessibilityDescription: "Travel Mode")
            ?? NSImage(systemSymbolName: on ? "suitcase.fill" : "suitcase", accessibilityDescription: "Travel Mode")
        image?.isTemplate = true
        button.image = image
        button.toolTip = on ? "Travel Mode is on" : "Travel Mode is off"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        model.refresh()
        let s = model.state
        menu.removeAllItems()

        func info(_ title: String) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        func action(_ title: String, _ selector: Selector, key: String = "", target: AnyObject? = nil) {
            let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
            item.target = target ?? self
            // Only Turn On/Off and Join wait for a running change to finish.
            item.isEnabled = !model.busy || (selector != #selector(toggleFromMenu) && selector != #selector(joinFromMenu))
            menu.addItem(item)
        }

        info(s.isOn ? "Travel Mode is On" : "Travel Mode is Off")
        if model.lidLockBroken { info("Lid lock isn't running: turn off and on again") }
        info("Wi-Fi: \(s.wifiMessage)")
        info("Battery: \(s.battery)\(s.pluggedIn ? ", plugged in" : "")")
        menu.addItem(.separator())
        action(s.isOn ? "Turn Off" : "Turn On", #selector(toggleFromMenu))
        if model.canJoin { action("Join \(s.hotspot)", #selector(joinFromMenu)) }
        menu.addItem(.separator())
        if let u = model.update { action("Version \(u.version) on GitHub…", #selector(openUpdatePage)) }
        action("Check for Updates…", #selector(checkForUpdatesNow))
        action("Open Travel Mode…", #selector(showWindow))
        let quit = NSMenuItem(title: "Quit Travel Mode", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @objc func toggleFromMenu() { model.setOn(!model.state.isOn) }
    @objc func joinFromMenu() { model.joinHotspot() }

    // MARK: Updates

    @objc func openUpdatePage() {
        if let u = model.update { NSWorkspace.shared.open(u.page) }
    }

    /// Menu items: open the window and check there, so the result shows next to the button.
    @objc func checkForUpdatesNow() {
        showWindow()
        model.checkForUpdates()
    }
}

// MARK: - Snapshot (docs and checks)

func snapshot(to path: String, dark: Bool, demo: Bool, away: Bool, sheet: Bool) -> Int32 {
    let model = TravelModel()
    if demo { model.loadDemo(away: away) } else { model.refreshNow() }
    if sheet { model.hotspotForm.name = model.state.hotspot }
    let content = sheet ? AnyView(HotspotSheet(model: model, form: model.hotspotForm))
        : AnyView(ContentView(model: model).frame(width: 400))
    let host = NSHostingView(rootView: content
        .background(Color(nsColor: .windowBackgroundColor)))
    host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let size = host.fittingSize
    let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: size.width, height: size.height),
                          styleMask: [.borderless], backing: .buffered, defer: false)
    window.appearance = host.appearance
    window.backgroundColor = dark ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.97, alpha: 1)
    window.contentView = host
    host.frame = NSRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    window.displayIfNeeded()
    guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return 1 }
    host.cacheDisplay(in: host.bounds, to: rep)
    guard let png = rep.representation(using: .png, properties: [:]) else { return 1 }
    do { try png.write(to: URL(fileURLWithPath: path)) } catch { return 1 }
    return 0
}

// MARK: - Entry point

let app = NSApplication.shared
let arguments = CommandLine.arguments
if arguments.contains("--check-update") { // prints the result of one update check, for testing
    UpdateCheck.check { result in
        switch result {
        case .available(let v, let page): print("available\t\(v)\t\(page.absoluteString)")
        case .upToDate(let v): print("current\t\(v)")
        case .failed(let why): print("failed\t\(why)")
        }
        exit(0)
    }
    RunLoop.main.run()
}
if let i = arguments.firstIndex(of: "--snapshot"), i + 1 < arguments.count {
    app.setActivationPolicy(.prohibited)
    exit(snapshot(to: arguments[i + 1], dark: arguments.contains("--dark"), demo: arguments.contains("--demo"),
                  away: arguments.contains("--away"), sheet: arguments.contains("--sheet")))
}
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
