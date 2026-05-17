import SwiftUI

// MARK: - Design Tokens

private extension Color {
    static let accent = Color(red: 0.486, green: 0.227, blue: 0.929)
    
    struct Weather {
        static let sunny = Color(red: 1.0, green: 0.8, blue: 0.0)
        static let cloudy = Color(red: 0.6, green: 0.7, blue: 0.85)
        static let rainy = Color(red: 0.4, green: 0.55, blue: 0.85)
        static let snowy = Color(red: 0.85, green: 0.9, blue: 1.0)
    }
}

// MARK: - Weather Card View

struct WeatherCardView: View {
    let data: WeatherData
    let onAction: ((String) -> Void)?
    
    var body: some View {
        VStack(spacing: 0) {
            // 主信息区
            HStack(alignment: .top, spacing: 16) {
                // 天气图标
                iconView
                
                // 温度和天气状况
                VStack(alignment: .leading, spacing: 4) {
                    Text(data.temperature)
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                    
                    Text(data.condition)
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                
                Spacer()
                
                // 日期和位置
                VStack(alignment: .trailing, spacing: 4) {
                    Text(data.date)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                    
                    Text(data.location)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            
            // 详情区
            if data.humidity != nil || data.wind != nil || data.suggestion != nil {
                Divider()
                    .background(Color.white.opacity(0.1))
                
                HStack(spacing: 20) {
                    if let humidity = data.humidity {
                        detailItem(icon: "humidity.fill", label: "湿度", value: humidity)
                    }
                    
                    if let wind = data.wind {
                        detailItem(icon: "wind", label: "风力", value: wind)
                    }
                    
                    Spacer()
                    
                    if let suggestion = data.suggestion {
                        Text(suggestion)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
    
    @ViewBuilder
    private var iconView: some View {
        ZStack {
            Circle()
                .fill(iconBackgroundColor.opacity(0.2))
                .frame(width: 52, height: 52)
            
            Image(systemName: data.iconName)
                .font(.system(size: 24))
                .foregroundStyle(iconBackgroundColor)
        }
    }
    
    private var iconBackgroundColor: Color {
        switch data.iconColor {
        case "sunny": return Color.Weather.sunny
        case "rainy": return Color.Weather.rainy
        case "snowy": return Color.Weather.snowy
        default: return Color.Weather.cloudy
        }
    }
    
    private func detailItem(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            
            Text(value)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
        }
    }
}

// MARK: - Action Card View

struct ActionCardView: View {
    let data: ActionCardData
    let onAction: ((String) -> Void)?
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 标题和副标题
            VStack(alignment: .leading, spacing: 4) {
                Text(data.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
                
                if let subtitle = data.subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .padding(14)
            
            // 操作按钮
            if !data.actions.isEmpty {
                Divider()
                    .background(Color.white.opacity(0.1))
                
                HStack(spacing: 8) {
                    ForEach(Array(data.actions.enumerated()), id: \.offset) { index, button in
                        actionButton(button, isPrimary: index == 0)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
    
    private func actionButton(_ button: ActionButton, isPrimary: Bool) -> some View {
        Button(action: {
            let text = "[按钮: \(button.label)]"
            onAction?(text)
        }) {
            Text(button.label)
                .font(.system(size: 12, weight: isPrimary ? .semibold : .medium))
                .foregroundStyle(isPrimary ? .white : Color.accent)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(
                    isPrimary
                        ? Color.accent
                        : Color.accent.opacity(0.15)
                )
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(Color.accent.opacity(0.3), lineWidth: isPrimary ? 0 : 1)
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Data Card View

struct DataCardView: View {
    let data: DataCardData
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 标题
            if !data.title.isEmpty {
                Text(data.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                
                Divider()
                    .background(Color.white.opacity(0.1))
            }
            
            // 键值对列表
            VStack(spacing: 0) {
                ForEach(Array(data.items.enumerated()), id: \.offset) { index, item in
                    HStack {
                        Text(item.label)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        
                        Spacer()
                        
                        Text(item.value)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    
                    if index < data.items.count - 1 {
                        Divider()
                            .background(Color.white.opacity(0.06))
                            .padding(.leading, 14)
                    }
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
}

// MARK: - Task List View

struct TaskListView: View {
    let data: TaskListData
    let onToggle: ((String, Bool) -> Void)?
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 标题
            if let title = data.title, !title.isEmpty {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                
                Divider()
                    .background(Color.white.opacity(0.1))
            }
            
            // 任务列表
            VStack(spacing: 0) {
                ForEach(Array(data.tasks.enumerated()), id: \.element.id) { index, task in
                    taskRow(task)
                    
                    if index < data.tasks.count - 1 {
                        Divider()
                            .background(Color.white.opacity(0.06))
                            .padding(.leading, 40)
                    }
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
    
    private func taskRow(_ task: TaskItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: task.checked ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 16))
                .foregroundStyle(task.checked ? Color.accent : .secondary)
                .onTapGesture {
                    onToggle?(task.id, !task.checked)
                }
            
            Text(task.label)
                .font(.system(size: 13))
                .foregroundStyle(task.checked ? .secondary : .primary)
                .strikethrough(task.checked, color: .secondary)
            
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

// MARK: - Progress Tracker View

struct ProgressTrackerView: View {
    let data: ProgressTrackerData
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 进度条
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    // 背景
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.white.opacity(0.1))
                        .frame(height: 4)
                    
                    // 填充
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.accent)
                        .frame(width: progressWidth(for: geometry.size.width), height: 4)
                }
            }
            .frame(height: 4)
            
            // 步骤标签
            HStack(spacing: 0) {
                ForEach(Array(data.steps.enumerated()), id: \.offset) { index, step in
                    stepLabel(step, index: index)
                    
                    if index < data.steps.count - 1 {
                        Spacer()
                    }
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
    
    private func stepLabel(_ step: ProgressStep, index: Int) -> some View {
        VStack(spacing: 4) {
            Circle()
                .fill(stepColor(step.status))
                .frame(width: 8, height: 8)
            
            Text(step.label)
                .font(.system(size: 10))
                .foregroundStyle(step.status == .pending ? .secondary : .primary)
                .lineLimit(1)
        }
        .frame(maxWidth: 60)
    }
    
    private func stepColor(_ status: ProgressStatus) -> Color {
        switch status {
        case .completed: return Color.accent
        case .active: return Color.accent
        case .pending: return Color.white.opacity(0.3)
        }
    }
    
    private func progressWidth(for totalWidth: CGFloat) -> CGFloat {
        guard data.steps.count > 1 else { return totalWidth }
        let stepWidth = totalWidth / CGFloat(data.steps.count - 1)
        return CGFloat(data.currentStep) * stepWidth
    }
}

// MARK: - Confirm Dialog View

struct ConfirmDialogView: View {
    let data: ConfirmDialogData
    let onAction: ((String) -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            Text(data.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
                .padding(.top, 14)

            Text(data.message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 14)

            Divider().background(Color.white.opacity(0.1))

            HStack(spacing: 0) {
                Button(action: {
                    onAction?("[取消: \(data.cancelLabel ?? "取消")]")
                }) {
                    Text(data.cancelLabel ?? "取消")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.plain)

                Divider().background(Color.white.opacity(0.1))

                Button(action: {
                    onAction?("[确认: \(data.confirmLabel ?? "确认")]")
                }) {
                    Text(data.confirmLabel ?? "确认")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.plain)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
}

// MARK: - Date Picker View

struct DatePickerView: View {
    let data: DatePickerData
    let onAction: ((String) -> Void)?
    @State private var selectedDate = Date()

    private var dateFormatter: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateStyle = .long
        return f
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(data.label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.top, 12)

            DatePicker("", selection: $selectedDate, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .padding(10)

            Divider().background(Color.white.opacity(0.1))

            Button(action: {
                let dateStr = dateFormatter.string(from: selectedDate)
                onAction?("选择日期: \(dateStr)")
            }) {
                Text("确认选择")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color.accent)
            }
            .buttonStyle(.plain)
        }
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
}

// MARK: - Select Picker View

struct SelectPickerView: View {
    let data: SelectPickerData
    let onAction: ((String) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(data.label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 8)

            ForEach(Array(data.options.enumerated()), id: \.offset) { index, option in
                Button(action: { onAction?("\(option)") }) {
                    HStack {
                        Text(option)
                            .font(.system(size: 13))
                            .foregroundStyle(.primary)

                        Spacer()

                        if option == (data.selected ?? data.options.first ?? "") {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.accent)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)

                if index < data.options.count - 1 {
                    Divider()
                        .background(Color.white.opacity(0.06))
                        .padding(.leading, 14)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
}

// MARK: - Preview

#Preview {
    VStack(spacing: 16) {
        WeatherCardView(
            data: WeatherData(
                location: "苏州",
                date: "明天",
                temperature: "18-26°C",
                condition: "多云",
                humidity: "65%",
                wind: "东南风 3级",
                suggestion: "适宜出行，记得带伞"
            ),
            onAction: nil
        )
        
        ActionCardView(
            data: ActionCardData(
                title: "苏州 → 上海",
                subtitle: "G1234 | 08:00-09:30 | 二等座 ¥54.5",
                actions: [
                    ActionButton(label: "预订", action: "book", params: ["train_no": "G1234"]),
                    ActionButton(label: "查看详情", action: "detail", params: nil)
                ]
            ),
            onAction: nil
        )
        
        DataCardView(
            data: DataCardData(
                title: "个人信息",
                items: [
                    DataCardItem(label: "姓名", value: "张三"),
                    DataCardItem(label: "手机", value: "138****8888"),
                    DataCardItem(label: "邮箱", value: "zhangsan@xxx.com")
                ]
            )
        )
        
        TaskListView(
            data: TaskListData(
                title: "待办事项",
                tasks: [
                    TaskItem(id: "1", label: "完成报告", checked: true),
                    TaskItem(id: "2", label: "发送邮件", checked: false),
                    TaskItem(id: "3", label: "预约会议", checked: false)
                ]
            ),
            onToggle: nil
        )
        
        ProgressTrackerView(
            data: ProgressTrackerData(
                steps: [
                    ProgressStep(label: "选择日期", status: .completed),
                    ProgressStep(label: "选择车次", status: .active),
                    ProgressStep(label: "确认订单", status: .pending),
                    ProgressStep(label: "支付", status: .pending)
                ],
                currentStep: 1
            )
        )
    }
    .padding()
    .background(Color.black)
    .environment(\.colorScheme, .dark)
}
