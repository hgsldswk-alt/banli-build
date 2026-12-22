import SwiftUI
import UIKit

struct ReminderSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var showPaywall = false

    var body: some View {
        @Bindable var model = model
        ShiftToolPage {
            if !model.isPro {
                ShiftToolCard {
                    Text("上班提醒、班次闹钟和锁屏实时显示属于高级版。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("解锁高级版") { showPaywall = true }
                        .buttonStyle(.bordered)
                }
            }
            ReminderPermissionRows()
            ShiftToolCard {
                Toggle("上班前提醒", isOn: $model.data.reminderEnabled)
                    .onChange(of: model.data.reminderEnabled) { _, on in
                        if on { Task { await model.authorizeNotifications() } }
                    }
                if model.data.reminderEnabled {
                    Text("提前多久提醒").font(.subheadline)
                    Picker("提前多久提醒", selection: $model.data.reminderMinutesBefore) {
                        ForEach([0, 15, 30, 45, 60, 90, 120], id: \.self) { m in
                            Text(m == 0 ? String(localized: "准点") : String(localized: "\(m) 分钟")).tag(m)
                        }
                    }
                    .pickerStyle(.menu).labelsHidden().buttonStyle(.bordered)
                }
            }
            .disabled(!model.isPro)

            ShiftToolCard {
                Toggle("前一晚提醒明天的班", isOn: $model.data.eveningReminderEnabled)
                    .onChange(of: model.data.eveningReminderEnabled) { _, on in
                        if on { Task { await model.authorizeNotifications() } }
                    }
                if model.data.eveningReminderEnabled {
                    DatePicker("提醒时间", selection: reminderClockBinding($model.data.eveningReminderMinutes),
                               displayedComponents: .hourAndMinute)
                    Toggle("明天休息也提醒", isOn: $model.data.remindOnOffDays)
                }
                Text("按班次开始日的前一天提醒，夜班和跨夜班也一样。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .disabled(!model.isPro)

            shiftAlarms
            ShiftToolCard {
                Toggle("锁屏实时显示", isOn: $model.data.liveActivityEnabled)
                    .disabled(!model.isPro)
                if model.data.liveActivityEnabled && !model.activitiesAllowed {
                    Text("实时活动已关闭，请在系统设置中打开。")
                        .foregroundStyle(.secondary)
                    SystemSettingsLink()
                }
                if model.data.liveActivityEnabled && model.data.liveShift(from: Date()) == nil {
                    Text("没有可显示的工作班次，请先设置排班。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Text("在锁屏和灵动岛显示下一个班的倒计时，上班中显示离下班还有多久。每次打开班历会刷新一次，系统最多显示约 8 小时；想一直显示，请添加锁屏小组件。")
                    .font(.footnote).foregroundStyle(.secondary)
                NavigationLink("桌面和锁屏小组件") { WidgetGuideView() }
                    .buttonStyle(.bordered)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("普通通知在静音或专注模式下可能没有声音；闹钟静音也会响，可以稍后再响（9 分钟）。")
                Text("提醒会提前排好几周，每次打开班历自动往后续排。两三周没打开过的话，打开一下就行。")
            }
            .font(.footnote).foregroundStyle(.secondary)
        }
        .navigationTitle("闹钟与提醒")
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .task { await model.refreshReminderPermissions() }
    }

    private var shiftAlarms: some View {
        @Bindable var model = model
        return ShiftToolCard("按班次设闹钟") {
            Text("每个班可以设多个闹钟，比如早班 6:00、6:10。调班后自动按新班次响，休息日不响。")
                .font(.footnote).foregroundStyle(.secondary)
            if ShiftAlarmScheduler.isAvailable {
                Text("响铃方式").font(.subheadline)
                Picker("响铃方式", selection: $model.data.alarmDelivery) {
                    Text("闹钟（静音也会响）").tag(AlarmDelivery.alarm)
                    Text("普通通知").tag(AlarmDelivery.notification)
                }
                .pickerStyle(.menu).labelsHidden().buttonStyle(.bordered)
                .disabled(!model.isPro)
                .onChange(of: model.data.alarmDelivery) { _, _ in
                    Task { await model.authorizeShiftAlarms() }
                }
            } else {
                LabeledContent("响铃方式", value: String(localized: "普通通知"))
                Text("把 iPhone 升级到 iOS 26 后，可以改用静音也会响的闹钟。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(model.data.types.filter { !$0.isOff }) { type in
                NavigationLink { ShiftAlarmsView(typeID: type.id) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        AlarmShiftHeading(type: type)
                        Text(alarmSummary(type))
                            .monospacedDigit().font(.subheadline.weight(.medium))
                            .foregroundStyle(.tint)
                    }
                    .multilineTextAlignment(.leading)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(type.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct AlarmShiftHeading: View {
    let type: ShiftType

    var body: some View {
        HStack(spacing: 12) {
            Capsule().fill(type.color).frame(width: 5, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(type.displayName).font(.headline)
                Text(type.timeText).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }
}

struct ShiftAlarmsView: View {
    @Environment(AppModel.self) private var model
    let typeID: UUID
    @State private var showPaywall = false

    var body: some View {
        List {
            if let type = model.data.type(id: typeID), !type.isOff {
                ShiftToolCard {
                    AlarmShiftHeading(type: type)
                    if !model.isPro {
                        Button("解锁高级版") { showPaywall = true }
                            .buttonStyle(.bordered)
                    }
                    Text("可以加多个，比如 6:00、6:10。夜班想提前一天响，就把「当天」改成「前一天」。左滑删除。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                ReminderPermissionRows()
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                ForEach(type.alarms) { alarm in
                    ShiftAlarmRow(alarm: alarmBinding(alarm), startMinutes: type.startMinutes)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                .onDelete { offsets in
                    guard model.isPro, var changed = model.data.type(id: typeID) else { return }
                    changed.alarms.remove(atOffsets: offsets)
                    model.updateType(changed)
                }
                .disabled(!model.isPro)

                Button {
                    guard model.isPro else { showPaywall = true; return }
                    var changed = type
                    let base = type.alarms.last.map { $0.minutes + 10 } ?? (type.startMinutes - 60)
                    let wrapped = (base % 1440 + 1440) % 1440
                    let dayBefore = type.alarms.last?.dayBefore ?? (type.startMinutes < 60)
                    changed.alarms.append(ShiftAlarm(minutes: wrapped, dayBefore: dayBefore))
                    model.updateType(changed)
                    Task { await model.authorizeShiftAlarms() }
                } label: {
                    Label("添加闹钟", systemImage: "plus")
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.bordered)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                NavigationLink("响铃方式与其他提醒") { ReminderSettingsView() }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else {
                Text("休息日不能设置闹钟，或这个班次已删除。")
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .modifier(ShiftToolSurface())
        .navigationTitle("这个班的闹钟")
        .toolbar { EditButton() }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .task { await model.refreshReminderPermissions() }
    }

    private func alarmBinding(_ original: ShiftAlarm) -> Binding<ShiftAlarm> {
        Binding(get: {
            model.data.type(id: typeID)?.alarms.first { $0.id == original.id } ?? original
        }, set: { value in
            guard model.isPro, var type = model.data.type(id: typeID), !type.isOff,
                  let index = type.alarms.firstIndex(where: { $0.id == original.id }) else { return }
            let wasEnabled = type.alarms[index].enabled
            type.alarms[index] = value
            model.updateType(type)
            if value.enabled && !wasEnabled { Task { await model.authorizeShiftAlarms() } }
        })
    }
}

private struct ShiftAlarmRow: View {
    @Binding var alarm: ShiftAlarm
    let startMinutes: Int

    var body: some View {
        ShiftToolCard {
            DatePicker("响铃时间", selection: reminderClockBinding($alarm.minutes), displayedComponents: .hourAndMinute)
            Menu {
                Button("当天") { alarm.dayBefore = false }
                Button("前一天") { alarm.dayBefore = true }
            } label: {
                HStack(spacing: 6) {
                    Text(alarm.dayBefore ? String(localized: "前一天") : String(localized: "当天"))
                    Image(systemName: "chevron.down").font(.caption2)
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 32)
            }
            .buttonStyle(.bordered)
            Toggle("开启闹钟", isOn: $alarm.enabled)
            if !alarm.dayBefore && alarm.minutes > startMinutes {
                Text("这个时间晚于上班时间，不会响。请提前，或改成「前一天」。")
                    .font(.footnote).foregroundStyle(.red)
            }
        }
    }
}

private struct SystemSettingsLink: View {
    var body: some View {
        Button { openBanLiSettings() } label: {
            Label("打开系统设置", systemImage: "arrow.up.right")
        }
        .buttonStyle(.bordered)
    }
}

struct ReminderPermissionRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.isPro {
            if model.notificationsNeedPermission && (model.data.reminderEnabled || model.data.eveningReminderEnabled ||
                ((model.data.alarmDelivery == .notification || !ShiftAlarmScheduler.isAuthorized) &&
                 model.data.types.contains { !$0.isOff && $0.alarms.contains { $0.enabled } })) {
                Button("允许通知") { Task { await model.authorizeNotifications() } }
                    .buttonStyle(.bordered)
            }
            if model.alarmsNeedPermission && model.data.alarmDelivery == .alarm && ShiftAlarmScheduler.isAvailable {
                Button("允许班次闹钟") { Task { await model.authorizeShiftAlarms() } }
                    .buttonStyle(.bordered)
            }
            if model.notificationsDenied {
                ShiftToolCard {
                    Label("通知权限已关闭，普通提醒无法送达。", systemImage: "bell.slash")
                    SystemSettingsLink()
                }
            }
            if model.alarmsDenied && model.data.alarmDelivery == .alarm && ShiftAlarmScheduler.isAvailable {
                ShiftToolCard {
                    Label("闹钟权限已关闭，班次闹钟不会响铃。", systemImage: "alarm")
                    SystemSettingsLink()
                }
            }
            if let status = model.reminderStatus {
                ShiftToolCard {
                    Text(status).foregroundStyle(.secondary)
                    Button("重试") { model.refreshReminders() }
                        .buttonStyle(.bordered)
                }
            }
        }
    }
}

private func reminderClockBinding(_ minutes: Binding<Int>) -> Binding<Date> {
    Binding(get: {
        ScheduleData.clockDate(minutes: minutes.wrappedValue, on: Date(), calendar: .banli) ?? Date()
    }, set: { date in
        let parts = Calendar.banli.dateComponents([.hour, .minute], from: date)
        minutes.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    })
}

private func alarmSummary(_ type: ShiftType) -> String {
    let on = type.alarms.filter(\.enabled)
    guard !on.isEmpty else { return String(localized: "未设置") }
    let times = on.prefix(3).map { ($0.dayBefore ? String(localized: "前一天") + " " : "") + ShiftType.clock($0.minutes) }
    let isChinese = (Locale.preferredLanguages.first ?? "").hasPrefix("zh")
    return times.joined(separator: isChinese ? "、" : ", ") + (on.count > 3 ? "…" : "")
}

private func openBanLiSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
}
