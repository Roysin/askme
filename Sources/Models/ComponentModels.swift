import Foundation

/// 天气数据模型
struct WeatherData: Codable, Hashable {
    let location: String
    let date: String
    let temperature: String
    let condition: String
    let humidity: String?
    let wind: String?
    let suggestion: String?
    
    /// 天气图标（SF Symbols）
    var iconName: String {
        switch condition.lowercased() {
        case let c where c.contains("晴"):
            return "sun.max.fill"
        case let c where c.contains("多云"):
            return "cloud.fill"
        case let c where c.contains("阴"):
            return "smoke.fill"
        case let c where c.contains("雨") || c.contains("小雨") || c.contains("中雨") || c.contains("大雨"):
            return "cloud.rain.fill"
        case let c where c.contains("雷"):
            return "cloud.bolt.rain.fill"
        case let c where c.contains("雪") || c.contains("雨夹雪"):
            return "cloud.snow.fill"
        case let c where c.contains("雾") || c.contains("霾"):
            return "cloud.fog.fill"
        default:
            return "cloud.fill"
        }
    }
    
    /// 天气图标背景色
    var iconColor: String {
        switch condition.lowercased() {
        case let c where c.contains("晴"):
            return "sunny"
        case let c where c.contains("雨") || c.contains("雷"):
            return "rainy"
        case let c where c.contains("雪"):
            return "snowy"
        default:
            return "cloudy"
        }
    }
}

/// ActionCard 数据模型
struct ActionCardData: Codable, Hashable {
    let title: String
    let subtitle: String?
    let actions: [ActionButton]
}

struct ActionButton: Codable, Hashable {
    let label: String
    let action: String
    let params: [String: String]?
}

/// 通用数据卡片
struct DataCardData: Codable, Hashable {
    let title: String
    let items: [DataCardItem]
}

struct DataCardItem: Codable, Hashable {
    let label: String
    let value: String
}

/// 任务列表
struct TaskListData: Codable, Hashable {
    let title: String?
    let tasks: [TaskItem]
}

struct TaskItem: Codable, Hashable {
    let id: String
    let label: String
    let checked: Bool
}

/// 进度追踪器
struct ProgressTrackerData: Codable, Hashable {
    let steps: [ProgressStep]
    let currentStep: Int
}

struct ProgressStep: Codable, Hashable {
    let label: String
    let status: ProgressStatus
}

enum ProgressStatus: String, Codable {
    case pending
    case active
    case completed
}

// MARK: - Confirm Dialog

struct ConfirmDialogData: Codable, Hashable {
    let title: String
    let message: String
    let confirmLabel: String?
    let cancelLabel: String?
}

// MARK: - Date Picker

struct DatePickerData: Codable, Hashable {
    let label: String
    let minDate: String?
    let maxDate: String?
}

// MARK: - Select Picker

struct SelectPickerData: Codable, Hashable {
    let label: String
    let options: [String]
    let selected: String?
}
