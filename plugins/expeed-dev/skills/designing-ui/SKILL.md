---
name: designing-ui
description: Use for UI design and development tasks — guides design-first, accessible, production-grade UI work with intentional aesthetics. Expeed design system sections pending design team input.
---

# Designing UI

## Overview

This skill guides design-first UI development — the discipline of thinking about what you're building and why before writing component code. It covers the universal principles (accessibility, design thinking, typography, layout, motion) that apply regardless of which design system or component library a project uses.

**What's Expeed-specific vs. universal:** The design thinking process, accessibility requirements, and aesthetic guidelines below are universal and usable now. The Expeed-specific sections (design system tokens, component catalog, design review workflow) are marked as pending design team input — they'll be populated before the `v1.0.0` org-wide release via `expeed-dev:capturing-learnings`.

**Brownfield rule:** If the project has an established design system, component library, or style guide, follow it. Do not introduce new patterns, colors, spacing, or component variants without explicit approval. The guidance below applies to new projects or where the project has no established visual direction.

## Design Thinking — Before You Code

Before writing any component code, answer these questions. Write the answers down (in a spec, a comment, or a message to the user). Skipping this step is how you end up with generic, forgettable interfaces.

### 1. Purpose

What problem does this UI solve? Who uses it? What's the one thing they need to accomplish? If you can't answer in one sentence, the scope is too broad — narrow it before designing.

### 2. Tone and aesthetic direction

Commit to a specific aesthetic. "Clean and modern" is not a direction — it's the absence of one. Pick something with personality:

- **Brutally minimal** — maximum whitespace, one accent color, stark typography
- **Editorial / magazine** — strong typographic hierarchy, large imagery, asymmetric layouts
- **Soft / pastel** — rounded corners, gentle gradients, warm tones, generous padding
- **Industrial / technical** — monospace type, visible grid lines, data-dense layouts
- **Luxury / premium** — dark backgrounds, thin serif typography, subtle animations
- **Playful / bold** — bright saturated colors, oversized elements, unexpected layouts
- **Retro-futuristic** — neon accents, glass morphism, dark mode with glow effects

The project's existing design system overrides this. But when there is no system, make a deliberate choice rather than defaulting to generic.

### 3. Constraints

What are the technical requirements? Mobile-first? Must work in IE? Specific framework (React, Angular, vanilla)? Performance budget? Offline support? These constrain what's possible — identify them upfront.

### 4. Differentiation

What makes this interface distinctive? If the answer is "nothing," push harder. Even internal tools benefit from intentional design — it signals quality and builds trust with users.

## Accessibility — Non-Negotiable

Target WCAG 2.1 AA compliance as a minimum. This is not optional regardless of project type, timeline pressure, or "it's just internal."

### Structure
- Semantic HTML elements over generic `<div>` and `<span>` — use `<nav>`, `<main>`, `<article>`, `<section>`, `<button>`, `<a>` for their intended purposes
- Heading hierarchy (`h1` → `h2` → `h3`) must be logical, not chosen for visual size
- Landmark regions for screen reader navigation

### Interaction
- All interactive elements keyboard-accessible with visible focus indicators
- Focus order follows visual reading order
- No keyboard traps — users can always tab away from any element
- Touch targets minimum 44x44px on mobile

### Visual
- Color contrast: 4.5:1 for normal text, 3:1 for large text (18px+ or 14px+ bold)
- No information conveyed by color alone — use icons, patterns, or text labels alongside
- Respect `prefers-reduced-motion` — disable non-essential animations when set
- Respect `prefers-color-scheme` — support dark mode when feasible

### Assistive technology
- ARIA labels where semantic HTML is insufficient — but prefer semantic HTML first
- `alt` text on all meaningful images; decorative images get `alt=""`
- Form inputs have visible associated `<label>` elements
- Error messages are programmatically associated with their fields via `aria-describedby`

## Typography

Typography is the single highest-impact design decision. It sets the tone before users read a word.

### Font selection
- **Avoid generic defaults** when the project allows custom fonts. Arial, Roboto, and system-ui are safe but forgettable. If the project has no font specified, propose one that matches the aesthetic direction.
- **Pair a display font with a body font.** Display (headings) can be expressive. Body (paragraphs, UI text) must be readable at small sizes.
- **Limit to 2 fonts maximum.** More than two creates visual noise.

### Hierarchy
- Establish a clear type scale: 4-6 distinct sizes, each with a purpose (hero, heading, subheading, body, caption, label)
- Use CSS custom properties for the scale so it's consistent and changeable:
  ```css
  --font-size-hero: 3rem;
  --font-size-h1: 2rem;
  --font-size-h2: 1.5rem;
  --font-size-body: 1rem;
  --font-size-caption: 0.875rem;
  ```
- Line height: 1.4-1.6 for body text, 1.1-1.2 for headings
- Letter spacing: tighten for large headings, default or slightly open for body

## Color and Theme

### Commit to a palette
- Define colors as CSS custom properties at the `:root` level
- Use a dominant color (60%), a secondary color (30%), and an accent (10%)
- Every color in the palette should have a purpose — don't add colors "just in case"
- Define semantic color tokens: `--color-primary`, `--color-error`, `--color-success`, `--color-surface`, `--color-text`

### Dark mode
- Don't just invert colors — redesign the palette for dark backgrounds
- Reduce contrast slightly (pure white on pure black is harsh)
- Increase surface elevation distinction (subtle background shifts between layers)

## Layout and Spatial Composition

### Grid systems
- Use CSS Grid or Flexbox — not float-based layouts
- Define a consistent spacing scale: `4px, 8px, 12px, 16px, 24px, 32px, 48px, 64px`
- Use CSS custom properties for spacing to maintain consistency

### Responsive design
- Mobile-first: start with the smallest viewport, add complexity for larger screens
- Use `min-width` media queries, not `max-width`
- Test at real breakpoints where the layout actually breaks, not at arbitrary device widths
- Content should drive breakpoints, not the other way around

### Visual interest
- Avoid uniformity — vary section heights, padding, and visual density
- Use whitespace deliberately (it's a design element, not empty space)
- Consider asymmetric layouts where appropriate — not everything needs to be centered
- Overlap, layering, and depth (via shadows or z-index) add dimension

## Motion and Animation

### When to animate
- Page transitions and route changes
- Elements entering the viewport (staggered reveals)
- State changes (hover, focus, active, loading → loaded)
- Micro-interactions (button press, toggle switch, form validation)

### When NOT to animate
- Critical content that users need immediately
- Repeated actions that would become annoying (every list item on every render)
- When `prefers-reduced-motion: reduce` is set — respect it

### Implementation
- Prefer CSS transitions and animations over JavaScript for simple effects
- Use `transform` and `opacity` for performant animations (they don't trigger layout reflow)
- Keep durations short: 150-300ms for micro-interactions, 300-500ms for page transitions
- Use appropriate easing: `ease-out` for entrances, `ease-in` for exits, `ease-in-out` for movement

```css
:root {
  --transition-fast: 150ms ease-out;
  --transition-normal: 250ms ease-out;
  --transition-slow: 400ms ease-in-out;
}
```

## Design-First Workflow

1. **Understand the problem.** Complete the Design Thinking section above before sketching.
2. **Low-fidelity first.** Sketch the layout and flow. A whiteboard photo or rough wireframe is sufficient. Focus on information hierarchy and user flow, not visual polish.
3. **Get feedback early.** Show the low-fi to the user or stakeholder before investing in high-fidelity implementation. It's cheaper to move boxes than to refactor components.
4. **High-fidelity implementation.** Build using the project's component library and design tokens. If no library exists, build components bottom-up: tokens → primitives → composites → pages.
5. **Visual review.** Compare implementation to approved design side-by-side. Check spacing, alignment, typography, color, and responsive behavior at multiple viewport sizes.
6. **Accessibility audit.** Run axe-core or Lighthouse accessibility audit. Fix all violations before requesting code review.

## Component Architecture

### Build bottom-up
- **Design tokens** → colors, spacing, typography, shadows, radii as CSS custom properties
- **Primitive components** → Button, Input, Text, Icon, Card (single responsibility, no business logic)
- **Composite components** → SearchBar, UserCard, NavigationMenu (compose primitives)
- **Page layouts** → compose composites into full views

### Component principles
- Each component owns its internal layout but not its external positioning (parent controls where it sits)
- Props control behavior and variants, not CSS overrides from parents
- Co-locate styles with components (CSS modules, styled-components, or scoped styles)
- Export a clear public API — consumers shouldn't need to know internal structure

## Expeed Design System (Pending)

> The following sections will be populated by Expeed's design team before the `v1.0.0` org-wide release. Until then, use the universal guidance above and the project's existing design system.

- **Design tokens** — _TBD: Expeed's color palette, spacing scale, typography tokens_
- **Component library catalog** — _TBD: available components, when to use each, how to extend_
- **Design review workflow** — _TBD: who reviews UI changes, what they check, approval criteria_
- **Handoff from design team** — _TBD: how designs arrive (Figma? tokens?), how to interpret specs_

## Using superpowers:frontend-design

If the `superpowers` plugin is installed alongside `expeed-dev`, you can invoke `superpowers:frontend-design` for additional creative direction. It focuses on pushing aesthetic boundaries and avoiding generic "AI look" interfaces. Use it when:

- You're building a greenfield UI with no existing design system
- You want creative direction beyond what this skill provides
- The project specifically calls for a distinctive, memorable visual identity

When both skills are available, use `expeed-dev:designing-ui` for the process and standards (accessibility, workflow, component architecture) and `superpowers:frontend-design` for the creative push (aesthetic direction, bold choices, visual distinctiveness).

## Contribute

If you have design-team-approved content to contribute — especially for the Expeed Design System section — use `expeed-dev:capturing-learnings` with the "Expeed-wide" routing path. Design team members: reach out to the expeed-dev plugin maintainers to schedule a content workshop for populating the pending sections.
