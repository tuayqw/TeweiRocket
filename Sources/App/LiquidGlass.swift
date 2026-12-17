// SPDX-License-Identifier: GPL-3.0-only
//
//  LiquidGlass.swift
//  Native iOS 26+ Liquid Glass helpers (including interactive deformation,
//  metaball container fusion, and matched-geometry morphing) with graceful
//  fallbacks for iOS 16–25.
//

import SwiftUI

struct FacetGlassContainer<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

extension View {
    @ViewBuilder
    func facetGlassMorphID<ID: Hashable & Sendable>(
        _ id: ID,
        in namespace: Namespace.ID
    ) -> some View {
        if #available(iOS 26.0, *) {
            self
                .glassEffectID(id, in: namespace)
                .glassEffectTransition(.matchedGeometry)
        } else {
            self
        }
    }

    @ViewBuilder
    func facetGlassUnionID<ID: Hashable & Sendable>(
        _ id: ID?,
        in namespace: Namespace.ID
    ) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffectUnion(id: id, namespace: namespace)
        } else {
            self
        }
    }

    @ViewBuilder
    func facetGlassSurface(
        cornerRadius: CGFloat = 18,
        interactive: Bool = false,
        clear: Bool = false,
        tint: Color? = nil
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(iOS 26.0, *) {
            let base: Glass = clear ? .clear : .regular
            let tinted = tint.map { base.tint($0) } ?? base
            let configured = interactive ? tinted.interactive() : tinted
            self.glassEffect(configured, in: shape)
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color.primary.opacity(0.18), Color.primary.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
                )
        }
    }

    @ViewBuilder
    func facetGlassCapsule(
        interactive: Bool = true,
        clear: Bool = false,
        tint: Color? = nil
    ) -> some View {
        if #available(iOS 26.0, *) {
            let base: Glass = clear ? .clear : .regular
            let tinted = tint.map { base.tint($0) } ?? base
            let configured = interactive ? tinted.interactive() : tinted
            self.glassEffect(configured, in: Capsule())
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule().strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                )
        }
    }

    @ViewBuilder
    func facetGlassCircle(
        interactive: Bool = true,
        clear: Bool = false,
        tint: Color? = nil
    ) -> some View {
        if #available(iOS 26.0, *) {
            let base: Glass = clear ? .clear : .regular
            let tinted = tint.map { base.tint($0) } ?? base
            let configured = interactive ? tinted.interactive() : tinted
            self.glassEffect(configured, in: Circle())
        } else {
            self
                .background(tint ?? Color.primary.opacity(0.12), in: Circle())
        }
    }

    @ViewBuilder
    func facetGlassButton(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if prominent {
                self.buttonStyle(.glassProminent)
            } else {
                self.buttonStyle(.glass)
            }
        } else {
            if prominent {
                self.buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
            } else {
                self.buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
            }
        }
    }
}
