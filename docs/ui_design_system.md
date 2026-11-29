# UniQalbi — UI Design System (Liquid Glass)

## Brand Colors (tokens)

```
primaryOrange   = #FF6B00
secondaryOrange = #FF8A00
lightOrange     = #FFB067
pureWhite       = #FFFFFF
softWhite       = #F8F9FC
pureBlack       = #000000
darkBackground  = #101010
darkSurface     = #1C1C1E
```

Semantic: success #2ECC71, warning #F1C40F, error #E74C3C, info #3498DB.

## Typography

- Font family: "Inter" (or system). Headings bold, body regular.
- Scale: display 32/40, headline 24/28, title 18/20, body 14/16, label 12/13.
- Support dynamic text scaling (accessibility) up to 1.3x.

## Liquid Glass

- Translucent cards: `BackdropFilter` blur (sigma 12–18) over gradient backgrounds.
- Glass surface: semi-transparent white (light) / dark surface (dark) with 1px border (white 12% / black 20%).
- Shadows: soft, layered, low opacity.
- Gradients: orange primary→secondary for CTAs.
- Rounded corners: 16–24px for cards, 12px for inputs/buttons, 999 for pills.
- Glass nav bars & floating bottom nav.
- Use glass **selectively** (performance). Provide `ReducedEffectsMode` (no blur, solid surfaces) for low-end devices / reduced motion.

## Components (packages/design_system)

- `GlassCard`, `GlassAppBar`, `GlassBottomNav`, `GlassButton`, `GlassTextField`, `GlassChip`, `GlassDialog`, `GlassSheet`, `GlassSkeleton`, `ShimmerBox`.
- `AppButton` (primary/secondary/ghost), `AppCard`, `AppBadge`, `AppAvatar`, `AppEmptyState`, `AppErrorState`, `AppLoadingState`, `AppOfflineBanner`.
- `ResponsiveLayout` (breakpoints: xs<360, sm<600, md<900, lg<1200, xl>=1200).
- `AdaptiveScaffold` (bottom nav mobile, rail tablet, sidebar desktop).

## Theming

- Light: softWhite bg, white surfaces, orange accents.
- Dark: darkBackground bg, darkSurface surfaces, orange accents.
- System default follows OS.
- Theme tokens via Riverpod; persisted in secure storage.

## Motion

- Page transitions: fade + slide (200–300ms, easeOutCubic).
- Micro-interactions: 120–180ms.
- Respect `prefers-reduced-motion` → disable non-essential animations.
- Haptics on supported platforms (light impact on tap, medium on success).

## Spacing & Grid

- 4pt base grid. Spacing tokens: 4,8,12,16,20,24,32,48.
- Max content width 1200px on web/desktop.

## Icons

- Material Symbols (rounded) or custom SVG set. Consistent stroke.

## Images

- Always use thumbnails first; full-res on demand.
- Aspect ratios: 1:1 avatars, 16:9 banners, 4:3 food cards.
- `cached_network_image` with placeholder shimmer.

## Accessibility

- Contrast ≥ 4.5:1 text, 3:1 large.
- Focus rings on web/desktop.
- Screen reader labels (`Semantics`).
- Scalable text, keyboard navigation, reduced motion.

## Remote Branding

- Super Admin can update logo, colors (within validated palette), login screen, splash via config. Applied at runtime through config provider; validated against allow-list (no arbitrary code).
- App restart may be required for some assets; handled gracefully.
