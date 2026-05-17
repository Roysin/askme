import Foundation

enum ContentSegment: Hashable {
    case markdown(String)
    case checkbox(checked: Bool, label: String)
    case quickButtons([String])
}

/// Parse a message content string into interactive segments.
///
/// Rules:
/// - Lines starting with `[x]` or `[ ]` → checkbox segments
/// - Trailing lines matching only `[label]` pattern → quickButtons segment
/// - Everything else → markdown segments
func parseInteractiveContent(_ text: String) -> [ContentSegment] {
    let lines = text.components(separatedBy: .newlines)
    var segments: [ContentSegment] = []
    var markdownLines: [String] = []
    var pendingButtons: [String] = []

    for line in lines {
        let trimmed = line.trimmingCharacters(in: .whitespaces)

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
        // Split by space and check every component is [word]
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

        // Regular line — flush pending buttons as markdown if any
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
