---
name: designing-ui
description: Use for UI design and development tasks — guides design-first UI work. STUB — full content pending Expeed design team input.
---

# Designing UI

## Status

**This skill is a stub in `v1.0.0-rc.1`.** Full content is pending input from Expeed's design team and will be delivered before `v1.0.0` ships org-wide. Using this skill in its current form will produce limited guidance.

The stub exists so that:
- The skill appears in Claude's skill catalog from day one
- Developers know that UI design guidance is coming
- Early feedback from the pilot can shape the full version

## Provisional Guidance

Until the design team provides their input, follow these defaults:

### Respect the existing design system

If the project has an established design system, component library, or style guide, follow it. Do not introduce new patterns, colors, spacing, or component variants without explicit approval from the design team. Brownfield discipline applies to UI just as much as to backend code.

### Accessibility first

Target WCAG 2.1 AA compliance as a minimum:
- Semantic HTML elements over generic divs
- All interactive elements keyboard-accessible
- Sufficient color contrast (4.5:1 for normal text, 3:1 for large text)
- ARIA labels where semantic HTML is insufficient
- Focus indicators visible on all interactive elements
- No information conveyed by color alone

### Design-first workflow

1. **Low-fidelity first.** Sketch the layout and flow before writing any component code. A whiteboard photo or rough wireframe is sufficient.
2. **Get feedback early.** Show the low-fi to the user or stakeholder before investing in high-fidelity implementation.
3. **High-fidelity implementation.** Build the approved design using the project's component library and design tokens.
4. **Visual review.** Compare the implementation to the approved design side-by-side before requesting code review.

### Fallback to superpowers

If the `superpowers` plugin is installed alongside `expeed-dev`, invoke `superpowers:frontend-design` for more detailed UI design guidance. It provides comprehensive frontend development workflows that complement this stub.

## What's Coming

The full version of this skill will include:

- **Expeed's design system reference** — tokens, colors, typography, spacing scale
- **Component library catalog** — available components, when to use each, how to extend
- **Design review workflow** — who reviews, what they check, approval criteria
- **Handoff from design team** — how designs arrive (Figma? tokens?), how to interpret specs
- **Responsive design patterns** — breakpoints, mobile-first rules, adaptive layouts
- **Animation and motion guidelines** — when to animate, duration and easing standards

## Contribute

If you have design-team-approved content to contribute to this skill, use `expeed-dev:capturing-learnings` with the "Expeed-wide" routing path. This will create a PR to update this skill with the new content.

Design team members: reach out to the expeed-dev plugin maintainers to schedule a content workshop for populating this skill before the `v1.0.0` release.
