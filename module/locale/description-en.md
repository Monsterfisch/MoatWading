# Moat Wading

Foot soldiers can walk through moats. They move slowly there, like in a marsh.

- Only when there is no way around on land: a unit with a land route takes it.
- The move cursor no longer shows "can't go there" over a moat or the ground behind it when a foot soldier leads the selection.
- Clicking on a moat with soldiers that can fill moats still fills it (the game's own order). Click on the ground behind the moat to wade across.
- You can click into a moat or across it. A group led by a foot soldier wades straight there; knights in that group cannot follow and stay put.
- "Log moat orders" (off by default) writes each step of a moat order to ucp3.log, to find out where it stops.
- Knights, horse archers, siege engines, workers and animals are still blocked by moats.
- Player and AI units follow the same rules.
- **Moat speed**: in % of marsh speed, 50 by default (twice as slow as a marsh). **Heavy armour** (pikemen, swordsmen, Arabian swordsmen, the lord): 33 by default (three times as slow). Applies as soon as a soldier steps into the water.
- Your own moat too: where a gate leads round, foot soldiers wade only when walking round through a gate takes much longer, counting how slow they are in the water (setting, at least 4 times as long by default).
- **AI attacks walls through moats**: AI foot soldiers attack walls from inside a full moat. Knights and siege engines still need dry ground. A foot soldier that cannot reach its spot in the moat is not lost; the spot is skipped for a while.
