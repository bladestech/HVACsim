# HVACsim — Development Plan

A realistic 3D HVAC and refrigeration career game in Godot 4. You start as an apprentice on service calls and grow into a contractor, then a manufacturer, then a group that owns many companies.

## Decisions
- **Engine:** Godot 4.8, GDScript, Forward+ renderer.
- **Realism:** between real diagnostics and training-grade. Readings are real numbers (pressures, superheat, subcooling, volts, amps) and you learn by doing. A mentor, a tech notebook and job debriefs explain the concepts, and you never need to calculate by hand.
- **Business:** hybrid. You stay first-person and run the company from in-world screens (office PC, phone, dispatch board).
- **Brands:** all fictional.
- **Units and setting:** US units (°F, psi), set during the R-410A → R-454B refrigerant transition.

## Architecture
- **Simulation is separate from the visuals.** `scripts/sim/` holds plain GDScript models of the refrigeration cycle and the 24V/240V electrical system. Scenes only display and interact with them. Hired techs later run jobs through the same simulation.
- **Content is data-driven.** Equipment, faults and jobs are Godot resources in `data/`.
- **Assets:**
  - Mechanical models are scripted in [sculta](https://github.com/wrong-nebula/sculta) (`art_src/models/*.sculta`). Run `npm run models` to build them into `assets/models/*.glb`.
  - Organic assets (people, plants, furniture), textures and HDRIs come from CC0 sources.

## Phases
0. **Setup:** Godot, git, sculta pipeline, folder layout, dev sandbox. *(done)*
1. **Apprentice slice** *(first playable done: 3 jobs, all 7 tools, mentor, notebook, saves. Next: art pass, more polish)*:
   - **World and controls:** first-person controller, interaction system and tool belt. One house with a split system (condenser, furnace and coil, thermostat, ducts, filter, disconnect).
   - **Simulation:** the refrigeration cycle, plus the 24V controls (thermostat, contactor, capacitor, motors).
   - **Tools:** gauges, multimeter, clamp meter, thermometers.
   - **Three service calls:** clogged filter, failed capacitor, slow refrigerant leak.
   - **Learning layer:** mentor hints, tech notebook, debrief.
   - **Saving:** basic save and load.
2. **Career loop:** job board, XP and money, certifications (EPA 608-style unlocks refrigerant handling), heat pumps, gas furnaces, mini-splits, walk-in coolers, buying parts, a van.
3. **Own shop:** office computer, hiring, dispatch, reputation, commercial contracts, maintenance agreements.
4. **Manufacturer:** designing units (efficiency, cost and reliability trade-offs), factories, a dealer network, fictional rival brands. Your units show up on service calls.
5. **Conglomerate:** acquisitions, subsidiaries, specializations.
