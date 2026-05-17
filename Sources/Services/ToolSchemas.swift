import Foundation

/// 工具 schema 管理
/// 定义 AI 可调用的所有工具（Function Calling）
enum ToolSchemas {
    
    /// 获取所有工具的 schema（用于 API 请求的 tools 参数）
    static var all: [[String: Any]] {
        [
            renderWeatherCard,
            renderActionCard,
            renderQuickReplies,
            renderConfirmDialog,
            renderTaskList,
            renderProgressTracker,
            renderDataCard,
            renderDatePicker,
            renderSelectPicker,
        ]
    }
    
    /// 获取内置组件对应的 tools schema
    /// 插件的 schema 由 ComponentRegistry 动态生成
    static var builtinTools: [[String: Any]] {
        all
    }
    
    // MARK: - WeatherCard
    
    /// 天气信息卡片
    static var renderWeatherCard: [String: Any] {
        [
            "type": "function",
            "function": [
                "name": "render_weather_card",
                "description": "显示天气信息卡片。当用户询问天气、气温、空气质量、是否需要带伞等信息时调用。",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "location": [
                            "type": "string",
                            "description": "城市名称，如'苏州'、'上海'"
                        ],
                        "date": [
                            "type": "string",
                            "description": "日期描述，如'今天'、'明天'、'周一'"
                        ],
                        "temperature": [
                            "type": "string",
                            "description": "温度范围，如'18-26°C'、'25度'"
                        ],
                        "condition": [
                            "type": "string",
                            "description": "天气状况，如'多云'、'晴天'、'小雨'"
                        ],
                        "humidity": [
                            "type": "string",
                            "description": "湿度，如'65%'，可选"
                        ],
                        "wind": [
                            "type": "string",
                            "description": "风力，如'东南风3级'，可选"
                        ],
                        "suggestion": [
                            "type": "string",
                            "description": "出行建议，如'适宜出行，记得带伞'，可选"
                        ]
                    ],
                    "required": ["location", "date", "temperature", "condition"]
                ]
            ]
        ]
    }
    
    // MARK: - ActionCard
    
    /// 带操作按钮的信息卡
    static var renderActionCard: [String: Any] {
        [
            "type": "function",
            "function": [
                "name": "render_action_card",
                "description": "显示带操作按钮的信息卡。用于展示可执行的选项列表，让用户选择操作。",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "title": [
                            "type": "string",
                            "description": "卡片标题，如'苏州 → 上海'"
                        ],
                        "subtitle": [
                            "type": "string",
                            "description": "副标题/描述，如'G1234 | 08:00-09:30 | 二等座 ¥54.5'，可选"
                        ],
                        "actions": [
                            "type": "array",
                            "description": "操作按钮列表",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "label": [
                                        "type": "string",
                                        "description": "按钮文字，如'预订'、'查看详情'"
                                    ],
                                    "action": [
                                        "type": "string",
                                        "description": "动作标识，用于后续处理，如'book'、'detail'"
                                    ],
                                    "params": [
                                        "type": "object",
                                        "description": "动作参数，如{ \"train_no\": \"G1234\" }"
                                    ]
                                ],
                                "required": ["label", "action"]
                            ]
                        ]
                    ],
                    "required": ["title", "actions"]
                ]
            ]
        ]
    }
    
    // MARK: - QuickReplies
    
    /// 快捷回复选项
    static var renderQuickReplies: [String: Any] {
        [
            "type": "function",
            "function": [
                "name": "render_quick_replies",
                "description": "显示快捷回复选项按钮。当需要用户提供简单选择时调用，如'是/否'、'好的/不行'等。",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "labels": [
                            "type": "array",
                            "description": "选项标签列表",
                            "items": ["type": "string"]
                        ]
                    ],
                    "required": ["labels"]
                ]
            ]
        ]
    }
    
    // MARK: - ConfirmDialog
    
    /// 确认对话框
    static var renderConfirmDialog: [String: Any] {
        [
            "type": "function",
            "function": [
                "name": "render_confirm_dialog",
                "description": "显示确认对话框。需要用户确认操作时调用，如'确认取消订单？'。",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "title": [
                            "type": "string",
                            "description": "对话框标题"
                        ],
                        "message": [
                            "type": "string",
                            "description": "确认消息内容"
                        ],
                        "confirmLabel": [
                            "type": "string",
                            "description": "确认按钮文字，默认'确认'"
                        ],
                        "cancelLabel": [
                            "type": "string",
                            "description": "取消按钮文字，默认'取消'"
                        ]
                    ],
                    "required": ["title", "message"]
                ]
            ]
        ]
    }
    
    // MARK: - TaskList
    
    /// 待办清单
    static var renderTaskList: [String: Any] {
        [
            "type": "function",
            "function": [
                "name": "render_task_list",
                "description": "显示待办清单。用户可以勾选完成任务。",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "title": [
                            "type": "string",
                            "description": "清单标题，可选"
                        ],
                        "tasks": [
                            "type": "array",
                            "description": "待办事项列表",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "id": [
                                        "type": "string",
                                        "description": "任务唯一ID"
                                    ],
                                    "label": [
                                        "type": "string",
                                        "description": "任务描述"
                                    ],
                                    "checked": [
                                        "type": "boolean",
                                        "description": "是否已完成"
                                    ]
                                ],
                                "required": ["id", "label"]
                            ]
                        ]
                    ],
                    "required": ["tasks"]
                ]
            ]
        ]
    }
    
    // MARK: - ProgressTracker
    
    /// 多步骤进度条
    static var renderProgressTracker: [String: Any] {
        [
            "type": "function",
            "function": [
                "name": "render_progress_tracker",
                "description": "显示多步骤进度条。用于引导用户完成多步骤任务，如订票流程。",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "steps": [
                            "type": "array",
                            "description": "步骤列表",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "label": [
                                        "type": "string",
                                        "description": "步骤名称"
                                    ],
                                    "status": [
                                        "type": "string",
                                        "enum": ["pending", "active", "completed"],
                                        "description": "步骤状态：pending=待完成, active=进行中, completed=已完成"
                                    ]
                                ],
                                "required": ["label", "status"]
                            ]
                        ],
                        "currentStep": [
                            "type": "integer",
                            "description": "当前步骤索引（0-based）"
                        ]
                    ],
                    "required": ["steps"]
                ]
            ]
        ]
    }
    
    // MARK: - DataCard
    
    /// 键值对数据卡片
    static var renderDataCard: [String: Any] {
        [
            "type": "function",
            "function": [
                "name": "render_data_card",
                "description": "显示键值对数据卡片。用于展示结构化信息，如个人信息、统计数据等。",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "title": [
                            "type": "string",
                            "description": "卡片标题"
                        ],
                        "items": [
                            "type": "array",
                            "description": "键值对列表",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "label": [
                                        "type": "string",
                                        "description": "字段名称"
                                    ],
                                    "value": [
                                        "type": "string",
                                        "description": "字段值"
                                    ]
                                ],
                                "required": ["label", "value"]
                            ]
                        ]
                    ],
                    "required": ["title", "items"]
                ]
            ]
        ]
    }
    
    // MARK: - DatePicker
    
    /// 日期选择器
    static var renderDatePicker: [String: Any] {
        [
            "type": "function",
            "function": [
                "name": "render_date_picker",
                "description": "显示日期选择器。用于需要用户选择日期的场景，如选择出发日期。",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "label": [
                            "type": "string",
                            "description": "标签文字，如'选择出发日期'"
                        ],
                        "minDate": [
                            "type": "string",
                            "description": "最早可选日期，格式 YYYY-MM-DD，如'2026-05-17'"
                        ],
                        "maxDate": [
                            "type": "string",
                            "description": "最晚可选日期，格式 YYYY-MM-DD"
                        ]
                    ],
                    "required": ["label"]
                ]
            ]
        ]
    }
    
    // MARK: - SelectPicker
    
    /// 下拉选择器
    static var renderSelectPicker: [String: Any] {
        [
            "type": "function",
            "function": [
                "name": "render_select_picker",
                "description": "显示下拉选择器。用于需要用户从多个选项中选择一个的场景。",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "label": [
                            "type": "string",
                            "description": "标签文字"
                        ],
                        "options": [
                            "type": "array",
                            "description": "选项列表",
                            "items": ["type": "string"]
                        ],
                        "selected": [
                            "type": "string",
                            "description": "默认选中的选项"
                        ]
                    ],
                    "required": ["label", "options"]
                ]
            ]
        ]
    }
}

// MARK: - Tool Result

/// 工具调用结果的 schema（用于 tool_role 消息）
struct ToolCallResult: Codable {
    let toolCallId: String
    let output: String
    
    enum CodingKeys: String, CodingKey {
        case toolCallId = "tool_call_id"
        case output
    }
}
