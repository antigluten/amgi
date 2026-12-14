//
//  AmgiWidget.swift
//  WidgetFeature
//
//  Created by Vladimir Gusev on 07.04.2026.
//

import WidgetKit
public import SwiftUI
import Theme

public struct AmgiWidget: Widget {
    let kind = "AmgiWidget"

    public init() {}

    public var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: AmgiWidgetIntent.self,
            provider: WidgetTimelineProvider()
        ) { entry in
            AmgiWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Amgi")
        .description(L("See your cards due today."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct AmgiWidgetEntryView: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.colorScheme) private var colorScheme
    let entry: WidgetEntry

    var body: some View {
        let palette = ThemeManager.shared.palette(for: colorScheme)
        Group {
            if let snapshot = entry.snapshot {
                switch family {
                case .systemMedium:
                    MediumWidgetView(snapshot: snapshot)
                case .systemLarge:
                    LargeWidgetView(snapshot: snapshot)
                default:
                    SmallWidgetView(snapshot: snapshot)
                }
            } else {
                Text("Open Amgi to refresh.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .containerBackground(palette.surface, for: .widget)
        .environment(\.palette, palette)
    }
}
