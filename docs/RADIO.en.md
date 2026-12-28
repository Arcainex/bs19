# Voice and radio

Notes for server owners on `bs_voice` and `bs_radio`. Everything here lives in two resources and does not
touch the database.

## Push-to-talk fix (bs_voice)

`bs_voice/client.lua` disabled the push-to-talk control (`249`) on every frame and then tried to simulate it with
`SetControlNormal`. FiveM's voice layer reads the real control, so nothing was ever transmitted: the talk key was
received by the script and the control was pressed, but `MumbleIsPlayerTalking` stayed `false` for everyone.

The control is now blocked only while nobody holds a talk key (N for proximity, or the radio key) or while the
player is muted. With the fix, proximity voice and the walkie radio work between two players.

Players need **Voice chat mode: Push to talk** in the FiveM settings and must hold **N** to speak nearby.

## Radio types (bs_radio)

The three radio items now behave differently:

| Item | Direct range | Relay hops | Base sound |
|---|---|---|---|
| `radio` (Field radio) | 300 m | 2 | narrow, with some static |
| `radio_advanced` (Expedition radio) | 700 m | 4 | wider, light static |
| `radio_military` (Military radio) | 1500 m | unlimited | clean |

- **Direct range** is per tier. For a transmitter/receiver pair the **shorter** of the two ranges applies (the same
  convention the relay hop limit already used). Beyond it, the signal needs relay antennas.
- **Quality drops with distance on direct links.** With `ratio = distance / pair range`:
  below `fair` (0.60) the sound is the base one, from `fair` it drops one step, from `poor` (0.85) two steps.
  The steps walk the ladder *military, expedition, field, noisy, very noisy*, so a military radio near the edge
  sounds like an expedition radio and a field radio ends up in static.
- **Dropouts.** From `dropoutFrom` (0.90) of the range the signal is skipped on some 250 ms ticks, up to
  `dropoutMax` (0.40) at the edge, which sounds like a choppy connection.
- Links that go through relay antennas keep their base quality; there is no extra degradation.

### Tuning

All numbers are in two tables:

- `resources/[beyond]/bs_radio/shared/walkie.lua`: `Walkie.tiers[n].range`, `Walkie.degrade`
  (`fair`, `poor`, `dropoutFrom`, `dropoutMax`) and `WalkieGraph.ladder`.
  `Walkie.directRange` is still the fallback for a tier without `range` and is still returned by `GetRadioSettings()`.
- `resources/[beyond]/bs_voice/client.lua`: the `walkieMixes` table (one audio preset per effect id 1..5:
  `freq_low`, `freq_hi`, `rm_mod_freq`, `rm_mix`, `fudge`). Ids 1..3 are the three radios, 4 and 5 are the
  degraded signal.

The per-tier `range` is not editable from the F1 config console (hops and `directRange` still are).

## Limits of this change

- The audio presets are a first estimate tuned by ear on one machine. Expect to adjust them.
- Not tested: players in different routing buckets, and the range cycling command (`bs_voicerange`, which has no
  default key).
- `bs_missions` depends on `bs_radio`, so it only starts when `bs_voice` and `bs_radio` are running.
