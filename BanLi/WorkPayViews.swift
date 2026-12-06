import SwiftUI


enum WorkPayPreview {
    private static let summaryKey = "workpay.preview.summary"
    private static let exportKey = "workpay.preview.export"

    static var summaryUsed: Bool {
        get { SharedStore.defaults.bool(forKey: summaryKey) }
        set { SharedStore.defaults.set(newValue, forKey: summaryKey) }
    }

    static var exportUsed: Bool {
        get { SharedStore.defaults.bool(forKey: exportKey) }
        set { SharedStore.defaults.set(newValue, forKey: exportKey) }
    }
}

extension OvertimeRule {
    var title: String {
        switch self {
        case .none: String(localized: "不算加班")
        case .weekly40: String(localized: "每周超过 40 小时")
        case .daily8: String(localized: "每天超过 8 小时")
        }
    }
}

extension PayPeriod {
    var title: String {
        switch self {
        case .weekly: String(localized: "每周")
        case .biweekly: String(localized: "每两周")
        case .semimonthly: String(localized: "每半个月（1–15 日、16 日–月底）")
        case .monthly: String(localized: "每月")
        }
    }
}

struct WorkPayView: View {
    @Environment(AppModel.self) private var model
    @State private var anchor = Date()
    @State private var showPaywall = false
    @State private var revealed = false
    @State private var exportFile: ExportFile?

    private var unlocked: Bool { model.isPro || revealed }

    var body: some View {
        let s = model.data.paySummary(containing: anchor)
        let cal = Calendar.banli
        List {
            Section {
                HStack {
                    Button { move(-1, s) } label: { Image(systemName: "chevron.left") }.buttonStyle(.borderless)
                        .accessibilityLabel(Text("上一期")).accessibilityIdentifier("workpay.prev")
                    Spacer()
                    Text(verbatim: "\(cal.monthDayCN(s.start)) – \(cal.monthDayCN(s.end))").font(.headline)
                    Spacer()
                    Button { move(1, s) } label: { Image(systemName: "chevron.right") }.buttonStyle(.borderless)
                        .accessibilityLabel(Text("下一期"))
                }
                LabeledContent("计入工时") { Text("\(WorkExport.hhmm(s.totalMinutes)) 小时").accessibilityIdentifier("workpay.total") }
                LabeledContent("记了实际的天数") { Text("\(s.loggedDays) 天") }
                if unlocked {
                    LabeledContent("其中加班") { Text("\(WorkExport.hhmm(s.overtimeMinutes)) 小时") }
                    if s.holidayMinutes > 0 {
                        LabeledContent("周休津贴") { Text("\(WorkExport.hhmm(s.holidayMinutes)) 小时").accessibilityIdentifier("workpay.holiday") }
                    }
                    if model.data.payRules.hourlyRate > 0 {
                        LabeledContent("税前") { Text(s.gross, format: .number.precision(.fractionLength(2))).accessibilityIdentifier("workpay.gross") }
                        if model.data.payRules.taxPercent > 0 {
                            LabeledContent("预计到手") { Text(s.net, format: .number.precision(.fractionLength(2))) }
                        }
                    } else {
                        Text("在下面填上时薪，就能算出这期工资。").font(.footnote).foregroundStyle(.secondary)
                    }
                } else {
                    Button {
                        if WorkPayPreview.summaryUsed { showPaywall = true } else { WorkPayPreview.summaryUsed = true; revealed = true }
                    } label: {
                        Label(WorkPayPreview.summaryUsed ? String(localized: "解锁高级版看加班和工资") : String(localized: "看这期加班和工资（免费看 1 次）"),
                              systemImage: "lock.open")
                    }
                    .accessibilityIdentifier("workpay.reveal")
                }
            } header: {
                Text("本期")
            } footer: {
                Text("没记实际的日子按排班时间算。数字是你自己记的，仅供核对工资条。")
            }

            if unlocked, let w = model.data.incomeWallStatus() {
                IncomeWallSection(w: w)
            }

            Section("导出工时记录") {
                Button { export(s) } label: { Label("导出这期工时表（CSV）", systemImage: "square.and.arrow.up") }
                    .accessibilityIdentifier("workpay.export")
                if !model.isPro && WorkPayPreview.exportUsed {
                    Text("高级版可以随时导出；免费的 1 次已用。").font(.footnote).foregroundStyle(.secondary)
                }
            }

            PayRulesSection()
        }
        .navigationTitle("工时和工资")
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .sheet(item: $exportFile) { file in ShareSheet(items: [file.url]) }
    }

    private func move(_ step: Int, _ s: PaySummary) {
        let cal = Calendar.banli
        let target = step < 0 ? cal.date(byAdding: .day, value: -1, to: s.start) : cal.date(byAdding: .day, value: 1, to: s.end)
        if let target { anchor = target }
    }

    private func export(_ s: PaySummary) {
        if !model.isPro {
            if WorkPayPreview.exportUsed { showPaywall = true; return }
            WorkPayPreview.exportUsed = true
        }
        let name = "BanLi-hours-\(DayKey.key(for: s.start))-\(DayKey.key(for: s.end)).csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try WorkExport.csv(s).write(to: url, atomically: true, encoding: .utf8)
            exportFile = ExportFile(url: url)
        } catch {
            model.alertMessage = String(localized: "导出失败，请再试一次。")
        }
    }
}

private struct ExportFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

struct IncomeWallSection: View {
    let w: IncomeWallStatus

    var body: some View {
            Section {
                ProgressView(value: w.progress) {
                    HStack {
                        Text("今年到本期")
                        Spacer()
                        Text(verbatim: "\(w.earned.formatted(.number.precision(.fractionLength(0)))) / \(w.wall.formatted(.number.precision(.fractionLength(0))))")
                            .monospacedDigit()
                    }
                }
                .tint(w.crossMonth == nil ? Color.green : Color.orange)
                .accessibilityIdentifier("workpay.wall.progress")
                LabeledContent("还差") { Text(w.remaining, format: .number.precision(.fractionLength(0))).accessibilityIdentifier("workpay.wall.remaining") }
                Group {
                    if let m = w.crossMonth {
                        Text("照现在的排班，预计 \(m) 月超过上限。")
                    } else {
                        Text("照现在的排班，今年不会超过上限。")
                    }
                }
                .font(.footnote).foregroundStyle(w.crossMonth == nil ? Color.secondary : Color.orange)
                .accessibilityIdentifier("workpay.wall.cross")
            } header: {
                Text("年收入上限")
            } footer: {
                Text("按税前、按发薪周期估算，只作参考；以公司和税务规定为准。")
            }
    }
}

struct PayRulesSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            HStack {
                Text("时薪")
                Spacer()
                TextField("0", value: rule(\.hourlyRate), format: .number.precision(.fractionLength(0...2)))
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 120)
                    .accessibilityIdentifier("workpay.rate")
            }
            Picker("发薪周期", selection: rule(\.period)) {
                ForEach(PayPeriod.allCases) { Text($0.title).tag($0) }
            }
            if model.data.payRules.period == .biweekly {
                DatePicker("某一期的第一天", selection: rule(\.biweeklyAnchor), displayedComponents: .date)
            }
            Picker("加班怎么算", selection: rule(\.overtime)) {
                ForEach(OvertimeRule.allCases) { Text($0.title).tag($0) }
            }
            if model.data.payRules.overtime != .none {
                Stepper(value: rule(\.overtimeMultiplier), in: 1...3, step: 0.25) {
                    Text("加班倍率 \(model.data.payRules.overtimeMultiplier, format: .number.precision(.fractionLength(0...2))) 倍")
                }
            }
            Stepper(value: rule(\.taxPercent), in: 0...60, step: 1) {
                HStack { Text("预估扣税"); Spacer(); Text(verbatim: "\(Int(model.data.payRules.taxPercent))%").foregroundStyle(.secondary) }
            }
            HStack {
                Text("夜班每小时另加")
                Spacer()
                TextField("0", value: rule(\.nightPremium), format: .number.precision(.fractionLength(0...2)))
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 120)
                    .accessibilityIdentifier("workpay.night")
            }
            Toggle("工时按 15 分钟取整", isOn: rule(\.roundTo15))
            holidayAndWeekdayRules
            incomeWallRules
        } header: {
            Text("算法")
        } footer: {
            Text("夜班指 22:00 到次日 6:00。只存在这台手机上。")
        }
    }

    @ViewBuilder private var holidayAndWeekdayRules: some View {
        Toggle(isOn: rule(\.weeklyHolidayPay)) {
            VStack(alignment: .leading, spacing: 2) {
                Text("周休津贴（每周满 15 小时）")
                Text("一周（周一到周日）满 15 小时，按 工时÷40×8 小时（最多 8 小时）加发时薪，韩国叫주휴수당。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("workpay.weeklyHoliday")
        DisclosureGroup("按星期另设时薪") {
            ForEach(weekdayOrder, id: \.self) { weekday in
                HStack {
                    Text(verbatim: Calendar.banli.weekdaySymbols[weekday - 1])
                    Spacer()
                    TextField("0", value: weekdayRate(weekday), format: .number.precision(.fractionLength(0...2)))
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 120)
                        .accessibilityIdentifier("workpay.weekday.\(weekday)")
                }
            }
            Text("填 0 就用上面的时薪。").font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("workpay.weekdayRates")
    }

    @ViewBuilder private var incomeWallRules: some View {
        DisclosureGroup("年收入上限（年収の壁）") {
            HStack {
                Text("上限")
                Spacer()
                TextField("0", value: rule(\.incomeWall), format: .number.precision(.fractionLength(0)))
                    .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(maxWidth: 140)
                    .accessibilityIdentifier("workpay.wall")
            }
            if showsJapanWalls {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(Self.japanWalls, id: \.self) { man in
                            wallPreset(man)
                        }
                    }
                }
            }
            Text("填 0 就不显示。会在上面显示今年到本期的收入、还差多少、预计哪个月超过。").font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("workpay.wallGroup")
    }

    private func wallPreset(_ man: Int) -> some View {
        let amount: Double = Double(man) * 10_000
        let selected: Bool = model.data.payRules.incomeWall == amount
        let color: Color = selected ? Color.accentColor : Color.gray
        let title: String = "\(man)万"
        return Button { model.data.payRules.incomeWall = amount } label: { Text(verbatim: title) }
            .buttonStyle(.bordered).controlSize(.small)
            .tint(color)
            .accessibilityIdentifier("workpay.wall.preset.\(man)")
    }

    static let japanWalls = [103, 106, 123, 130, 150, 160]
    private var showsJapanWalls: Bool {
        Locale.current.language.languageCode == .japanese || Locale.current.region == .japan
            || ProcessInfo.processInfo.environment["BANLI_JP_WALLS"] == "1"
    }

    private var weekdayOrder: [Int] { [2, 3, 4, 5, 6, 7, 1] }

    private func weekdayRate(_ weekday: Int) -> Binding<Double> {
        Binding(get: { model.data.payRules.weekdayRates[weekday] ?? 0 },
                set: { value in model.data.payRules.weekdayRates[weekday] = value > 0 ? value : nil })
    }

    private func rule<T>(_ key: WritableKeyPath<PayRules, T>) -> Binding<T> {
        Binding(get: { model.data.payRules[keyPath: key] }, set: { model.data.payRules[keyPath: key] = $0 })
    }
}
