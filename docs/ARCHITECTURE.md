# Technical architecture and implementation guide

**Status:** runnable first-playable foundation. The initial permission block was
resolved by explicit owner approval. The project separates authoritative
simulation from procedural visuals, camera, construction input, and HUD.

## Engine baseline

Use the standard **Godot 4.7.2 stable** build, whose release was verified against
the upstream Godot release API on 2026-11-25. Use GDScript, not C#, for the shared
desktop/Web code path. Pin the same engine and matching export templates in
developer instructions and CI. Reassess the pin before implementation if the
release's platform support or project requirements change.

Start with Compatibility rendering on all platforms. Add an optional Forward+
desktop profile only after the same gameplay scene can run in both profiles.
See [ART_AND_PLATFORMS.md](ART_AND_PLATFORMS.md).

## Current repository structure

```text
project.godot                     # Application, main scene, renderer, input actions
export_presets.cfg               # Linux and single-threaded Web presets
scenes/main.tscn                 # Composition entry point
scripts/
  main.gd                       # Fixed clock, commands, save/autosave lifecycle and component wiring
  building_catalog.gd           # Building definitions
  colony_simulation.gd          # State, validation, deliveries, economy, charter and state export/import
  utility_network.gd            # Deterministic layered utility solver (storage, priorities, capacity/loss, diagnostics)
  hazard_system.gd              # Seeded hazard forecasting, thermal runaway, mitigation and repair estimates
  habitation_labor_system.gd    # Tiered habitation comfort, lunar tourism hotel proximity, and labor unrest/strikes
  save_schema.gd                # Versioned data-only v2 schema, strict validation and v1->v2 migration registry
  save_storage_backend.gd       # Atomic desktop file backend, Web localStorage backend and test memory backend
  colony_save_store.gd          # Slot management, overwrite conflict policy, backups and structured errors
  lunar_site.gd                 # Visual world: terrain meshes, rocks, boulders, modules, landers, survey flags, prospecting visuals, lighting
  survey_flag.gd                # Vacuum-rigid 3D tripod crossbar pennant for persistent survey markers
  lunar_module.gd               # Spacecraft-style procedural hardware and shared build/damage/repair/active states
  supply_lander.gd              # Original SELENE supply lander driven by authoritative delivery state
  lunar_terrain.gd              # CPU heightfield, craters, grading and GPU textures
  site_survey.gd                # Immovable landmarks, seeded subsurface resource map, survey radius and flag styles
shaders/
  regolith.gdshader             # Displaced regolith, self-shadowing, grading and build overlay
  module_surface.gdshader       # Quilted thermal blankets and photovoltaic cell detail
  isometric_camera.gd           # Pan, orbit and zoom
  colony_hud.gd                 # Presentation, save/recovery controls and command signals
tests/
  test_simulation.gd           # Headless behavioral tests
  test_utility_network.gd      # Headless layered utility network solver tests
  test_saves.gd                # Headless save schema, migration, atomic write, backup and fault tests
  test_prospecting.gd          # Headless subsurface survey, lab-range prospecting and survey flag tests
  test_habitation_labor.gd     # Headless tiered habitation, lunar hotel tourism and labor unrest/negotiation tests
  test_scene.gd                # Scene integration smoke tests
  capture_views.gd             # Look-development screenshot capture (needs a display)
docs/                          # Design, roadmap, technical and art direction
.github/
  workflows/                  # Pinned import and headless test checks
  ISSUE_TEMPLATE/             # Focused bug/feature templates
```

The first implementation is intentionally small; it does not contain empty
framework folders. Extract separate utility/economy/crew services when future
behavior warrants the boundary. Imported production assets will get dedicated
scenes and provenance records rather than coupling them to simulation state.
Commit script `.gd.uid` sidecars; ignore `.godot/` and generated build outputs.

## Data and simulation contract

- Store buildings by stable ID and integer grid cell. Definitions describe
  costs, footprint, placement rules, production, and demand; scenes only display
  those definitions and state.
- Use explicit units and time steps. The first-playable values are abstract
  units/day. Later physical models must migrate or replace them explicitly.
- Tick deterministically with a fixed one-day simulation step, independent of
  render frame rate. The driver clamps each frame's elapsed time to 250 ms before
  applying speed. Longer suspend/background gaps are discarded, not replayed,
  so returning to a tab does not suddenly run many unattended days.
- Pause prevents all state advancement; changing speed changes tick frequency,
  not the amount of output or upkeep per simulation day.
- `LunarSite` passes each authoritative building's active state to `LunarModule`.
  The game clock advances cosmetic mechanisms with the same pause, speed, and
  suspend-gap clamp as simulation time; animations never produce resources.
- Avoid deep dependencies on Node3D or UI nodes in the simulation so headless
  tests can instantiate it without rendering.
- Commands validate before modifying state. Failed placement must not charge
  credits or emit a success event. Show a precise user-facing rejection.
- Signals communicate changed state and explicit notifications. The HUD does
  not independently calculate production or alter authoritative state.

## Standardized connectors and layered utility network solver

Every building declares local `service_ports` and `power_ports` in `BuildingCatalog`, rotated by its integer `facing` (`0..3` in 90° steps around `+Y`). Two orthogonally adjacent cells connect on a layer only when matching ports face each other and neither building is `isolated`. Diagonal placement never connects.

`ColonySimulation.recalculate()` builds per-layer directional port maps (including elevated `power_lines` as power-only conduits that can coexist on top of `tunnel` tiles as crossings) and delegates evaluation to [`UtilityNetwork`](../scripts/utility_network.gd):

1. **Per-layer topology (`power`, `water`, `oxygen`, `heat`):** Each layer discovers connected components independently in deterministic sorted `(x, y)` cell order. `power_networks` track the electrical grid (mated Power Connectors + `power_lines`); `service_networks` (`networks`) track pressurized service corridors (strictly mated Service Connectors, `tunnel` corridors, and `support_hub` 4-way adapters).
2. **Deterministic snapshot fixed-point:** Evaluation starts from a conservative snapshot where only unconditional, operational, non-isolated generators/links are active, then runs a bounded fixed-point loop (`MAX_ITERATIONS = 16`). Each iteration reads only the previous snapshot so dictionary order never affects results. Oscillating dependency cycles are detected by state signature and resolved conservatively to the intersection of the cycle.
3. **Priority shedding, storage conservation, and crew access:** Each layer allocates effective generation (after optional transport losses and bottleneck caps) plus available storage discharge strictly by priority tier (`Life Support` -> `Habitats` -> `Production`) and sorted `(x, y)` order. Under `protect_essential`, storage below `reserve_floor` is reserved for life support and habitats. `apply_storage_step` charges from surplus and deducts used discharge once per simulation day without creating resources. Staffed production modules (`lab`, `mine`) additionally require service-corridor access to safe crew (`crew_access`).
4. **Cause-chain diagnostics:** Network summaries expose `shortages`, `causes` (tracing downstream water/oxygen/heat failures to upstream power/night/damage), `shed_cells`, per-layer `storage`, and estimated `reserve_days`.

Player-facing storage structures (`#20`), HUD cause-chain/reserve overlays, and interactive isolation controls build on this unified solver in follow-up PRs.

## Forecastable hazards and repair backend

[`HazardSystem`](../scripts/hazard_system.gd) owns seeded, forecastable lunar hazards (`solar_flare`, `meteoroid_impact`, `dust_abrasion`, `equipment_failure`, and reactor `thermal_runaway`) independently of rendering and UI:

- **Seeded determinism and save/load:** RNG seed and 64-bit RNG state serialize as strings in `ColonySimulation.export_state()` / `import_state()`, so save/load never rerolls upcoming forecasts or impact targets.
- **Sandbox and destructive gating:** Severity (`off`, `low`, `standard`, `high`) defaults to `off` and `destructive_enabled` defaults to `false`, preserving baseline accounting and ensuring destructive impacts are never active before repair/resilience UX is wired.
- **Warning lead time and defensive actions:** Forecasts expose warning countdowns, cause strings, and mitigation options. `ColonySimulation` validates before charging credits for `start_repair(cell)`, `service_building(cell)`, `reinforce_building(cell)`, `set_solar_shelter(active)`, and `scram_reactor(cell)`. Active repairs advance at full speed with safe crew and emergency half-speed during outages so recovery is always possible.

HUD forecast banners, repair/reinforce/SCRAM buttons in `DetailsPanel`, and sandbox severity controls build on this backend in a follow-up UX PR (`#10`).

## Tiered habitation, lunar tourism hotels and labor unrest backend

[`HabitationLaborSystem`](../scripts/habitation_labor_system.gd) owns the Phase 2 simulation backend for tiered habitation, separate lunar tourism hotels, and morale-driven labor unrest/strikes (`#34`), keeping simulation state independent of rendering and UI:

- **Tiered habitation (`BuildingCatalog`):** Basic Hab (`habitat`, 8 crew, neutral baseline comfort), Inflatable Habitat (`inflatable_hab`, 50 crew, higher comfort), and Advanced Habitat Complex (`advanced_hab`, 150 crew, common areas and highest comfort). All habitat tiers share `UtilityNetwork.PRIORITY_HABITAT` and contribute capacity-weighted comfort morale bonuses on safe days.
- **Lunar Hotel (`hotel`, 20 tourist capacity):** Tracked separately from worker `crew` and prioritized under `UtilityNetwork.PRIORITY_PRODUCTION` so life support and worker habitats stay protected during outages. Daily occupancy and revenue scale with morale and site appeal, gaining scenic bonuses from nearby flagged selenographic landmarks, craters/boulders, and surveyed deposits while suffering industrial penalties near mines and fission reactors.
- **Escalating labor unrest & transparent negotiations:** Low morale progresses deterministically through `calm` -> `discontent` (95% output) -> `miner_fights` (85% output) -> `slowdown` (65% output) -> `strike` (0% industrial/science/tourism output while life support remains active). During `slowdown` or `strike`, `ColonySimulation.negotiate_labor()` validates and resolves `concession` (credit payout + truce), `build_commitment` (timed habitation upgrade pledge with completion bonus or breach strike), or `shift_adjustment` (5-day 75% output cap with daily morale recovery). State persists cleanly in v2 saves via `SaveSchema`.

Dedicated 3D structure models, BuildDeck cards, and the interactive Strike Negotiation HUD dialog will follow in separate UX/structure PRs.

## Subsurface survey, prospecting visuals and 3D survey flags

`SiteSurvey` and `ColonySimulation` own the seeded subsurface resource map, geological fog-of-war, Science Lab `R = 5` prospecting jobs, and persistent survey flags (`#33`). `LunarSite` renders this state without owning any rules:

- **Geological fog-of-war (`regolith.gdshader`):** `overlay_image` encodes `has_surveyed_ice` in `R` and `is_surveyed` in `A`, keeping unsurveyed deposits hidden and subtly cross-hatching unexplored regolith when the build/survey overlay is enabled.
- **Persistent 3D survey flags (`scripts/survey_flag.gd`):** Vacuum-rigid tripod crossbar pennants color- and icon-coded from `SiteSurvey.FLAG_STYLES` (`ICE`, `TiO2`, `He3`, `LMK`, `NOTE`), synchronized by `flag_id` and automatically removed when deleted or auto-stowed on construction.
- **Lab prospecting range rings and scan markers:** Each operational Science Lab renders a terrain-conforming coverage ring (toggled via `LunarSite.set_prospect_overlay`) and active `prospect_jobs` render ground scan markers whose scanner head rotates via `advance_modules(delta)` only while unpaused.

## Construction and camera

Project the mouse ray onto the build plane and map it to integer grid cells.
Validate map bounds, occupancy, resource requirements, and credits before
placement. Use green/red preview feedback plus text, not color alone.
UI-handled input must not reach world construction. Keep placement, inspection,
and demolition as explicit modes with a visible cancel action.

Use an orthographic Camera3D on a pitched orbit rig. Provide bounded WASD/arrow
pan, Q/E rotation, wheel zoom, and UI equivalents. Keep grid transforms unchanged
when rotating the camera. Map actions through Godot's InputMap, not raw key codes,
so rebinding can be introduced without rewriting controllers.

## Persistence and compatibility

Persistence uses a versioned, data-only JSON schema (`SaveSchema`, currently v2
with an explicit sequential migration path starting from v1 -> v2) and never
serializes scene nodes or engine objects. Each save stores `colony_id`,
`site_seed`, exact 64-bit `rng` (`seed`/`state` as integer strings to avoid
53-bit JSON float truncation), simulation `time`, `resources` (including
forward-compatible `storage`), `economy`, `crew` (`morale`, `health`, `roles`),
`research`, `scenario` (`id`, `charter_complete`, `flags`, `last_report`),
ordered `graded` pads, `buildings` (IDs, cells, kinds, construction/condition/
repair states), and landing-pad `deliveries`.

- `ColonySaveStore` validates schema, types, ranges, cell bounds, landmark
  exclusions, unique IDs, and delivery references on a parsed copy before
  mutating live simulation state.
- Desktop (`SaveStorageBackend.FileBackend`) writes to `<slot>.json.tmp`,
  flushes and verifies byte length, atomically rotates valid primaries into
  `<slot>.json.bak`, and promotes the temporary file via rename.
- Web (`SaveStorageBackend.WebBackend`) persists synchronously via
  `window.localStorage` (with backup keys), classifies `QuotaExceededError` and
  `SecurityError`/unavailable storage explicitly without clobbering existing
  saves, and binds `visibilitychange` + `pagehide` lifecycle autosaves.
- Restart/new game assigns a fresh `colony_id`. Default overwrite policy
  (`SAME_COLONY_ONLY`) blocks accidental overwrites of a different colony's
  manual or autosave slot until the player explicitly confirms overwrite.
- Corrupt or unsupported future-version files are preserved untouched and
  surface actionable HUD warnings plus one-click backup restoration when a
  valid `.bak` exists.

## Validation and CI

On a fresh checkout, execute:

```sh
godot --headless --path . --editor --import
godot --headless --path . --script tests/test_simulation.gd
godot --headless --path . --script tests/test_saves.gd
godot --headless --path . --script tests/test_scene.gd
```

All three test scripts return nonzero on failed checks. CI pins the engine version,
verifies its SHA-512 release checksum, rejects import errors, runs all three
scripts, and has a bounded job timeout. Export/browser/performance qualification
remains tracked in the validation issue rather than being implied by headless
test success.

Behavioral coverage should include:

- Rejected occupancy, out-of-bounds, unaffordable, and ice-only placements without
  state mutation.
- Orthogonal connection, diagonal isolation, link removal, and component merge.
- Power loss cascading to water, oxygen, heat, habitat safety, and morale.
- Night transitions at days 21 and 31; reliable generation preserves services.
- Output/upkeep/funding accounting and zero production without safe crew.
- Pause and speed invariance; identical commands produce identical state.
- An achievable founding charter, including exact thresholds and restart reset.
- Scene load, camera/HUD wiring, UI input isolation, and placement feedback.

Then export Linux and Web using matching templates. Serve Web over HTTP and
exercise actual browser interaction, not only export completion. Qualify
renderer behavior and inspect engine/browser errors. Record results; do not
claim runtime success from static file checks.

## Contributor workflow

Take an issue with clear acceptance criteria; keep changes scoped to that
milestone. Update directly related documents when behavior changes. Future
development uses reviewable pull requests unless the owner gives a task-specific
publication instruction. The owner's direct-to-main instruction applies to this
initial setup; it is not an assumed permanent contribution policy.

## Lunar terrain

- `LunarTerrain` builds a 128 x 128 unit heightfield (1024^2 texels, 0.125 units each):
  macro relief from `FastNoiseLite`, then roughly 2,800 stamped craters. Craters follow
  a power-law size distribution, and most are degraded (soft bowls, no halo). A few are
  fresh, with sharp rims and rayed bright ejecta stored in an albedo channel.
- Heights upload as an `RH` texture, displacing a 512-subdivision plane in
  `regolith.gdshader`. The shader derives normals from the heightfield, adds rotated
  tiling micro-crater normals, and ray-marches the heightfield toward the sun for
  crisp terrain self-shadows (there is no atmosphere, so there is no haze). It uses
  a Lommel-Seeliger/Lambert regolith BRDF.
- Rocks and pebbles are MultiMesh instances of procedurally chipped meshes,
  clustered around fresh crater rims. `LunarSite.cell_rocks` maps cells to the
  instances that grading hides. Large boulders are separate meshes.
- `SiteSurvey` defines immovable landmarks. `ColonySimulation.blocked` rejects
  construction and bulldozing there.
- Grading: `ColonySimulation.graded` is authoritative and kept in grading order.
  `LunarSite.synchronize` flattens newly graded cells with `LunarTerrain.grade()`,
  which levels the cell to its mean height (blended with adjacent pads). It feathers
  into rough neighbours with a small spoil berm, marks the graded mask, and uploads
  textures. A reset restores the base heightfield and rocks.
- Buildings, the preview and cursor picking use the pad or terrain height
  (`LunarSite.surface_position`, iterative `ColonyGame.ground_point`).
