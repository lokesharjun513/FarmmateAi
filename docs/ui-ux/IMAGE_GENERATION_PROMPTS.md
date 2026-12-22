# Image Generation Prompts — (CANCELLED)

**Status: IMAGE-DIRECTION CANCELLED — 2026-12-08.**

The "Premium Minimal Agricultural Dashboard" redesign **cancels the image
generation direction**. No photographic backgrounds, generated illustrations,
renders, or external assets are needed; the dashboard ships with the existing
icon family through the centralized `DashboardGlyph` swap point. See
`ASSET_INVENTORY.md` for the cancellation record and the swap mechanism.

The prompts below are retained as the historical record of the earlier
approved "Modern Agricultural (photorealistic)" direction. They are
**superseded** and are not active requirements.

---

## Historical (Superseded) — Modern Agricultural prompts

**Design system:** Modern Agricultural (`MODERN_AGRICULTURAL_DESIGN_SYSTEM.md`)
**Revision:** 2026-12-08 — photorealistic / realistic 3D style (supersedes
all earlier flat-vector prompts).
**Palette:** approved tokens only (see below).

---

## 0. Shared Style Preamble (prepend to every prompt)

```
Photorealistic premium visual for a farmer-first mobile app.
Realistic 3D rendering with natural lighting, subtle soft shadows and
visible depth. Forest-green and olive colour treatment throughout.

Approved palette (strictly these hues; lighting may lighten/darken
them naturally, no off-palette hues):
  deep forest green #233D21, olive green #405B30, leaf green #87BD51,
  mint surface #EDF3E8, background light #F7F9F4,
  amber gold #E9B949, ink #17251A, white #FFFFFF.

No text. No logos. No watermarks. No humans with visible faces.
No emoji. Photorealistic or realistic 3D only — never flat vector,
never cartoon, never clip-art.
```

---

## 1. Agricultural Backgrounds (photorealistic)

### 1.1 Home landscape backdrop — `farm_landscape_home.png` (1280×640, 2× 2560×1280)

```
Photorealistic agricultural landscape, wide 2:1 panorama.
Golden-hour daylight, soft warm sun low on the horizon, gentle natural
haze. Layered farmland in deep forest green #233D21 and olive green
#405B30: a foreground field with neat plow furrows, mid-ground
terrace rows of young crops with leaf-green #87BD51 tones, background
hills and a distant tree line. Sky occupies the upper third — pale
mint #EDF3E8 to off-white #F7F9F4 with a few soft clouds. Natural
lighting from the upper left, subtle long shadows, rich depth of
field. No text, no people, no buildings other than a tiny distant
farmhouse silhouette. Must remain legible under a text overlay on the
upper portion.
```

### 1.2 Weather landscape backdrop (optional) — `farm_landscape_weather.png` (1280×640)

```
Photorealistic agricultural landscape at dusk, wide 2:1 panorama.
Fading daylight with teal-to-forest mix drawn from the approved
palette (forest #233D21 dominant, olive #405B30 field rows, mint
#EDF3E8 sky glow). Subtle rain-washed sheen on the soil, distant
storm light on the horizon. Quiet, atmospheric, deep depth of field.
No text, no people, no logos.
```

---

## 2. Weather Illustrations (realistic premium 3D — day + night)

Shared rules: center subject on transparent background; soft contact shadow
under the object; consistent 3D render style across the whole set (same
camera angle, same light direction upper-left, same material language);
rounded, friendly but realistic forms; natural amber/gold ambient light for
day, cool ink/forest moonlight for night.

### 2.1 Clear — `weather_clear_day.png` / `weather_clear_night.png` (192×192, 288×288)

```
Day: realistic 3D sun disc with soft luminous corona, warm amber gold
#E9B949 core blending into pale mint #EDF3E8 glow; two tiny leaf-green
#87BD51 sprout accents at the base of the composition; gentle bloom,
no hard edges.
Night: realistic 3D moon (crescent) in pale mint #EDF3E8 with soft
glow, deep ink #17251A night background tones around it and two small
stars; cool, calm lighting.
```

### 2.2 Cloudy — `weather_cloud_day.png` / `weather_cloud_night.png`

```
Day: realistic volumetric 3D cumulus cloud in soft white #FFFFFF and
mint #EDF3E8, underside subtly olive #405B30-grey, natural soft
shading, light from upper-left, gentle contact shadow.
Night: same cloud rendered in nocturnal light — darker tones, deep
forest #233D21 and ink #17251A shadow side, faint mint moonlight rim,
tiny star accents.
```

### 2.3 Rain — `weather_rain_day.png` / `weather_rain_night.png`

```
Day: 3D rain cloud (same cloud family as cloudy) with four or five
straight realistic raindrops in translucent sky tones, a small splash
arc at the base in mint #EDF3E8; wet sheen, natural light.
Night: nocturnal rain cloud with cooler ink #17251A and forest
#233D21 shading, moonlit drops catching faint highlights.
```

### 2.4 Storm — `weather_storm_day.png` / `weather_storm_night.png`

```
Day: dramatic 3D thundercloud, dense and layered, deep forest #233D21
and ink #17251A body with olive #405B30 underlit rim; a single sharp
amber gold #E9B949 lightning bolt in the foreground; two rain streaks;
ominous but clean, natural lighting.
Night: same storm cloud at night: even darker, moonlight rim on the
cloud top, the same amber bolt glowing against the dark sky.
```

### 2.5 Fog — `weather_fog_day.png` / `weather_fog_night.png`

```
Day: 3D fog cloud silhouette with two soft horizontal mist bands below
it, translucent mint #EDF3E8 and pale grey-green; calm, low contrast,
soft diffusion, gentle depth.
Night: same composition in nocturnal light — forest #233D21 and ink
#17251A mist, moonlit band highlights, colder and quieter.
```

### 2.6 Snow — `weather_snow_day.png` / `weather_snow_night.png`

```
Day: 3D snow cloud in white #FFFFFF and mint #EDF3E8 with three or
four falling snowflakes (small crystalline forms), a soft snow mound
arc at the base; clean, bright, natural light.
Night: nocturnal snow cloud with ink #17251A underside, moonlit white
flakes catching highlights, cool quiet palette.
```

### 2.7 Partly cloudy (optional) — `weather_partly_cloudy_day.png` / `weather_partly_cloudy_night.png`

```
Day: sun corner + overlapping cloud (clear + cloudy family merged),
amber gold #E9B949 sun left, white/mint cloud right.
Night: moon corner + overlapping cloud (clear-night + cloud-night
family merged), cool moonlight.
```

---

## 3. Farm Thumbnails (photographic illustrative)

> Illustrative imagery only — NOT photographs of any registered farm.

### 3.1 `farm_thumbnail_placeholder.png` (240×240, 2× 480×480, 3× 720×720)

```
Photographic-style aerial view of a small cultivated field plot,
square composition. Neat soil rows in olive green #405B30 and deep
forest #233D21 with young leaf-green #87BD51 crop sprouts in the
furrows; a thin darker boundary line on the plot edge; natural
afternoon sunlight, soft shadows, gentle depth. Warm and inviting,
not a broken-image look. No text, no people, no logos.
```

### 3.2 `farm_thumbnail_field.png` (optional)

```
Photographic-style landscape view of open farmland rows — same palette
and light family as the placeholder, slightly wider crop, shows a
field edge with a small tree line.
```

### 3.3 `farm_thumbnail_orchard.png` (optional)

```
Photographic-style view of young orchard rows — same palette and light
family, small saplings with leaf-green #87BD51 foliage aligned in
rows, deep forest #233D21 background.
```

---

## 4. Quick-Action Icons (consistent 3D)

> All four share one render style: same camera angle, same light direction,
> same depth, same palette. Each fills the 72×72 canvas with ~10% padding.

### 4.1 `quick_add_crop.png` (72×72)

```
Realistic 3D render: a small healthy seedling sprouting from a soft
soil mound, leaf-green #87BD51 leaves, deep forest #233D21 stem, soil
in olive #405B30 tones; a floating glossy amber gold #E9B949 plus
badge at the top right corner. Natural lighting, subtle shadow under
the mound. Consistent with the other three quick-action icons.
```

### 4.2 `quick_add_farm.png` (72×72)

```
Realistic 3D render: a miniature farm plot with furrows and a tiny
barn silhouette, olive #405B30 and forest #233D21, leaf-green #87BD51
crop rows; a floating glossy amber gold #E9B949 plus badge at the top
right. Same light, depth and style as quick_add_crop.
```

### 4.3 `quick_tasks.png` (72×72)

```
Realistic 3D render: a compact agricultural sprayer / knapsack
sprayer with a droplet, forest #233D21 body, olive #405B30 accents,
mint #EDF3E8 droplet; small glossy amber gold #E9B949 check badge at
the top right. Same light, depth and style as the others.
```

### 4.4 `quick_ai.png` (72×72)

```
Realistic 3D render: a leaf that blends into a friendly small AI chip
node at its tip, leaf-green #87BD51 leaf with deep forest #233D21
veins, subtle glowing mint #EDF3E8 node. Same light, depth and style
as the others. Clearly communicates agriculture + AI.
```

---

## 5. Seedling Illustration (realistic) — `seedling_premium.png` (480×480, 2× 960×960)

```
Realistic premium 3D seedling: one young plant with two broad leaves
in leaf-green #87BD51 with slightly darker #233D21 vein lines, a firm
stem, growing from a soft soil mound in olive #405B30 and deep forest
#233D21 tones with a few soil granules; a gentle mint #EDF3E8 ground
arc under the mound. Natural light from upper-left, soft contact
shadow, visible depth, rich but clean. Designed to sit centered in a
240dp square with ~10% padding — no clipping. More detailed and
realistic than a flat illustration; no text.
```

---

## 6. FarmMate AI Robot Mascot (premium 3D)

### 6.1 `ai_mascot.png` (512×512)

```
Premium realistic 3D mascot: a friendly rounded agricultural robot
("agri-bot"). Pill-shaped head with a leaf antenna (leaf-green
#87BD51 leaf on a thin stem), a warm simple smiling screen face
(gently glowing mint #EDF3E8), small rounded body hinting at a
tractor/field posture with olive #405B30 panels and deep forest
#233D21 body; amber gold #E9B949 accents on the joints. Soft
studio lighting with a subtle contact shadow, gentle highlights,
visible depth. Cheerful, trustworthy, modern. No text, no logos.
```

### 6.2 `ai_mascot_badge.png` (optional, 256×256)

```
Same mascot, cropped to head-and-shoulders badge composition for small
avatar use. Same style and lighting.
```

---

## 7. Branding & Navigation Icons (SVG only)

> Simple interface/navigation icons only. Flat vector is permitted **only**
> here, using the approved palette. Two-state support: outline (unselected)
> and filled (selected).

### 7.1 `nav_home.svg` (24×24)

```
Minimal home icon: a simple house outline with a rounded roof,
2px stroke, palette: deep forest green #233D21 for the outlined
state, filled leaf green #87BD51 for the active state.
```

### 7.2 `nav_farms.svg` (24×24)

```
Minimal farm icon: a small barn outline with a simple field row
baseline, 2px stroke, same two-state palette as nav_home.
```

### 7.3 `nav_ask_ai.svg` (24×24)

```
Minimal AI icon: a leaf outline with a small spark node at the tip,
2px stroke, same two-state palette.
```

### 7.4 `nav_crops.svg` (24×24)

```
Minimal crops icon: three small sprout outlines of increasing height,
2px stroke, same two-state palette.
```

### 7.5 `nav_profile.svg` (24×24)

```
Minimal profile icon: a simple person outline inside a rounded
circle, 2px stroke, same two-state palette.
```

---

## 8. Generation Checklist (for the artist / image model)

| Asset | Sizes needed | Variants | Priority |
|---|---|---|---|
| `farm_landscape_home.png` | 1280×640 + 2× | day | High |
| `farm_landscape_weather.png` | 1280×640 | dusk | Optional |
| `weather_{clear,cloud,rain,storm,fog,snow}_{day,night}.png` | 192 + 288 | 12 (+2 optional) | High |
| `farm_thumbnail_placeholder.png` | 240 + 480 + 720 | 1 (+2 optional) | High |
| `quick_add_crop.png`, `quick_add_farm.png`, `quick_tasks.png`, `quick_ai.png` | 72 | 4 | High |
| `seedling_premium.png` | 480 + 960 | 1 | High |
| `ai_mascot.png` | 512 | 1 (+badge) | High |
| `nav_{home,farms,ask_ai,crops,profile}.svg` | 24×24 | 5 | Medium |

**Rules:**

1. All realistic assets must be consistent 3D/photorealistic renders with the
   same light direction, depth, and palette — never flat vector, never
   cartoon.
2. No text in any asset.
3. Every colour must come from the approved palette — no off-palette hues.
4. Export PNG at 2×/3× for all raster assets.
5. Name files kebab-case under `assets/` by domain.
6. SVG is permitted only for the navigation/interface icons (§7).
7. Record generator/date in `assets/ATTRIBUTION.md`.
8. Day/night weather sets must be visually distinct but share the same 3D
   style; select by the model's sunrise/sunset context.
