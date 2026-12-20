# Klonn — naming notes

Working brand: **Klonn — by Tovo Labs**.

## Why this name

- **Echoes the architecture**: every node holds a replica of the record, so the
  system survives network loss — "klon" feels like *clone* without saying
  "clone" literally.
- **Short and ownable**: one syllable, easy to say across languages, short enough
  for title bars and the Windows taskbar. It avoids crowded terms like "Care
  Plus" (already used by health products in other markets).
- **Pairing**: "Klonn — by Tovo Labs" reads as a product under a company.

## Shortlist considered

| Name | Meaning | Why not chosen |
|---|---|---|
| **Klonn** | replica-per-node, one syllable | **chosen working name** |
| **Klinik** | clinical, locally resonant | generic, hard to trademark |
| **Sano** | Latin *sanus*, "whole" | common in health branding globally |
| **Vita** | life | heavily used |
| **Carewell** | care + well | too close to existing marks |

## Changing the name later

The name appears in three places in code and docs:

1. `lib/theme/klonn_theme.dart` — `KlonnColors`/`KlonnTheme`/`KlonnText` class names
2. `lib/widgets/klonn_rail.dart` — "Klonn" / "BY TOVO LABS" brand copy
3. `README.md` and `research/prototype` copy

The Windows runner executable comes from `windows/runner/main.cpp` / project
name; renaming the package is a `flutter create --project-name` step, not an
edit. For a brand-only change, edit items 1–3; the code will still compile.
