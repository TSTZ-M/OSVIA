import WidgetKit
import SwiftUI
import AppIntents

// 控制中心 / 锁屏底部按钮 / 操作按钮：一键语音、一键新对话（iOS 18+）。
// 动作是共享的 OpenOSVIAIntent（Shared/OpenIntents.swift），应用和扩展两个 target 都编译它。
struct OSVIAVoiceControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "OSVIAVoiceControl") {
            ControlWidgetButton(action: OpenOSVIAIntent(entry: .voice)) {
                Label(String(localized: "OSVIA Voice"), systemImage: "mic.fill")
            }
            .tint(BrandPalette.mint)
        }
        .displayName("OSVIA Voice")
        .description("Open OSVIA and start voice input.")
    }
}

struct OSVIAChatControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "OSVIAChatControl") {
            ControlWidgetButton(action: OpenOSVIAIntent(entry: .chat)) {
                Label(String(localized: "OSVIA Chat"), systemImage: "bubble.left.fill")
            }
            .tint(BrandPalette.mint)
        }
        .displayName("OSVIA Chat")
        .description("Open OSVIA and start a new chat.")
    }
}

struct OSVIAMailControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "OSVIAMailControl") {
            ControlWidgetButton(action: OpenOSVIAIntent(entry: .mail)) {
                Label(String(localized: "OSVIA Mail"), systemImage: "envelope.fill")
            }
            .tint(BrandPalette.mint)
        }
        .displayName("OSVIA Mail")
        .description("Open your OSVIA mail.")
    }
}

struct OSVIATasksControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "OSVIATasksControl") {
            ControlWidgetButton(action: OpenOSVIAIntent(entry: .tasks)) {
                Label(String(localized: "OSVIA Tasks"), systemImage: "checklist")
            }
            .tint(BrandPalette.mint)
        }
        .displayName("OSVIA Tasks")
        .description("Open today's tasks in OSVIA.")
    }
}

struct OSVIADropsControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "OSVIADropsControl") {
            ControlWidgetButton(action: OpenOSVIAIntent(entry: .drops)) {
                Label(String(localized: "OSVIA Transfer"), systemImage: "arrow.up.arrow.down")
            }
            .tint(BrandPalette.mint)
        }
        .displayName("OSVIA Transfer")
        .description("Send text and files between your phone and computer.")
    }
}
