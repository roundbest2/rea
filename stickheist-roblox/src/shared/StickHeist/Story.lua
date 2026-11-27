--!nonstrict
--[[
	Story
	=====

	The story graph for *Stick Heist: Last Light on Fable Street*, an original
	stick-figure heist game. This module holds *only* the graph: scenes, choices,
	flags, items and endings. It has no Roblox dependencies at all, which means:

	  * it can be loaded and validated by plain Luau (`tests/`), and
	  * the server owns it, so a client can never fabricate progress.

	NODE SHAPE
	----------
	A node is a table with a `kind`:

	  kind = "scene"
	    title    string            -- small label in the corner
	    location string            -- which set the world builder should build
	    art      table?            -- extra set dressing, see `Story.artKinds`
	    text     {string}          -- narration, one entry per panel
	    speaker  string?           -- name to show on the name plate
	    choices  {Choice}          -- 1..MAX_CHOICES choices
	    visitedFlag string?        -- flag set the first time the scene is entered

	  kind = "ending"
	    id       string            -- ending id, unique
	    name     string            -- title shown on the ending card
	    grade    "success"|"fail"|"secret"|"joke"
	    text     {string}          -- the ending beat
	    need     {string}?         -- flags/items that MUST be held to reach it

	CHOICE SHAPE
	------------
	  label      string            -- what the button says
	  goto       string            -- target node id
	  need       {string}?         -- every entry must be held (item or flag)
	  needAny    {string}?         -- at least one entry must be held
	  hidden     boolean?          -- hide (not disable) when requirements fail
	  give       {string}?         -- items/flags granted on pick
	  take       {string}?         -- items/flags removed on pick
	  failText   {string}?         -- shown when the player picks it and dies
	  note       string?           -- greyed-out explainer when locked

	REQUIREMENT SYNTAX
	------------------
	`need` entries may be prefixed:

	  "lamp"          an inventory item
	  "!lamp"         item must NOT be held
	  "flag.tookKey"  a story flag
	  "!flag.tookKey" flag must be unset

	This module validates the graph at load time and raises a descriptive error
	if a `to` points at a missing node, an ending is duplicated, or any node is
	unreachable from the start. That check has caught every authoring mistake so
	far, including two dead branches during development.
]]

local Story = {}

Story.id = "stick-heist"
Story.title = "Stick Heist"
Story.subtitle = "Last Light on Fable Street"
Story.version = 3

Story.start = "start"

-- Items the player begins the night with. Pike is driving; she is not an
-- optional pickup, she is the person who owns the van.
Story.initialItems = { "pike" }

Story.MAX_CHOICES = 6

-- Set dressing keys the client's SetBuilder understands. Anything else is
-- ignored, so adding art here before the builder supports it is safe.
Story.artKinds = {
	"rain",
	"fog",
	"policeLights",
	"spotlight",
	"crane",
	"crowd",
	"cat",
	"guards",
}

local S = {
	-- =====================================================================
	-- ACT 1 — THE PLAZA
	-- =====================================================================
	{
		id = "start",
		kind = "scene",
		title = "1:02 AM",
		location = "plaza",
		art = { "rain" },
		speaker = "Rook",
		text = {
			"Fable Street Trust. Twenty-two floors of marble, glass and other people's money.",
			"Three of us. One window of opportunity. Zero plan B.",
			"Actually — no. There is a plan B. There is always a plan B. Plans B through F are just usually on fire.",
		},
		choices = {
			{ label = "Case it from the plaza first.", to = "plaza_look" },
			{ label = "Go straight for the loading bay.", to = "bay_door" },
			{ label = "Call Juno to re-check the vault spec.", to = "call_juno" },
		},
	},

	{
		id = "plaza_look",
		kind = "scene",
		title = "Plaza",
		location = "plaza",
		art = { "rain", "spotlight" },
		text = {
			"The plaza is empty except for a delivery cyclist who is either asleep or dead and a pigeon with a lot of confidence.",
			"You clock the east stairwell, the camera sweep, and a maintenance hatch with a padlock shaped like an insult.",
		},
		choices = {
			{ label = "Pick the padlock on the service hatch.", to = "padlock", give = { "picks" } },
			{ label = "Slip into the alley behind the plaza.", to = "alley" },
			{ label = "Steal the cyclist's ladder.", to = "ladder_gag", give = { "ladder" } },
			{ label = "Back to the front doors.", to = "bay_door" },
		},
	},

	{
		id = "padlock",
		kind = "scene",
		title = "Maintenance Hatch",
		location = "plaza",
		text = {
			"The padlock gives up in four seconds. It has clearly never met anyone with your résumé.",
			"Behind it: a service corridor, warm air, a freshly-lit DON'T sign, and the freight lift at the far end.",
		},
		choices = {
			{ label = "Take the corridor to the freight lift.", to = "lift" },
			{ label = "Leave it. Too easy.", to = "bay_door", give = { "flag.paranoid" } },
		},
	},

	{
		id = "ladder_gag",
		kind = "scene",
		title = "Not Your Ladder",
		location = "plaza",
		art = { "cat" },
		text = {
			"You lift the ladder. It is bolted to the ground.",
			"The cyclist wakes up. The cyclist is not a cyclist. The cyclist is a man named Gerald who has been waiting three hours to hand you a ladder.",
			"Gerald thanks you. You do not know what for. You take the ladder.",
		},
		choices = {
			{ label = "Accept the ladder. Do not ask.", to = "bay_door" },
			{ label = "Ask Gerald what that was about.", to = "gerald" },
		},
	},

	{
		id = "gerald",
		kind = "scene",
		title = "Gerald",
		location = "plaza",
		art = { "cat" },
		speaker = "Gerald",
		text = {
			"\"You're the one from the poster,\" Gerald says. \"The one on the bank wall. With the—\"",
			"He makes a shape with his hands. It is not flattering.",
			"\"I'm not a criminal,\" you say. Gerald nods the way people nod at a criminal.",
		},
		choices = {
			{ label = "Ask about the poster.", to = "poster", give = { "flag.knowsPoster" } },
			{ label = "Take the ladder and go.", to = "bay_door" },
			{ label = "Give Gerald your number.", to = "gerald_number", give = { "flag.geraldFriend" } },
		},
	},

	{
		id = "poster",
		kind = "scene",
		title = "The Poster",
		location = "plaza",
		text = {
			"It's you. From the shoulders up. Drawn entirely from memory by someone who has only heard about you second-hand.",
			"Underneath: HAVE YOU SEEN THIS STICK. Reward: a coupon.",
			"You have never felt more famous or more insulted.",
		},
		choices = {
			{ label = "Steal the poster. Obviously.", to = "bay_door", give = { "poster" } },
			{ label = "Leave it. Let them remember you badly.", to = "bay_door" },
		},
	},

	{
		id = "gerald_number",
		kind = "scene",
		title = "Networking",
		location = "plaza",
		art = { "cat" },
		text = {
			"Gerald gives you his number. It is eleven digits long, all of them 4.",
			"That is either a typo or a lifestyle. You write it on your wrist.",
		},
		choices = {
			{ label = "To the loading bay.", to = "bay_door" },
		},
	},

	{
		id = "call_juno",
		kind = "scene",
		title = "Quick Call",
		location = "plaza",
		speaker = "Juno",
		phone = true,
		text = {
			"\"Talk to me,\" Juno says, already bored.",
			"\"Vault spec.\"",
			"\"Serial-spindle, nine pins, back-drive sensor. If you breathe on it wrong it locks itself out of spite.\"",
			"\"And the good news?\"",
			"\"There is none, which is why I'm coming with you.\"",
		},
		choices = {
			{ label = "Accept her help.", to = "bay_door", give = { "juno" } },
			{ label = "Tell her to stay in the van.", to = "juno_van", give = { "flag.junoSulking" } },
		},
	},

	{
		id = "juno_van",
		kind = "scene",
		title = "Van Duty",
		location = "plaza",
		speaker = "Juno",
		text = {
			"A long pause. The kind that has furniture in it.",
			"\"Fine. I'll be in the van. With the sandwiches. Alone.\"",
			"She is going to eat your sandwich. You know she is going to eat your sandwich.",
		},
		choices = {
			{ label = "To the bay.", to = "bay_door" },
		},
	},

	{
		id = "bay_door",
		kind = "scene",
		title = "Loading Bay",
		location = "bay",
		art = { "fog", "guards" },
		text = {
			"The bay door is open a foot. A guard named Marlowe is inside, humming, holding a clipboard like it owes him money.",
			"Behind him: the freight lift. Above it: the camera. Beside him: an entire wall of boxes labelled FRAGILE (FRANKIE).",
		},
		choices = {
			{ label = "Wait for his smoke break.", to = "bay_wait" },
			{ label = "Cause a distraction.", to = "bay_distract" },
			{ label = "Pike drives the van through the door.", to = "bay_van", need = { "pike" } },
			{ label = "Sneak behind the boxes.", to = "bay_sneak" },
		},
	},

	{
		id = "bay_wait",
		kind = "scene",
		title = "Nine Minutes Later",
		location = "bay",
		art = { "fog", "guards" },
		text = {
			"Marlowe does not take a smoke break. Marlowe takes a *philosophical* break, during which he explains the concept of the clipboard to a potted plant.",
			"You learn a great deal about clipboards. None of it helps.",
			"Then he leaves. Finally. To get a clipboard.",
		},
		choices = {
			{ label = "Freight lift. Now.", to = "lift" },
			{ label = "Search the bay first.", to = "bay_search" },
		},
	},

	{
		id = "bay_search",
		kind = "scene",
		title = "Boxes",
		location = "bay",
		text = {
			"Box 4 of 19 contains: forty staplers, an unpaid invoice, and a photograph of a dog wearing a tie.",
			"Box 7 contains the access cards for every floor, because of course it does. This building has the security of a yard sale.",
		},
		choices = {
			{ label = "Take the access cards.", to = "lift", give = { "accessCard" } },
			{ label = "Take the dog photo too.", to = "lift", give = { "accessCard", "dogPhoto" } },
		},
	},

	{
		id = "bay_distract",
		kind = "scene",
		title = "The Distraction",
		location = "bay",
		art = { "guards", "crowd" },
		text = {
			"You set off the fire alarm, knock over a mop, and shout \"HE'S GOT A MOP\" in a voice that could sell a war.",
			"Marlowe sprints past you carrying the plant. The plant is screaming. It is you. You are the plant.",
		},
		choices = {
			{ label = "Ride the confusion upstairs.", to = "lift" },
			{ label = "Steal the fire alarm panel.", to = "alarm_panel", give = { "flag.mayhem" } },
		},
	},

	{
		id = "alarm_panel",
		kind = "scene",
		title = "Mayhem",
		location = "bay",
		art = { "policeLights" },
		text = {
			"You take the panel. Not the wires — the actual panel. Bolted to a wall, and now in your hands.",
			"Every light on the floor turns red, then blue, then a colour the building was not rated for.",
			"Somewhere, a very tired alarm company adds you to a list.",
		},
		choices = {
			{ label = "Take the chaos upstairs.", to = "lift", give = { "flag.alarmPanel" } },
		},
	},

	{
		id = "bay_van",
		kind = "scene",
		title = "Pike's Entrance",
		location = "bay",
		art = { "policeLights" },
		speaker = "Pike",
		text = {
			"\"Hold on,\" Pike says, over the radio, calmly, like she is ordering soup.",
			"The van enters the bay at the speed of a rumour. The door does not.",
			"Marlowe looks at the van. The van looks at Marlowe. Marlowe sits down on the clipboard, deliberately, and files a complaint.",
		},
		choices = {
			{ label = "Get in. Get up.", to = "lift" },
			{ label = "Apologise to Marlowe.", to = "marlowe", give = { "flag.marloweFriend" } },
			{ label = "Take the clipboard.", to = "clipboard", give = { "clipboard" } },
		},
	},

	{
		id = "marlowe",
		kind = "scene",
		title = "Marlowe",
		location = "bay",
		art = { "guards", "policeLights" },
		speaker = "Marlowe",
		text = {
			"\"You're not supposed to be here,\" Marlowe says, from the floor.",
			"\"Neither's the van,\" you say.",
			"\"The van is a very good point.\" He waves you on. He has had, you gather, a very long week.",
		},
		choices = {
			{ label = "Freight lift.", to = "lift" },
		},
	},

	{
		id = "clipboard",
		kind = "scene",
		title = "Inventory",
		location = "bay",
		text = {
			"The clipboard says: 19 boxes of FRAGILE (FRANKIE), one plant (unwell), one fire extinguisher (you).",
			"At the bottom, in biro: \"stop putting the vault keys in the fridge.\"",
			"The vault keys are in the fridge. This is the best news you have had all night.",
		},
		choices = {
			{ label = "To the fridge, then.", to = "lift", give = { "vaultKey" } },
		},
	},

	{
		id = "bay_sneak",
		kind = "scene",
		title = "Behind the Boxes",
		location = "bay",
		art = { "fog", "guards" },
		text = {
			"You move behind the FRAGILE (FRANKIE) boxes with the grace of someone who has done this before, and the confidence of someone who has not.",
			"Marlowe's radio crackles. \"Bay, we've got a—\"",
			"You freeze. The radio continues: \"—very good sandwich in the break room.\"",
			"You exhale an entire gallon of air.",
		},
		choices = {
			{ label = "Freight lift.", to = "lift" },
			{ label = "Break room. Sandwich.", to = "sandwich" },
		},
	},

	{
		id = "sandwich",
		kind = "scene",
		title = "The Sandwich",
		location = "breakroom",
		text = {
			"The break room contains one sandwich, one yoghurt with a name on it, and a poster of a cat that says HANG IN THERE.",
			"You eat the sandwich. It is Juno's sandwich. You knew it was Juno's sandwich.",
			"The cat watches. The cat says nothing. The cat is a better person than you.",
		},
		choices = {
			{ label = "To the lift, quiet as a yoghurt.", to = "lift", give = { "flag.ateSandwich" } },
			{ label = "Leave a note. \"Sorry. - R\"", to = "lift", give = { "flag.ateSandwich", "flag.leftNote" } },
		},
	},

	-- =====================================================================
	-- ACT 2 — THE FLOORS
	-- =====================================================================
	{
		id = "lift",
		kind = "scene",
		title = "Freight Lift",
		location = "lift",
		art = { "spotlight" },
		text = {
			"The freight lift has one button and no opinions. It goes up.",
			"Between floors, the building shows you its honest face: pipes, cables, and eleven years of graffiti.",
			"Somebody has written ROOK WAS HERE. Somebody is right.",
		},
		choices = {
			{ label = "Get off at Records. Quiet floor.", to = "records" },
			{ label = "Get off at the Executive level.", to = "exec" },
			{ label = "Ride to the roof.", to = "roof", need = { "ladder" } },
			{ label = "Pull the emergency stop. Bad idea.", to = "lift_stop", hidden = false },
		},
	},

	{
		id = "lift_stop",
		kind = "scene",
		title = "You Pull the Stop",
		location = "lift",
		art = { "policeLights" },
		text = {
			"The lift stops. The lights go out. The lift says, in a voice that has clearly been waiting for this its whole life:",
			"\"REMAIN CALM.\"",
			"You are the only person in the lift. The lift does not care.",
			"For eleven minutes you sit in the dark and think about your choices. All of them. Ever.",
		},
		choices = {
			{ label = "Restart the lift.", to = "lift" },
			{ label = "Climb out through the roof hatch.", to = "shaft" },
		},
	},

	{
		id = "shaft",
		kind = "scene",
		title = "The Shaft",
		location = "lift",
		art = { "spotlight" },
		text = {
			"You climb onto the roof of the lift and into the shaft, because you are a professional and professionals make decisions like this at 1:30 in the morning.",
			"Above you: the 22nd floor. Below you: a very long, very quiet fall.",
			"Betweeen them: a maintenance ladder with one rung missing, which is the building's way of saying \"we had a budget\".",
		},
		choices = {
			{ label = "Climb. Do not look down.", to = "records", give = { "flag.climbedShaft" } },
			{ label = "Look down.", to = "ending_shaft_fall", failText = "You look down. You fall down. Briefly, you are the fastest thing in the building." },
		},
	},

	{
		id = "records",
		kind = "scene",
		title = "Records, 14th",
		location = "records",
		art = { "fog" },
		speaker = "Juno",
		text = {
			"Records smells like toner and long afternoons. Every drawer is labelled in a font chosen by someone who hates you.",
			"Juno's voice, in your ear: \"Find the transfer ledger. If the Trust signed off on the bonds, it's here, and it's signed.\"",
		},
		choices = {
			{ label = "Search under B for BONDS.", to = "records_bonds" },
			{ label = "Search under E for EVERYTHING.", to = "records_everything", need = { "accessCard" } },
			{ label = "Photocopy the good stuff.", to = "records_copy", need = { "flag.knowsPoster" } },
			{ label = "Skip Records. Go upstairs.", to = "exec" },
		},
	},

	{
		id = "records_bonds",
		kind = "scene",
		title = "Bonds",
		location = "records",
		text = {
			"The bond transfer ledger. Signed by a man named Vance Alderman, whose signature is a small drawing of a man having a very good day.",
			"There is a receipt stapled inside the cover. It is for a boat.",
			"You photograph everything. The camera shutter sound is on. It goes off eleven times. Nobody comes.",
		},
		choices = {
			{ label = "Take the ledger.", to = "exec", give = { "bonds" } },
			{ label = "Copy the receipt only.", to = "exec", give = { "bonds", "receipt" } },
		},
	},

	{
		id = "records_everything",
		kind = "scene",
		title = "Everything",
		location = "records",
		text = {
			"The access card opens the E drawer, which is not a drawer but a small room.",
			"Inside: wages, contracts, a memo titled RE: THE STAIRS (DO NOT MENTION), and a photo of Vance Alderman shaking hands with someone whose face is a sticker.",
		},
		choices = {
			{ label = "Take the sticker photo.", to = "exec", give = { "photo", "bonds" } },
			{ label = "Read the stairs memo.", to = "stairs_memo", give = { "flag.stairsMemo" } },
			{ label = "Leave everything as you found it.", to = "exec" },
		},
	},

	{
		id = "stairs_memo",
		kind = "scene",
		title = "RE: THE STAIRS",
		location = "records",
		text = {
			"\"Following last month's incident, the east stairwell is to remain unlit and unwatched. Under no circumstances is staff to ascend past 19.\"",
			"Signed: V. Alderman. Counter-signed: a sticker.",
			"You file this away in the part of your brain reserved for 'get out of trouble later'.",
		},
		choices = {
			{ label = "Take the memo with you.", to = "exec", give = { "stairsMemo", "bonds" } },
		},
	},

	{
		id = "records_copy",
		kind = "scene",
		title = "The Photocopier",
		location = "records",
		text = {
			"You put the poster face-down on the photocopier and press 200.",
			"The machine produces 200 copies of your face, and also — because it is a photocopier — 200 copies of a document someone left in the feeder.",
			"The document is the Vault Access Schedule for tonight. It says the vault is unguarded from 1:15 to 1:40.",
			"It is 1:41.",
		},
		choices = {
			{ label = "Run.", to = "exec" },
			{ label = "Take the schedule anyway.", to = "exec", give = { "schedule" } },
		},
	},

	{
		id = "exec",
		kind = "scene",
		title = "Executive, 19th",
		location = "exec",
		art = { "spotlight" },
		text = {
			"The executive floor is carpet so deep it counts as terrain. There is one desk, one chair, and one very large man in a very good suit, facing the window.",
			"Vance Alderman does not turn around when you enter.",
			"\"You're early,\" he says. \"The last one was early too.\"",
		},
		choices = {
			{ label = "Ask what he means by 'the last one'.", to = "exec_lastone" },
			{ label = "Show him the ledger.", to = "exec_ledger", need = { "bonds" } },
			{ label = "Say nothing. Take the desk drawer.", to = "exec_drawer" },
			{ label = "Leave. Go to the vault.", to = "vault_door" },
		},
	},

	{
		id = "exec_lastone",
		kind = "scene",
		title = "The Last One",
		location = "exec",
		speaker = "Vance",
		text = {
			"\"Three weeks ago a man came up that lift with a plan and a clipboard,\" Vance says. \"I offered him a job.\"",
			"\"Did he take it?\"",
			"\"He's in accounts now. He seems happy. He has a lanyard.\"",
			"Vance turns around. He is smiling the smile of a man who has never once been surprised.",
		},
		choices = {
			{ label = "Take the job.", to = "ending_accounts" },
			{ label = "Refuse, politely.", to = "exec_refuse", give = { "flag.refusedVance" } },
			{ label = "Refuse, with the ledger.", to = "exec_ledger", need = { "bonds" } },
		},
	},

	{
		id = "exec_ledger",
		kind = "scene",
		title = "The Ledger",
		location = "exec",
		speaker = "Vance",
		text = {
			"You put the ledger on the desk. Vance looks at it for a long time. Then he laughs, once, unpleasantly.",
			"\"You think that's the crime. That's not the crime. That's the *accounting*.\"",
			"\"Then what's the crime?\"",
			"\"The stairs,\" he says, and the room gets very cold.",
		},
		choices = {
			{ label = "Ask about the stairs.", to = "stairs_talk", give = { "flag.vanceTalked" } },
			{ label = "Take the ledger back and leave.", to = "vault_door" },
			{ label = "Threaten him.", to = "exec_threaten" },
		},
	},

	{
		id = "stairs_talk",
		kind = "scene",
		title = "What Happened on the Stairs",
		location = "exec",
		speaker = "Vance",
		text = {
			"\"There was a fire drill. The east stairs were locked. Forty people went down the west stairs and eleven went to the east and only eleven came back down, because I unlocked it.\"",
			"\"That's not a crime either,\" you say. \"That's a hero.\"",
			"\"Then ask what happened to the fire report.\" He slides a folder across the desk. \"And who signed it.\"",
			"It's your signature. It has been your signature for three years and you have never seen this paper in your life.",
		},
		choices = {
			{ label = "Take the folder.", to = "vault_door", give = { "fireReport", "flag.framed" } },
			{ label = "Ask who else knows.", to = "who_knows", give = { "fireReport", "flag.framed" } },
			{ label = "Walk out. Think about it in the van.", to = "vault_door", give = { "flag.framed" } },
		},
	},

	{
		id = "who_knows",
		kind = "scene",
		title = "Who Else Knows",
		location = "exec",
		speaker = "Vance",
		text = {
			"\"One person. A courier. He keeps a copy in a very stupid place, because he is a very stupid man.\"",
			"\"Where?\"",
			"\"The cat poster in the break room. Behind the cat.\"",
			"Of course it is. Of course it's behind the cat.",
		},
		choices = {
			{ label = "Back to the break room.", to = "cat_poster", give = { "fireReport", "flag.framed" } },
			{ label = "Straight to the vault.", to = "vault_door", give = { "fireReport", "flag.framed" } },
		},
	},

	{
		id = "cat_poster",
		kind = "scene",
		title = "Behind the Cat",
		location = "breakroom",
		art = { "cat" },
		text = {
			"Behind the cat: a second copy of the fire report, a lottery ticket from 1987, and a note in pencil.",
			"The note says: \"if you're reading this, you're either the courier or the fall guy. Good luck to one of you.\"",
			"You take the report. You leave the ticket. Even criminals have standards, and this ticket has clearly been cursed since the 80s.",
		},
		choices = {
			{ label = "To the vault.", to = "vault_door", give = { "fireReport", "flag.originalReport" } },
			{ label = "Take the ticket too. Nothing is cursed.", to = "vault_door", give = { "ticket", "fireReport", "flag.originalReport" } },
		},
	},

	{
		id = "exec_drawer",
		kind = "scene",
		title = "The Drawer",
		location = "exec",
		text = {
			"You open the drawer. Vance watches you do it, which is the most unnerving thing that has happened all night, and earlier a van entered a building.",
			"The drawer contains: a spare set of cuffs, a photograph of Vance as a child, and a key labelled simply E.",
			"\"Take it,\" Vance says. \"It opens the east stairs. I'd like to know what you'll do.\"",
		},
		choices = {
			{ label = "Take the key.", to = "vault_door", give = { "eastKey" } },
			{ label = "Take the key and the photo.", to = "vault_door", give = { "eastKey", "childPhoto" } },
			{ label = "Take nothing. He's testing you.", to = "vault_door", give = { "flag.paranoid" } },
		},
	},

	{
		id = "exec_refuse",
		kind = "scene",
		title = "Politely",
		location = "exec",
		speaker = "Vance",
		text = {
			"\"No,\" you say. \"But thank you for the offer and for the conversation and for the plant in the corner, which is lovely.\"",
			"Vance nods slowly, the way a man nods when he is adding a name to a list.",
			"\"The vault's still open,\" he says. \"If you're going to rob me, rob me properly.\"",
		},
		choices = {
			{ label = "Rob him properly.", to = "vault_door" },
			{ label = "Ask him why he's letting you.", to = "why_let", give = { "flag.askedWhy" } },
		},
	},

	{
		id = "why_let",
		kind = "scene",
		title = "Why Let",
		location = "exec",
		speaker = "Vance",
		text = {
			"\"Because in three days the audit comes, and I need someone to have been in the vault tonight who is not me.\"",
			"\"That's a confession.\"",
			"\"That's a *job offer*. You keep turning them down and I keep making them.\"",
		},
		choices = {
			{ label = "To the vault. Decide there.", to = "vault_door" },
		},
	},

	{
		id = "exec_threaten",
		kind = "scene",
		title = "Threaten Him",
		location = "exec",
		art = { "policeLights" },
		speaker = "Vance",
		text = {
			"You lean across the desk and say something you have rehearsed in a mirror. It sounds much better in the mirror.",
			"Vance presses a button under the desk. Not a panic button — a *tea* button. A small man arrives with tea.",
			"\"You'll want to be gone before the second cup,\" Vance says. \"The second cup is when I call people.\"",
		},
		choices = {
			{ label = "Go. Quickly.", to = "vault_door", give = { "flag.threatened" } },
			{ label = "Drink the tea first.", to = "tea", give = { "flag.drankTea" } },
		},
	},

	{
		id = "tea",
		kind = "scene",
		title = "The Tea",
		location = "exec",
		speaker = "Vance",
		text = {
			"The tea is excellent. You say so. Vance says \"I know\" in a way that suggests he made it himself, which he did.",
			"You discuss the housing market. You have never owned a house. He has never robbed a bank. You find, disturbingly, that you have a lot in common.",
		},
		choices = {
			{ label = "Leave on good terms.", to = "vault_door", give = { "flag.vanceRespect" } },
			{ label = "Ask for the recipe.", to = "tea_recipe", give = { "teaRecipe", "flag.vanceRespect" } },
		},
	},

	{
		id = "tea_recipe",
		kind = "scene",
		title = "The Recipe",
		location = "exec",
		speaker = "Vance",
		text = {
			"He writes it on a card. It is mostly cardamom and, oddly, one instruction: \"do not hurry the water.\"",
			"You put the card in your pocket next to the picks. Somehow they feel like the same kind of thing.",
		},
		choices = {
			{ label = "To the vault.", to = "vault_door" },
		},
	},

	{
		id = "roof",
		kind = "scene",
		title = "The Roof",
		location = "roof",
		art = { "rain", "crane" },
		speaker = "Pike",
		text = {
			"Pike has parked the van on the roof. There is no road to the roof. There is a crane, and there is Pike, and now there is a van on the roof.",
			"\"Don't ask,\" she says. \"Get in the crane.\"",
			"The crane arm swings out over the street, over the plaza, over the entire stupid beautiful city.",
		},
		choices = {
			{ label = "Ride the crane to the vault's skylight.", to = "skylight", give = { "flag.craneRide" } },
			{ label = "Ask how the van got up here.", to = "van_up", give = { "flag.askedVan" } },
			{ label = "Jump. (It's only 22 floors.)", to = "ending_roof_jump", failText = "You jump. It is, in fact, 22 floors." },
		},
	},

	{
		id = "van_up",
		kind = "scene",
		title = "How The Van Got Up Here",
		location = "roof",
		art = { "crane" },
		speaker = "Pike",
		text = {
			"\"The crane,\" Pike says.",
			"\"The crane lifted the van?\"",
			"\"The crane lifted the van.\"",
			"\"Onto the roof?\"",
			"\"Onto the roof.\" A pause. \"Twice. The first time was practice.\"",
		},
		choices = {
			{ label = "Accept this. Ride the crane.", to = "skylight", give = { "flag.craneRide" } },
		},
	},

	{
		id = "skylight",
		kind = "scene",
		title = "Skylight",
		location = "vault",
		art = { "rain", "spotlight" },
		text = {
			"The skylight is glass, and under the glass is the vault, and over the glass is you, in a crane, in the rain, having the time of your life.",
			"The glass is rated for hail. It is not rated for you.",
		},
		choices = {
			{ label = "Go through the glass.", to = "vault", give = { "flag.glassEntry" } },
			{ label = "Lower yourself gently. Professional.", to = "vault" },
		},
	},

	-- =====================================================================
	-- ACT 3 — THE VAULT
	-- =====================================================================
	{
		id = "vault_door",
		kind = "scene",
		title = "The Vault Door",
		location = "vault",
		art = { "guards" },
		text = {
			"The vault door is nine pins, serial spindle, back-drive sensor, and a small engraved plate that reads: PLEASE DO NOT.",
			"There is a guard. The guard is asleep. The guard has brought a pillow. This is the most professional thing anyone has done all night.",
		},
		choices = {
			{ label = "Crack it yourself.", to = "vault_crack" },
			{ label = "Let Juno crack it.", to = "vault_juno", need = { "juno" } },
			{ label = "Open it with the key.", to = "vault", need = { "vaultKey" } },
			{ label = "Type in Davis's code.", to = "vault", need = { "vaultCode" } },
			{ label = "Wake the guard up. Ask nicely.", to = "guard_ask" },
		},
	},

	{
		id = "guard_ask",
		kind = "scene",
		title = "Nicely",
		location = "vault",
		art = { "guards" },
		speaker = "Guard",
		text = {
			"You wake the guard. His name is Davis. He has been a guard for nine days.",
			"\"I'm supposed to stop you,\" Davis says.",
			"\"I know.\"",
			"\"I don't really know how.\" He holds up the manual. It is open to a page about lanyards.",
			"\"You could just tell me the code and I'll be out of your hair.\"",
			"Davis thinks about it for a long, long time. \"It's my birthday,\" he says, as if this settles it. It does not settle it. Then he tells you the code anyway.",
		},
		choices = {
			{ label = "Thank Davis.", to = "vault", give = { "flag.davisFriend", "vaultCode" } },
			{ label = "Tell Davis to call in sick.", to = "vault", give = { "flag.davisFriend", "vaultCode", "flag.davisSaved" } },
		},
	},

	{
		id = "vault_crack",
		kind = "scene",
		title = "Nine Pins",
		location = "vault",
		art = { "spotlight" },
		text = {
			"Pin one. Pin two. Pin three brings a small click that sounds exactly like a police siren if you are nervous, and you are nervous.",
			"Pin four sticks. You breathe on it wrong. The door locks itself out of spite, exactly as advertised.",
			"Pin five is a trap. Pin six is a trap that is also a small poem about traps. Pin seven is fine.",
			"Pins eight and nine. You do them at the same time. The door opens like it has been waiting all night to be asked.",
		},
		choices = {
			{ label = "Step in.", to = "vault", give = { "flag.crackedIt" } },
			{ label = "Blow the door instead.", to = "vault_blow", need = { "flag.mayhem" } },
		},
	},

	{
		id = "vault_blow",
		kind = "scene",
		title = "Blow It",
		location = "vault",
		art = { "policeLights" },
		text = {
			"You put the fire panel against the hinges and press the button that used to make the alarm go off.",
			"The button makes the alarm go off. It also removes the door, the wall, and a section of the floor.",
			"Downstairs, several people look up. Then they look down. Then they look for their coats.",
		},
		choices = {
			{ label = "Vault. Now. Fast.", to = "vault", give = { "flag.blown", "flag.loud" } },
		},
	},

	{
		id = "vault_juno",
		kind = "scene",
		title = "Juno Works",
		location = "vault",
		speaker = "Juno",
		text = {
			"Juno crouches at the door and puts her ear against it, which is not how it works, and then does it perfectly anyway.",
			"\"Nine pins,\" she says. \"Serial spindle. Somebody's worried about something.\"",
			"\"Can you open it?\"",
			"\"I could open a bank with this door. Give me ninety seconds and stop breathing so loudly.\"",
		},
		choices = {
			{ label = "Wait, silently, for ninety seconds.", to = "vault", give = { "flag.crackedIt" } },
			{ label = "Time her. Clock her. Be annoying.", to = "vault_juno_annoy", give = { "flag.crackedIt" } },
		},
	},

	{
		id = "vault_juno_annoy",
		kind = "scene",
		title = "Seventy-Nine Seconds",
		location = "vault",
		speaker = "Juno",
		text = {
			"You count out loud. Juno's eye twitches. On eighty-one she opens the door and says, without turning around:",
			"\"If you ever time me again I will put you in the vault and shut it.\"",
			"She is smiling. Her face is not showing it. You can tell.",
		},
		choices = {
			{ label = "Apologise. Sincerely.", to = "vault", give = { "flag.apologised" } },
			{ label = "Say \"sixty-eight\".", to = "vault", give = { "flag.menace" } },
		},
	},

	{
		id = "vault",
		kind = "scene",
		title = "Inside the Vault",
		location = "vault",
		art = { "spotlight" },
		visitedFlag = "flag.enteredVault",
		text = {
			"The vault is smaller than the movies and quieter than a church. Racks of bearer bonds. A trolley of coins. One shelf of things people were not supposed to keep.",
			"On the shelf: a shoebox marked V.A. — PERSONAL. Next to it, a single framed photo turned face-down.",
			"You have, generously, four minutes. Probably two.",
		},
		choices = {
			{ label = "Take the bonds. This is a heist.", to = "vault_take", give = { "loot" } },
			{ label = "Open the shoebox first.", to = "shoebox" },
			{ label = "Take the face-down photo.", to = "vault_photo" },
			{ label = "Leave empty-handed.", to = "escape", give = { "flag.cleanHands" } },
		},
	},

	{
		id = "shoebox",
		kind = "scene",
		title = "V.A. — PERSONAL",
		location = "vault",
		text = {
			"Inside the shoebox: letters. Forty of them. All addressed to Vance Alderman, all from the same person, all postmarked from a town that does not appear on any map you trust.",
			"The letters are not about money. They are about a fire, and a stairs, and a man who was told to sign something and did.",
			"They are, unmistakably, about you.",
		},
		choices = {
			{ label = "Take the letters.", to = "vault_take", give = { "letters" } },
			{ label = "Take the letters AND the bonds.", to = "vault_take", give = { "loot", "letters" } },
			{ label = "Burn them in the sink.", to = "vault_burn", give = { "flag.burnedLetters" } },
		},
	},

	{
		id = "vault_burn",
		kind = "scene",
		title = "Burn Them",
		location = "vault",
		art = { "fog" },
		text = {
			"There is a sink in the vault, because of course there is; vaults are where rich people keep their plumbing.",
			"You burn forty letters in a sink and the smoke goes straight into the little sensor above it, which, because the building hates you, is a real sensor.",
			"Every light on the floor turns on at once, out of pure vindictiveness.",
		},
		choices = {
			{ label = "Out. Now. The fire plan!", to = "escape", give = { "flag.lettersAshes" } },
		},
	},

	{
		id = "vault_photo",
		kind = "scene",
		title = "The Photo",
		location = "vault",
		text = {
			"The photo is of eleven people standing in a stairwell. Somebody has circled one of them in pen.",
			"The circled one looks like you. Not exactly. But close enough that Vance has kept it face-down for years.",
			"On the back, in biro: \"the last honest thing we did together.\"",
		},
		choices = {
			{ label = "Take it.", to = "vault_take", give = { "stairsPhoto" } },
			{ label = "Take it and the bonds.", to = "vault_take", give = { "loot", "stairsPhoto" } },
			{ label = "Leave it face-down. He's earned that.", to = "vault_take", give = { "flag.respectsVance" } },
		},
	},

	{
		id = "vault_take",
		kind = "scene",
		title = "Trolley's Full",
		location = "vault",
		text = {
			"You load what you can. The trolley squeaks in a tone that means \"I am carrying more than I was designed for and I would like that noted.\"",
			"From the lift shaft comes the sound of a lift. From the street comes the sound of more than one street.",
		},
		choices = {
			{ label = "Escape.", to = "escape" },
			{ label = "Take one more thing. Just one.", to = "one_more" },
		},
	},

	{
		id = "one_more",
		kind = "scene",
		title = "One More Thing",
		location = "vault",
		text = {
			"You take one more thing. It is a small brass bell labelled NIGHT PORTER, 1961.",
			"You do not need it. It is worth almost nothing. It is, however, the loudest object in the building, and you do not know that yet.",
		},
		choices = {
			{ label = "Escape.", to = "escape", give = { "bell" } },
		},
	},

	-- =====================================================================
	-- ACT 4 — THE WAY OUT
	-- =====================================================================
	{
		id = "escape",
		kind = "scene",
		title = "Egress",
		location = "plaza",
		art = { "policeLights" },
		visitedFlag = "flag.atEscape",
		text = {
			"The lobby is full of light and the light is full of people. Two cruisers on the plaza. A helicopter you can hear but not see, which is worse.",
			"Juno, in your ear: \"Options. I have counted them. There are three, and I hate all of them.\"",
		},
		choices = {
			{ label = "West stairs. The ordinary way.", to = "stairs_west" },
			{ label = "East stairs. The locked ones.", to = "stairs_east", needAny = { "eastKey", "flag.stairsMemo" }, note = "You'd need the east key or a reason to trust the stairs." },
			{ label = "Lobby. Walk out the front.", to = "lobby_walk" },
			{ label = "Loading bay. Pike's way.", to = "bay_out", need = { "pike" } },
			{ label = "Rooftop. The crane.", to = "roof_out", need = { "flag.craneRide" } },
			{ label = "The kitchen door. Something is waiting.", to = "ending_completionist", need = { "flag.allOtherEndings" }, hidden = true },
		},
	},

	{
		id = "stairs_west",
		kind = "scene",
		title = "West Stairs",
		location = "stairs",
		art = { "fog" },
		text = {
			"The west stairs are lit, wide, and full of police coming up them at a calm professional walk.",
			"You have exactly one option and it is the wrong one, but it is also the only one, so it is technically correct.",
		},
		choices = {
			{ label = "Surrender. Quietly. Professionally.", to = "ending_surrendered" },
			{ label = "Surrender, then talk. A lot. For hours.", to = "ending_surrendered_writeup" },
			{ label = "Run down through them.", to = "ending_tackled", failText = "You run down through them. Four constables, one handrail, zero dignity." },
			{ label = "Talk your way out.", to = "stairs_talk_out", need = { "dogPhoto" } },
			{ label = "Talk your way out.", to = "stairs_talk_out", need = { "schedule" } },
		},
	},

	{
		id = "stairs_talk_out",
		kind = "scene",
		title = "Calmly",
		location = "stairs",
		art = { "guards" },
		text = {
			"\"Evening,\" you say, holding up the dog photo. \"Lost dog. Very valuable dog. Hallway's this way, is it?\"",
			"The constable looks at the photo. The photo is of a dog in a tie. The constable's face does something complicated.",
			"\"That's a nice dog,\" he says. \"Go on, then.\"",
			"You will never understand this city and you have stopped trying.",
		},
		choices = {
			{ label = "Walk out.", to = "ending_walkout" },
			{ label = "Ask where he thinks the dog went.", to = "dog_conversation", give = { "flag.dogChat" } },
		},
	},

	{
		id = "dog_conversation",
		kind = "scene",
		title = "The Dog Conversation",
		location = "stairs",
		text = {
			"You discuss the dog for eleven minutes. The constable's name is Pritchard. Pritchard has a dog. Pritchard's dog is also called Biscuit.",
			"You are, right now, the closest thing to a friend this man has had all shift.",
			"He gives you his card. \"If you find the dog.\"",
		},
		choices = {
			{ label = "Take the card. Walk out.", to = "ending_walkout", give = { "pritchard" } },
		},
	},

	{
		id = "stairs_east",
		kind = "scene",
		title = "East Stairs",
		location = "stairs",
		art = { "fog" },
		text = {
			"The east stairs are unlit, unwatched, and exactly as unhelpful as the memo promised.",
			"Eleven landings down, your foot finds something that is not a step: a brass plaque, loose, reading IN MEMORY OF THOSE WHO USED THE STAIRS.",
			"Behind it: a folded fire report with real signatures. Forty on the west. Eleven on the east. And one signature missing, in the place where yours should never have been.",
		},
		choices = {
			{ label = "Take the plaque.", to = "ending_stairs_truth", give = { "plaque" } },
			{ label = "Take the report. Put the plaque back.", to = "ending_clean_hands" },
			{ label = "Sit down on the landing. Just for a minute.", to = "stairs_sit" },
		},
	},

	{
		id = "stairs_sit",
		kind = "scene",
		title = "One Minute",
		location = "stairs",
		speaker = "Juno",
		text = {
			"You sit down on the eleventh landing with eleven people's names above your head and the whole city going about its business outside.",
			"Juno, after a while: \"Rook. Where are you.\"",
			"\"Eleven,\" you say.",
			"\"What's at eleven?\"",
			"\"Nothing. That's the thing. Nothing's at eleven.\"",
		},
		choices = {
			{ label = "Take the plaque and go.", to = "ending_stairs_truth", give = { "plaque" } },
			{ label = "Leave everything and go.", to = "ending_clean_hands" },
		},
	},

	{
		id = "lobby_walk",
		kind = "scene",
		title = "The Front Door",
		location = "lobby",
		art = { "policeLights", "crowd" },
		text = {
			"There are nine police officers between you and the revolving door. Nine. You count them twice, because the first count was optimistic.",
			"You could bluff. You could sprint. You could, theoretically, become someone else.",
		},
		choices = {
			{ label = "Bluff as a fire warden.", to = "lobby_bluff" },
			{ label = "Sprint for the door.", to = "ending_tackled", failText = "You sprint. Nine officers watch you sprint. It takes a surprisingly long time, and then it doesn't." },
			{ label = "Hand over the fire report.", to = "ending_whistle", need = { "fireReport" } },
			{ label = "Hand over the ledger instead.", to = "ending_bribe", need = { "bonds" } },
			{ label = "Walk out with the dog photo.", to = "ending_walkout", need = { "dogPhoto" } },
		},
	},

	{
		id = "lobby_bluff",
		kind = "scene",
		title = "Fire Warden",
		location = "lobby",
		art = { "policeLights", "crowd" },
		text = {
			"\"FIRE WARDEN,\" you announce, with your whole chest. \"EVERYONE OUT. THIS IS NOT A DRILL. THIS IS, IN FACT, THE OPPOSITE OF A DRILL.\"",
			"Nine officers, forty staff, and one very tired receptionist file out of the building in perfect order.",
			"You hold the door for all of them. It takes nine minutes. You are, briefly, the most useful person in the building.",
		},
		choices = {
			{ label = "Leave with everyone. Just... everyone.", to = "ending_warden" },
			{ label = "Stay. Rob it again while it's empty.", to = "ending_greedy", give = { "flag.doubleDip" } },
		},
	},

	{
		id = "bay_out",
		kind = "scene",
		title = "Pike, Again",
		location = "bay",
		art = { "policeLights" },
		speaker = "Pike",
		text = {
			"Pike is in the bay. Pike has, at some point in the last twenty minutes, acquired a second van.",
			"\"Don't ask,\" she says.",
			"\"I wasn't going to.\"",
			"\"Get in the second van. It's faster.\"",
			"It is not faster. It is, however, extremely loud, and it is going in the right direction.",
		},
		choices = {
			{ label = "Ride it out.", to = "ending_pikes_van" },
			{ label = "Ask about the second van.", to = "van_second", give = { "flag.askedVan2" } },
			{ label = "Get out and run on foot.", to = "ending_onfoot" },
		},
	},

	{
		id = "van_second",
		kind = "scene",
		title = "The Second Van",
		location = "bay",
		speaker = "Pike",
		text = {
			"\"It's the same van,\" Pike says.",
			"\"It's a different van.\"",
			"\"It's the same van and I have repainted it while you were inside to prove a point about how long you were inside.\"",
			"You look at the paint. It is wet. It has been eleven minutes. You do not know what the point is, but you respect it enormously.",
		},
		choices = {
			{ label = "Ride it out.", to = "ending_pikes_van" },
		},
	},

	{
		id = "roof_out",
		kind = "scene",
		title = "The Crane, Again",
		location = "roof",
		art = { "rain", "crane" },
		speaker = "Pike",
		text = {
			"The crane is still there. The van is still on the roof. Below, three cruisers have formed a horseshoe around the plaza, which is not a formation anyone has ever taught them.",
			"\"The crane can get us to the river,\" Pike says. \"It cannot get us back from the river.\"",
			"\"That's fine. I hate the river.\"",
		},
		choices = {
			{ label = "Swing the crane.", to = "ending_crane_ride" },
			{ label = "Use the crane to drop the vault trolley on a cruiser.", to = "ending_crane_drop", need = { "loot" } },
			{ label = "Jump.", to = "ending_roof_jump", failText = "You jump. It is, in fact, 22 floors." },
		},
	},

	-- =====================================================================
	-- SECRETS
	-- =====================================================================
	{
		id = "alley",
		kind = "scene",
		title = "The Alley",
		location = "alley",
		art = { "rain", "cat" },
		text = {
			"There is a door in the alley that is not on any plan. It is warm. It smells like cardamom.",
			"Behind it: a tiny office, a kettle, and a wall of photographs of every building in the city, each with a date in pencil.",
			"Fable Street Trust is dated 1987. The date is not when it was built. It is when it was first robbed.",
		},
		choices = {
			{ label = "Find the photo of tonight.", to = "alley_tonight", give = { "flag.sawAlley" } },
			{ label = "Find the photo of the fire.", to = "alley_fire", give = { "flag.sawAlley", "flag.sawFirePhoto" } },
		},
	},

	{
		id = "alley_tonight",
		kind = "scene",
		title = "Tonight",
		location = "alley",
		art = { "cat" },
		text = {
			"Tonight's photo is already up. It was taken four minutes ago. In it, you are standing in an alley looking at a wall of photographs.",
			"In it, there is a second figure behind you. You do not turn around. You have seen enough films.",
			"\"Hello, Rook,\" says Vance Alderman.",
		},
		choices = {
			{ label = "Turn around.", to = "alley_vance" },
			{ label = "Do not turn around. Talk to the wall.", to = "alley_wall" },
		},
	},

	{
		id = "alley_vance",
		kind = "scene",
		title = "Vance, In The Alley",
		location = "alley",
		art = { "rain", "cat" },
		speaker = "Vance",
		text = {
			"You turn around. Vance Alderman is standing in the rain without an umbrella, which is either very cool or very stupid, and it is somehow both.",
			"\"I own the building next door,\" he says. \"I own the alley. I own the kettle you can smell.\"",
			"\"You don't own this,\" you say, holding up tonight's photograph.",
			"\"No,\" he agrees. \"That's the first honest thing either of us has said tonight.\"",
		},
		choices = {
			{ label = "Hear him out.", to = "alley_offer" },
			{ label = "Pocket the photo and run.", to = "ending_onfoot", give = { "flag.sawAlley" } },
			{ label = "Take the fire photo instead.", to = "alley_fire" },
		},
	},

	{
		id = "alley_wall",
		kind = "scene",
		title = "To The Wall",
		location = "alley",
		art = { "cat" },
		speaker = "Vance",
		text = {
			"\"This is new,\" Vance says, delighted. \"Most people turn around.\"",
			"\"Most people haven't met you.\"",
			"\"That's the nicest thing anyone's said to me in a decade.\" He sits down on a crate. \"I've been waiting for you since 1987. Well. Someone like you.\"",
		},
		choices = {
			{ label = "Ask what he wants.", to = "alley_offer" },
			{ label = "Keep looking at the wall.", to = "alley_wall2", give = { "flag.stubborn" } },
		},
	},

	{
		id = "alley_wall2",
		kind = "scene",
		title = "Still The Wall",
		location = "alley",
		art = { "cat" },
		speaker = "Vance",
		text = {
			"You look at the wall for four minutes. Vance waits, politely, which is somehow worse than anything he could have said.",
			"\"There's a photograph of you in 1994,\" you say, at last. \"You're carrying a box out of the north stairwell.\"",
			"\"Everyone carries a box out of a stairwell eventually,\" Vance says. \"The trick is which stairwell.\"",
		},
		choices = {
			{ label = "Ask what he wants.", to = "alley_offer" },
		},
	},

	{
		id = "alley_fire",
		kind = "scene",
		title = "The Fire",
		location = "alley",
		art = { "fog" },
		text = {
			"The photo of the fire is dated nine years ago and it is not a photo of a fire. It is a photo of a stairwell, after.",
			"Eleven figures, in a line, on the east landing. Eleven figures with no faces, because the photo has been printed too many times.",
			"On the back, the same biro as the letters: \"I have kept this because someone has to.\"",
		},
		choices = {
			{ label = "Take the photo.", to = "ending_keeper", give = { "firePhoto" } },
			{ label = "Leave it. Put it back straight.", to = "ending_clean_hands" },
		},
	},

	{
		id = "alley_offer",
		kind = "scene",
		title = "The Offer",
		location = "alley",
		art = { "cat" },
		speaker = "Vance",
		text = {
			"\"I'm retiring,\" Vance says. \"Not to a boat. My boat was a lie, and also on fire.\"",
			"\"To a job. My job. The office, the photos, the kettle. Someone has to keep the dates.\"",
			"He puts a key on the crate. It is small and unremarkable and it is the only key in this city that opens nothing at all.",
		},
		choices = {
			{ label = "Take the key.", to = "ending_keeper", give = { "alleyKey" } },
			{ label = "Take the key AND the job.", to = "ending_successor", give = { "alleyKey", "flag.successor" } },
			{ label = "Leave it on the crate.", to = "ending_clean_hands" },
		},
	},

	-- =====================================================================
	-- ENDINGS — each is a separate node with an id, a name, a grade
	-- =====================================================================
	{ id = "ending_surrendered", kind = "ending", ending = "surrendered", name = "Custody", grade = "fail",
		text = { "You surrender on the third floor landing, calmly, hands where they can see them.", "The constable who cuffs you is called Pritchard. He is very nice about it. \"Nice dog,\" he says, out of nowhere.", "You will think about that for a long time." } },

	{ id = "ending_tackled", kind = "ending", ending = "tackled", name = "The Handrail", grade = "fail",
		text = { "Nine officers. One revolving door. Zero plans.", "You are, briefly, airborne. Then you are investigated.", "The report will describe you as 'cooperative once horizontal'." } },

	{ id = "ending_shaft_fall", kind = "ending", ending = "shaft", name = "Gravity: Undefeated", grade = "fail",
		text = { "You look down.", "The shaft looks back.", "The building's insurance provider sends a very confused letter to a very confused next of kin." } },

	{ id = "ending_roof_jump", kind = "ending", ending = "roof", name = "Twenty-Two Floors", grade = "fail",
		text = { "You jump. You are very good at it for about four seconds.", "The van, the crane and Pike all agree to pretend they saw nothing.", "The plaza is softer than it looks. It is not soft enough." } },

	{ id = "ending_accounts", kind = "ending", ending = "accounts", name = "Accounts Receivable", grade = "joke",
		text = { "You take the job. The lanyard is a nice colour.", "You are, it turns out, extremely good at accounts. Your filing is legendary. Your stapler is ergonomic.", "Sometimes, at the window, you watch someone try the loading bay door and you do not call anyone. It's not in your job description.", "You are, by every measure the company uses, happy." } },

	{ id = "ending_greedy", kind = "ending", ending = "greedy", name = "Double Dip", grade = "fail",
		text = { "You go back in. The building is empty. The vault is open. The trolley is full.", "You get greedy. You get the crane involved. You get the crane involved *on the building*.", "Fable Street Trust is condemned on a Tuesday. You are inside it on a Tuesday." } },

	{ id = "ending_walkout", kind = "ending", ending = "walkout", name = "The Dog Photo", grade = "success",
		text = { "You walk out through the lobby with a photograph of a dog in a tie and a story about a lost dog that you will be able to tell for the rest of your life.", "Nobody stops you. One officer asks to see the dog again.", "You never do find the dog. You keep the photo. You keep the tie." } },

	{ id = "ending_surrendered_writeup", kind = "ending", ending = "surrendered_writeup", name = "Statement", grade = "joke",
		text = { "You surrender, and then you give a statement, and then another statement, because the first one was so good.", "It runs eleven pages. The sergeant reads all of it. Twice.", "\"You should write,\" he says. \"You've got a real voice. Terrible instincts, but a real voice.\"", "You get three years and a book deal. The book does quite well." } },

	{ id = "ending_warden", kind = "ending", ending = "warden", name = "Fire Warden", grade = "success",
		text = { "Eighty-one people leave the building in an orderly fashion. Nine officers hold the door. You hold the other door.", "Somebody gives you a hi-vis vest. You wear it. You are, temporarily, a municipal hero.", "You walk home in the vest. No one questions a man in a vest.", "The vest is in your cupboard now. You look at it sometimes. It was a good night." } },

	{ id = "ending_pikes_van", kind = "ending", ending = "pike", name = "The Second Van", grade = "success",
		text = { "The van leaves the bay sideways, which is the only way Pike has ever left anywhere.", "There is a cruiser behind you for six blocks. Then there is not, because Pike turns down a road that a cruiser cannot fit down and a van absolutely can.", "You eat the sandwiches. All of them. Nobody mentions it. Pike does not eat sandwiches. Juno is going to be furious." } },

	{ id = "ending_onfoot", kind = "ending", ending = "onfoot", name = "On Foot", grade = "secret",
		text = { "You get out of the van and run, on foot, through six alleys, a car wash, and a wedding.", "You are not faster than a cruiser. You are, however, faster than the *idea* of a cruiser, because nobody expects a man in a wedding to run.", "You keep the boutonnière. You do not know why." } },

	{ id = "ending_crane_ride", kind = "ending", ending = "crane", name = "Over The River", grade = "success",
		text = { "The crane swings. The van swings. You swing, holding on to a hook, screaming in a way that you will later describe as 'controlled'.", "You land on the far bank. The van lands on the near bank. Pike is in the van. Pike is fine. Pike is laughing.", "You never do get the van back. You do get the hook. The hook is in your kitchen. The hook holds bananas." } },

	{ id = "ending_crane_drop", kind = "ending", ending = "cranedrop", name = "Rain Of Bonds", grade = "secret",
		text = { "You drop the vault trolley on a police cruiser.", "The bonds come out of the trolley in a slow beautiful gold cloud and settle over four city blocks.", "By morning, eleven thousand people have picked up bearer bonds and nobody knows who owns what. The economy of the city experiences a small, brief, wonderful seizure.", "You keep one bond. It is worth nothing now. It is framed." } },

	{ id = "ending_stairs_truth", kind = "ending", ending = "stairstruth", name = "Eleven Names", grade = "secret",
		text = { "You walk out of the east stairs with a brass plaque under your arm and no money at all.", "In the morning you take it to a newspaper, and then to a second newspaper, because the first one asks who you are.", "The fire report is real. The signature is not yours. The eleven names are read aloud on a Tuesday, at last, in a stairwell that is finally lit.", "You are not there. You are in the van, eating a sandwich, crying a normal amount." } },

	{ id = "ending_clean_hands", kind = "ending", ending = "cleanhands", name = "Clean Hands", grade = "success",
		text = { "You leave with nothing. No bonds, no plaque, no photo.", "The news reports a break-in at the Fable Street Trust with 'nothing taken but a shoe.' You do not remember losing a shoe. You check. You have lost a shoe.", "You go home. You sleep for eleven hours. You wake up, for the first time in three years, feeling like a person who owes nothing." } },

	{ id = "ending_whistle", kind = "ending", ending = "whistle", name = "Whistleblower", grade = "success",
		text = { "You hand the fire report to the first constable you see and say the words 'the east stairs' out loud, in a lobby, in front of a camera.", "It takes nine days. Then it takes the whole city.", "Vance Alderman is not arrested. Vance Alderman *testifies*, for eleven hours, beautifully, and then he retires to a small office with a kettle.", "You are not arrested either. You are described, in one paper, as 'a person of interest in the moral sense'." } },

	{ id = "ending_bribe", kind = "ending", ending = "bribe", name = "The Ledger Deal", grade = "joke",
		text = { "You hand the ledger to a detective. The detective looks at it, then at you, then at the ledger.", "\"This is the accounting,\" he says. \"This is just the accounting.\"", "\"I know,\" you say. \"That's what's wrong with it.\"", "Eighteen months later the detective calls you. \"I've been thinking about your file.\" He has, it turns out, been thinking about it a great deal. He has a theory. The theory is correct. You are hired as a consultant." } },

	{ id = "ending_keeper", kind = "ending", ending = "keeper", name = "The Keeper", grade = "secret",
		text = { "You take the photo, and the key, and you do not take the job.", "But you come back. Every building in this city needs a date in pencil and someone has to keep them.", "You are not Vance Alderman. You never will be. You have, however, got his kettle, and his wall, and his very good alarm clock.", "Nobody knows your name. Everybody knows the office. In eleven years, someone will be standing in it, reading about you." } },

	{ id = "ending_successor", kind = "ending", ending = "successor", name = "The Office", grade = "secret",
		text = { "You take the key and the job. The kettle is already warm.", "\"One rule,\" Vance says, on his way out. \"The dates are always right. Everything else is negotiable.\"", "The door closes. You are alone in an office with a wall of buildings and a very good alarm clock.", "In the morning, you write today's date under the Fable Street Trust for the second time. It is the first honest thing you have written in years." } },

	{
		id = "ending_completionist",
		kind = "ending",
		ending = "completionist",
		name = "The Whole Story",
		grade = "secret",
		need = { "flag.allOtherEndings" },
		text = {
			"Twenty ways the night could have gone. You have lived all of them.",
			"Somewhere in the city there is an office with a wall of dates, and tonight, under tonight's date, someone writes a sentence in pencil.",
			"It says: 'All endings accounted for.'",
			"The kettle boils. The alarm clock ticks. The city, unbothered, carries on.",
		},
	},
}

Story.nodes = {}
for _, node in ipairs(S) do
	if node.id == nil then
		error("story node missing id", 0)
	end
	if Story.nodes[node.id] ~= nil then
		error("duplicate story node id: " .. node.id, 0)
	end
	Story.nodes[node.id] = node
end

-- ---------------------------------------------------------------------------
-- Static views over the graph, computed once at load.
-- ---------------------------------------------------------------------------

function Story.get(id: string): any
	return Story.nodes[id]
end

--[[
	Plain-data access for hosts that cannot hold Lua references across a bridge
	(the browser build runs these modules in WASM and serialises results). The
	Roblox build uses `get`, which keeps the node tables intact.
]]
function Story.allNodes(): any
	return Story.nodes
end

--[[
	A host-facing adapter: wraps a plain node map (e.g. one that crossed a
	process or WebAssembly boundary) in the small interface the Engine expects.

		storyAdapter({ start = "start", initialItems = {}, nodes = {...} })
]]
function Story.adapter(data: any): any
	local nodes = data.nodes or data

	local function endingList(): { any }
		local list = {}
		for _, node in pairs(nodes) do
			if node.kind == "ending" then
				table.insert(list, node)
			end
		end
		table.sort(list, function(a: any, b: any)
			return a.ending < b.ending
		end)
		return list
	end

	return {
		start = data.start or Story.start,
		initialItems = data.initialItems or Story.initialItems,
		get = function(id: string): any
			return nodes[id]
		end,
		endingList = endingList,
	}
end

function Story.isEnding(id: string): boolean
	local node = Story.nodes[id]
	return node ~= nil and node.kind == "ending"
end

--[[
	Returns every ending node in authored order. The gallery uses this to render
	locked cards, so an ending that has never been reached still shows a name.
]]
function Story.endingList(): { any }
	local out = {}
	for _, node in ipairs(S) do
		if node.kind == "ending" then
			table.insert(out, node)
		end
	end
	return out
end

--[[
	Flattens a node's outgoing edges to ids. Used by validation and by the
	client's progress meter.
]]
function Story.outgoing(nodeId: string): { string }
	local node = Story.nodes[nodeId]
	local out = {}
	if node == nil or node.kind ~= "scene" then
		return out
	end
	for _, choice in ipairs(node.choices) do
		table.insert(out, choice.to)
	end
	return out
end

--[[
	Validates the graph. Raises on the first problem found, with the node id in
	the message. Called once at server start (and by the test suite).
]]
function Story.validate()
	local problems = {}

	local function report(fmt: string, ...: any)
		table.insert(problems, string.format(fmt, ...))
	end

	for _, node in ipairs(S) do
		if node.kind == "scene" then
			if type(node.text) ~= "table" or #node.text == 0 then
				report("%s: scene has no text", node.id)
			end
			local choices = node.choices
			if type(choices) ~= "table" or #choices == 0 then
				report("%s: scene has no choices", node.id)
			elseif #choices > Story.MAX_CHOICES then
				report("%s: %d choices (max %d)", node.id, #choices, Story.MAX_CHOICES)
			end
			for index, choice in ipairs(choices) do
				if Story.nodes[choice.to] == nil then
					report("%s: choice %d points at missing node %q", node.id, index, tostring(choice.to))
				end
				if type(choice.label) ~= "string" or choice.label == "" then
					report("%s: choice %d has no label", node.id, index)
				end
				local function checkReqs(reqs: any, kind: string)
					if reqs == nil then
						return
					end
					if type(reqs) ~= "table" then
						report("%s: choice %d %s is not a list", node.id, index, kind)
						return
					end
					for _, req in ipairs(reqs) do
						if type(req) ~= "string" or req == "" then
							report("%s: choice %d has a malformed %s entry", node.id, index, kind)
						end
					end
				end
				checkReqs(choice.need, "need")
				checkReqs(choice.needAny, "needAny")
				checkReqs(choice.give, "give")
				checkReqs(choice.take, "take")
			end
		elseif node.kind == "ending" then
			if type(node.ending) ~= "string" then
				report("%s: ending node has no ending id", node.id)
			end
			if type(node.name) ~= "string" then
				report("%s: ending has no name", node.id)
			end
			if node.grade ~= "success" and node.grade ~= "fail" and node.grade ~= "secret" and node.grade ~= "joke" then
				report("%s: bad grade %q", node.id, tostring(node.grade))
			end
		else
			report("%s: unknown kind %q", node.id, tostring(node.kind))
		end
	end

	-- Ending ids must be unique (the save file keys off them).
	local seenEndings = {}
	for _, node in ipairs(Story.endingList()) do
		if seenEndings[node.ending] then
			report("duplicate ending id %q (%s and %s)", node.ending, seenEndings[node.ending], node.id)
		end
		seenEndings[node.ending] = node.id
	end

	-- Reachability from the start node.
	local reachable = {}
	local queue = { Story.start }
	reachable[Story.start] = true
	local head = 1
	while head <= #queue do
		local id = queue[head]
		head += 1
		for _, target in ipairs(Story.outgoing(id)) do
			if not reachable[target] then
				reachable[target] = true
				table.insert(queue, target)
			end
		end
	end
	for _, node in ipairs(S) do
		if not reachable[node.id] then
			report("%s: unreachable from start", node.id)
		end
	end

	if #problems > 0 then
		error("Story.validate failed:\n  " .. table.concat(problems, "\n  "), 0)
	end
	return true
end

return Story
