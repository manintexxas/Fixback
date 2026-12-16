# FIXBACK Universal Design Tokens

**Version:** 0.2.0  
**Design identity:** Minimalist Slate & FIXBACK Blue  
**Appearance modes:** Light and Dark  
**Package:** `fixback_tokens`

## Architecture

The package separates values into three layers:

1. **Primitive tokens** contain raw palette, spacing, radius, icon-size, and typography values.
2. **Semantic tokens** give values a role in the interface. Color semantics are resolved through Flutter's `ColorScheme` and `FixbackColors` theme extension.
3. **Component tokens** provide component-specific dimensions and theme-aware color resolvers.

`FixbackTheme.light` and `FixbackTheme.dark` are the package's Flutter theme presets.

## Theme setup

```dart
import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

MaterialApp(
  theme: FixbackTheme.light,
  darkTheme: FixbackTheme.dark,
  themeMode: ThemeMode.system,
  home: const AppHome(),
);
```

An application may instead select `ThemeMode.light` or `ThemeMode.dark` according to its own product requirements.

## Reading semantic colors

Use Flutter's standard color roles for standard Material colors:

```dart
final scheme = Theme.of(context).colorScheme;
final primary = scheme.primary;
final onSurface = scheme.onSurface;
```

Use `FixbackColors` for FIXBACK-specific semantic roles. Focus and disabled colors resolve from the active Flutter theme with `FixbackColors.focusOf(context)` and `FixbackColors.disabledOf(context)`:

```dart
final scheme = Theme.of(context).colorScheme;
final fixback = FixbackColors.of(context);
final canvas = fixback.canvas;
final secondaryText = fixback.textSecondary;
final primaryContainer = scheme.primaryContainer;
final warning = fixback.warning;
final focus = FixbackColors.focusOf(context);
final success = fixback.success;
final reportAccent = FixbackSemanticColorRole.warning.resolve(
  scheme,
  fixback,
);
```

`FixbackColors` is a `ThemeExtension`; it changes with the active theme and participates in theme interpolation.

## Component token usage

Component dimensions are static. Colors that depend on appearance are resolved from the active `ColorScheme` or `FixbackColors` instance.

```dart
final scheme = Theme.of(context).colorScheme;
final buttonBackground = FixbackButtonTokens.primaryBackground(scheme);

final semantic = FixbackColors.of(context);
final badgeForeground = FixbackStatusBadgeTokens.resolvedForeground(semantic);
```

## Design direction

- Preserve FIXBACK's blue primary identity.
- Use Slate neutrals and FIXBACK Blue for the core interface.
- Resolve interactive accents through Material semantic roles such as
  `primary`, `primaryContainer`, and their matching foreground roles.
- Keep the retained `accentLilac` token out of current navigation, unread,
  action, and status components.
- Use Soft White for Light Mode canvas and Soft Black for Dark Mode canvas.
- Avoid pure white and pure black as dominant page backgrounds.
- Keep functional status colors distinct while using softened foreground tones.
- Do not communicate status by color alone; use text, icons, or other meaningful cues.

## Color decisions and retained values

The following proposed palette values were accepted as the reconstruction baseline:

| Role | Light | Dark |
|---|---|---|
| Canvas | `#F6F6FA` | `#20232A` |
| Surface | `#FCFCFE` | `#292C35` |
| Surface container | `#EEF0F5` | `#323540` |
| Primary | `#4968B1` | `#AAB9E8` |
| Secondary | `#E8EDF7` | `#333D55` |
| Primary text | `#292D3B` | `#F1F0F6` |
| Secondary text | `#626B7B` | `#B5B8C5` |
| Border | `#DEE1E9` | `#424550` |
| Accent lilac | `#76679F` | `#B7A9E2` |
| Success | `#2F704F` | `#8AC6A3` |
| Warning | `#94612A` | `#E5C080` |
| Error | `#A34B56` | `#E7A0A7` |
| Information | `#4968B1` | `#AAB9E8` |

The Soft Lilac token remains exposed for compatibility with existing design
assets, but current application surfaces and interactive states use the
semantic blue/slate roles above.

Existing Light Mode status-container tints and shadow values were retained because replacements were not part of the approved palette comparison. Dark Mode status containers use the neutral surface container; status meaning is carried by foreground color and text/icon rather than a saturated container fill.

Spacing, radius, icon dimensions, and the existing typography scale were retained as the starting baseline. The explicit Inter font-family override was removed so the active platform theme supplies the system sans-serif baseline. Technical data uses a monospace style.

The ticket-card image ratio remains an unresolved legacy conflict: the source token says `4 / 3`, while its previous test expected `16 / 9`. The implementation currently retains the source value, but neither ratio is declared approved by this reconstruction. Resolve this product/design decision before treating the ticket-card media token as final.

## Accessibility

The tests verify contrast for the core foreground/background pairs in both appearances. This does not replace page-level WCAG testing. Applications must also check focus indicators, controls, status presentation, text scaling, keyboard navigation, and assistive-technology semantics in their own contexts.

## Compatibility note

Version `0.2.0` changes the public color-token API. Old static color access such as `FixbackColors.primary` is replaced by `Theme.of(context).colorScheme.primary`. FIXBACK-specific colors are read with `FixbackColors.of(context)`. Component color tokens that vary by appearance are resolver methods instead of static constants.
