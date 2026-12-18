# Overlay cosmetic packs: format and licence boundary

Written December 18, 2026. Status: **proposal**. Nothing here is implemented; no store, purchase or download code
exists. This is the written format and licence boundary to settle before any store code, as decided on December 18,
2026 (paid cosmetics for the [3D controller overlay](controller-overlay.md) are worth pursuing; native Xbox streaming
is dropped, see [Xbox Cloud Gaming](xbox-cloud-gaming.md)).

This is an engineering plan, not legal advice. Have a lawyer review the licence text, terms of sale and privacy policy
once before the first sale.

## 1. Decisions

| Decision | Reason |
| --- | --- |
| Sell **content**, never app code or features | Nokcandu is GPL-3.0 (it includes Moonlight's core, GPL-3.0, and chiaki-ng, AGPL-3.0). Anyone may rebuild it with an unlock check removed, so code-level gating protects nothing and selling features invites forks that strip them. |
| Paid content ships as **separate data packs** under their own licence | The GPL covers the program, not separate data it reads. Packs are data loaded at runtime, never compiled into or bundled with the app. |
| The app stays **fully functional with no pack** | Every current overlay feature, the built-in *Default* style, saved styles and Copy/Paste Style stay free. A pack only adds looks. |
| **Realistic controller shapes stay free** and are never sold | The overlay's Xbox, DualSense/DS4, Switch Pro and Steam drawings follow those makers' protected designs. Showing the controller in use is descriptive; selling skins for those shapes profits from their designs. |
| Paid packs contain **materials, colours, gradients, effects, backgrounds and original controller designs** | These are the project's own work. |
| **No platform logos or marks** in paid content | No PlayStation, Xbox, Nintendo or Steam logos, button glyph artwork copied from them, or their names in product titles. Compatibility wording ("for DualSense") is the only use. |
| Effects are **data-driven presets** | Any new rendering code (Swift, Metal, SceneKit shader modifiers) ships in the GPL app and is public. Packs carry only parameters and art that drive that public code. |
| Sell **outside the Mac App Store**, through a merchant of record | The GPL conflicts with App Store terms. A merchant of record (Paddle, Lemon Squeezy, FastSpring or similar) handles VAT/sales tax, refunds and EU withdrawal rules. The choice of provider is open. |

## 2. What a pack is

A pack is a folder (distributed as a `.nokpack` zip) that the app reads as data:

```
Midnight Glass.nokpack/
  pack.json          manifest (below)
  LICENSE.txt        the pack's own licence (section 4); the GPL does not apply
  ATTRIBUTION.txt    source and licence of every third-party asset, if any
  preview.png        shop and picker thumbnail
  textures/          PNG or KTX2 images referenced by the manifest
  models/            optional: original controller bodies (USDZ or SceneKit .scn)
```

### Manifest (`pack.json`)

```json
{
  "format": 1,
  "id": "com.nokcandu.pack.midnight-glass",
  "name": "Midnight Glass",
  "version": "1.0.0",
  "minAppVersion": "0.17.0",
  "licence": "nokcandu-pack-1",
  "styles": [
    {
      "name": "Midnight Glass",
      "style": { "bodyGradient": { "colors": ["#101826", "#3A4E6B"], "angle": 90 }, "highlightColor": "#7FE7FF" },
      "material": { "kind": "glass", "roughness": 0.15, "texture": "textures/frost.png" },
      "effects": [ { "kind": "glow", "on": "pressed", "color": "#7FE7FF", "radius": 6 } ],
      "backdrop": "textures/backdrop.png"
    }
  ],
  "bodies": [
    { "name": "Arc", "model": "models/arc.usdz", "layout": "xbox" }
  ]
}
```

- `style` is exactly the existing `ControllerOverlaySettings.Style` (size, opacity, view angle, colours, gradients,
  background), so a pack style is a superset of what Copy/Paste Style already exchanges. Its free part can be pasted
  into any copy of the app; that is intentional and harmless, because colours alone are not what is sold.
- `material`, `effects` and `backdrop` are new, closed vocabularies interpreted by public app code. Unknown `kind`
  values are ignored (lenient decoding, like the rest of the overlay settings), so older apps degrade to the plain
  style instead of failing.
- `bodies` are **original** controller shapes. `layout` names which existing part layout (`OverlayLayout`) the body's
  buttons, sticks and pads follow, so input display and mappings keep working. A body may not reproduce a maker's
  controller shape.
- Pack ids are reverse-DNS. Third-party packs, if allowed later, use their own prefix.

## 3. How the app uses packs (planned)

- Installed under `~/Library/Application Support/Nokcandu/Overlay Packs/<id>/`, outside the app bundle so app updates
  and Undo never touch them, and removing a pack never touches saved styles.
- The 3D Overlay page's **Styles** list shows pack styles beside saved ones, marked with the pack's name. Choosing one
  applies its `style` and records `pack id + style name` in the overlay settings; if the pack is later removed, the
  overlay falls back to the plain `style` values it already holds.
- Validation before loading: manifest decodes, every referenced file is inside the pack folder (no `..`, no symlinks
  out), images and models are size-limited, total pack size is capped. Packs contain no executable code, scripts or
  shader source; anything else in the folder is ignored.
- **No account and no copy protection in the app.** A purchase delivers a download link and a receipt from the merchant
  of record. The app may offer "Add Pack…" for a downloaded file; it does not phone home to check ownership. The pack
  licence, not technical measures, is what restricts redistribution.

## 4. Licence boundary in the repository

Before the first paid pack:

1. Add `Assets/LICENSE-ASSETS.md` stating that the GPL-3.0 in `LICENSE` covers the program and its built-in assets,
   and that overlay packs distributed separately are under their own licence and are not part of the program.
2. Keep paid pack sources **out of this repository** (a separate private repository), so nothing paid is ever
   published under the GPL by accident.
3. Write the pack licence (`nokcandu-pack-1`): personal use on the buyer's own computers, streaming and recording
   output may be shown publicly (including monetised streams), no redistribution or resale of the pack files.
4. Built-in free styles and the realistic controller drawings remain GPL with the app.
5. If outside contributors' art goes into paid packs, get a written assignment or licence first. Code contributions
   to the GPL app do not affect selling packs.

## 5. Content sourcing rules

- Made in-house, commissioned under a written commercial licence, or CC0 / CC-BY with credit in `ATTRIBUTION.txt`.
- Never CC-BY-NC, "free for personal use" files, game rips, or traced manufacturer artwork.
- Keep a provenance record (author, licence, date, source link) for every asset in the private pack repository.

## 6. Before launch (not engineering)

Terms of sale, a refund policy and a privacy policy. Purchases mean an email address and payment data held by the
merchant of record, so the app's current "no account" privacy statement needs a section for the store even though
the app itself still collects nothing.

## 7. Implementation stages (when started)

1. Core: `OverlayPack` manifest model, lenient decoding, path and size validation, tests (NokcanduCore).
2. App: load installed packs, show their styles in **Styles**, apply and fall back; "Add Pack…" and "Remove".
3. Rendering: the material and effect vocabularies (glass, metal, matte, glow on pressed, trails), as public code with
   free sample presets so the GPL app demonstrates every effect.
4. Original bodies with `layout` mapping.
5. Store page and merchant of record, outside the app.

Migration: none for existing installations; saved styles and overlay settings are unchanged, and a settings value
naming a pack is ignored by older versions. Undo: removing a pack folder.

## Open questions

- Which merchant of record.
- Whether third-party creators may publish packs, and on what terms.
- Pricing and whether bundles or a "supporter" pack come first.
