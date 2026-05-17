import Foundation

enum ContentSegment: Hashable {
    case markdown(String)
    case checkbox(checked: Bool, label: String)
    case quickButtons([String])
    
    // AI 组件
    case weatherCard(WeatherData)
    case actionCard(ActionCardData)
    case dataCard(DataCardData)
    case taskList(TaskListData)
    case progressTracker(ProgressTrackerData)
    case confirmDialog(ConfirmDialogData)
    case datePicker(DatePickerData)
    case selectPicker(SelectPickerData)
}

/// Parse a message content string into interactive segments.
///
/// Rules:
/// - Lines starting with `[x]` or `[ ]` → checkbox segments
/// - Trailing lines matching only `[label]` pattern → quickButtons segment
/// - JSON with "component" field → AI component segments
/// - Everything else → markdown segments
func parseInteractiveContent(_ text: String) -> [ContentSegment] {
    // 1. 先提取所有 AI 组件 JSON 并清理文本
    let (cleanedText, aiComponents) = extractAndCleanAIComponents(from: text)
    
    // 2. 对清理后的文本做常规解析
    let lines = cleanedText.components(separatedBy: .newlines)
    var segments: [ContentSegment] = []
    var markdownLines: [String] = []
    var pendingButtons: [String] = []
    
    // 过滤掉只包含 JSON 组的空行
    let nonEmptyLines = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    let hasContent = !nonEmptyLines.isEmpty

    for line in lines {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { continue }

        // Checkbox: [x] or [ ] at start of line
        if trimmed.hasPrefix("[x] ") || trimmed.hasPrefix("[X] ") {
            flushMarkdown(&markdownLines, into: &segments)
            flushButtons(&pendingButtons, into: &segments)
            let label = String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespaces)
            segments.append(.checkbox(checked: true, label: label))
            continue
        }
        if trimmed.hasPrefix("[ ] ") {
            flushMarkdown(&markdownLines, into: &segments)
            flushButtons(&pendingButtons, into: &segments)
            let label = String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespaces)
            segments.append(.checkbox(checked: false, label: label))
            continue
        }

        // Quick button(s): line like [详细] [精简] [例子]
        let components = trimmed.split(separator: " ").map(String.init)
        let allAreButtons = !components.isEmpty && components.allSatisfy { comp in
            comp.hasPrefix("[") && comp.hasSuffix("]")
                && comp.count > 2 && comp.count < 30
                && !comp.dropFirst().dropLast().contains("[")
                && !comp.dropFirst().dropLast().contains("]")
        }
        if allAreButtons {
            pendingButtons.append(contentsOf: components)
            continue
        }

        // Regular line
        if !pendingButtons.isEmpty {
            for b in pendingButtons { markdownLines.append(b) }
            pendingButtons.removeAll()
        }
        markdownLines.append(line)
    }

    // Trailing buttons → quickButtons segment
    if !pendingButtons.isEmpty {
        flushMarkdown(&markdownLines, into: &segments)
        let labels = pendingButtons.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "[]")) }
        segments.append(.quickButtons(labels))
    } else {
        flushMarkdown(&markdownLines, into: &segments)
    }
    
    // 3. 追加 AI 组件
    segments.append(contentsOf: aiComponents)
    
    // 4. 如果有 AI 组件，清除前置的 markdown 文本
    // （组件包含了足够的信息展示，文字内容重复）
    if !aiComponents.isEmpty {
        segments.removeAll { segment in
            if case .markdown = segment { return true }
            return false
        }
        NSLog("[ContentParser] After cleanup: %ld segments (removed markdown)", segments.count)
    }

    return segments
}

private func flushMarkdown(_ lines: inout [String], into segments: inout [ContentSegment]) {
    guard !lines.isEmpty else { return }
    let md = lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
    if !md.isEmpty {
        segments.append(.markdown(md))
    }
    lines.removeAll()
}

private func flushButtons(_ buttons: inout [String], into segments: inout [ContentSegment]) {
    guard !buttons.isEmpty else { return }
    let labels = buttons.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "[]")) }
    segments.append(.quickButtons(labels))
    buttons.removeAll()
}

// MARK: - AI Component Extraction

/// 从文本中提取 AI 组件 JSON，返回（清理后的文本，提取的组件列表）
private func extractAndCleanAIComponents(from text: String) -> (String, [ContentSegment]) {
    var components: [ContentSegment] = []
    var rangesToRemove: [ClosedRange<String.Index>] = []
    
    var searchStart = text.startIndex
    
    while true {
        // 查找 "component": 关键词
        let remaining = text[searchStart...]
        guard let keywordStart = remaining.range(of: "\"component\"") else { break }
        
        // 从 "component" 往前找第一个 {
        let beforeKeyword = text[searchStart..<keywordStart.lowerBound]
        guard let jsonStart = beforeKeyword.lastIndex(of: "{") else { break }
        
        // 从 jsonStart 开始括号匹配，找到配对的 }
        let jsonContent = text[jsonStart...]
        var depth = 0
        var jsonEnd = jsonStart
        
        for ch in jsonContent.indices {
            let c = text[ch]
            if c == "{" { depth += 1 }
            else if c == "}" { depth -= 1 }
            
            if depth == 0 {
                jsonEnd = ch
                break
            }
        }
        
        guard depth == 0 else { break } // 括号不匹配
        
        let jsonRange = jsonStart...jsonEnd
        let jsonString = String(text[jsonRange])
        NSLog("[ContentParser] Found JSON: %@", String(jsonString.prefix(80)))
        
        if let component = parseComponentJSON(jsonString) {
            components.append(component)
            rangesToRemove.append(jsonRange)
            searchStart = text.index(after: jsonEnd)
        } else {
            searchStart = text.index(after: keywordStart.lowerBound)
        }
    }
    
    // 清理文本：移除已提取的 JSON
    var cleaned = text
    for range in rangesToRemove.reversed() {
        // 把 JSON 前后多余的换行和空格也清理掉
        let before = cleaned[..<range.lowerBound]
        let after = cleaned[range.upperBound...]
        
        // 移除 JSON 后的换行和空格
        var trimmedBefore = String(before)
        while trimmedBefore.hasSuffix("\n") || trimmedBefore.hasSuffix(" ") {
            trimmedBefore = String(trimmedBefore.dropLast())
        }
        
        var trimmedAfter = String(after)
        while trimmedAfter.hasPrefix("\n") || trimmedAfter.hasPrefix(" ") {
            trimmedAfter = String(trimmedAfter.dropFirst())
        }
        
        cleaned = trimmedBefore + (trimmedBefore.isEmpty || trimmedAfter.isEmpty ? "" : "\n") + trimmedAfter
    }
    
    return (cleaned, components)
}

private func parseComponentJSON(_ rawJSON: String) -> ContentSegment? {
    // Strip ```json and ``` code block markers
    var cleaned = rawJSON.trimmingCharacters(in: .whitespacesAndNewlines)
    if cleaned.hasPrefix("```json") {
        cleaned = String(cleaned.dropFirst(7))
    } else if cleaned.hasPrefix("`````") {
        cleaned = String(cleaned.dropFirst(3))
    }
    if cleaned.hasSuffix("`````") {
        cleaned = String(cleaned.dropLast(3))
    }
    cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)

    guard let data = cleaned.data(using: .utf8) else {
        return nil
    }

    // Standard: component + props
    struct CW: Codable {
        let component: String?
        let props: [String: AnyCodable]?
        let data: [String: AnyCodable]?  // some models use "data" instead of "props"
    }
    if let w = try? JSONDecoder().decode(CW.self, from: data),
       let name = w.component {
        return parseComponent(name, props: w.props ?? w.data ?? [:])
    }
    // Fallback: type + props/data
    struct TW: Codable {
        let type: String?
        let props: [String: AnyCodable]?
        let data: [String: AnyCodable]?
    }
    if let w = try? JSONDecoder().decode(TW.self, from: data),
       let name = w.type {
        return parseComponent(name, props: w.props ?? w.data ?? [:])
    }
    return nil
}

/// Find the first array-of-dictionaries field in props (scans ALL keys).
private func findArrayOfObjects(in props: [String: AnyCodable]) -> [[String: Any]]? {
    let preferred = ["actions", "items", "options", "tasks", "choices", "tips", "suggestions", "entries", "list", "data"]
    // Helper: try to extract [[String:Any]] from Any value (handles AnyCodable nesting)
    func extractDicts(_ value: Any) -> [[String: Any]]? {
        if let arr = value as? [[String: Any]] { return arr }
        if let arr = value as? [Any] {
            let dicts = arr.compactMap { $0 as? [String: Any] }
            if !dicts.isEmpty { return dicts }
        }
        // Handle [String:AnyCodable] wrapping
        if let arr = value as? [[String: AnyCodable]] {
            return arr.map { $0.mapValues { $0.value } }
        }
        if let arr = value as? [Any] {
            let converted = arr.compactMap { elem -> [String: Any]? in
                if let d = elem as? [String: Any] { return d }
                if let d = elem as? [String: AnyCodable] { return d.mapValues { $0.value } }
                return nil
            }
            if !converted.isEmpty { return converted }
        }
        return nil
    }

    for key in preferred {
        if let val = props[key]?.value, let arr = extractDicts(val), !arr.isEmpty { return arr }
    }
    for (key, prop) in props where !preferred.contains(key) {
        if let arr = extractDicts(prop.value), !arr.isEmpty { return arr }
    }
    return nil
}

/// Find a string field from props trying multiple key names.
private func findString(in props: [String: AnyCodable], keys: [String]) -> String? {
    for key in keys {
        if let v = props[key]?.value as? String { return v }
    }
    return nil
}

private func parseComponent(_ name: String, props: [String: AnyCodable]) -> ContentSegment? {
    switch name {
    case "WeatherCard": return parseWeatherCard(props)
    case "ActionCard": return parseActionCard(props)
    case "DataCard": return parseDataCard(props)
    case "TaskList": return parseTaskList(props)
    case "ProgressTracker": return parseProgressTracker(props)
    case "ConfirmDialog": return parseConfirmDialog(props)
    case "DatePicker": return parseDatePicker(props)
    case "SelectPicker": return parseSelectPicker(props)
    default: return nil
    }
}

private func parseWeatherCard(_ props: [String: AnyCodable]) -> ContentSegment? {
    // Try multiple field name variants + nested dicts (e.g. current.temp, today.high)
    func str(_ keys: String...) -> String? {
        for k in keys {
            if let v = props[k]?.value as? String { return v }
            // Try inside child dicts
            for (_, prop) in props {
                if let dict = prop.value as? [String: Any], let v = dict[k] as? String { return v }
            }
        }
        return nil
    }
    func int(_ keys: String...) -> String? {
        for k in keys {
            if let v = props[k]?.value as? Int { return "\(v)°C" }
            if let v = props[k]?.value as? Double { return "\(Int(v))°C" }
            // Try inside child dicts
            for (_, prop) in props {
                if let dict = prop.value as? [String: Any] {
                    if let v = dict[k] as? Int { return "\(v)°C" }
                    if let v = dict[k] as? Double { return "\(Int(v))°C" }
                }
            }
        }
        return nil
    }

    guard let condition = str("condition", "weather", "sky") else { return nil }
    let location = str("location", "city", "name", "place") ?? ""
    let temperature = str("temperature", "temp", "tempRange")
        ?? int("temp", "high", "max", "maxTemp")
        ?? (str("high", "maxTemp").map { "\($0)" } ?? "")

    let weatherData = WeatherData(
        location: location,
        date: str("date", "day", "time") ?? "今天",
        temperature: temperature,
        condition: condition,
        humidity: str("humidity", "humidityStr"),
        wind: str("wind", "windStr", "windSpeed"),
        suggestion: str("suggestion", "tips", "advice", "note"))

    return .weatherCard(weatherData)
}

private func parseActionCard(_ props: [String: AnyCodable]) -> ContentSegment? {
    guard let title = findString(in: props, keys: ["title", "prompt", "header", "name", "subject", "topic"]) else { return nil }

    let subtitle = findString(in: props, keys: ["subtitle", "description", "desc", "summary", "detail"])

    var actions: [ActionButton] = []
    // Generic: scan ALL props for the first array-of-objects field
    let items = findArrayOfObjects(in: props)
    if let items = items {
        for item in items {
            let label: String? = (item["label"] as? String)
                    ?? (item["name"] as? String)
                    ?? (item["title"] as? String)
                    ?? (item["emoji"] as? String)
            guard let label = label else { continue }
            let action = item["action"] as? String
                     ?? item["id"] as? String
                     ?? item["key"] as? String
                     ?? item["type"] as? String
                     ?? label
            let params = item["params"] as? [String: String]
            actions.append(ActionButton(label: label, action: action, params: params))
        }
    }

    return .actionCard(ActionCardData(title: title, subtitle: subtitle, actions: actions))
}

private func parseDataCard(_ props: [String: AnyCodable]) -> ContentSegment? {
    guard let title = findString(in: props, keys: ["title", "subject", "name", "header"]) else { return nil }

    var items: [DataCardItem] = []
    if let itemsArray = findArrayOfObjects(in: props) {
        for itemDict in itemsArray {
            let label = (itemDict["label"] as? String) ?? (itemDict["name"] as? String) ?? (itemDict["key"] as? String) ?? ""
            let value = (itemDict["value"] as? String) ?? (itemDict["val"] as? String) ?? (itemDict["data"] as? String) ?? ""
            if !label.isEmpty { items.append(DataCardItem(label: label, value: value)) }
        }
    }

    return .dataCard(DataCardData(title: title, items: items))
}

private func parseTaskList(_ props: [String: AnyCodable]) -> ContentSegment? {
    let title = findString(in: props, keys: ["title", "subject", "header", "name"])

    var tasks: [TaskItem] = []
    if let tasksArray = findArrayOfObjects(in: props) {
        for taskDict in tasksArray {
            if let id = taskDict["id"] as? String,
               let label = taskDict["label"] as? String {
                let checked = taskDict["checked"] as? Bool ?? false
                tasks.append(TaskItem(id: id, label: label, checked: checked))
            }
        }
    }
    
    return .taskList(TaskListData(title: title, tasks: tasks))
}

private func parseProgressTracker(_ props: [String: AnyCodable]) -> ContentSegment? {
    var steps: [ProgressStep] = []
    if let stepsArray = props["steps"]?.value as? [[String: Any]] {
        for stepDict in stepsArray {
            if let label = stepDict["label"] as? String {
                let statusStr = stepDict["status"] as? String ?? "pending"
                let status = ProgressStatus(rawValue: statusStr) ?? .pending
                steps.append(ProgressStep(label: label, status: status))
            }
        }
    }
    
    let currentStep = props["currentStep"]?.value as? Int ?? 0
    
    return .progressTracker(ProgressTrackerData(steps: steps, currentStep: currentStep))
}

private func parseConfirmDialog(_ props: [String: AnyCodable]) -> ContentSegment? {
    guard let title = props["title"]?.value as? String,
          let message = props["message"]?.value as? String else {
        return nil
    }

    return .confirmDialog(ConfirmDialogData(
        title: title,
        message: message,
        confirmLabel: props["confirmLabel"]?.value as? String,
        cancelLabel: props["cancelLabel"]?.value as? String
    ))
}

private func parseDatePicker(_ props: [String: AnyCodable]) -> ContentSegment? {
    guard let label = props["label"]?.value as? String ?? props["title"]?.value as? String else { return nil }

    return .datePicker(DatePickerData(
        label: label,
        minDate: props["minDate"]?.value as? String,
        maxDate: props["maxDate"]?.value as? String
    ))
}

private func parseSelectPicker(_ props: [String: AnyCodable]) -> ContentSegment? {
    guard let label = props["label"]?.value as? String ?? props["title"]?.value as? String else { return nil }

    var options: [String] = []
    if let stringOptions = props["options"]?.value as? [String] {
        options = stringOptions
    } else if let objectOptions = props["options"]?.value as? [[String: Any]] {
        for opt in objectOptions {
            if let label = opt["label"] as? String {
                options.append(label)
            } else if let value = opt["value"] as? String {
                options.append(value)
            }
        }
    }

    return .selectPicker(SelectPickerData(
        label: label,
        options: options,
        selected: props["selected"]?.value as? String
    ))
}

// MARK: - AnyCodable Helper

/// 允许 JSON 解码任意类型的 wrapper
struct AnyCodable: Codable {
    let value: Any
    
    init(_ value: Any) {
        self.value = value
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        
        if container.decodeNil() {
            value = NSNull()
        } else if let bool = try? container.decode(Bool.self) {
            value = bool
        } else if let int = try? container.decode(Int.self) {
            value = int
        } else if let double = try? container.decode(Double.self) {
            value = double
        } else if let string = try? container.decode(String.self) {
            value = string
        } else if let array = try? container.decode([AnyCodable].self) {
            value = array.map { $0.value }
        } else if let dict = try? container.decode([String: AnyCodable].self) {
            value = dict.mapValues { $0.value }
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported type")
        }
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        
        switch value {
        case is NSNull:
            try container.encodeNil()
        case let bool as Bool:
            try container.encode(bool)
        case let int as Int:
            try container.encode(int)
        case let double as Double:
            try container.encode(double)
        case let string as String:
            try container.encode(string)
        case let array as [Any]:
            try container.encode(array.map { AnyCodable($0) })
        case let dict as [String: Any]:
            try container.encode(dict.mapValues { AnyCodable($0) })
        default:
            throw EncodingError.invalidValue(value, EncodingError.Context(codingPath: container.codingPath, debugDescription: "Unsupported type"))
        }
    }
}
