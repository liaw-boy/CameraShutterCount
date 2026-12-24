import SwiftUI
import UniformTypeIdentifiers
import AppKit
import CameraShutterCore

public struct ContentView: View {
    @StateObject private var cameraManager = CameraManager.shared
    @StateObject private var updater = Updater.shared
    @State private var selectedTab: AppTab = .inspection
    @State private var isTargetedForDrop = false
    @State private var showLog = false
    @State private var dbSearchText = ""
    @State private var dbSelectedBrand: CameraBrand? = nil
    @State private var histSearchText = ""
    @State private var histSource: HistorySource = .all
    @State private var confirmClear = false
    @State private var copiedNotice = false
    @State private var copiedCommand = false
    @State private var analysisNumber = 0
    
    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "開發版"
    }
    
    /// The simulated cameras are a development aid: only shown when launched with CSC_DEMO=1.
    private var demoMode: Bool { ProcessInfo.processInfo.environment["CSC_DEMO"] == "1" }
    
    private var hasExifTool: Bool { cameraManager.exifToolURL != nil }
    
    public init() {}
    
    public enum AppTab: String, CaseIterable, Identifiable {
        case inspection = "快門檢測"
        case database = "型號壽命庫"
        case history = "檢測紀錄"
        
        public var id: String { rawValue }
        
        var icon: CSIcon {
            switch self {
            case .inspection: return .iris
            case .database: return .camera
            case .history: return .history
            }
        }
    }
    
    enum HistorySource: Hashable { case all, usb, file }
    
    public var body: some View {
        VStack(spacing: 0) {
            headerView
            tabSelectorView
            
            if let message = cameraManager.errorMessage {
                errorBanner(message)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 10)
            }
            
            ZStack {
                switch selectedTab {
                case .inspection: inspectionTabView
                case .database: databaseTabView
                case .history: historyTabView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            
            footerView
        }
        .frame(minWidth: 820, idealWidth: 860, minHeight: 820, idealHeight: 860)
        .background(CS.bg)
        .ignoresSafeArea(.container, edges: .top)
        .background(CSWindowConfigurator())
        .preferredColorScheme(.light)
    }
    
    // MARK: - Header
    private var headerView: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 38, height: 38)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(appTitle)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(CS.text)
                Text("專業相機快門檢測與壽命分析")
                    .font(.system(size: 13))
                    .foregroundColor(CS.textDim)
            }
            
            Spacer()
            
            HStack(spacing: 8) {
                Text(cameraManager.isConnected ? "已連線" : "未連線")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(cameraManager.isConnected ? CS.good : CS.textDim)
                
                if cameraManager.isConnected {
                    Button("中斷連線", action: disconnect)
                        .buttonStyle(CSButtonStyle(kind: .secondary))
                        .help("與相機中斷連線")
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 34)
        .padding(.bottom, 12)
    }
    
    private func disconnect() {
        cameraManager.disconnectCamera()
    }
    
    // MARK: - Tab selector
    private var tabSelectorView: some View {
        HStack(spacing: 6) {
        HStack(spacing: 2) {
            ForEach(AppTab.allCases) { tab in
                let active = selectedTab == tab
                Button(action: { selectedTab = tab }) {
                    HStack(spacing: 6) {
                        CSIconView(icon: tab.icon, size: 14, color: active ? CS.accent : CS.textDim)
                        Text(tab.rawValue)
                            .font(.system(size: 14, weight: active ? .bold : .medium))
                            .foregroundColor(active ? CS.text : CS.textDim)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(active ? CS.surface : .clear)
                            .shadow(color: active ? Color.black.opacity(0.10) : .clear, radius: 3, y: 1)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(CS.track))
            Spacer()
            
            Button(action: openFileDialog) {
                HStack(spacing: 6) {
                    CSIconView(icon: .photo, size: 13, color: CS.text)
                    Text("選取照片")
                }
            }
            .buttonStyle(CSButtonStyle(kind: .secondary))
            .disabled(!hasExifTool)
            .help(hasExifTool ? "手動選擇 RAW 或 JPEG 照片進行快門檢測" : "請先安裝 exiftool")
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 10)
    }
    
    private var appTitle: String { "Camera Shutter Count" }
    
    /// The brand logo is shown next to the name, so drop the brand prefix from the model name.
    private func modelName(_ name: String, brand: CameraBrand) -> String {
        guard brand.logo != nil else { return name }
        let prefix = brand.rawValue + " "
        return name.lowercased().hasPrefix(prefix.lowercased()) ? String(name.dropFirst(prefix.count)) : name
    }
    
    // =========================================================================
    // MARK: - Tab 1: Inspection
    // =========================================================================
    private var inspectionTabView: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let report = cameraManager.currentReport {
                    shutterReportCard(report: report)
                    trendCard(for: report)
                    compactDropZone
                } else if cameraManager.isConnected {
                    connectedWaitingView
                } else {
                    hardwareMonitorBanner
                    brandSupportBadgeBar
                    connectionStepsCard
                    if demoMode { multiBrandSimulationSection }
                    if !hasExifTool { exifToolSetupCard }
                    standardDropZone
                }
                
                // Home state shows it right below the simulation tests; other states append it here.
                if !hasExifTool && (cameraManager.currentReport != nil || cameraManager.isConnected) { exifToolSetupCard }
                if showLog { activityLogView }
            }
            .padding(18)
        }
    }
    
    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Circle().fill(CS.bad).frame(width: 8, height: 8)
            Text(message).font(.system(size: 13)).foregroundColor(CS.text)
            Spacer()
            Button("關閉") { cameraManager.errorMessage = nil }
                .buttonStyle(CSButtonStyle(kind: .secondary))
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(CS.bad.opacity(0.12)))
    }
    
    private var hardwareMonitorBanner: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("等待連接相機")
                    .font(.system(size: 14, weight: .bold)).foregroundColor(CS.text)
                Text("用 USB 線連接相機並開機，會自動辨識並讀取快門次數")
                    .font(.system(size: 12)).foregroundColor(CS.textDim)
            }
            Spacer()
            CSChip(text: "只讀取，不寫入相機", color: CS.good)
        }
        .csCard(padding: 14, radius: 12)
    }
    
    private var brandSupportBadgeBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("支援品牌與通訊協定")
                .font(.system(size: 13, weight: .bold)).foregroundColor(CS.textDim)
            HStack(spacing: 8) {
                brandChip(brand: "Canon", protocols: "MPU / PTP / CR3", color: CS.brand(.canon))
                brandChip(brand: "Nikon", protocols: "PTP / NEF", color: CS.brand(.nikon))
                brandChip(brand: "Sony", protocols: "ARW / EXIF", color: CS.brand(.sony))
                brandChip(brand: "Fujifilm", protocols: "RAF / EXIF", color: CS.brand(.fujifilm))
                brandChip(brand: "Pentax", protocols: "DNG / PEF", color: CS.brand(.pentax))
            }
        }
    }
    
    private func brandChip(brand: String, protocols: String, color: Color) -> some View {
        let b = CameraBrand.allCases.first { $0.rawValue == brand } ?? .generic
        return VStack(alignment: .leading, spacing: 4) {
            CSBrandMark(brand: b, height: 18).frame(maxWidth: .infinity, alignment: .leading)
            Text(protocols).font(.system(size: 11)).foregroundColor(CS.textDim).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .csCard(padding: 10, radius: 10)
    }
    
    private var connectionStepsCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                CSIconView(icon: .usb, size: 20, color: CS.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("相機連線指南").font(.system(size: 15, weight: .bold)).foregroundColor(CS.text)
                    Text("請先退出原廠管理軟體 (如 EOS Utility、NX Studio)")
                        .font(.system(size: 13)).foregroundColor(CS.textDim)
                }
                Spacer()
            }
            HStack(spacing: 8) {
                stepBadge(number: 1, title: "關閉 Wi-Fi", sub: "釋放相機 USB 埠")
                stepBadge(number: 2, title: "連接傳輸線", sub: "使用高速 USB 線")
                stepBadge(number: 3, title: "開啟相機電源", sub: "切換開關至 ON")
            }
        }
        .csCard()
    }
    
    private func stepBadge(number: Int, title: String, sub: String) -> some View {
        HStack(spacing: 8) {
            Text("\(number)")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(CS.accent))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .bold)).foregroundColor(CS.text)
                Text(sub).font(.system(size: 11)).foregroundColor(CS.textDim)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(CS.inset))
    }
    
    private var multiBrandSimulationSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("快速模擬各廠牌通訊測試")
                .font(.system(size: 13)).foregroundColor(CS.textDim)
            HStack(spacing: 8) {
                simButton(title: "Canon 5D4", brand: .canon)
                simButton(title: "Nikon Z8", brand: .nikon)
                simButton(title: "Sony A7 IV", brand: .sony)
                simButton(title: "Fuji X-T5", brand: .fujifilm)
                simButton(title: "Pentax K-1", brand: .pentax)
            }
        }
    }
    
    private func simButton(title: String, brand: CameraBrand) -> some View {
        Button(action: { cameraManager.simulateDevice(brand: brand) }) {
            HStack(spacing: 5) {
                CSIconView(icon: .play, size: 9, color: CS.brand(brand), weight: 1.4)
                Text(title).font(.system(size: 13, weight: .medium))
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(CSButtonStyle(kind: .secondary))
    }
    
    private var standardDropZone: some View {
        VStack(spacing: 9) {
            CSIconView(icon: .download, size: 28, color: isTargetedForDrop ? CS.accent : CS.textDim, weight: 1.8)
            Text("免傳輸線？直接拖曳照片至此快速檢測")
                .font(.system(size: 15, weight: .bold)).foregroundColor(CS.text)
            Text("支援相機拍攝之原始照片，即時解析快門次數中繼資料")
                .font(.system(size: 13)).foregroundColor(CS.textDim)
            HStack(spacing: 6) {
                formatPill("CR3 / CR2"); formatPill("NEF"); formatPill("ARW"); formatPill("RAF"); formatPill("DNG"); formatPill("JPG")
            }
            .padding(.top, 2)
            Button("選取檔案") { openFileDialog() }
                .buttonStyle(CSButtonStyle(kind: .secondary))
                .disabled(!hasExifTool)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .padding(.horizontal, 14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isTargetedForDrop ? CS.accent : CS.stroke.opacity(2), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(isTargetedForDrop ? CS.accent.opacity(0.07) : .clear))
        )
        .opacity(hasExifTool ? 1 : 0.5)
        .onDrop(of: [.fileURL], isTargeted: $isTargetedForDrop) { handleDrop(providers: $0) }
    }
    
    private func formatPill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(CS.soft))
            .foregroundColor(CS.textDim)
    }
    
    // MARK: - Report card
    private func remaining(_ r: ShutterReport) -> UInt32 {
        r.ratedLife > r.shutterCount ? r.ratedLife - r.shutterCount : 0
    }
    
    private func shutterReportCard(report: ShutterReport) -> some View {
        let known = report.hasRatedLife
        let color = known ? CS.wear(report.lifePercentage) : CS.textDim
        return VStack(spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        CSBrandMark(brand: report.brand, height: 18)
                        Text(modelName(report.cameraName, brand: report.brand)).font(.system(size: 19, weight: .bold)).foregroundColor(CS.text)
                        CSChip(text: report.healthRating, color: color)
                    }
                    HStack(spacing: 8) {
                        Text("序號 \(report.serialNumber)")
                            .font(.system(size: 13, design: .monospaced)).foregroundColor(CS.textDim)
                        Button(action: {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(report.serialNumber, forType: .string)
                            copiedNotice = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedNotice = false }
                        }) {
                            CSIconView(icon: copiedNotice ? .check : .copy, size: 12, color: copiedNotice ? CS.good : CS.textDim)
                                .frame(width: 28, height: 28).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("複製機身序號")
                    }
                    if let file = report.sourceFileName {
                        Text("來源檔案 \(file)")
                            .font(.system(size: 12)).foregroundColor(CS.textDim).lineLimit(1).truncationMode(.middle)
                    }
                }
                Spacer()
                Text(report.isFileBased ? "檔案解析" : "USB 直讀")
                    .font(.system(size: 13, weight: .medium)).foregroundColor(CS.textDim)
                .help(report.readingMethod.rawValue)
            }
            
            HStack(spacing: 24) {
                if known { CSRingGauge(fraction: report.lifePercentage, color: color) }
                VStack(alignment: .leading, spacing: 4) {
                    Text("累計快門擊發次數").font(.system(size: 14, weight: .medium)).foregroundColor(CS.textDim)
                    Text(formattedNumber(report.shutterCount))
                        .font(.system(size: 46, weight: .heavy, design: .rounded))
                        .foregroundColor(CS.text)
                        .minimumScaleFactor(0.6).lineLimit(1)
                }
                Spacer()
            }
            
            if known {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("額定壽命（參考值）\(formattedNumber(report.ratedLife)) 次").font(.system(size: 13)).foregroundColor(CS.textDim)
                        Spacer()
                        Text("預估剩餘 \(formattedNumber(remaining(report))) 次").font(.system(size: 13, weight: .bold)).foregroundColor(color)
                    }
                    CSBar(fraction: report.lifePercentage, color: color)
                }
            
            } else {
                Text("此機型尚未收錄額定壽命，無法計算耗損比例與預估剩餘。")
                    .font(.system(size: 13)).foregroundColor(CS.textDim)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            
            HStack(spacing: 8) {
                statTile(title: "機械快門釋放", value: "\(formattedNumber(report.shutterCount)) 次")
                if let mirror = report.mirrorCount {
                    statTile(title: "反光鏡作動", value: "\(formattedNumber(mirror)) 次")
                } else {
                    statTile(title: "快門架構", value: "電子/機械")
                }
                statTile(title: "預估剩餘", value: known ? "\(formattedNumber(remaining(report))) 次" : "—")
                statTile(title: "檢測時間", value: DateFormatter.localizedString(from: report.timestamp, dateStyle: .none, timeStyle: .short))
            }
        }
        .csCard(padding: 18, radius: 16)
    }
    
    private func statTile(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.system(size: 12)).foregroundColor(CS.textDim)
            Text(value).font(.system(size: 15, weight: .bold, design: .rounded)).foregroundColor(CS.text)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9).padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(CS.inset))
    }
    
    @ViewBuilder
    private func trendCard(for report: ShutterReport) -> some View {
        let series = cameraManager.trend(forSerial: report.serialNumber)
        if series.count >= 2, let first = series.first, let last = series.last {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    CSIconView(icon: .chart, size: 13, color: CS.accent)
                    Text("同機身次數變化").font(.system(size: 14, weight: .bold)).foregroundColor(CS.text)
                    Spacer()
                    Text("共 \(series.count) 次檢測").font(.system(size: 12)).foregroundColor(CS.textDim)
                }
                CSSparkline(values: series.map { Double($0.shutterCount) }, color: CS.accent)
                    .frame(height: 64)
                HStack {
                    Text(DateFormatter.localizedString(from: first.timestamp, dateStyle: .short, timeStyle: .none))
                    Spacer()
                    let delta = Int64(last.shutterCount) - Int64(first.shutterCount)
                    Text("期間變化 \(delta >= 0 ? "+" : "")\(delta) 次").foregroundColor(CS.text)
                    Spacer()
                    Text(DateFormatter.localizedString(from: last.timestamp, dateStyle: .short, timeStyle: .none))
                }
                .font(.system(size: 12)).foregroundColor(CS.textDim)
            }
            .csCard()
        }
    }
    
    private var compactDropZone: some View {
        HStack(spacing: 10) {
            CSIconView(icon: .download, size: 14)
            Text("拖曳其他照片至此快速切換檢測").font(.system(size: 13)).foregroundColor(CS.textDim)
            Spacer()
            Button("瀏覽檔案") { openFileDialog() }
                .buttonStyle(CSButtonStyle(kind: .ghost))
                .disabled(!hasExifTool)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(isTargetedForDrop ? CS.accent : CS.stroke.opacity(2), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        )
        .onDrop(of: [.fileURL], isTargeted: $isTargetedForDrop) { handleDrop(providers: $0) }
    }
    
    // =========================================================================
    // MARK: - Tab 2: Database
    // =========================================================================
    private var databaseTabView: some View {
        VStack(spacing: 12) {
            VStack(spacing: 10) {
                CSSearchField(placeholder: "搜尋相機型號，如 5D4、Z8、A7、R5、X-T5", text: $dbSearchText)
                CSSegmented(items: [
                    (CameraBrand?.none, "全部"), (.some(.canon), "Canon"), (.some(.nikon), "Nikon"),
                    (.some(.sony), "Sony"), (.some(.fujifilm), "Fuji"), (.some(.pentax), "Pentax"), (.some(.ricoh), "Ricoh")
                ], selection: $dbSelectedBrand)
            }
            .padding(.horizontal, 18)
            
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(filteredModels) { cameraDatabaseRow(model: $0) }
                    if filteredModels.isEmpty {
                        emptyState(icon: .search, title: "找不到符合的型號", sub: "試試縮短關鍵字或切換品牌。")
                    }
                }
                .padding(.horizontal, 18).padding(.bottom, 14)
            }
        }
    }
    
    private var filteredModels: [CameraModelInfo] {
        CameraModelDatabase.allModels.filter { model in
            let matchesBrand = dbSelectedBrand == nil || model.brand == dbSelectedBrand
            let matchesSearch = dbSearchText.isEmpty || model.name.localizedCaseInsensitiveContains(dbSearchText)
            return matchesBrand && matchesSearch
        }
    }
    
    private func cameraDatabaseRow(model: CameraModelInfo) -> some View {
        HStack(spacing: 12) {
            CSBrandMark(brand: model.brand, height: 16).frame(width: 50, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(modelName(model.name, brand: model.brand)).font(.system(size: 15, weight: .bold)).foregroundColor(CS.text)
                Text(model.shutterType).font(.system(size: 12)).foregroundColor(CS.textDim).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(formattedNumber(model.ratedLife)) 次")
                    .font(.system(size: 15, weight: .bold, design: .rounded)).foregroundColor(CS.text)
                Text("額定壽命（參考值）").font(.system(size: 11)).foregroundColor(CS.textDim)
            }
        }
        .csCard(padding: 12, radius: 12)
    }
    
    // =========================================================================
    // MARK: - Tab 3: History
    // =========================================================================
    private var filteredHistory: [ShutterReport] {
        cameraManager.history.filter { r in
            switch histSource {
            case .all: break
            case .usb: if r.isFileBased { return false }
            case .file: if !r.isFileBased { return false }
            }
            guard !histSearchText.isEmpty else { return true }
            return r.cameraName.localizedCaseInsensitiveContains(histSearchText)
                || r.serialNumber.localizedCaseInsensitiveContains(histSearchText)
                || (r.sourceFileName ?? "").localizedCaseInsensitiveContains(histSearchText)
        }
    }
    
    private var historyTabView: some View {
        VStack(spacing: 12) {
            HStack {
                Text("共 \(cameraManager.history.count) 筆檢測紀錄")
                    .font(.system(size: 14, weight: .bold)).foregroundColor(CS.textDim)
                Spacer()
                if !cameraManager.history.isEmpty {
                    Button(action: { exportHistory(csv: true) }) {
                        HStack(spacing: 5) { CSIconView(icon: .export, size: 12, color: CS.text); Text("CSV") }
                    }.buttonStyle(CSButtonStyle(kind: .secondary))
                    Button(action: { exportHistory(csv: false) }) {
                        HStack(spacing: 5) { CSIconView(icon: .export, size: 12, color: CS.text); Text("JSON") }
                    }.buttonStyle(CSButtonStyle(kind: .secondary))
                    
                    if confirmClear {
                        Button("確定清除") { cameraManager.clearHistory(); confirmClear = false }
                            .buttonStyle(CSButtonStyle(kind: .danger))
                        Button("取消") { confirmClear = false }
                            .buttonStyle(CSButtonStyle(kind: .ghost))
                    } else {
                        Button(action: { confirmClear = true }) {
                            HStack(spacing: 5) { CSIconView(icon: .trash, size: 12, color: CS.bad); Text("清除") }
                        }.buttonStyle(CSButtonStyle(kind: .danger))
                    }
                }
            }
            .padding(.horizontal, 18)
            
            if cameraManager.history.isEmpty {
                emptyState(icon: .history, title: "目前尚無快門檢測紀錄", sub: "透過 USB 讀取或拖曳照片檢測後，紀錄會自動保存於此。")
            } else {
                VStack(spacing: 10) {
                    CSSearchField(placeholder: "搜尋型號、序號或檔名", text: $histSearchText)
                    CSSegmented(items: [(HistorySource.all, "全部"), (.usb, "USB 直讀"), (.file, "檔案解析")], selection: $histSource)
                }
                .padding(.horizontal, 18)
                
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredHistory) { historyRow(report: $0) }
                        if filteredHistory.isEmpty {
                            emptyState(icon: .search, title: "沒有符合的紀錄", sub: "調整搜尋或來源篩選。")
                        }
                    }
                    .padding(.horizontal, 18).padding(.bottom, 14)
                }
            }
        }
    }
    
    private func historyRow(report: ShutterReport) -> some View {
        let color = report.hasRatedLife ? CS.wear(report.lifePercentage) : CS.textDim
        return HStack(spacing: 12) {
            CSBrandMark(brand: report.brand, height: 16).frame(width: 50, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(modelName(report.cameraName, brand: report.brand)).font(.system(size: 15, weight: .bold)).foregroundColor(CS.text)
                    CSChip(text: report.healthRating, color: color)
                }
                Text("序號 \(report.serialNumber) · \(report.isFileBased ? "檔案解析" : "USB 直讀") · \(DateFormatter.localizedString(from: report.timestamp, dateStyle: .short, timeStyle: .short))")
                    .font(.system(size: 12)).foregroundColor(CS.textDim).lineLimit(1)
                if let file = report.sourceFileName {
                    Text(file).font(.system(size: 12, design: .monospaced)).foregroundColor(CS.textDim.opacity(0.8))
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(formattedNumber(report.shutterCount)) 次")
                    .font(.system(size: 15, weight: .bold, design: .rounded)).foregroundColor(CS.text)
                Text(report.hasRatedLife ? "已耗損 \(Int((report.lifePercentage * 100).rounded()))%" : "額定壽命未收錄").font(.system(size: 11)).foregroundColor(CS.textDim)
            }
            CSIconButton(icon: .trash, size: 12, color: CS.textDim) { cameraManager.deleteReport(id: report.id) }
                .help("刪除此筆紀錄")
            CSIconButton(icon: .chevron, size: 12, color: CS.text) {
                cameraManager.currentReport = report
                selectedTab = .inspection
            }
            .help("在快門檢測中檢視")
        }
        .csCard(padding: 12, radius: 12)
    }
    
    private func emptyState(icon: CSIcon, title: String, sub: String) -> some View {
        VStack(spacing: 10) {
            CSIconView(icon: icon, size: 34, color: CS.textDim.opacity(0.6), weight: 1.5)
            Text(title).font(.system(size: 15, weight: .bold)).foregroundColor(CS.text)
            Text(sub).font(.system(size: 13)).foregroundColor(CS.textDim).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(36)
    }
    
    // MARK: - Footer
    private var footerView: some View {
        HStack(spacing: 8) {
            Button(action: { showLog.toggle() }) {
                HStack(spacing: 6) {
                    CSIconView(icon: .terminal, size: 13)
                    Text(showLog ? "隱藏通訊日誌" : "通訊日誌").font(.system(size: 13)).foregroundColor(CS.textDim)
                }
                .padding(.vertical, 8)
                .padding(.trailing, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            
            Text("版本 \(appVersion)").font(.system(size: 12)).foregroundColor(CS.textDim)
            
            if updater.isAvailable {
                Button(updater.newVersion.map { "有新版本 \($0)，更新" } ?? "檢查更新") { updater.checkForUpdates() }
                    .buttonStyle(CSButtonStyle(kind: updater.newVersion == nil ? .ghost : .primary))
                    .disabled(!updater.canCheck)
            }
            
            Spacer()
            
            if let report = cameraManager.currentReport {
                Button("匯出證明") { exportCertificate(report: report) }
                    .buttonStyle(CSButtonStyle(kind: .secondary))
                Button("複製報告") { copyReport(report: report) }
                    .buttonStyle(CSButtonStyle(kind: .secondary))
            }
            Button(cameraManager.currentReport == nil ? "讀取快門" : "重新讀取") { Task { await cameraManager.readShutterCount() } }
                .buttonStyle(CSButtonStyle(kind: .primary, tint: CS.brand(cameraManager.detectedBrand)))
                .disabled(!cameraManager.isConnected || cameraManager.isReading
                           || !cameraManager.detectedBrand.supportsUSBReading)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(CS.surface.opacity(0.7).overlay(Rectangle().fill(CS.stroke).frame(height: 1), alignment: .top))
    }
    
    // MARK: - Helpers
    private func formattedNumber(_ n: UInt32) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: n)) ?? "\(n)"
    }
    
    private func safeFileComponent(_ s: String) -> String {
        String(s.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" })
    }
    
    private func openFileDialog() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [
            UTType(filenameExtension: "cr3") ?? .data,
            UTType(filenameExtension: "cr2") ?? .data,
            UTType(filenameExtension: "nef") ?? .data,
            UTType(filenameExtension: "arw") ?? .data,
            UTType(filenameExtension: "raf") ?? .data,
            UTType(filenameExtension: "dng") ?? .data,
            .jpeg
        ]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url { analyze(url) }
    }
    
    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url = url else { return }
            DispatchQueue.main.async { analyze(url) }
        }
        return true
    }
    
    private func analyze(_ url: URL) {
        let name = url.lastPathComponent
        guard let tool = cameraManager.exifToolURL else {
            cameraManager.errorMessage = "尚未安裝 exiftool，請先依畫面上的說明安裝後再讀取照片。"
            selectedTab = .inspection
            return
        }
        analysisNumber += 1
        let number = analysisNumber
        Task {
            let result = await UniversalFileParser.parseDetailed(fileURL: url, exifTool: tool)
            await MainActor.run {
                if case .success(let report) = result { cameraManager.recordReport(report) }
                guard number == analysisNumber else { return }  // a newer photo was chosen meanwhile
                switch result {
                case .success(let report):
                    cameraManager.errorMessage = nil
                    cameraManager.currentReport = report
                    // The read button follows this brand: a photo must not change it while a camera is connected.
                    if !cameraManager.isConnected { cameraManager.detectedBrand = report.brand }
                    selectedTab = .inspection
                case .failure(let error):
                    cameraManager.errorMessage = message(for: error, fileName: name)
                }
            }
        }
    }
    
    private func message(for error: FileParseError, fileName: String) -> String {
        switch error {
        case .unsupportedFormat(let ext):
            return "「\(fileName)」的格式（.\(ext)）不支援。支援 CR3、CR2、NEF、ARW、RAF、DNG、JPG。"
        case .exifToolMissing:
            return "尚未安裝 exiftool，請先依畫面上的說明安裝後再讀取照片。"
        case .noShutterCount(let model):
            return "「\(fileName)」讀不到快門次數：\(model) 的檔案可能沒有記錄快門次數，部分機型只能用 USB 直連讀取。"
        case .toolFailed(let detail):
            return "「\(fileName)」讀取失敗：\(detail)"
        case .timedOut:
            return "讀取「\(fileName)」逾時，請稍後再試。"
        }
    }
    
    private func chooseExifTool() {
        let panel = NSOpenPanel()
        panel.message = "請選擇 exiftool 執行檔"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/opt/homebrew/bin")
        if panel.runModal() == .OK, let url = panel.url {
            if cameraManager.setCustomExifTool(path: url.path) {
                cameraManager.errorMessage = nil
            } else {
                cameraManager.errorMessage = "選到的檔案不是可執行的 exiftool（檔名必須是 exiftool）。"
            }
        }
    }
    
    private var exifToolSetupCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                CSIconView(icon: .download, size: 22, color: CS.accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text("讀取照片檔案前，請先安裝 exiftool")
                        .font(.system(size: 16, weight: .bold)).foregroundColor(CS.text)
                    Text("exiftool 是免費的獨立工具，本程式用它讀取照片裡的快門資料。用 USB 直連相機則不需要。")
                        .font(.system(size: 13)).foregroundColor(CS.textDim)
                }
            }
            
            VStack(alignment: .leading, spacing: 6) {
                Text("方法一：用 Homebrew 安裝（在「終端機」貼上執行）")
                    .font(.system(size: 12, weight: .semibold)).foregroundColor(CS.textDim)
                HStack(spacing: 8) {
                    Text(ExifToolLocator.installCommand)
                        .font(.system(size: 14, design: .monospaced)).foregroundColor(CS.text)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(CS.inset))
                        .textSelection(.enabled)
                    Button(copiedCommand ? "已複製" : "複製指令") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(ExifToolLocator.installCommand, forType: .string)
                        copiedCommand = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedCommand = false }
                    }
                    .buttonStyle(CSButtonStyle(kind: .secondary))
                }
            }
            
            VStack(alignment: .leading, spacing: 6) {
                Text("方法二：到官網下載 macOS 安裝包")
                    .font(.system(size: 12, weight: .semibold)).foregroundColor(CS.textDim)
                Button("前往 exiftool.org 下載") {
                    if let url = URL(string: ExifToolLocator.downloadPage) { NSWorkspace.shared.open(url) }
                }
                .buttonStyle(CSButtonStyle(kind: .primary))
            }
            
            HStack(spacing: 8) {
                Text("安裝完成後回到這個視窗會自動偵測。")
                    .font(.system(size: 12)).foregroundColor(CS.textDim)
                Spacer()
                Button("手動指定位置") { chooseExifTool() }
                    .buttonStyle(CSButtonStyle(kind: .ghost))
                Button("重新偵測") { cameraManager.refreshExifTool() }
                    .buttonStyle(CSButtonStyle(kind: .secondary))
            }
        }
        .csCard(padding: 18, radius: 16)
    }
    
    private func exportHistory(csv: Bool) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = csv ? "shutter_history.csv" : "shutter_history.json"
        panel.allowedContentTypes = [csv ? .commaSeparatedText : .json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            // Excel needs the byte order mark to read the Chinese columns as UTF-8.
            let data = csv ? Data(("\u{FEFF}" + HistoryExporter.csv(cameraManager.history)).utf8) : try HistoryExporter.json(cameraManager.history)
            try data.write(to: url, options: .atomic)
        } catch {
            cameraManager.errorMessage = "匯出失敗: \(error.localizedDescription)"
        }
    }
    
    private func copyReport(report: ShutterReport) {
        let text = """
        【Camera Shutter Count 檢測證明】
        相機品牌: \(report.brand.rawValue)
        機身型號: \(report.cameraName)
        機身序號: \(report.serialNumber)
        快門次數: \(formattedNumber(report.shutterCount)) 次
        額定壽命（參考值）: \(report.hasRatedLife ? "\(formattedNumber(report.ratedLife)) 次" : "未收錄")
        磨損比例: \(report.hasRatedLife ? "\(String(format: "%.1f", report.lifePercentage * 100))% (\(report.healthRating))" : "無法計算")
        檢測途徑: \(report.readingMethod.rawValue)
        檢測時間: \(DateFormatter.localizedString(from: report.timestamp, dateStyle: .medium, timeStyle: .medium))
        通訊安全: \(report.isFileBased ? "檔案解析，未連接相機" : "僅送出讀取指令（指令白名單強制）")
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    
    private func exportCertificate(report: ShutterReport) {
        let savePanel = NSSavePanel()
        savePanel.nameFieldStringValue = "ShutterReport_\(safeFileComponent(report.cameraName))_\(safeFileComponent(report.serialNumber)).txt"
        savePanel.allowedContentTypes = [.plainText]
        if savePanel.runModal() == .OK, let url = savePanel.url {
            let content = """
            ================================================================================
                                CAMERA SHUTTER COUNT INSPECTION CERTIFICATE
                                       相機快門擊發次數與壽命檢驗證明
            ================================================================================
            
            [機身資訊]
            相機品牌: \(report.brand.rawValue)
            機身型號: \(report.cameraName)
            機身序號: \(report.serialNumber)
            檢測時間: \(DateFormatter.localizedString(from: report.timestamp, dateStyle: .long, timeStyle: .medium))
            
            [快門狀態與健康評級]
            累計機械快門擊發數: \(formattedNumber(report.shutterCount)) 次
            額定壽命（參考值）: \(report.hasRatedLife ? "\(formattedNumber(report.ratedLife)) 次" : "未收錄")
            快門耗損比例:       \(report.hasRatedLife ? "\(String(format: "%.1f", report.lifePercentage * 100))%" : "無法計算")
            健康狀況評等:       \(report.healthRating)
            
            [通訊協定與安全防護]
            檢測途徑:           \(report.readingMethod.rawValue)
            通訊安全:           \(report.isFileBased ? "檔案解析（未連接相機）" : "僅送出讀取指令（指令白名單強制）")
            
            ================================================================================
            Generated by Camera Shutter Count for macOS - Native Inspection Engine
            ================================================================================
            """
            do {
                try content.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                cameraManager.errorMessage = "證明書儲存失敗：\(error.localizedDescription)"
            }
        }
    }
    
    // MARK: - Waiting / log
    private var connectedWaitingView: some View {
        VStack(spacing: 14) {
            if cameraManager.isReading {
                ProgressView().controlSize(.regular)
                Text("正在向 \(cameraManager.detectedBrand.rawValue) 相機發送 PTP 指令讀取快門…")
                    .font(.system(size: 14)).foregroundColor(CS.textDim)
            } else {
                Text("已偵測到 \(cameraManager.cameraName)")
                    .font(.system(size: 16, weight: .semibold)).foregroundColor(CS.text)
                Text(cameraManager.detectedBrand.supportsUSBReading
                     ? "尚未讀取。按右下角「讀取快門」才會連線並送出讀取指令。"
                     : "這個裝置無法經由 USB 讀取快門次數（讀卡機或不支援的機型），請改拖曳照片檔案。")
                    .font(.system(size: 14)).foregroundColor(CS.textDim)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(34)
        .csCard(padding: 0, radius: 14)
    }
    
    private var activityLogView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("底層通訊即時傳輸日誌").font(.system(size: 13, weight: .bold)).foregroundColor(CS.text)
                Spacer()
                Button("清空") { cameraManager.logMessages.removeAll() }
                    .buttonStyle(CSButtonStyle(kind: .ghost))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(cameraManager.logMessages.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.system(size: 12, design: .monospaced)).foregroundColor(CS.textDim)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 100)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(CS.inset))
        }
        .csCard(padding: 12, radius: 12)
    }
}
