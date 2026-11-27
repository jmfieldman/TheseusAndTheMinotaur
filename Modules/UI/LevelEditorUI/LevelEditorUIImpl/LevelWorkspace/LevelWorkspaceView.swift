//
//  LevelWorkspaceView.swift
//  Copyright © 2026 Theseus.
//

import DesignSystem
import SFSafeSymbols
import SwiftUI
import SwiftUIEx

/// The editor window: library on the left, the design board in the middle,
/// the play board on the right, and the generator along the bottom.
public struct LevelWorkspaceView: HostedView {
    let viewModel: LevelWorkspaceViewModel

    public init(viewModel: LevelWorkspaceViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        HStack(spacing: 0) {
            LibrarySidebar(viewModel: viewModel)
                .frame(width: 236)
            Divider().overlay(DesignTokens.separator)
            VStack(spacing: .l) {
                HStack(alignment: .top, spacing: .l) {
                    DesignPanel(viewModel: viewModel)
                    PlayPanel(viewModel: viewModel)
                }
                GeneratorPanel(viewModel: viewModel)
            }
            .padding(.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(DesignTokens.windowBackground)
        .overlay(alignment: .top) {
            BannerView(viewModel: viewModel)
                .padding(.top, .s)
        }
        .animation(.snappy(duration: 0.2), value: viewModel.banner.value)
    }
}

/// The dismissable message banner.
private struct BannerView: View {
    let viewModel: LevelWorkspaceViewModel

    var body: some View {
        if let banner = viewModel.banner.value {
            HStack(spacing: .s) {
                Image(systemSymbol: banner.kind == .error ? .exclamationmarkTriangleFill : .checkmarkCircleFill)
                    .foregroundStyle(banner.kind == .error ? DesignTokens.error : DesignTokens.positive)
                Text(banner.text).textStyle(.body)
                Button {
                    viewModel.dismissBannerTask.fire()
                } label: {
                    Image(systemSymbol: .xmark).textStyle(.caption)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, .m)
            .padding(.vertical, .s)
            .background(DesignTokens.raisedBackground, in: .capsule)
            .shadow(color: DesignTokens.shadow, radius: 10, y: 4)
            .transition(.move(edge: .top).combined(with: .opacity))
            .task(id: banner) {
                try? await Task.sleep(for: .seconds(banner.kind == .error ? 6 : 3))
                viewModel.dismissBannerTask.fire()
            }
        }
    }
}

#Preview("Light") {
    LevelWorkspaceView(viewModel: LevelWorkspaceViewModel())
        .frame(width: 1440, height: 900)
        .preferredColorScheme(.light)
}

#Preview("Dark") {
    LevelWorkspaceView(viewModel: LevelWorkspaceViewModel())
        .frame(width: 1440, height: 900)
        .preferredColorScheme(.dark)
}
