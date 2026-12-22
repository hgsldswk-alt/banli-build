import SwiftUI


struct ShiftToolSurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .background(Color(hex: scheme == .dark ? "191612" : "FFF7EE").ignoresSafeArea())
            .tint(Color(hex: scheme == .dark ? "FFB675" : "A14913"))
            .toggleStyle(ShiftCheckStyle())
            .navigationBarTitleDisplayMode(.inline)
    }
}

struct ShiftToolPage<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                content
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity)
        }
        .modifier(ShiftToolSurface())
    }
}

struct ShiftToolCard<Content: View>: View {
    let title: LocalizedStringKey?
    let content: Content

    init(_ title: LocalizedStringKey? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title)
                    .font(.system(.headline, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .card()
    }
}

private struct ShiftCheckStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: configuration.isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(.tint)
                configuration.label
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 3)
            .background(Color.accentColor.opacity(configuration.isOn ? 0.16 : 0.04),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: Binding(get: { configuration.isOn }, set: { configuration.isOn = $0 })) { configuration.label }
                .toggleStyle(.switch)
        }
    }
}

private struct ShiftToolTile: View {
    let title: LocalizedStringKey
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(.headline, design: .rounded))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .topLeading)
        .padding(16)
        .card()
        .contentShape(Rectangle())
    }
}


struct SettingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showPaywall = false
    @State private var confirmClear = false
    @State private var editingCurrent: CustomSchedule?
    @State private var openCycle = LaunchArgs.has("-cycle")
    @State private var openPicker = LaunchArgs.has("-picker")
    @State private var openReminders = LaunchArgs.has("-reminders")
    @State private var openAlarms = LaunchArgs.has("-alarms")

    var body: some View {
        NavigationStack {
            ShiftToolPage {
                scheduleCard
                tools
                if !Launch.isFree {
                    ProBanner(isPro: model.isPro, price: model.product?.displayPrice ?? String(localized: "查看价格")) {
                        showPaywall = true
                    }
                    if !model.isPro {
                        Text("一次买断，以后不再收费。").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                sharing
                weather
                ShiftToolCard("关于") {
                    HStack {
                        Text("班历").font(.headline)
                        Spacer()
                        Text("版本")
                        Text(verbatim: Bundle.main.appVersion).monospacedDigit()
                    }
                    .font(.subheadline)
                    Text("所有排班数据只保存在你的手机上，不联网上传，不收集任何个人信息。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("恢复购买") { Task { await model.restore() } }
                        .buttonStyle(.bordered)
                    Button("清除所有单日调班", role: .destructive) { confirmClear = true }
                        .frame(minHeight: 44)
                        .disabled(model.data.overrides.isEmpty)
                }
            }
            .navigationTitle("排班工具")
            .onAppear {
                if openCycle {
                    openCycle = false
                    editingCurrent = model.editableCurrent()
                }
            }
            .navigationDestination(isPresented: $openPicker) { TemplatePickerView() }
            .sheet(item: $editingCurrent) { draft in
                NavigationStack {
                    CustomScheduleEditor(schedule: draft, isNew: false, replacesCurrent: true) {
                        editingCurrent = nil
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { editingCurrent = nil }
                        }
                    }
                }
                .interactiveDismissDisabled()
            }
            .navigationDestination(isPresented: $openReminders) { ReminderSettingsView() }
            .navigationDestination(isPresented: $openAlarms) {
                if let type = model.data.types.first(where: { !$0.isOff }) {
                    ShiftAlarmsView(typeID: type.id)
                }
            }
            .sheet(isPresented: $showPaywall) { PaywallView() }
            .confirmationDialog("清除后，所有单日调班都恢复成循环排班。", isPresented: $confirmClear,
                                titleVisibility: .visible) {
                Button("清除", role: .destructive) { model.data.overrides = [:] }
            }
        }
    }

    private var scheduleCard: some View {
        ShiftToolCard {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("排班方式").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    Text(model.data.displayTemplateName)
                        .font(.system(.title2, design: .rounded).bold())
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { openPicker = true }
                Button { openPicker = true } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.title3.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .background(Color.accentColor.opacity(0.14), in: Circle())
                }
                .accessibilityLabel(Text("选择排班方式"))
            }
            ShiftWeekStrip(data: model.data)
            Button {
                editingCurrent = model.editableCurrent()
            } label: {
                Text("改当前排班：天数、上下班时间")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.bordered)
        }
    }

    private var tools: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: typeSize.isAccessibilitySize ? 1 : 2)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
            NavigationLink { TodayPositionView() } label: {
                ShiftToolTile(title: "今天是循环的第几天", symbol: "repeat")
            }
            NavigationLink { WorkPayView() } label: {
                ShiftToolTile(title: "工时和工资", symbol: "chart.bar.fill")
            }
            .accessibilityIdentifier("settings.workpay")
            .accessibilityHint(Text("记实际上下班时间，按时薪和加班算这期工资，导出工时表留底。"))
            NavigationLink { ReminderSettingsView() } label: {
                ShiftToolTile(title: "闹钟与提醒", symbol: "alarm.fill")
            }
            NavigationLink { WidgetGuideView() } label: {
                ShiftToolTile(title: "桌面和锁屏小组件", symbol: "rectangle.grid.2x2")
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var sharing: some View {
        ShiftToolCard("班组共享") {
            Text("同一个班组排班一样：一个人排好，发口令到群里，大家一键导入。口令里只有班次和循环，不含备注和单日调班。")
                .font(.footnote).foregroundStyle(.secondary)
            ShareCodeRows()
                .buttonStyle(.bordered)
            ImportCodeRow()
        }
        ShiftToolCard {
            ICSExportRow()
                .buttonStyle(.bordered)
            Text("把未来 90 天的班次存成日历文件，选「日历」导入后，家人在 iPhone 日历里也能看到。不读取你的日历。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var weather: some View {
        ShiftToolCard("温馨提示") {
            Toggle("天气提醒", isOn: Binding(
                get: { model.weatherEnabled },
                set: { on in
                    if on {
                        Task { await model.enableWeather() }
                    } else {
                        WeatherCache.enabled = false
                        model.weatherEnabled = false
                    }
                }
            ))
            Text("开启后按你所在城市的天气，提醒上下班带伞、加衣。只在打开 App 时更新，最多每小时一次。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

private struct ShiftWeekStrip: View {
    let data: ScheduleData

    var body: some View {
        let today = Date()
        let calendar = Calendar.banli
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { offset in
                if let day = calendar.date(byAdding: .day, value: offset, to: today) {
                    let shift = data.shift(on: day)
                    VStack(spacing: 6) {
                        Text(verbatim: String(calendar.component(.day, from: day)))
                            .font(.caption.monospacedDigit())
                        Capsule()
                            .fill(shift?.color ?? .secondary)
                            .frame(height: 5)
                        Text(verbatim: shift?.shortName ?? "–")
                            .font(.subheadline.weight(.bold))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color.accentColor.opacity(offset == 0 ? 0.20 : 0.05),
                                in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: calendar.monthDayCN(day) + ", " +
                        (shift?.displayName ?? String(localized: "未设置"))))
                }
            }
        }
    }
}

private struct ProBanner: View {
    let isPro: Bool
    let price: String
    let action: () -> Void

    var body: some View {
        Button {
            if !isPro { action() }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: isPro ? "checkmark.seal.fill" : "crown.fill")
                    .font(.title2)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(.white.opacity(0.2)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(isPro ? String(localized: "已解锁高级版") : String(localized: "班历高级版"))
                        .font(.headline)
                    Text(isPro ? String(localized: "小组件、闹钟和锁屏实时显示都能用了") : String(localized: "小组件 · 班次闹钟 · 锁屏实时显示"))
                        .font(.caption)
                        .opacity(0.85)
                }
                Spacer()
                if !isPro {
                    Text(price)
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(.white))
                        .foregroundStyle(Color(hex: "E8763A"))
                }
            }
            .foregroundStyle(.white)
            .padding(16)
            .background(
                LinearGradient(colors: [Color(hex: "F7A858"), Color(hex: "E8763A")],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}


struct TemplatePickerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var onImported: (() -> Void)? = nil
    var onFinished: (() -> Void)? = nil
    var title = String(localized: "选择排班方式")

    private struct EditorTarget: Identifiable {
        let id = UUID()
        let schedule: CustomSchedule
        let isNew: Bool
    }

    @State private var editor: EditorTarget?
    @State private var deleting: CustomSchedule?
    @State private var switching: CustomSchedule?

    var body: some View {
        List {
            if let onImported {
                Section {
                    ImportCodeRow(onImported: onImported)
                }
            }

            if !model.customSchedules.isEmpty {
                Section {
                    ForEach(model.customSchedules) { c in
                        HStack(spacing: 8) {
                            Button {
                                use(c)
                            } label: {
                                ScheduleRow(name: c.name,
                                            detail: String(localized: "一个循环 \(c.cycle.count) 天"),
                                            chips: c.cycle.compactMap { c.type(id: $0) }.map { ($0.displayName, $0.colorHex) },
                                            selected: model.data.customID == c.id)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Button {
                                editor = EditorTarget(schedule: c, isNew: false)
                            } label: {
                                Image(systemName: "pencil.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(Color.accentColor)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(Text("编辑"))
                            .accessibilityIdentifier("editSchedule")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .card()
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .swipeActions(edge: .trailing) {
                            Button("删除", role: .destructive) { deleting = c }
                            Button("编辑") { editor = EditorTarget(schedule: c, isNew: false) }
                                .tint(.orange)
                        }
                    }
                } header: {
                    Text("我的排班")
                } footer: {
                    Text("点一下就换成这套。点铅笔改名字、班次和时间，左滑删除。")
                }
            }

            Section {
                ForEach(ScheduleTemplate.all) { t in
                    Button {
                        let start = t.id == "custom"
                            ? CustomSchedule.blank(name: CustomSchedule.defaultName(existing: model.customSchedules))
                            : CustomSchedule.from(t)
                        editor = EditorTarget(schedule: start, isNew: true)
                    } label: {
                        ScheduleRow(name: t.name, detail: t.detail,
                                    chips: t.pattern.map { (t.kinds[$0].name, t.kinds[$0].colorHex) },
                                    selected: false)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .card()
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            } header: {
                Text(model.customSchedules.isEmpty ? String(localized: "选一个最接近的，下一步可以改") : String(localized: "从模板新建"))
            } footer: {
                Text("点开后在同一页里改名字、天数、上下班时间，再点一下今天是哪天，保存就好。")
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .modifier(ShiftToolSurface())
        .navigationTitle(title)
        .confirmationDialog(
            "换成「\(switching?.name ?? "")」会清空现在的单日调班；备注和提醒设置会保留。",
            isPresented: Binding(get: { switching != nil }, set: { if !$0 { switching = nil } }),
            titleVisibility: .visible
        ) {
            Button("换") {
                if let switching { model.applyCustom(switching) }
                switching = nil
            }
        }
        .confirmationDialog(
            "删除「\(deleting?.name ?? "")」？删除后不能恢复；如果正在用它，日历照旧不变。",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let deleting { model.deleteCustom(id: deleting.id) }
                deleting = nil
            }
        }
        .sheet(item: $editor) { target in
            NavigationStack {
                CustomScheduleEditor(schedule: target.schedule, isNew: target.isNew) {
                    editor = nil
                    onFinished?()
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { editor = nil }
                    }
                }
            }
            .interactiveDismissDisabled()
        }
    }

    private func use(_ c: CustomSchedule) {
        guard model.data.customID != c.id else {
            onFinished?()
            return
        }
        if model.data.overrides.isEmpty || onFinished != nil {
            model.applyCustom(c)
            onFinished?()
        } else {
            switching = c
        }
    }
}

private struct ScheduleRow: View {
    let name: String
    let detail: String
    let chips: [(String, String)]
    let selected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(BuiltInNames.localized(name)).font(.headline).foregroundStyle(.primary)
                Spacer()
                if selected {
                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                }
            }
            Text(detail).font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 22), spacing: 4)], alignment: .leading, spacing: 4) {
                ForEach(Array(chips.prefix(12).enumerated()), id: \.offset) { _, chip in
                    Text(String(BuiltInNames.localized(chip.0).prefix(1)))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: chip.1)))
                }
                if chips.count > 12 {
                    Text("…").foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }
}


struct TodayPositionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var onDone: (() -> Void)? = nil

    var body: some View {
        let todayIndex = model.data.cycleIndex(on: Date())
        ShiftToolPage {
            Text("今天上的是循环里的哪一天？")
                .font(.title3.bold())
            Text("比如两班倒今天是第二个夜班，就选对应的那一天。选好后整个日历会自动排好。")
                .font(.subheadline).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 12)], spacing: 12) {
                ForEach(Array(model.data.cycle.enumerated()), id: \.offset) { i, id in
                    Button {
                        model.setToday(isCycleDay: i)
                        if let onDone { onDone() } else { dismiss() }
                    } label: {
                        ShiftToolCard {
                            HStack {
                                Text("第 \(i + 1) 天").font(.subheadline)
                                Spacer(minLength: 2)
                                if todayIndex == i {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                                }
                            }
                            if let t = model.data.type(id: id) {
                                Capsule().fill(t.color).frame(height: 5)
                                Text(t.displayName).font(.headline).multilineTextAlignment(.leading)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(todayIndex == i ? .isSelected : [])
                }
            }
        }
        .navigationTitle("今天是第几天")
    }
}


struct WidgetGuideView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ShiftToolPage {
            Text("请离开班历，在主屏幕或锁定屏幕上添加小组件。")
                .font(.headline)
            if !model.isPro {
                Text("小组件是高级版功能。没解锁时，小组件上会提示解锁。")
                    .foregroundStyle(.secondary)
            }
            ShiftToolCard("加到桌面") {
                Text("1. 在桌面空白处长按，直到图标开始晃动")
                Text("2. 点左上角「编辑」→「添加小组件」")
                Text("3. 搜索「班历」，选大小后点「添加小组件」")
            }
            ShiftToolCard("加到锁屏") {
                Text("1. 在锁屏长按，点「自定」→「锁定屏幕」")
                Text("2. 点时间下方的小组件区域")
                Text("3. 选「班历」")
            }
        }
        .navigationTitle("桌面和锁屏小组件")
    }
}

extension Bundle {
    var appVersion: String {
        let v = object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let b = object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(v) (\(b))"
    }
}
