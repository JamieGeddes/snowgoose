# Design

## Structure
One connected snowy town. Five areas, each closed off by a gate until the previous area's final task is done.
Each level: 7 tasks on a to-do list. Completing any 5 reveals the final task; completing that opens the next gate.

1. Frozen Pond (tutorial)  2. Winter Market  3. Sledging Hill  4. Railway Station  5. Town Square Fête

## Level 1: Frozen Pond
Area about 60 x 60 m ringed by pines and snowbanks. Goose starts in a reed nest on the south bank.

Places: frozen pond with an ice-fishing hole; hot chocolate hut with counter, service bell and OPEN/CLOSED sign;
bench; half-built snowman (no face, hat or scarf); woodpile; jetty; locked gate north to the market.

People:
- Ice fisher: sits on a stool by the hole. Owns rod, bucket of fish, flask, radio, flat cap. Fetches stolen things back.
- Skater: laps the pond. Wears earmuffs. Falls if startled by a close honk or if an item lies in the lap path.
- Hut keeper: serves at the hut, walks out to tidy mugs, restock the woodpile and answer the bell. Keys hang on a hook in the hut.

Tasks:
1. Get onto the ice (goose enters the pond zone)
2. Take a fish back to your nest
3. Drop the flask down the fishing hole
4. Make the skater fall over
5. Flip the hut sign to CLOSED
6. Change the radio station
7. Finish the snowman (carrot from the hut, the fisher's cap, the skater's earmuffs)
Final: Borrow the hut keeper's keys and unlock the market gate

Props to model: stool, fishing rod, bucket, fish, flask, radio, flat cap, earmuffs, mug, marshmallow jar, carrot,
service bell, hut sign, key ring, bench, snowman body, woodpile and logs, jetty, hut, gate and fence, lamp post,
pine tree (3 sizes), snowbank, rocks, reeds, nest, crate, broom, sledge.

Control tips (as built): once the start-of-level controls bar has faded (every level shows it, as players
can start anywhere from the level select), the pond teaches one control at a time in a small pill at the
bottom of the screen; controls used while the bar was up are not taught. The order: move, then look, the
to-do list and honk, each a moment after the one before; sneak the first time a villager spots the goose
and run the first time one gives chase (both only once the goose has moved). A tip goes as soon as the
control is used, or after 9 s; a control already used is never taught, and tips done are remembered in
user://settings.cfg. Switch them off, or back on to see them all again, under Pause > Settings > Tips.
Pause > Controls lists every control.

## Moving between levels
Each area is its own scene (the 4K frame budget is tight). Once a level's gate is open, walking through it
loads the next area; the gate you arrived by leads back. Title "Play" resumes in the furthest unlocked area.

## Level 2: Winter Market
Cobbled market street about 50 x 40 m between snow-topped stone walls. Goose arrives through the pond gate
on the south side. Locked gate to the Sledging Hill at the north-east corner, held shut by a wooden latch bar.

Places: bakery stall (brick red awning) with a handcart of trays parked behind it; greengrocer stall (pine
awning) with a cabbage pyramid, platform scales and an A-frame price chalkboard; knitwear stall (plum awning)
with a wicker chair; chestnut brazier with a bench beside it; frozen fountain with a heron statue in the
middle of the street; market bell on a post; parked sledge; barrels, sacks, crates, bunting, lamp posts.

People:
- Baker: carries trays of buns from the handcart to the stall, serves, answers the market bell.
  Owns buns, gingerbread men, tray. Drops the tray if honked at from close by while carrying it.
- Greengrocer: weighs veg, restacks cabbages, sweeps, rewrites the chalkboard. Owns turnips, cabbages,
  apples, broom. Shoos the goose off the scales and away from the stall.
- Knitter: sits knitting in the wicker chair, gets up now and then to rearrange hats. Owns the ball of wool,
  bobble hats, mittens. Slow, but sees a long way.
- Shopper: wanders stall to stall, setting a wicker basket down while browsing. Owns the basket, the bag
  of roast chestnuts and the sledge. Chases hard but gives up quickly.

Tasks:
1. Weigh yourself on the greengrocer's scales (goose stands in the scales zone)
2. Rub out the prices on the chalkboard
3. Topple the cabbage pyramid
4. Sneak a turnip into the shopper's basket (while it is set down)
5. Take the knitter's wool for a walk to the fountain
6. Make the baker drop the tray
7. Have a picnic on the brazier bench (bun, gingerbread man, bag of roast chestnuts)
Final: Lift the latch and drag the sledge through the hill gate

Props to model: market stall (three awning colours), handcart, baking tray, bun, gingerbread man, turnip,
cabbage, apple, platform scales, chalkboard, wicker chair, wool ball, bobble hat, mitten, knitting basket,
shopping basket, chestnut bag, brazier, fountain with heron statue, bell post, latch bar, barrel, sack,
bunting, stone wall section, wall gate arch.

As built (where the level differs from the plan above):
- The walled square is 44 x 36 m (11 by 9 wall sections), not 50 x 40: the larger square felt empty.
- Scales: the goose has to stand on the platform for about a second to be weighed.
- Cabbages: pulling any cabbage out of the pyramid topples the rest; the greengrocer gathers them back.
- The bag of roast chestnuts rides in the shopper's basket; the turnip only goes in while she has set the
  basket down to browse, and then rides along in it.
- The wool ball leaves a strand of wool back to the knitting basket wherever it goes.
- Tray: the baker carries it between the handcart and the counter both ways; a close honk while she
  carries it drops it, and a loaded tray spills buns anyone can take.
- Picnic: food left by the bench is laid out on the seat. A spilt bun counts as well as one from the stall.
- Final: lifting the latch swings the hill gate ajar; the sledge must be dragged into the space beyond the
  arch and let go. The gate then opens fully and leads on to the hill.

## Level 3: Sledging Hill
A snowy slope about 48 x 52 m, ringed by pines, climbing 7 m from the town wall at the bottom to a summit
plateau. Goose arrives through the market arch at the south-east corner. The gate to the Railway Station is
in the same wall at the south-west corner, at the foot of the sledge run, banked shut with drifted snow.

Places: sledge-hire shed (hatch, counter and a door that shuts) with a rack and a long toboggan beside it;
lost property box; bonfire ringed by log seats; the sledge run, a packed groove straight down the west side
from a START banner to the station gate, marked with slalom flags; snow fort on a terrace half-way up, with a
flag and a snowball pile; a snow bear being sculpted on a second terrace; cairn on the summit.

People:
- Hire keeper: serves at the hatch, waxes sledges at the rack, rummages in the back of the shed, tends the
  bonfire. Owns the toboggan and the bucket of snow. Shoos the goose out of the shed.
- Sledger: gets her breath back at the top, sledges down the run, tows the sledge back up. Wears a bobble hat.
- Sculptor: works on the snow bear, steps back to admire it, fetches snow, warms up at the fire. Owns the
  trowel and the bear's head.
- Fort builder: packs snowballs, keeps lookout, patches the wall, goes down to the fire to thaw out. Owns the
  flag and a flask. Shoos the goose out of the fort.

Tasks:
1. Honk from the top of the hill (by the cairn)
2. Send the sledge down the hill without its rider (push it off the start line while she rests)
3. Plant the snow fort's flag on the summit
4. Knock the head off the snow bear
5. Shut the hire keeper in his shed
6. Put out the bonfire with the bucket of snow
7. Fill the lost property box: a hat, a trowel, a flask (the sledger's, the sculptor's, the fort builder's)
Final: Send the toboggan down the run and through the station gate

Props to model: hire shed and door, toboggan, sledge rack, snow fort wall section, fort flag, snowball pile,
snow bear body and head, bonfire and flames, log seat, lost property box, trowel, cairn, run banner, slalom
flag, bucket of snow.

As built:
- A honk as the sledger rides past tips her off the sledge and knocks her hat off; otherwise it is out of
  the goose's reach. She does not stop to stare at the goose while riding.
- A pushed sledge slides to the bottom on its own; she runs down and tows it back.
- The bear's head is a heavy ball: shoved off, it rolls away down the slope and the sculptor fetches it.
- Shut in, the keeper rattles the door for about 16 seconds before forcing it. The goose can open it again.
- The bucket empties onto the fire and refills once it is back by the shed; the keeper relights the fire
  when his rounds next take him to it.
- Things left by the lost property box are tucked inside. Their owners fetch them back, which does not undo
  the task.
- Final: the toboggan is the keeper's, so it has to be dragged the length of the hill and left behind the
  START banner while he is out of the way (shut in, for instance). It then slides off by itself. Before the
  final task is on the list it stops at the bottom; after, it bursts the station gate open.

## Level 4: Railway Station
A branch-line halt about 56 x 36 m between the town walls. Goose arrives through the hill arch at the
north-east corner, where the toboggan lies nose-down in a drift. A single track runs east-west along the
south side with a raised platform (0.5 m, a ramp at each end) on its north edge. The road to the Town Square
crosses the track at a level crossing in the south-west corner; its gates stay shut across the road for as
long as the train stands at the platform.

Places: station building on the platform (ticket hatch, canopy, name board); a small train standing at the
platform, facing west: tank engine, one carriage and an open-doored luggage van whose floor is level with
the platform; semaphore signal with a ground lever frame; water crane with a pull chain beside the engine;
platform clock; departures board; station master's lectern; bench; luggage trolley; an empty open suitcase
left by the bench; coal bunker; buffer stop at the east end; tunnel mouth in the west wall.

People:
- Station master: paces the platform, checks the clock, writes at his lectern, inspects the engine by the
  water crane, sets the signal and the departures board right. Owns the whistle (left on the lectern while
  he is on his rounds). Chases hard.
- Porter: wheels the trolley between the building and the luggage van, loads and unloads cases, stops for
  a breather on a crate. Fetches luggage back out of the van.
- Ticket clerk: sits behind the hatch, comes out to sweep the platform and fetch coal. Owns the roll of
  tickets on the hatch counter. Shoos the goose off the counter.
- Passenger: waits on the bench with a suitcase, a newspaper and a sandwich; gets up to read the board and
  look down the line. Goes to the hatch to complain if the board says CANCELLED.

Tasks:
1. Stow away in the luggage van (goose enters the van)
2. Pull the signal lever
3. Blow the station master's whistle (honk with it in the beak)
4. Load the passenger's suitcase into the luggage van
5. Cancel the 4:15 on the departures board
6. Give the station master a shower at the water crane (pull the chain while he inspects the engine)
7. Pack the empty suitcase: a sandwich, a newspaper, a ticket
Final: Send the train off (signal clear, then blow the whistle) so the crossing gates open

Props to model: station building, platform edge section, track section, tank engine, carriage, luggage van,
buffer stop, tunnel mouth, semaphore post and arm, lever frame and lever, water crane and chain, platform
clock, departures board (on time and cancelled), lectern, luggage trolley, suitcase, open suitcase,
newspaper, sandwich, ticket, ticket roll, whistle, station name board, coal bunker, crossing gate leaf
and posts.

As built:
- The walled yard is 56 x 32 m, not 56 x 36: deeper, the yard behind the building felt empty.
- The building stands on raised ground behind the platform; only its canopy reaches over the paving.
- The crossing has a pair of gates on each side of the track, and the strip south of the line is closed
  off except for the road, so the goose cannot walk along the rails to the square. Opened, both leaves
  swing a quarter turn to lie across the line.
- Ticket: a single loose ticket on the counter; the roll beside it is decoration.
- Station master: he sees to one thing at a time, the signal before the board. A cancelled board brings
  him straight over. When the goose pulls the signal off he carries on with what he is doing for 8 s
  (SIGNAL_GRACE) before he goes to put it right, so even standing at the lever he leaves it off for
  about 10 s, and 14 s or more from the lectern or the crane. On his rounds he also puts the board right
  at the far end, and the signal back from the lectern once its grace period is over.
- The water only soaks him while he stands right under the spout, looking the engine over.
- Porter: anything left in the luggage van he carries back out when he next loads it, which does not
  undo the task.
- Passenger: she goes to complain only when the goose cancels the board, and stays at the hatch for
  about 12 s even if the board is put right sooner, leaving her suitcase and her things on the bench.
- Things left by the open suitcase are laid in its tray, and are then the case's: their owners leave
  them be (they still chase a goose carrying them there) and settle back into their routines. When the
  third goes in the lid snaps shut on them and stays shut for the visit. On a later visit the case is
  shut with the three things inside it. The case is two props, suitcase_tray and suitcase_lid, so the lid
  can swing.
- Blowing the whistle at a clear signal before the final task is listed only gets a toot from the engine.
- Final: with the final listed, whistle at a clear signal and the train pulls out west into the tunnel. A
  goose in the van hops out first and luggage in it goes home; a goose or loose things on the line are
  nudged off it; the gates open once the train has gone. While a van task is still to do it backs in
  again 30 s later (RETURN_DELAY), the crossing gates shut across the road while it crosses and open
  again once it stands at the platform, so the square exit is open whenever the train is standing or
  gone. It can be sent off again the same way (and comes back again while a van task is left); with
  both van tasks done it stays away for the visit. On a later visit the train is at the platform with
  the gates open.
- Train sounds come from the engine: the level's train_track zone rides on its funnel.
- Added: the clerk carries a broom out to sweep; a puff from the beak when the whistle is blown.
## Level 5: Town Square Fête
The last area and the end of the game. A cobbled square about 48 x 40 m, walled on the north, east and
west, with a row of townhouse fronts along the south side. Goose arrives through the station arch in the
north wall, towards the east end. There is no gate onward: the final task opens the fête and ends the game.

Places: octagonal bandstand in the middle with steps up, a music stand, a chair and a tuba stand; the
great fir tree at the west end, strung with unlit lights, with a switch box at its foot; the mayor's dais
on the south side with a lectern and the ceremonial scissors on a cushioned stand; a ribbon stretched
between two posts across the front of the dais; cake competition table (a grand cake, a plain cake and a
burnt, sunken one) with a produce table beside it; tombola stall with a drum on a crank and a shelf of
prizes; refreshment table with a punch bowl; statue of the town's founder on a low plinth, bare-headed,
one arm held out; benches, bunting, lamp posts, barrels, a FÊTE banner.

People:
- Mayor: rehearses the speech at the lectern, inspects the ribbon, admires the tree and checks its switch,
  takes a cup of punch. Wears the top hat. Owns the speech notes (left on the lectern while on rounds) and
  the scissors. Chases hard; switches the tree lights back off.
- Tuba player: practises on the bandstand, stands the tuba on its stand and goes for punch, sorts music at
  the stand. Jumps at a close honk; while she is playing that is a wrong note.
- Cake judge: tastes each cake in turn, writes notes, weighs up the marrow at the produce table. Owns the
  rosette (beside the grand cake) and the marrow. Shoos the goose away from the tables; puts the rosette back.
- Tombola keeper: turns the drum, tidies the prize shelf, calls for custom at the front of the stall.
  Owns the teddy bear and the feather boa. Shoos the goose off the stall. Slow to notice.

Tasks:
1. Spin the tombola (work the crank while the keeper is not at it)
2. Give first prize to the burnt cake (leave the rosette by it)
3. Drop the mayor's speech in the punch bowl
4. Make the tuba player play a wrong note (honk close by while she plays)
5. Switch on the tree lights early
6. Stuff the teddy bear into the tuba (while it is on its stand)
7. Dress the statue for the fête: a top hat, a feather boa, a prize marrow
Final: Borrow the ceremonial scissors and cut the ribbon

Ids:
- npcs: mayor, tuba_player, cake_judge, tombola_keeper
- items: top_hat (worn by the mayor), speech_notes, scissors (heavy), rosette, marrow, teddy_bear, feather_boa
- zones: punch_bowl (swallows what lands in it), burnt_cake, tuba_bell, statue, ribbon, tombola and
  cake_tables (protected), bandstand
- targets: tombola_crank, tree_switch
- level facts: tombola_spun {}, wrong_note {}, tree_lit {by}, tuba_stuffed {}, ribbon_cut {}

Finale: when the ribbon is cut its halves fall, the tree lights and every lamp come on, fireworks go up
over the townhouses and the villagers stop to clap. The end card reads "The End" and lets the goose carry
on honking about.

As built:
- The square is 48 x 40 m as planned. Arriving from the station, the goose stands inside the arch facing
  the square; walking back out through the arch leads to the station (always open).
- The mayor also guards the dais: he shoos a goose off it when he sees one there.
- Tombola: the crank works only while the keeper is away from the drum. A spin sends tickets flying and
  tips the teddy off its shelf; the rattle makes her look round. She calls for custom out front facing
  the bandstand, her back to the prize shelves: the moment to take the teddy or the boa.
- Rosette, speech, statue, teddy: the cake table, punch bowl, plinth and tuba bell are all above a goose's
  beak, so things left beside them are put in place: the rosette dropped by the burnt cake is laid on top
  of it, anything let go of at the punch table's side goes into the bowl, the hat, boa and marrow left at
  the foot of the plinth go on the founder's head, hand and plinth, and the teddy left by the standing
  tuba goes into its bell.
- The speech dissolves in the punch; a dry copy turns up on the lectern a little later.
- Wrong note: she plays standing on the bandstand with the tuba in her arms (it rocks to an oom-pah). A
  goose that walks up in front of her is stared at, and then a honk only makes her jump; round the back,
  outside the railings, a sneaking goose is close enough. She stands the tuba on its stand to sort her music
  and to go for punch; coming back, she tips any teddy out of it and it goes back to the tombola shelf.
- Tree lights: the mayor comes over to switch them off, and switches them off himself on his rounds. Sending
  him across the square this way empties the dais for a while.
- Top hat: the mayor takes his punch to the bench by the statue and sits facing the founder. Seated, his hat
  is within reach of a goose behind the bench; pulling it off makes him jump, then chase. The plinth is a
  few steps away. Owners take their things back off the statue when they see them there, so the boa and the
  marrow go up first and the hat last.
- Final: the scissors must be dragged by the goose to the ribbon (scissors left lying there earlier do not
  count). Before the final task is listed the ribbon only shivers.
- Finale: the ribbon falls in two, the tree lights and the lamps come on one by one, fireworks burst over
  the townhouses for about 40 seconds, and the villagers hurry to the front of the dais to cheer for about
  30 seconds before going back to the fête. Loaded again once complete, the square shows the cut ribbon and
  every light on, without the show.

Props to model: bandstand, music stand, tuba, tuba stand, great fir tree, tree lights (off and lit), tree
star, switch box and lever, dais, lectern, speech notes, scissors, scissors stand, ribbon posts, ribbon
(whole, and the two cut halves), trestle table, grand cake, plain cake, burnt cake, rosette, marrow, tombola
stall, tombola drum, teddy bear, feather boa, punch bowl, cups, founder statue, top hat, townhouse front
(three colours), fête banner.

## Web build

The browser version is the same Godot project exported with the Web preset (`export_presets.cfg`), not a
separate codebase: every level, task and model is shared. It is published to GitHub Pages by
`.github/workflows/pages.yml` on each push to `main`. Build and try it locally:

```
godot --headless --path . --export-release Web build/web/index.html
python3 -m http.server 8765 --bind 127.0.0.1 --directory build/web    # then open http://127.0.0.1:8765
```

What differs from the desktop build, and why:

- Renderer: Compatibility (WebGL 2) in place of Forward+. The toon shaders carry the fixes that make the
  two match (`toon_ambient`, `toon_linear`, the outline's CUSTOM0 check). There is no SSAO.
- Anti-aliasing: Compatibility has no screen-space AA, so `Settings` uses MSAA: 4x up to a little over
  1080p's worth of 3D pixels, 2x above that (4x at Retina size ran at about 30 fps on an M4 Air).
- No threads (`variant/thread_support=false`): a threaded build needs cross-origin isolation headers, which
  GitHub Pages cannot send. The sound bank is therefore synthesised on the main thread: with engine
  start-up, the loading page stays up for about four seconds after the download on an M4 Air.
- Audio: mixed by the engine (`audio/general/default_playback_type.web=0`), as on desktop. The web default
  of browser "samples" drops the bus reverb and limiter and left the wind bed silent.
- Keys: pause is P or Escape (Escape also leaves fullscreen). Sneak is C alone, on desktop too (Ctrl+W
  would close the tab, and on a Mac Ctrl+arrow switches desktops). Controllers use the same mapping as desktop but have not been tested in a browser.
- Pause menu settings: "Fullscreen" replaces "VSync", which the browser owns.
- Page: `tools/web/shell.html` is the loading screen (title, progress bar, key list).
- Saves and settings live in the browser's IndexedDB for the site, so they are per browser.
- Dev command-line arguments (`--shot`, `--dev-*`, a scene path) are not available in the browser.
