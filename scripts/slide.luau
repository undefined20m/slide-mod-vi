-- Slide 0.36.26 for GTA VI (game build 1.0.2.1), a Luau script for VISE 0.9.0 or newer.
-- MIT licence, see slide/LICENSE.txt.
--
--   Run, then press Ctrl (B on a controller): you slide along the ground.
--   Optional dives are off by default. Turn on Enable dives to use double-tap Space.
--
-- It uses the game's own moves for sliding down a slope. You slow down on the flat, go on for longer downhill, and stop at
-- walls and edges, sweep people off their feet, then get up with the move the game has for that, still going forward. Nothing you press cuts it short. You can
-- aim and shoot during it: the slide lies on top of the game's own controls, which go on underneath, so it is the game that
-- aims and shoots. It goes by the game's own time, so slow motion slows it down with everything else.
-- Settings: VISE menu (F4 / Insert), window "Slide". Saving this file reloads it in game.

local LOCOMOTION = "gameplay@locomotion@male_generic@"
local SET = LOCOMOTION .. "terrain@sliding@normal@"
local ENTER = { dict = SET .. "enter@run", clip = "enter_fwd_0", s = 1.5 }
local RISE = { dict = SET .. "exit@run", clip = "start_fwd_45", rate = 1.4 } -- it turns by 45 degrees: the heading is held
local STYLES = {
    { name = "low", dict = SET .. "var_a@low_intensity", clip = "slide_low" },
    { name = "fast", dict = SET .. "var_a@high_intensity", clip = "slide_high" },
}
-- Keys you can choose. Not the ones for walking, aiming and shooting, Esc, or the keys that open the VISE menu.
local KEYS = string.split("B C E F G H I J K L M N O P Q R T U V X Y Z 0 1 2 3 4 5 6 7 8 9 F1 F2 F3 F5 F6 F7 F8 F9 F10 F11 F12 "
    .. "SPACE SHIFT CTRL ALT TAB CAPSLOCK BACKSPACE ENTER UP DOWN LEFT RIGHT HOME END PAGEUP PAGEDOWN DELETE MMB MOUSE4 MOUSE5 "
    .. "NUMPAD0 NUMPAD1 NUMPAD2 NUMPAD3 NUMPAD4 NUMPAD5 NUMPAD6 NUMPAD7 NUMPAD8 NUMPAD9", " ")
local PADS = { "A", "B", "X", "Y", "LB", "RB", "LS", "RS", "DPAD_UP", "DPAD_DOWN", "DPAD_LEFT", "DPAD_RIGHT", "off" }
local END_SPEED = 3.2 -- m/s: slower than this you get up
local KEEP = 0.85 -- of your running speed is left at the end of a slide when you sprint on: the get-up runs you back up
local RUN_OUT = 3.6 -- m/s while getting up, if you hold a direction
local AIM_HANDOFF = 0.6 -- controls unlock here. Keep the hand guided until the game actually aims.
local SPRINT = vise.joaat("INPUT_SPRINT")
local DEFAULTS: { [string]: any } = { on = true, key = "CTRL", pad = "B", need = 4.5, push = 0.92, length = 0.82, rate = 1.4, rise = 0.9, style = 1, aim = true, zoom = 1.15, follow = true, arms = true, focus = true, focus_costs = true, focus_ends = true, sweep = true, sweep_power = 1, sweep_hurt = 5 }

-- Held off while you slide; GUN only while the game's own aiming isn't on.
local OFF: { number }, GUN: { number } = {}, {}
for _, n in { "MELEE_ATTACK", "MELEE_GRAPPLE", "MELEE_BLOCK", "JUMP", "DUCK", "COVER", "ENTER", "DIVE", "INTERACT_LOCKON", "LOOT", "PICKUP", "PHONE", "TOGGLE_HOLSTER" } do
    table.insert(OFF, vise.joaat("INPUT_" .. n))
end
for _, n in { "AIM", "AIM_IN_AIR", "ATTACK", "RELOAD" } do
    table.insert(GUN, vise.joaat("INPUT_" .. n))
end

DEFAULTS.slides, DEFAULTS.dive = true, false
DEFAULTS.focus_slide = 20
DEFAULTS.distance = 4.6 -- metres before getting up, zero uses the normal slowdown alone
local cfg: { [string]: any } = {}
local changed: number? = nil
local saved = vise.storage.get("settings")
for k, v in DEFAULTS do
    cfg[k] = if type(saved) == "table" and type(saved[k]) == type(v) then saved[k] else v
end
cfg.style = math.clamp(math.floor(cfg.style), 1, #STYLES)
if cfg.key == "LALT" then
    cfg.key = "ALT"
end
if not table.find(KEYS, cfg.key) then
    cfg.key = DEFAULTS.key
end
if not table.find(PADS, cfg.pad) then
    cfg.pad = DEFAULTS.pad
end
if type(saved) == "table" and saved.distance == nil and math.abs(cfg.push - 1.30) < 0.001 then
    cfg.push = DEFAULTS.push -- the old default: a jump to 1.3 times your speed looked like being pulled by the feet
end
cfg.focus_slide = math.clamp(cfg.focus_slide, 0, 50)
cfg.distance = math.clamp(cfg.distance, 0, 20)

-- Seconds of game time: it stands still while the game is paused and runs slower in slow motion.
local clock = 0.0
local function now(): number
    return clock
end

local LOG_DETAILS = false -- true: every slide is written to vise.log, with numbers. For finding faults
local function detail(text: string)
    if LOG_DETAILS then
        vise.log(text)
    end
end

local told: { [string]: boolean } = {}
local function log_once(text: string)
    if not told[text] then
        told[text] = true
        vise.log("slide: " .. text)
    end
end

local function call(name: string, sig: string, ...: any): (any, any, any)
    local ok, a, b, c = pcall(vise.native.call, name, sig, ...)
    if not ok then
        log_once(name .. " failed: " .. tostring(a))
        return nil, nil, nil
    end
    return a, b, c
end

local function anim(what: string, ...: any): any
    local ok, r = pcall(vise.anim[what], ...)
    if not ok then
        log_once("animation " .. what .. " failed: " .. tostring(r))
        return nil
    end
    return r
end

-- What a line from a to b hits: where, and how much that faces up.
local function probe(ax: number, ay: number, az: number, bx: number, by: number, bz: number, ignore: string): (number?, number, number, number, string?, number, number)
    local test = call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", ax, ay, az, bx, by, bz, -1, ignore, 4)
    if type(test) == "number" and test > 0 then
        local hit, pos, normal, ent = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
        local status = call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", test, hit, pos, normal, ent, false)
        if status == 2 and buffer.readu8(hit, 0) ~= 0 then
            return buffer.readf32(pos, 0), buffer.readf32(pos, 4), buffer.readf32(pos, 8), buffer.readf32(normal, 8), buffer.readstring(ent, 0, 16),
                buffer.readf32(normal, 0), buffer.readf32(normal, 4)
        end
    end
    return nil, 0, 0, 0, nil, 0, 0
end

local UNARMED = 0x5595784F
local PARTNER = { [0xD058819F] = true, [0x072B3FF4] = true } -- Lucia and Jason: you slide past each other

-- Parts of a body: the bone's name as a signed number, and which part of the limp body it is (the same for everybody on
-- two legs, read in the running game).
local function bone(name: string): number
    local h = vise.joaat(name)
    return if h >= 0x80000000 then h - 0x100000000 else h
end
local L_HAND, R_HAND, SHOULDER = bone("SKEL_L_Hand"), bone("SKEL_R_Hand"), bone("SKEL_R_UpperArm")
local L_SHOULDER = bone("SKEL_L_UpperArm")
local HEAD, HIPS, SHINS = bone("SKEL_Head"), bone("SKEL_Pelvis"), { { bone("SKEL_L_Calf"), 6 }, { bone("SKEL_R_Calf"), 8 } }

type Limb = { bone: number, part: number, goal: number, gain: number, x: number?, y: number, at: number, was: number, add: number, top: number }
type Swept = {
    who: string, at: number, x: number, y: number, v: number, dx: number, dy: number, was: boolean, limp: number?, loose: boolean,
    limbs: { Limb }, tilt: number?, turned: number, most: number, -- how far over the body is, and went in all (degrees)
}
type Slide = {
    dive: any?,
    hit: { [string]: boolean }, -- who was swept already
    at: number, dx: number, dy: number, v: number, v0: number, slope: number, x: number, y: number, z: number,
    gain: number?, gained: number?, -- what the speed setting adds to your running speed, and how much of it came in yet
    travel: number?, -- progress towards the slide limit, in normal-speed metres
    early: any?, -- the first 0.6 s, for the log: how fast the body and the hips went
    went: number, wished: number, high: number?, step: boolean, air: number, dict: string, clip: string, loop: boolean,
    heading: number?, cut: string?, why: string?, rise: number?, -- since when you get up
    shot_at: number, -- when you last held the trigger
    played: number, again: number, -- when its move was last started, and how often again
    base: { number }, shaken: number, seen: number?, -- from when it is watched whether the push moves you (time, went, wished); stumbles cut short; when its move was first seen
    old: { dict: string, clip: string, at: number }?, -- the move before: ends once the new one covers it, or you would see the standing body through both
    aim: boolean, -- you aim or shoot now
    handedOff: boolean?, -- normal aiming has taken the weapon back during the rise
    runningRise: boolean?, runFree: boolean?, -- one-way transfer of the lowered gun to running locomotion
    riseFading: boolean?, -- the run exit is already blending out under the gun pose
    turnRate: number?, turnUnit: number?, turnPeak: number?, -- facing changes independently of the slide momentum
    backstep: number?, -- how far the body is facing away from the direction of travel
    aimUntil: number?, -- keep the wrist up through a brief interruption in aim
    nativeSince: number?, -- ignore flickers as the normal controls come back
    run: number, sprint: boolean, under: boolean, forced: any, real: number,
    aimed: number, -- for how long
    dot: boolean, drawn: number, -- the crosshair is on; in how many pictures
}
local slide: Slide? = nil
local last: { x: number, y: number, z: number, who: string }? = nil
local best: { v: number, dx: number, dy: number, at: number } = { v = 0, dx = 0, dy = 1, at = -9 } -- how fast you just were, and which way
local ended, asked = -9.0, -9.0
local carry: { v: number, dx: number, dy: number, at: number }? = nil -- sprinting on after it

local Arms: any = { on = nil, wait = -9, asked = -9, bad = false, refs = {} }
Arms.SETS = {
    short = "gameplay@ai_combat@amb_m@shortarm@hero@standing@aim@idle@stance_lw",
    long = "gameplay@ai_combat@amb_m@longarm@base@standing@aim@idle@stance_lw",
}
Arms.CLIP = "aim_def_front"
-- The slide splays the fingers. IK moves the wrist but can't close the hand around the grip.
Arms.GRIP = "gameplay@combat@weapon@grip@primary@pistol@2h@normal@default@rh"
Arms.GRIP_CLIP = "grip_mid"
Arms.WAYS = { -- which bones the pose moves: the game's own masks
    { name = "right arm", filter = "rightarm_nospine_filter" },
    { name = "right arm only", filter = "bonemask_armonly_r" },
    { name = "both arms", filter = "botharms_nospine_filter" },
}
Arms.way = vise.storage.get("arms_mask")
if type(Arms.way) ~= "number" or Arms.way < 1 then
    Arms.way = 1
end
-- The pose's clip says "no reaching with this arm" as strongly as the pose is played, and the game heeds that only at full
-- strength: so never 1. How the hand is sent to the crosshair: 2: told for the spot the gun sits in, 64: turned like the thing.
Arms.TRY = {
    { name = "grip and wrist IK", thing = true, flags = 66 },
    { name = "pose 97 %, a hidden thing", thing = true, flags = 66, weight = 0.97 },
    { name = "pose 45 %, a hidden thing", thing = true, flags = 66, weight = 0.45 },
    { name = "pose 97 %, a spot in the world", flags = 2, world = true, weight = 0.97 },
}
Arms.GOOD = 60 -- in degrees, across the barrel and half of the arm's: worse than that and another way is tried
Arms.got = vise.storage.get("arms_got4")
if type(Arms.got) ~= "table" then
    Arms.got = {}
end
-- How a gun lies in the hand: its right, front and up side in the frame the hand is turned by. The same for all of them
-- (measured with two guns, 20 Dec; the barrel is the model's right side).
Arms.TURN = { 1, 0, 0, 0, 0, -1, 0, 1, 0 }
Arms.MODEL = vise.mm3_64("prop_am_breezeblock_01a")
Arms.NOBODY = string.rep("\0", 16)

-- The first good way; until there is one, the next that wasn't measured yet; if none is good, the best.
function Arms.pick(): number
    local best = 1
    for i in Arms.TRY do
        local v = Arms.got[tostring(i)]
        if type(v) ~= "number" or v <= Arms.GOOD then
            return i
        elseif v < Arms.got[tostring(best)] then
            best = i
        end
    end
    return best
end

-- The hidden thing hangs in the sky, out of sight; only how it is turned counts.
function Arms.real(h: any): boolean
    return type(h) == "string" and vise.native.handle_valid(h) and call("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true
end

function Arms.fetch(x: number, y: number, z: number)
    if not cfg.aim or not cfg.arms or Arms.bad or Arms.thing or Arms.TRY[Arms.pick()].thing ~= true then
        return
    end
    Arms.tx, Arms.ty, Arms.tz, Arms.tat = x, y, z + 45, now()
    call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", Arms.MODEL, x, y, z + 45, true)
end

function Arms.look()
    if not Arms.tat then
        return
    end
    local h = call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", Arms.tx, Arms.ty, Arms.tz, 3.0, Arms.MODEL, 0, true)
    if not Arms.real(h) then
        h = call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", Arms.tx, Arms.ty, Arms.tz, 3.0, Arms.MODEL, 0, false)
    end
    if Arms.real(h) then
        call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
        Arms.thing, Arms.tat = h, nil
    elseif now() - Arms.tat > 3 then
        Arms.tat = nil
        log_once("the hidden thing never came")
    end
end

function Arms.drop()
    if Arms.thing then
        if Arms.real(Arms.thing) then
            call("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(Arms.thing))
        end
        Arms.thing = nil
    end
end
Arms.bad = Arms.way > #Arms.WAYS

function Arms.load()
    if now() - Arms.asked < 1 then
        return
    end
    Arms.asked = now()
    if anim("has_dict_loaded", Arms.GRIP) ~= true then
        anim("request_dict", Arms.GRIP)
    end
    for _, d in Arms.SETS do
        if anim("has_dict_loaded", d) ~= true then
            anim("request_dict", d)
        end
    end
end

local function ready(): boolean
    local all = true
    for _, d in { ENTER.dict, STYLES[1].dict, STYLES[2].dict, RISE.dict } do
        if anim("has_dict_loaded", d) ~= true then
            all = all and d == RISE.dict -- without that one you get up in a simple way
            if now() - asked > 1 then
                anim("request_dict", d)
            end
        end
    end
    if cfg.aim and cfg.arms then
        Arms.load()
    end
    if not all and now() - asked > 1 then
        asked = now()
    end
    return all
end

local function able(ped: string): boolean
    return call("PED::IS_PED_ON_FOOT", "h->b", ped) == true and call("PED::IS_PED_RAGDOLL", "h->b", ped) ~= true
        and call("ENTITY::IS_ENTITY_IN_AIR", "h->b", ped) ~= true and call("PED::IS_PED_SWIMMING", "h->b", ped) ~= true
        and call("PED::IS_PED_CLIMBING", "h->b", ped) ~= true and call("PED::IS_PED_VAULTING", "h->b", ped) ~= true
end

-- What you are busy with, or nil. A slide would cut it off, so it doesn't start then.
local Busy: any = { no = -9, hit = -9, why = "" }
Busy.CHECKS = {
    { "PED::IS_PED_RELOADING", "reloading" }, { "PED::IS_PED_JUMPING", "jumping" }, { "PED::IS_PED_FALLING", "falling" },
    { "TASK::IS_PED_GETTING_UP", "getting up" }, { "PED::GET_PED_IS_DOING_COMBAT_ROLL", "rolling" }, { "PED::GET_PED_IS_GRAPPLING", "grappling" },
    { "PED::GET_PED_IS_BEING_GRAPPLED", "being held" }, { "PED::_IS_PED_CLIMBING_LADDER", "on a ladder" },
    { "PED::IS_PED_GETTING_INTO_A_VEHICLE", "getting into a vehicle" },
}
-- Throwing moves of the game: whoever plays them (the game itself or another script), the throw is finished first.
Busy.THROWS = {
    { "gameplay@sports@am_football@proto@shots@quick_shots@med", "shot_fwd_0" }, { "gameplay@sports@am_football@proto_female@shots@quick_shots@med", "shot_fwd_0" },
    { "gameplay@sports@am_football@proto@shots@quick_shots@aggressive", "shot_fwd_0" }, { "gameplay@sports@flyingdisc@proto@shots@quick_shots@med", "shot_fwd_0" },
    { "gameplay@sports@basketball@proto@release_sweep_throw_no_prime", "release_med_0" },
}

function Busy.doing(ped: string, jump: boolean?): string?
    if now() - Busy.hit < 0.4 or call("PED::IS_PED_PERFORMING_MELEE_ACTION", "h,i32,u32->b", ped, -1, 0) == true then
        return "attacking"
    end
    for _, c in Busy.CHECKS do
        if not (jump and (c[2] == "jumping" or c[2] == "rolling" or c[2] == "falling")) and call(c[1], "h->b", ped) == true then
            return c[2]
        end
    end
    for _, c in Busy.THROWS do
        if call("ENTITY::IS_ENTITY_PLAYING_ANIM", "h,u32,u32,i32->b", ped, vise.joaat(c[1]), vise.joaat(c[2]), 3) == true then
            return "throwing"
        end
    end
    return nil
end

-- The key was pressed: may the slide start? A key hammered while you were busy has to rest for half a second first.
function Busy.lets(ped: string): boolean
    local why = Busy.doing(ped)
    if not why and now() - Busy.no > 0.5 then
        return true
    end
    if why and (why ~= Busy.why or now() - Busy.no > 2) then
        detail("slide: not now, you're " .. why)
        Busy.why = why
    end
    Busy.no = now()
    return false
end

-- The view opens a little while you slide: a camera that copies the game's own each frame, only wider. The game blends to
-- it and back.
local View: any = { BODY = { { bone("SKEL_Pelvis"), 0.2 }, { bone("SKEL_L_Foot"), 0.1 }, { bone("SKEL_R_Foot"), 0.1 } }, cam = nil, on = false, off_at = 0, back = 0, down = 0, x = 0, y = 0, z = 0 }

-- Where the picture is taken from: the game's own camera, or a little behind and below it.
function View.eye(): (any, number, number)
    local x, y, z = call("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
    if type(x) == "number" and View.on then
        return x + View.x, y + View.y, z + View.z
    end
    return x, y, z
end

-- The game's camera stays where it is for someone standing, so lying on the ground you were cut off by the lower edge
-- (20 Dec). It goes down and back just as far as it takes to see all of you, and not into a wall.
function View.follow(ped: string, dt: number, want: boolean)
    local x, y, z = call("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
    local rx, _, rz = call("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
    local fov = call("CAMERA::GET_GAMEPLAY_CAM_FOV", "->f32")
    if type(x) ~= "number" or type(rx) ~= "number" or type(fov) ~= "number" then
        return
    end
    if math.abs(rx) > 1.6 or math.abs(rz) > 6.4 then
        rx, rz = math.rad(rx), math.rad(rz)
    end
    local fx, fy, fz = -math.sin(rz) * math.cos(rx), math.cos(rz) * math.cos(rx), math.sin(rx)
    local ux, uy, uz = math.sin(rz) * math.sin(rx), -math.cos(rz) * math.sin(rx), math.cos(rx)
    local back, down = 0, 0
    local diving = slide and slide.dive and want and cfg.follow
    if want and cfg.follow then
        local edge = (if diving then 0.62 else 0.8) * math.tan(math.rad(fov) / 2) * cfg.zoom
        for _, b in View.BODY do
            local px, py, pz = call("PED::GET_PED_BONE_COORDS", "h,i32,v3->v3", ped, b[1], 0.0, 0.0, 0.0)
            if type(px) == "number" and (px ~= 0 or py ~= 0) then
                px, py, pz = px - x, py - y, pz - z - b[2]
                local low = -(px * ux + py * uy + pz * uz) - edge * (px * fx + py * fy + pz * fz) -- so far below that place
                local d = math.clamp(low * 0.5 / math.max(uz, 0.3), 0, 0.45)
                down = math.max(down, d)
                back = math.max(back, math.clamp((low - d * uz) / edge, 0, 1.2))
            end
        end
    end
    if diving then
        -- Keep the launch foot in frame without dropping the view before push-off.
        local lead=math.clamp((now()-slide.at-0.10)/0.25,0,1)
        lead=lead*lead*(3-2*lead)
        local t=slide.dive.recovering or 0
        lead*=1-t*t*(3-2*t)
        back=math.max(back,lead*(if slide.dive.key=="back" then 1.05 else 0.62))
        down=math.max(down,lead*0.36)
        if slide.dive.key=="fwd" then
            -- A low boot can demand full pullback before the planted
            -- step has even finished. Ease both framing offsets together.
            local u=math.clamp((now()-slide.at)/0.25,0,1)
            local v=math.clamp(t/0.72,0,1)
            local follow=u*u*(3-2*u)*(1-v*v*(3-2*v))
            back=math.min(back,0.85)*follow
            down=down*follow
        end
    end
    View.back += (back - View.back) * (1 - math.exp(-dt * (if diving then 16 elseif back > View.back then 9 else 5)))
    View.down += (down - View.down) * (1 - math.exp(-dt * (if diving then 16 elseif down > View.down then 9 else 5)))
    local sx, sy, sz = -fx * View.back, -fy * View.back, -fz * View.back - View.down
    local far = math.sqrt(sx * sx + sy * sy + sz * sz)
    if far > 0.02 then
        local more = (far + 0.25) / far
        local hx, hy, hz = probe(x, y, z, x + sx * more, y + sy * more, z + sz * more, ped)
        if hx then
            local k = math.clamp((math.sqrt((hx - x) ^ 2 + (hy - y) ^ 2 + (hz - z) ^ 2) - 0.25) / far, 0, 1)
            sx, sy, sz = sx * k, sy * k, sz * k
        end
    end
    View.x, View.y, View.z = sx, sy, sz
    View.most = math.max(View.most or 0, far)
end

function View.copy(wide: number)
    local x, y, z = call("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
    local rx, ry, rz = call("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
    local fov = call("CAMERA::GET_GAMEPLAY_CAM_FOV", "->f32")
    if type(x) ~= "number" or type(rx) ~= "number" or type(fov) ~= "number" or fov < 5 or fov > 120 then
        return false
    end
    fov = math.deg(2 * math.atan(math.tan(math.rad(fov) / 2) * wide))
    x, y, z = x + View.x, y + View.y, z + View.z
    if not View.cam then
        local cam = call("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32", vise.joaat("DEFAULT_SCRIPTED_CAMERA"), x, y, z, rx, ry, rz, fov, true, 2)
        if type(cam) ~= "number" or cam <= 0 then
            log_once("no camera for the wider view")
            return false
        end
        View.cam = cam
        return true
    end
    call("CAMERA::SET_CAM_COORD", "i32,v3,b->", View.cam, x, y, z, false)
    call("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", View.cam, rx, ry, rz, 2, false)
    call("CAMERA::SET_CAM_FOV", "i32,f32->", View.cam, fov)
    return true
end

function View.drop()
    if View.cam then
        if View.on then
            call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, false, 0, true, false, 0)
        end
        call("CAMERA::SET_CAM_ACTIVE", "i32,b->", View.cam, false)
        call("CAMERA::DESTROY_CAM", "i32,b->", View.cam, false)
    end
    View.cam, View.on = nil, false
    View.back, View.down, View.x, View.y, View.z = 0, 0, 0, 0, 0
end

function View.step(want: boolean)
    if want and not View.on then
        if call("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "->b") == false and not View.cam then
            log_once("no wider view: some other camera is on")
            return
        end
        if View.copy(cfg.zoom) then
            call("CAMERA::SET_CAM_ACTIVE", "i32,b->", View.cam, true)
            call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 350, true, false, 0)
            View.on = true
        end
    elseif View.on and not want then
        View.copy(cfg.zoom)
        call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 350, true, false, 0)
        View.on, View.off_at = false, now()
    elseif View.cam then
        View.copy(cfg.zoom) -- also while it blends back
        if not View.on and now() - View.off_at > 0.5 then
            View.drop()
        end
    end
end

-- How fast you go, ten times a second, from the moment you get up (S: the game says you sprint).
local Trace: any = { at = nil, next = 0, list = {} }

function Trace.start(v: number)
    Trace.at, Trace.next, Trace.list = now(), now(), { string.format("%.1f before |", v) }
end

function Trace.step(ped: string, mark: string)
    if not Trace.at or now() < Trace.next then
        return
    end
    Trace.next = now() + 0.1
    local vx, vy = call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", ped, -1)
    if type(vx) == "number" then
        table.insert(Trace.list, string.format("%.1f%s%s", math.sqrt(vx * vx + vy * vy), if call("TASK::IS_PED_SPRINTING", "h->b", ped) == true then "S" else "", mark) .. (if #Trace.list % 4 == 1 then string.format("(%.1f)", call("TASK::GET_PED_DESIRED_MOVE_BLEND_RATIO", "h->f32", ped) or -1) else ""))
    end
    if now() - Trace.at > 2.4 then
        detail("slide: speed every 0.1 s from getting up: " .. table.concat(Trace.list, " "))
        Trace.at = nil
    end
end

local function end_old(ped: string, s: Slide)
    local o = s.old
    if o then
        s.old = nil
        if o.clip ~= s.clip then
            anim("stop", ped, o.dict, o.clip, 1 / (if s.dive then 0.18 else 0.15)) -- a stop takes 1 / seconds
        end
    end
end

local function bone_at(who: string, b: number): (number?, number, number)
    local x, y, z = call("PED::GET_PED_BONE_COORDS", "h,i32,v3->v3", who, b, 0.0, 0.0, 0.0)
    if type(x) == "number" and (x ~= 0 or y ~= 0) then
        return x, y, z
    end
    return nil, 0, 0
end

-- Aiming in it. The game aims underneath; how the body shows that can be done in different ways. Each is measured the first
-- times you aim in a slide, then the best one stays. One that spoils the pose is left at once.
local Gun: any = { m = nil, shot = -9, bad = vise.storage.get("left_out") == "shoot" }
if vise.storage.get("trying") == "shoot" then
    Gun.bad = true
    vise.storage.set("left_out", "shoot")
    vise.storage.set("trying", "")
end
Gun.SHORT = {
    [0x63701876] = true, [0x29EB8AE0] = true, [0x362C337E] = true, [0xB46F4EFE] = true, [0x5875B5DC] = true,
    [0x58A6DAA2] = true, [0x9FCAD864] = true, [0xA0F6D6A7] = true, [0x63900E61] = true, [0xB0942FB7] = true,
    [0x796A1F2A] = true, [0xA96D4140] = true, [0x40C2BFB8] = true,
}
Gun.AUTOMATIC = {
    [0x58A6DAA2] = true, [0x78F78BAD] = true, [0x5EA6E528] = true, [0x42A2194A] = true, [0x9B877501] = true,
    [0xEDDA1BF8] = true, [0x241C85A2] = true, [0x817F229B] = true, [0xD20C3144] = true, [0x298D4E30] = true,
    [0x01B42DD9] = true, [0x5DD5E66D] = true, [0xB371B958] = true, [0x62315124] = true, [0xD1882243] = true,
    [0xF2FB85F4] = true,
}

-- Where the middle of the screen points to: the first thing there behind you, or 150 m away.
function Gun.spot(ped: string): (number?, number, number)
    local x, y, z = View.eye()
    local tx, ty, tz = Gun.target()
    if not tx or type(x) ~= "number" then
        return nil, 0, 0
    end
    local dx, dy, dz = (tx - x) / 30, (ty - y) / 30, (tz - z) / 30
    local px, py = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
    local near = if type(px) == "number" then math.max((px - x) * dx + (py - y) * dy, 0) + 0.6 else 3 -- nothing between the camera and you
    local hx, hy, hz = probe(x + dx * near, y + dy * near, z + dz * near, x + dx * 150, y + dy * 150, z + dz * 150, ped)
    if hx then
        return hx + dx * 0.1, hy + dy * 0.1, hz + dz * 0.1
    end
    return x + dx * 150, y + dy * 150, z + dz * 150
end

function Gun.left(ped: string, gun: number): any -- rounds you have for it
    return call("WEAPON::GET_PED_AMMO_BY_TYPE", "h,u32->i32", ped, call("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", ped, gun) or 0)
end

-- Measure ordinary fire outside the mod's movement tasks. Only use closely
-- spaced shots at normal speed. Keep the samples local to this session.
Gun.rates = {}
function Gun.interval(gun: number): number
    local rate=Gun.rates[gun]
    return (rate and rate.period) or (if Gun.AUTOMATIC[gun] then 0.10 else 0.15)
end

function Gun.observe(ped: string)
    local prev=Gun.normal
    local held=vise.input.is_down("LMB") or vise.input.pad_is_down("RT")
    if held then Gun.watchUntil=now()+0.10
    elseif prev then prev.held=false end
    if not held and now()>(Gun.watchUntil or -1) then
        if prev then prev.firing=false end
        return
    end
    if call("PED::IS_PED_SHOOTING","h->b",ped)~=true then
        if prev then prev.firing=false end
        return
    end
    local gun=call("WEAPON::GET_SELECTED_PED_WEAPON","h->u32",ped)
    if not gun or gun==0 then return end
    local ammo=Gun.left(ped,gun)
    local real=vise.time.clock()
    local same=prev and prev.gun==gun and prev.ped==ped
    if same and prev.firing and (not ammo or not prev.ammo or ammo>=prev.ammo) then return end
    if same and real-prev.at<0.04 then
        prev.ammo,prev.firing=ammo,true
        return
    end
    Gun.normal={gun=gun,ped=ped,at=real,game=now(),ammo=ammo,held=held,firing=true}
    if not same then return end
    local gap=real-prev.at
    local auto=Gun.AUTOMATIC[gun]
    if (auto and (not prev.held or not held)) or gap<(if auto then 0.05 else 0.09)
        or gap>(if auto then 0.30 else 0.24) or math.abs(now()-prev.game-gap)>gap*0.12 then return end
    if ammo and prev.ammo and prev.ammo-ammo~=1 then return end
    local r=Gun.rates[gun] or {samples={}}
    Gun.rates[gun]=r
    table.insert(r.samples,gap)
    if #r.samples>7 then table.remove(r.samples,1) end
    if #r.samples<3 then return end
    -- Trim a single short frame. Slow, deliberate clicks aren't the fire limit.
    local sorted=table.clone(r.samples)
    table.sort(sorted)
    local period=sorted[if auto then math.ceil(#sorted/2) else 2]
    if not r.period or math.abs(period-r.period)>0.012 then
        detail(string.format("slide: normal fire %08X, %.0f ms between shots",gun,period*1000))
    end
    r.period=period
end

-- A shot of your own gun, by the game, as if the trigger was pulled. A note is stored before the very first one and taken away
-- two seconds later: if the game dies in between it is never done again.
function Gun.shoot(ped: string, m: any, dive: any?)
    local i = vise.input
    local click = i.just_pressed("LMB") or i.pad_just_pressed("RT")
    local held = i.is_down("LMB") or i.pad_is_down("RT")
    local gun = call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", ped) or 0
    if Gun.bad then return end
    local real=vise.time.clock()
    local automatic=Gun.AUTOMATIC[gun]
    if dive then
        -- Input is sampled in real time. Slow motion already affects the
        -- game's weapon-ready check, so don't slow the trigger a second time.
        if click then
            dive.pressGun,dive.pressUntil=gun,real+0.11
        end
        local queued=dive.pressGun==gun and real<=(dive.pressUntil or -1)
        if not queued and not (held and automatic) then return end
        if dive.lastGun==gun and real+0.00001<(dive.nextShot or -1) then return end
    elseif not (click and now()-Gun.shot>0.15 or held and automatic and now()-Gun.shot>0.1) then
        return
    end
    if call("WEAPON::IS_PED_WEAPON_READY_TO_SHOOT", "h->b", ped) ~= true then
        m.empty += 1
        return
    end
    local x, y, z = Gun.spot(ped)
    if x then
        if not Gun.safe then
            vise.storage.set("trying", "shoot")
            Gun.safe = now()
        end
        Gun.shot = now()
        if dive then
            dive.pressGun=nil
            dive.lastGun=gun
            dive.period=Gun.interval(gun)
            dive.nextShot=real+dive.period
            dive.firstFire=dive.firstFire or real
            dive.lastFire=real
            dive.kickAt=now()
        end
        if m.own == 0 then
            m.ammo = Gun.left(ped, gun)
        end
        m.own += 1
        m.gun = gun
        call("PED::_SHOOT_TRIGGER_AT_COORDS", "h,v3,b,f32,i32,f32->h", ped, x, y, z, true, 1.0, 0, -1.0)
    end
end

function Gun.calm()
    if type(Gun.safe) == "number" and now() - Gun.safe > 2 then
        Gun.safe = true
        vise.storage.set("trying", "")
    end
end

-- A place on the line you aim along, far away.
function Gun.target(): (number?, number, number)
    local x, y, z = View.eye()
    local rx, _, rz = call("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
    if type(x) ~= "number" or type(rx) ~= "number" then
        return nil, 0, 0
    end
    if math.abs(rx) > 1.6 or math.abs(rz) > 6.4 then
        rx, rz = math.rad(rx), math.rad(rz)
    end
    return x - math.sin(rz) * math.cos(rx) * 30, y + math.cos(rz) * math.cos(rx) * 30, z + math.sin(rx) * 30
end

local function armed(ped: string): boolean
    local w = call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", ped)
    return type(w) == "number" and w ~= 0 and w ~= UNARMED
end

-- The arms while you aim: one of the game's own aiming poses lies on them, and the hand is drawn along the line from the
-- shoulder to the crosshair. Where to is told from your own body, so that it keeps up with you at 8 m/s.
function Arms.releaseGrip(ped: string, out: number)
    if Arms.on and Arms.on.grip then
        anim("stop", ped, Arms.GRIP, Arms.GRIP_CLIP, if out < 1 then 1 / math.max(0.03, out) else out)
        Arms.on.grip = nil
    end
end

function Arms.offer(gun: number)
    if (Arms.offered or 0) ~= gun and vise.events and vise.events.emit then
        Arms.offered = gun
        pcall(vise.events.emit, "slide:grip", gun)
    end
end

-- Native calls and clip playback use the entire 16-byte handle. The VISE
-- pose service takes its low 64 bits as an exact ID, including for clear.
function Arms.poseId(ped: string): string
    if #ped~=16 then return ped end
    if Arms.posePed~=ped then
        local bytes=buffer.fromstring(ped)
        Arms.poseKey=string.format("0x%08x%08x",buffer.readu32(bytes,4),buffer.readu32(bytes,0))
        Arms.posePed=ped
    end
    return Arms.poseKey
end

function Arms.setPose(ped: string,joint: number|string,opts: any): boolean
    local ok,set,err=pcall(vise.anim.pose.set,Arms.poseId(ped),joint,opts)
    if ok and set then return true end
    log_once("pose rejected for "..tostring(joint).." ("..tostring(if ok then err else set)..")")
    return false
end

function Arms.clearPose(ped: string)
    local ok,cleared,err=pcall(vise.anim.pose.clear,Arms.poseId(ped))
    if not ok or err then log_once("pose cleanup failed ("..tostring(if ok then err else cleared)..")") end
end

function Arms.stop(ped: string, out: number)
    if Arms.on then
        Arms.offer(0)
        local o = Arms.on
        if out < 1 then out = 1 / math.max(0.03, out) end -- given in seconds (0.04 to 0.3): a stop takes 1 / seconds
        if o.wristPose and vise.anim.pose then Arms.clearPose(ped) end
        Arms.releaseGrip(ped, out)
        if o.n >= 5 then
            local c = o.seen_from or { 0, 0, 0 }
            detail(string.format("slide: the gun arm, %d pictures: hand %.2f m from where it was sent (%.2f at worst), gun %.0f degrees off; the crosshair from your chest: right %.2f, front %.2f, up %.2f",
                o.n, o.miss, o.worst, o.off, c[1], c[2], c[3]))
        end
        if not o.bare then
            anim("stop", ped, o.dict, o.clip or Arms.CLIP, out)
        end
        if o.riseN then
            detail(string.format("slide: aimed rise %d frames, barrel mean %.0f deg, peak %.0f deg, peak wrist miss %.2f m, normal aim %s",
                o.riseN, o.riseSum / o.riseN, o.risePeak, o.riseMiss or 0, tostring(o.normal == true)))
        end
        Arms.on = nil
    end
end

-- A throw owns the wrist until release. The timeout also covers an interrupted reload of Weapon Throw.
if vise.events and vise.events.on then
    vise.events.on("weapon_throw:windup", function(active: any)
        if type(active) == "table" and Arms.on and Arms.on.grip and Arms.hold and Arms.dir
            and active.gun == Arms.on.gun and type(active.duration) == "number" then
            Arms.on.toss = { at = now(), duration = math.clamp(active.duration, 0.01, 3.6), from = Arms.hold, dir = Arms.dir }
            pcall(vise.events.emit, "slide:toss_taken", active.gun) -- Weapon Throw then lets go when the whip gets there
            return
        end
        if type(active) == "table" and type(active.duration) == "number" then
            local a = Arms.on
            detail("slide: throw arm not guided: " .. (if not a then "no gun arm" elseif not a.grip then "no grip"
                elseif not (Arms.hold and Arms.dir) then "no hold yet" elseif active.gun ~= a.gun then "another gun" else "?"))
        end
        if Arms.on and Arms.on.toss then
            Arms.on.toss.done = true
            -- Weapon Throw 0.41.2 says when the gun has left the hand: the game may show it in the hand for some frames more.
            Arms.on.toss.thrown = type(active) == "table" and active.released == true
        end
        Arms.throwUntil = now() + (if active == true then 4.5 else 0.22)
        if active == true and Arms.on then
            local ped = call("PLAYER::PLAYER_PED_ID", "->h")
            if ped and vise.native.handle_valid(ped) then
                Arms.stop(ped, 0.04)
            end
        end
    end)
end

-- The hidden thing turned so that your gun, which lies in its frame like Arms.TURN says, points along dx, dy, dz, upright.
function Arms.aim_thing(h: string, dx: number, dy: number, dz: number)
    local flat = math.max(math.sqrt(dx * dx + dy * dy), 0.05)
    local ux, uy, uz = -dx * dz / flat, -dy * dz / flat, flat -- up, square to the barrel
    local n = math.sqrt(ux * ux + uy * uy + uz * uz)
    ux, uy, uz = ux / n, uy / n, uz / n
    local fx, fy, fz = uy * dz - uz * dy, uz * dx - ux * dz, ux * dy - uy * dx
    -- Roll a diving grip with the shoulders, instead of keeping an upright
    -- pistol while the forearm rotates underneath it.
    if Arms.on and Arms.on.cant then
        local c,r=math.cos(Arms.on.cant),math.sin(Arms.on.cant)
        fx,fy,fz,ux,uy,uz=fx*c-ux*r,fy*c-uy*r,fz*c-uz*r,ux*c+fx*r,uy*c+fy*r,uz*c+fz*r
    end
    local t = Arms.TURN
    local function axis(i: number): (number, number, number)
        return dx * t[i] + fx * t[3 + i] + ux * t[6 + i], dy * t[i] + fy * t[3 + i] + uy * t[6 + i], dz * t[i] + fz * t[3 + i] + uz * t[6 + i]
    end
    local ax, ay, az = axis(1)
    local bx, by, bz = axis(2)
    local cx, cy, cz = axis(3)
    dx, dy, dz, fx, fy, fz, ux, uy, uz = ax, ay, az, bx, by, bz, cx, cy, cz
    -- In radians (read in the game 20 Dec: 0x141B3AEA0). With degrees it pointed anywhere, and the hand with it.
    local pitch, roll, yaw = math.asin(math.clamp(fz, -1, 1)), math.atan2(-dz, uz), math.atan2(-fx, fy)
    if math.sqrt(fx * fx + fy * fy) < 0.001 then -- straight up (a gun held upright): then only the two together are known
        roll, yaw = 0, math.atan2(dy, dx)
    end
    call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", h, pitch, roll, yaw, 2, false)
    local is = if Arms.checked then nil else Arms.axes(h)
    if is then
        Arms.checked = true
        detail(string.format("slide: the hidden thing is turned %.0f degrees off", math.deg(math.acos(math.clamp(is[1] * dx + is[2] * dy + is[3] * dz, -1, 1)))))
    end
end

function Arms.axes(h: string): { number }?
    local ax, ay, az = call("ENTITY::_GET_ENTITY_RIGHT_VECTOR", "h->v3", h)
    local bx, by, bz = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", h)
    if type(ax) ~= "number" or type(bx) ~= "number" then
        return nil
    end
    return { ax, ay, az, bx, by, bz, ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx }
end

-- Compare the visible barrel with last frame's aim. Correct a persistent wrist bias, never the shot or the camera.
-- Keep the correction perpendicular to the aim line and below 25 degrees, even if the arm can't reach.
function Arms.check(ped: string, dt: number, low: boolean, dx: number, dy: number, dz: number)
    local o = Arms.on
    local prev = Arms.dir
    if not prev or not Arms.goal then
        return
    end
    local settled = now() - o.at >= 0.14
    local along, across, bx, by, bz = Arms.gun(ped, prev[1], prev[2], prev[3])
    o.along, o.across = along, across
    local steady = not low and not o.low and dx * prev[1] + dy * prev[2] + dz * prev[3] > 0.97
    local decay = math.exp(-dt * (if steady and bx then 2.5 else 16))
    local x, y, z = o.cx * decay, o.cy * decay, o.cz * decay
    if settled and steady and bx and not Arms.TRY[o.try].world and across > 2 and across < 80 and now() - o.kick > 0.065 then
        local k = 1 - math.exp(-dt * 8)
        x, y, z = x + (prev[1] - bx) * k, y + (prev[2] - by) * k, z + (prev[3] - bz) * k
    end
    local dot = x * dx + y * dy + z * dz
    x, y, z = x - dx * dot, y - dy * dot, z - dz * dot
    local scale = 1 / math.max(1, math.sqrt(x * x + y * y + z * z) / 0.466)
    o.cx, o.cy, o.cz = x * scale, y * scale, z * scale
    if not settled or not along then
        return
    end
    if o.rise and not low then
        o.riseN = (o.riseN or 0) + 1
        o.riseSum = (o.riseSum or 0) + across
        o.risePeak = math.max(o.risePeak or 0, across)
    end
    local rx, ry, rz = bone_at(ped, R_HAND)
    if rx then
        local n = o.n + 1
        local miss = math.sqrt((rx - Arms.goal[1]) ^ 2 + (ry - Arms.goal[2]) ^ 2 + (rz - Arms.goal[3]) ^ 2)
        o.n, o.miss, o.off = n, o.miss + (miss - o.miss) / n, o.off + (across - o.off) / n
        o.worst = math.max(o.worst, miss)
        if o.rise and not low then o.riseMiss = math.max(o.riseMiss or 0, miss) end
    end
end

-- The slide has you on one side, your chest turned away from where you are going. A straight line from the shoulder to the
-- crosshair can run right through your own body. Limit the hand in chest space without dragging the barrel off target.
function Arms.around(ped: string, sx: number, sy: number, sz: number, dx: number, dy: number, dz: number, reach: number, low: boolean): (number, number, number, number, number, number)
    local lx, ly, lz = bone_at(ped, L_SHOULDER)
    local hx, hy, hz = bone_at(ped, HIPS)
    local plain = not lx or not hx
    local rx, ry, rz, ux, uy, uz = 0, 0, 0, 0, 0, 0
    if not plain then
        rx, ry, rz = sx - lx, sy - ly, sz - lz -- your right
        local n = math.sqrt(rx * rx + ry * ry + rz * rz)
        rx, ry, rz = rx / math.max(n, 0.01), ry / math.max(n, 0.01), rz / math.max(n, 0.01)
        ux, uy, uz = (sx + lx) / 2 - hx, (sy + ly) / 2 - hy, (sz + lz) / 2 - hz -- up along your back
        local k = ux * rx + uy * ry + uz * rz
        ux, uy, uz = ux - k * rx, uy - k * ry, uz - k * rz
        local m = math.sqrt(ux * ux + uy * uy + uz * uz)
        ux, uy, uz = ux / math.max(m, 0.01), uy / math.max(m, 0.01), uz / math.max(m, 0.01)
        plain = n < 0.05 or m < 0.05
    end
    if plain then
        return dx, dy, dz, dx * reach, dy * reach, dz * reach
    end
    local fx, fy, fz = uy * rz - uz * ry, uz * rx - ux * rz, ux * ry - uy * rx -- out of your chest
    local r, f, u = dx * rx + dy * ry + dz * rz, dx * fx + dy * fy + dz * fz, dx * ux + dy * uy + dz * uz
    if Arms.on then
        Arms.on.seen_from = { r, f, u }
    end
    f = math.max(f, if low then 0.5 * math.abs(r) else -0.3 * math.abs(r))
    local n = math.sqrt(r * r + f * f + u * u)
    if n < 0.3 then
        r, f, u, n = 0, 1, 0, 1 -- straight behind your back: straight out then
    end
    r, f, u = r / n, f / n, u / n
    local gr, gf, gu = math.max(r * reach, -0.2), f * reach, u * reach
    gf = math.max(gf, 0.3 * math.clamp(-gr / 0.1, 0, 1), if low then 0.2 else 0) -- across your chest: in front of it, the elbow bent
    -- When the torso reclines, following the aim line down the spine puts the hand on the thighs.
    -- Keep the wrist in front of the ribcage while the barrel can still pitch down.
    if u < 0 then
        gu = math.max(gu, if low then -0.16 else -0.12)
        gf = math.max(gf, reach * math.min(-u * 1.55, 0.78))
    end
    local scale = reach / math.max(reach, math.sqrt(gr * gr + gf * gf + gu * gu))
    if low then
        dx, dy, dz = r * rx + f * fx + u * ux, r * ry + f * fy + u * uy, r * rz + f * fz + u * uz
    end
    return dx, dy, dz, (gr * rx + gf * fx + gu * ux) * scale, (gr * ry + gf * fy + gu * uy) * scale, (gr * rz + gf * fz + gu * uz) * scale
end

-- The right hand (4) to a place in the world, the gun along dx, dy, dz; the two times are in ms.
function Arms.hand(ped: string, x: number, y: number, z: number, dx: number, dy: number, dz: number)
    local t = Arms.TRY[Arms.on.try]
    local fade = if Arms.on.rise then 285 else 200
    -- A fixed target quickly winds up behind a running shoulder. Finish
    -- the IK fade inside the grip blend before the next running stride.
    if slide and not slide.dive and slide.sprint and (not slide.rise or slide.runningRise) and Arms.on.low and not Arms.on.toss then
        fade = 80
    end
    if t.world or not Arms.thing then
        -- Cover the first frames while the rotating target is still loading.
        call("PED::SET_IK_TARGET", "h,i32,h,i32,v3,i32,i32,i32->", ped, 4, Arms.NOBODY, -1, x, y, z, 2, 60, fade)
        return
    end
    Arms.aim_thing(Arms.thing, dx, dy, dz)
    local ox, oy, oz = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", Arms.thing, x, y, z)
    if type(ox) == "number" then
        call("PED::SET_IK_TARGET", "h,i32,h,i32,v3,i32,i32,i32->", ped, 4, Arms.thing, -1, ox, oy, oz, t.flags, 100, fade)
    end
end

-- Only guns are pointed: not a bat, not a grenade.
function Arms.points(gun: number): boolean
    if Arms.asked_for ~= gun then
        Arms.asked_for = gun
        Arms.is_gun = call("WEAPON::GET_WEAPONTYPE_GROUP", "u32->u32", gun) ~= vise.joaat("GROUP_MELEE") and call("WEAPON::_IS_WEAPON_THROWABLE", "u32->b", gun) ~= true
    end
    return Arms.is_gun
end

-- Let the shoulders lead a sideways look. Follow large turns with the hips
-- so the wrist never has to reach through the spine. Velocity stays in s.dx/dy.
function Arms.face(ped: string, s: Slide, dx: number, dy: number, dt: number)
    if not s.dx or dx*dx + dy*dy < 0.01 or dt <= 0 then return end
    local function wrap(a: number): number
        return (a + math.pi) % (2 * math.pi) - math.pi
    end
    local sight = math.atan2(-dx, dy)
    local travel = math.atan2(-s.dx, s.dy)
    local yaw = wrap(sight - travel)
    local angle = math.abs(yaw)
    if angle <= math.rad(38) and not s.turnRate then return end
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    local h = call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
    if type(fx) ~= "number" or type(h) ~= "number" or fx*fx + fy*fy < 0.01 then return end
    local facing = math.atan2(-fx, fy)
    -- Match the heading units against the actual forward vector as in Weapon Throw.
    if not s.turnUnit and math.abs(h) > 0.05 then
        local radians, degrees = math.abs(wrap(h-facing)), math.abs(wrap(math.rad(h)-facing))
        if math.min(radians,degrees) > 0.1 then return end
        s.turnUnit = if radians < degrees then 1 else 180 / math.pi
    end
    local unit = s.turnUnit or 1
    local t = math.clamp((angle - math.rad(38)) / math.rad(112), 0, 1)
    local target = travel + yaw * t*t*(3-2*t)
    local delta = wrap(target - facing)
    local rate = s.turnRate or 0
    -- Preserve the direction of an in-progress turn across the +/-180 seam.
    if math.abs(delta) > math.rad(171) and rate * delta < 0 then
        delta += if rate > 0 then 2*math.pi else -2*math.pi
    end
    local limit = math.rad(if s.rise then 295 else 405)
    local wanted = math.clamp(delta * 11, -limit, limit)
    rate += math.clamp(wanted - rate, -math.rad(2300)*dt, math.rad(2300)*dt)
    local step = rate * math.min(dt, 1/20)
    if step * delta >= 0 and math.abs(step) > math.abs(delta) then
        step, rate = delta, 0
    end
    s.turnRate = rate
    s.turnPeak = math.max(s.turnPeak or 0, math.abs(wrap(facing - travel)))
    local back = math.clamp((math.abs(wrap(facing - travel)) - math.rad(80)) / math.rad(68), 0, 1)
    s.backstep = back * back * (3 - 2 * back)
    if math.abs(step) > 0.00001 then
        s.heading = h + step * unit
        call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, s.heading)
    end
end

-- low: you don't aim. The gun is held forward all the same, the arm bent: the slide's own move leaves it hanging in the hand
-- any way round.
function Arms.step(ped: string, gun: number, sx: number, sy: number, sz: number, dx: number, dy: number, dz: number, dt: number, low: boolean, rising: boolean)
    if Arms.on and Arms.on.gun ~= gun then
        Arms.stop(ped, 0.15)
    end
    if not cfg.arms or Arms.bad or now() < Arms.wait or now() < (Arms.throwUntil or -1) or not Arms.points(gun) then
        return
    end
    if not Arms.on then
        local long = not Gun.SHORT[gun]
        local dict = if long then Arms.SETS.long else Arms.SETS.short
        if anim("has_dict_loaded", dict) ~= true then
            Arms.load()
            log_once("the aiming poses aren't loaded yet")
            return
        end
        local want = Arms.pick()
        local thing = Arms.TRY[want].thing
        local waiting = thing and Arms.tat and now() - Arms.tat < 0.4
        if low and not (thing and (waiting or Arms.real(Arms.thing))) then
            return
        end
        local try = if thing and not waiting and not Arms.real(Arms.thing) then 4 else want
        local weight = Arms.TRY[try].weight
        if rising and weight then
            return -- a second animation would replace the get-up clip
        end
        local r: any = if not weight then {} else anim("play", ped, dict, Arms.CLIP, { weight = weight, blend_in = 0.1, blend_out = 0.25, loop = true,
            upper_body = Arms.WAYS[Arms.way].upper, secondary = Arms.WAYS[Arms.way].upper, filter = Arms.WAYS[Arms.way].filter,
            secondary_flags = 1 }) -- the game's second place: the slide goes on under it
        if type(r) ~= "table" or r.status == "unavailable" then
            log_once("the aiming pose can't be played")
            Arms.bad = true
            return
        end
        Arms.dir, Arms.hold, Arms.last = nil, nil, nil
        Arms.on = { dict = dict, gun = gun, long = long, at = now(), seen = false, try = try, bare = weight == nil,
            n = 0, miss = 0, off = 0, worst = 0, cx = 0, cy = 0, cz = 0, kick = -9, low = low }
    elseif not Arms.on.bare then
        local playing = call("ENTITY::IS_ENTITY_PLAYING_ANIM", "h,u32,u32,i32->b", ped, vise.joaat(Arms.on.dict), vise.joaat(Arms.CLIP), 3) == true
        Arms.on.seen = Arms.on.seen or playing
        if not playing and now() - Arms.on.at > 0.2 then -- something else needs the arms, a throw maybe
            if not Arms.on.seen then
                log_once("the aiming pose didn't start")
            end
            Arms.on, Arms.wait = nil, now() + (if Arms.on.seen then 1.2 else 0.3)
            return
        end
    end
    local arm = Arms.on
    if rising and not arm.rise then
        arm.rise = (slide and slide.rise) or now()
    end
    if arm.bare and not arm.gripTried and not (rising and slide and slide.under) and anim("has_dict_loaded", Arms.GRIP) == true then
        arm.gripTried = true
        local result = anim("play", ped, Arms.GRIP, Arms.GRIP_CLIP, { weight = 0.98, loop = true,
            blend_in = 0.08, blend_out = 0.15, filter = "rightarm_nospine_filter", secondary_flags = 1 })
        if type(result) == "table" and result.status ~= "unavailable" then
            arm.grip = now()
        else
            log_once("right-hand grip unavailable")
        end
    elseif arm.grip and not arm.gripChecked and now() - arm.grip > 0.16 then
        arm.gripChecked = true
        local playing = call("ENTITY::IS_ENTITY_PLAYING_ANIM", "h,u32,u32,i32->b", ped, vise.joaat(Arms.GRIP), vise.joaat(Arms.GRIP_CLIP), 3)
        detail("slide: right-hand grip playing " .. tostring(playing))
    end
    if rising and arm.grip and not arm.riseChecked and slide and slide.rise and now() - slide.rise > 0.15 then
        arm.riseChecked = true
        local playing = call("ENTITY::IS_ENTITY_PLAYING_ANIM", "h,u32,u32,i32->b", ped, vise.joaat(Arms.GRIP), vise.joaat(Arms.GRIP_CLIP), 3)
        detail("slide: right-hand grip during rise " .. tostring(playing))
        if playing == false and not slide.under and not slide.runningRise then
            arm.grip, arm.gripTried, arm.gripChecked = nil, nil, nil
        end
    end
    -- For a fast camera whip let the arm lead to the side, then follow the
    -- sight line as the torso catches up. Only a relaxed carry folds down.
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    local rear = 0
    if type(fx) == "number" and fx * dx + fy * dy < 0 then
        local yaw = math.atan2(fx * dy - fy * dx, fx * dx + fy * dy)
        local angle
        if not low and slide and slide.turnRate ~= nil then
            local side = if math.abs(yaw) > math.rad(165) and slide.turnRate ~= 0 then slide.turnRate else yaw
            angle = math.sign(side) * math.rad(90)
        else
            rear = math.clamp((math.abs(yaw) - math.rad(96)) / math.rad(54), 0, 1)
            rear = rear * rear * (3 - 2 * rear)
            angle = yaw * (1 - rear)
        end
        local flat = math.sqrt(math.max(0, 1 - dz * dz)) / math.max(math.sqrt(fx * fx + fy * fy), 0.01)
        dx, dy = (fx * math.cos(angle) - fy * math.sin(angle)) * flat, (fy * math.cos(angle) + fx * math.sin(angle)) * flat
    end
    local long = arm.long
    local carryWeight = if low then 1 else rear
    local far = if long then 0.35 - 0.05 * carryWeight else 0.52 - 0.12 * carryWeight
    local drop = if long then 0.025 + 0.055 * carryWeight else 0.08 * carryWeight
    local gx, gy, gz
    dx, dy, dz, gx, gy, gz = Arms.around(ped, sx, sy, sz, dx, dy, dz, far, low)
    gz -= drop
    -- The get-up turns the chest by 45 degrees. Ease out of the chest limits into a
    -- shoulder-relative stance before the game takes the wrist back.
    local blend = 0
    if rising then
        local phase = (now() - arm.rise) / math.max(cfg.rise, 0.2)
        local running = slide and slide.runningRise
        local t = if low and running then math.clamp((phase - 0.10) / 0.49, 0, 1)
            elseif low then math.clamp((phase - 0.18) / 0.65, 0, 1) else math.clamp(phase / 0.55, 0, 1)
        blend = t * t * (3 - 2 * t)
        if low and type(fx) == "number" then
            local forward = if long then 0.27 elseif running then 0.15 else 0.22
            if running then
                -- Let the muzzle fall with the forearm, away from the camera line.
                local pitch = if long then 0.42 else 0.82
                local flat = math.cos(pitch)
                dx += (fx * flat - dx) * blend
                dy += (fy * flat - dy) * blend
                dz += (-math.sin(pitch) - dz) * blend
            end
            gx += (fx * forward - gx) * blend
            gy += (fy * forward - gy) * blend
            gz += ((if long then -0.19 else -0.32) - gz) * blend
        elseif not low then
            local reach = if long then 0.34 else 0.51
            local weight = blend * (1 - rear)
            gx += (dx * reach - gx) * weight
            gy += (dy * reach - gy) * weight
            gz += (dz * reach - drop - gz) * weight
        end
    end
    local was, k = Arms.dir, 1 - math.exp(-dt * (if low then 10 else 25))
    if was then
        if rising then
            -- Limit the angular step as well as the reach when the torso swings under a steady camera.
            local turn = math.acos(math.clamp(was[1]*dx + was[2]*dy + was[3]*dz, -1, 1))
            if turn > 0.001 and turn < math.pi - 0.001 then
                local step = math.min(turn * k, math.rad(260) * dt)
                local a, b = math.sin(turn - step) / math.sin(turn), math.sin(step) / math.sin(turn)
                dx, dy, dz = was[1]*a + dx*b, was[2]*a + dy*b, was[3]*a + dz*b
                k = 1
            end
        end
        dx, dy, dz = was[1] + (dx - was[1]) * k, was[2] + (dy - was[2]) * k, was[3] + (dz - was[3]) * k
        local n = math.max(math.sqrt(dx * dx + dy * dy + dz * dz), 0.01)
        dx, dy, dz = dx / n, dy / n, dz / n
        local o = Arms.hold
        if rising then
            local distance = math.sqrt((gx - o[1]) ^ 2 + (gy - o[2]) ^ 2 + (gz - o[3]) ^ 2)
            k = math.min(1 - math.exp(-dt * 12), dt * 1.5 / math.max(distance, 0.001))
        end
        gx, gy, gz = o[1] + (gx - o[1]) * k, o[2] + (gy - o[2]) * k, o[3] + (gz - o[3]) * k
    end
    if Gun.m and not low and Gun.m.kickGun == gun then
        arm.kick = Gun.m.kick
    end
    Arms.check(ped, dt, low or rear > 0, dx, dy, dz)
    arm.low = low or rear > 0
    Arms.dir, Arms.hold = { dx, dy, dz }, { gx, gy, gz }
    -- A short kick and a longer settle. Keep both out of the smoothing history so bursts never accumulate.
    local age = now() - arm.kick
    local kick = if low or age >= 0.14 then 0 else math.min(age / 0.028, 1) * ((0.14 - age) / 0.112) ^ 2
    local pull = kick * (if long then 0.018 else 0.026)
    gx, gy, gz = gx - dx * pull, gy - dy * pull, gz - dz * pull + pull * 0.4
    local correction = if low then 1 - blend else 1 - 0.4 * blend
    dx, dy, dz = dx + arm.cx * correction, dy + arm.cy * correction, dz + arm.cz * correction + kick * (if long then 0.035 else 0.065)
    local norm = math.max(math.sqrt(dx * dx + dy * dy + dz * dz), 0.01)
    dx, dy, dz = dx / norm, dy / norm, dz / norm
    -- By the time the picture is drawn you are a step further, 10 cm at 7 m/s: so is the hand's place.
    local l = Arms.last
    local mx, my, mz = 0, 0, 0
    if l and math.sqrt((sx - l[1]) ^ 2 + (sy - l[2]) ^ 2 + (sz - l[3]) ^ 2) < 0.4 then
        mx, my, mz = sx - l[1], sy - l[2], sz - l[3]
        if rising then
            -- A shoulder lifting through a cut in the clip is not forward momentum.
            local lead = math.min(1, 3 * dt / math.max(math.sqrt(mx * mx + my * my + mz * mz), 0.001))
            mx, my, mz = mx * lead, my * lead, mz * lead
        end
    end
    Arms.last = { sx, sy, sz }
    local x,y,z = sx + gx + mx, sy + gy + my, sz + gz + mz
    -- Limit the actual target relative to the moving player. A small change
    -- in shoulder space alone cannot smooth the shoulder jumping in a blend.
    if slide then
        local prev = arm.relative
        if rising and prev then
            local vx,vy,vz = x-slide.x-prev[1],y-slide.y-prev[2],z-slide.z-prev[3]
            local fraction = math.min(1, dt*2.6/math.max(0.001,math.sqrt(vx*vx+vy*vy+vz*vz)))
            x,y,z = x-vx*(1-fraction),y-vy*(1-fraction),z-vz*(1-fraction)
        end
        arm.relative = {x-slide.x,y-slide.y,z-slide.z}
    end
    Arms.goal = {x,y,z}
    if slide and slide.high then
        -- Keep the pistol clear of the pavement even when the camera points down over the shoulder.
        local floor = slide.z - slide.high
        Arms.goal[3] = math.max(Arms.goal[3], math.min(sz + 0.14, floor + 0.34))
    end
    Arms.hand(ped, Arms.goal[1], Arms.goal[2], Arms.goal[3], dx, dy, dz)
    if not rising and arm.grip and slide then Arms.offer(gun) end
end

-- A throw from the slide. Slide says slide:let_go when the whip gets there (toss.duration by this clock), Weapon Throw lets
-- go then and sends weapon_throw:windup { released = true } (false: it did not leave the hand).
-- The hand is drawn back beside your head with the gun cocked up, waits there a moment, then whips forward faster and
-- faster through the moment it lets go; after that it carries on across your body and down, slowing to a stop, and the
-- fingers open. The draw and the whip are parts of the windup (the whip runs a little past it); the follow-through is in s.
Arms.COCK, Arms.WHIP, Arms.FOLLOW = 0.58, 0.46, 0.26

function Arms.told_toss(toss: any, how: string)
    detail(string.format("slide: throw arm %s: drawn back %.2f s, hand %.1f m/s as it let go (%.1f at most), followed through %.2f s, hand %.2f m from where it was sent on average",
        how, toss.duration * Arms.COCK, toss.rel or 0, toss.peak or 0, if toss.free then now() - toss.free else 0, (toss.miss or 0) / math.max(toss.n or 0, 1)))
end

function Arms.toss(ped: string, s: Slide, dt: number): boolean
    local arm = Arms.on
    local toss = arm and arm.toss
    if not toss then return false end
    local elapsed = now() - toss.at
    local holding = call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", ped) == arm.gun
    if toss.done and not toss.free then
        if toss.thrown or not holding then
            toss.free, toss.rel = now(), toss.hv -- it has left the hand: follow through
            Arms.releaseGrip(ped, 1 / 0.06) -- the fingers open (a stop takes 1 / seconds)
        else
            toss.waited = toss.waited or now()
        end
    end
    if not toss.done and not toss.told and elapsed >= toss.duration then
        toss.told = true
        pcall(vise.events.emit, "slide:let_go", arm.gun)
    end
    local follow = if toss.free then (now() - toss.free) / Arms.FOLLOW else 0
    local finished = if toss.free then follow >= 1
        elseif toss.done then now() - (toss.waited or now()) > 0.06 -- called off: the gun is still in the hand
        else elapsed > toss.duration + 0.20 or not holding
    if finished then
        Arms.told_toss(toss, if toss.free then "thrown" else "not thrown")
        Arms.stop(ped, 1 / 0.12)
        return false
    end
    local sx, sy, sz, dx, dy, dz = Gun.line(ped, dt)
    if not sx then return true end
    Arms.face(ped, s, dx, dy, dt)
    local flat = math.max(math.sqrt(dx*dx + dy*dy), 0.05)
    local hx, hy, rx, ry = dx / flat, dy / flat, dy / flat, -dx / flat -- ahead and to your right, level
    local function at(f: number, r: number, u: number): (number, number, number)
        return hx*f + rx*r, hy*f + ry*r, u
    end
    local function unit(x: number, y: number, z: number): (number, number, number)
        local n = math.max(math.sqrt(x*x + y*y + z*z), 0.001)
        return x / n, y / n, z / n
    end
    local lift = math.clamp(dz * 0.56, -0.12, 0.18) -- thrown up or down a little
    local gx, gy, gz, ax, ay, az
    if toss.free then
        -- On from where the whip had got to, as fast as it was going, to across the body and down.
        local p, v = toss.last or { at(0.4, 0.1, lift) }, toss.speed or { 0, 0, 0 }
        local u = math.min(follow, 1)
        local k = Arms.FOLLOW * math.min(1, 0.45 / math.max(0.001, Arms.FOLLOW * math.sqrt(v[1]^2 + v[2]^2 + v[3]^2)))
        local h0, h1, h2 = 2*u^3 - 3*u^2 + 1, (u^3 - 2*u^2 + u) * k, 3*u^2 - 2*u^3
        local fx, fy, fz = at(0.36, -0.16, lift - 0.24)
        gx, gy, gz = p[1]*h0 + v[1]*h1 + fx*h2, p[2]*h0 + v[2]*h1 + fy*h2, p[3]*h0 + v[3]*h1 + fz*h2
        local w = u * u * (3 - 2 * u)
        local ox, oy, oz = unit(at(0.6, -0.3, -0.6)) -- the wrist rolls over
        ax, ay, az = unit(dx + (ox - dx) * w, dy + (oy - dy) * w, dz + (oz - dz) * w)
    else
        local t = elapsed / toss.duration
        local draw = math.clamp(t / Arms.COCK, 0, 1)
        draw = draw * draw * (3 - 2 * draw)
        local whip = math.clamp((t - Arms.COCK) / Arms.WHIP, 0, 1)
        whip = whip * whip * whip -- faster and faster: fastest as it lets go
        local bx, by, bz = at(-0.18, 0.32, 0.20) -- drawn back beside the head
        local ex, ey, ez = at(0.56, 0.08, lift + 0.04) -- the arm out straight along the throw
        local start = toss.from
        local px, py, pz = start[1] + (bx - start[1]) * draw, start[2] + (by - start[2]) * draw, start[3] + (bz - start[3]) * draw
        gx, gy, gz = px + (ex - px) * whip, py + (ey - py) * whip, pz + (ez - pz) * whip
        local cx, cy, cz = unit(at(-0.35, 0.25, 0.90)) -- the gun cocked: muzzle up and back
        local dir = toss.dir
        local qx, qy, qz = dir[1] + (cx - dir[1]) * draw, dir[2] + (cy - dir[2]) * draw, dir[3] + (cz - dir[3]) * draw
        ax, ay, az = unit(qx + (dx - qx) * whip, qy + (dy - qy) * whip, qz + (dz - qz) * whip)
        local l = toss.last
        if l and dt > 0 then
            toss.speed = { (gx - l[1]) / dt, (gy - l[2]) / dt, (gz - l[3]) / dt }
        end
        toss.last = { gx, gy, gz }
    end
    local reach = math.sqrt(gx*gx + gy*gy + gz*gz)
    if reach > 0.6 then
        gx, gy, gz = gx * 0.6 / reach, gy * 0.6 / reach, gz * 0.6 / reach
    end
    if s.high then gz = math.max(gz, math.min(0.19, s.z - s.high + 0.39 - sz)) end
    -- How fast the hand really goes, from your shoulder (the slide itself left out), and how near where it was sent.
    local wx, wy, wz = bone_at(ped, R_HAND)
    if wx then
        local ox, oy, oz = wx - sx, wy - sy, wz - sz
        local was = toss.hand
        if was and dt > 0 then
            toss.hv = math.sqrt((ox - was[1])^2 + (oy - was[2])^2 + (oz - was[3])^2) / dt
            toss.peak = math.max(toss.peak or 0, toss.hv)
        end
        toss.hand = { ox, oy, oz }
        local aim = toss.aim
        if aim then
            toss.miss = (toss.miss or 0) + math.sqrt((ox - aim[1])^2 + (oy - aim[2])^2 + (oz - aim[3])^2)
            toss.n = (toss.n or 0) + 1
        end
        toss.aim = { gx, gy, gz }
    end
    local lead = math.min(dt * s.v, 0.10)
    Arms.hand(ped, sx+gx+s.dx*lead, sy+gy+s.dy*lead, sz+gz, ax, ay, az)
    return true
end

-- How far two sides of your gun point away from a direction, in degrees: along it and across it.
function Arms.gun(ped: string, dx: number, dy: number, dz: number): (number?, number, number?, number, number)
    local h = call("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", "h,i32->h", ped, 0)
    if not h or not vise.native.handle_valid(h) then
        return nil, 0, nil, 0, 0
    end
    local ax, ay, az = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", h)
    local bx, by, bz = call("ENTITY::_GET_ENTITY_RIGHT_VECTOR", "h->v3", h)
    if type(ax) ~= "number" or type(bx) ~= "number" then
        return nil, 0, nil, 0, 0
    end
    return math.deg(math.acos(math.clamp(ax * dx + ay * dy + az * dz, -1, 1))), math.deg(math.acos(math.clamp(bx * dx + by * dy + bz * dz, -1, 1))), bx, by, bz
end

-- How the gun lies when the game itself aims, once for each kind: to compare.
function Arms.compare(ped: string)
    if not (vise.input.is_down("RMB") or vise.input.pad_is_down("LT")) then
        Arms.aims = nil
        return
    end
    Arms.aims = Arms.aims or now()
    if now() - Arms.aims < 0.8 or not armed(ped) then
        return
    end
    local kind = if Gun.SHORT[call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", ped) or 0] then "short" else "long"
    local sx, sy, sz = bone_at(ped, SHOULDER)
    local tx, ty, tz = Gun.target()
    if Arms.refs[kind] or not sx or not tx or call("PLAYER::IS_PLAYER_FREE_AIMING", "i32->b", call("PLAYER::PLAYER_ID", "->i32") or 0) ~= true then
        return
    end
    Arms.refs[kind] = true
    local dx, dy, dz = tx - sx, ty - sy, tz - sz
    local d = math.max(math.sqrt(dx * dx + dy * dy + dz * dz), 0.01)
    local along, across = Arms.gun(ped, dx / d, dy / d, dz / d)
    local hx, hy, hz = bone_at(ped, R_HAND)
    local lx, ly, lz = bone_at(ped, L_HAND)
    if along and hx and lx then
        local ux, uy, uz = hx - sx, hy - sy, hz - sz
        local reach = math.sqrt(ux * ux + uy * uy + uz * uz)
        detail(string.format("slide: the game's own aiming (%s gun): gun %.0f along, %.0f across, arm %.0f degrees off, %.2f m out, hands %.2f m apart", kind, along, across,
            math.deg(math.acos(math.clamp((ux * dx + uy * dy + uz * dz) / d / math.max(reach, 0.01), -1, 1))), reach, math.sqrt((hx - lx) ^ 2 + (hy - ly) ^ 2 + (hz - lz) ^ 2)))
    end
end

function Gun.begin()
    if not Gun.m then
        Gun.m = { at = now(), time = 0, shots = 0, trigger = 0, own = 0, empty = 0, ammo = nil, gun = 0, k = 0, hips = 0, hands = 0, point = 0, last = 0, along = 0, across = 0, pose = "no pose", free = 0 }
    end
end

-- From your shoulder to what is under the crosshair. How far that is changes softly: the arm doesn't twitch when you look past
-- someone.
function Gun.line(ped: string, dt: number): (number?, number, number, number, number, number)
    local sx, sy, sz = bone_at(ped, SHOULDER)
    local x, y, z = View.eye()
    local tx, ty, tz = Gun.target()
    local hx, hy, hz = Gun.spot(ped)
    if not sx or not tx or not hx then
        return nil, 0, 0, 0, 0, 0
    end
    local far = math.clamp(math.sqrt((hx - x) ^ 2 + (hy - y) ^ 2 + (hz - z) ^ 2), 5, 60)
    Gun.far = if Gun.far and now() - Gun.far_at < 0.3 then Gun.far + (far - Gun.far) * math.min(dt * 10, 1) else far
    Gun.far_at = now()
    local dx, dy, dz = x + (tx - x) / 30 * Gun.far - sx, y + (ty - y) / 30 * Gun.far - sy, z + (tz - z) / 30 * Gun.far - sz
    local d = math.max(math.sqrt(dx * dx + dy * dy + dz * dz), 0.01)
    return sx, sy, sz, dx / d, dy / d, dz / d
end

-- You slide with the gun in your hand, without aiming.
function Gun.low(ped: string, dt: number, rising: boolean?)
    local sx, sy, sz, dx, dy, dz = Gun.line(ped, dt)
    if sx then
        Arms.step(ped, call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", ped) or 0, sx, sy, sz, dx, dy, dz, dt, true, rising == true)
    end
end

function Gun.step(ped: string, s: Slide, z: number, dt: number)
    local m = Gun.m
    s.aimed += dt
    m.time += dt
    local shooting = call("PED::IS_PED_SHOOTING", "h->b", ped) == true
    local gun = call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", ped) or 0
    if shooting and not m.shooting then
        m.kick, m.kickGun = now(), gun
        if s.dive and now()-(s.dive.kickAt or -1)>0.055 then s.dive.kickAt=now() end
    end
    m.shooting = shooting
    m.shots += if shooting then 1 else 0
    m.trigger += if vise.input.is_down("LMB") or vise.input.pad_is_down("RT") then 1 else 0
    local nativeAim = call("PLAYER::IS_PLAYER_FREE_AIMING", "i32->b", call("PLAYER::PLAYER_ID", "->i32") or 0) == true
    if s.dive and (nativeAim or (shooting and s.rise and now()-s.rise>=s.dive.recovery*AIM_HANDOFF)) then
        s.dive.pressGun=nil
        if shooting then
            s.dive.lastGun=gun
            s.dive.nextShot=vise.time.clock()+Gun.interval(gun)
        end
    elseif not nativeAim and not s.handedOff then
        Gun.shoot(ped, m, s.dive)
    elseif s.dive then
        s.dive.pressGun=nil
    end
    if s.rise and not s.handedOff then
        local elapsed = now() - s.rise
        local duration=if s.dive then s.dive.recovery else cfg.rise
        s.nativeSince = if nativeAim and elapsed >= duration * AIM_HANDOFF then s.nativeSince or now() else nil
        if s.nativeSince and now() - s.nativeSince >= 0.10 and elapsed >= duration * 0.78 then
            s.handedOff = true
            if Arms.on then Arms.on.normal = true end
            detail(string.format("slide: wrist handed to normal aim %.2f s into rise (%.2f s stable)", elapsed, now() - s.nativeSince))
        end
    end
    if not cfg.arms or s.handedOff or s.runFree then
        Arms.stop(ped, 0.28)
        return
    end
    if s.dive then return end -- Dive.pose keeps the two arms together, even between shots.
    local sx, sy, sz, dx, dy, dz = Gun.line(ped, dt)
    if not sx then
        return
    end
    if not Arms.on then
        local _, _, hz = bone_at(ped, HIPS)
        m.free = hz - (z - (s.high or 1))
    end
    if not nativeAim and now() >= (Arms.throwUntil or -1) and Arms.points(gun) and not s.under then
        Arms.face(ped, s, dx, dy, dt)
    end
    Arms.step(ped, gun, sx, sy, sz, dx, dy, dz, dt, false, s.rise ~= nil)
    if s.rise then
        return -- standing up is expected here; don't score it as a broken slide pose
    end
    if Arms.on and now() - Arms.on.at > 0.25 and now() - (m.up_at or -1) > 0.2 and now() - s.at > 0.4 then
        local hx, _, hz = bone_at(ped, HIPS)
        local lx, ly, lz = bone_at(ped, L_HAND)
        local rx, ry, rz = bone_at(ped, R_HAND)
        if hx and lx and rx and s.high then
            m.k += 1
            m.pose, m.try = if Arms.on.long then "long" else "short", Arms.on.try
            if m.k == 4 then -- which parts of the body the game moves this way right now
                m.parts = ""
                for i = 0, 6 do
                    m.parts ..= if call("IK::_INVERSE_KINEMATICS_IS_ACTIVE", "h,i32->b", ped, i) == true then tostring(i) else "-"
                end
            end
            m.hips += hz - (z - s.high)
            m.hands += math.sqrt((rx - lx) ^ 2 + (ry - ly) ^ 2 + (rz - lz) ^ 2)
            local ax, ay, az = rx - sx, ry - sy, rz - sz
            local w = Arms.hold
            m.last = math.deg(math.acos(math.clamp((ax * w[1] + ay * w[2] + az * w[3]) / math.max(math.sqrt(ax * ax + ay * ay + az * az) * math.sqrt(w[1] * w[1] + w[2] * w[2] + w[3] * w[3]), 0.01), -1, 1)))
            m.point += m.last
            if Arms.on.along then
                m.along += Arms.on.along
                m.across += Arms.on.across
                m.samples = (m.samples or 0) + 1
            end
            if m.k >= 3 and (m.hips / m.k > math.max(0.72, m.free + 0.1) or m.hands / m.k > 1.35) then -- standing, or the arms straight out
                detail(string.format("slide: pose %d (%s) spoils the slide: hips %.2f m up, %.2f before, hands %.2f m apart", Arms.way, Arms.WAYS[Arms.way].name, m.hips / m.k, m.free, m.hands / m.k))
                Arms.stop(ped, 0.1)
                Arms.way += 1
                Arms.wait = now() + 1.2 -- the next one in the next slide
                Arms.bad = Arms.way > #Arms.WAYS
                vise.storage.set("arms_mask", Arms.way)
            end
        end
    end
end

-- The log cuts off long lines.
function Gun.done(ped: string, s: Slide)
    local m = Gun.m
    Gun.m = nil
    Arms.stop(ped, 0.25)
    if not m or m.time < 0.05 then
        return
    end
    if s.dive and s.dive.firstFire and m.own>1 then
        detail(string.format("slide: %d dive trigger requests, mean real gap %.0f ms, target %.0f ms",m.own,1000*(s.dive.lastFire-s.dive.firstFire)/(m.own-1),1000*s.dive.period))
    end
    detail(string.format("slide: aimed %.2f s, trigger %d, fired %d (by the script %d, not ready %d), rounds %s -> %s", m.time, m.trigger, m.shots, m.own, m.empty, tostring(m.ammo),
        if m.own > 0 then tostring(Gun.left(ped, m.gun)) else "?"))
    if not m.try or not m.samples then
        return
    end
    local k = math.max(m.k, 1)
    detail(string.format("slide: arm, %s, pose %d, way %d (%s), %d frames: arm %.0f degrees off (%.0f at the end), gun %.0f along, %.0f across, hands %.2f m apart, hips %.2f m up (%.2f before), moved %s", m.pose, Arms.way, m.try, Arms.TRY[m.try].name, m.k, m.point / k, m.last, m.along / m.samples, m.across / m.samples, m.hands / k, m.hips / k, m.free, m.parts or "?"))
    if m.samples >= 6 and type(Arms.got[tostring(m.try)]) ~= "number" then
        Arms.got[tostring(m.try)] = math.floor(m.across / m.samples + 0.5 * m.point / k)
        vise.storage.set("arms_got4", Arms.got)
        if Arms.got[tostring(m.try)] <= Arms.GOOD then
            detail(string.format("slide: way %d points the gun well: it stays", m.try))
            return
        end
        local n = 0
        for i in Arms.TRY do
            n += if type(Arms.got[tostring(i)]) == "number" then 1 else 0
        end
        if n == #Arms.TRY then
            detail(string.format("slide: all ways to aim the arm are measured, number %d was the best", Arms.pick()))
        end
    end
end

-- Focus, the game's slow time. The player has two special abilities (slot 0 or 1; the calls look into slot * 8 + 0x70
-- without checking the number, so never any other). 0 is Focus as you know it, with the meter. The game turns it down in a
-- slide; 1 comes on, but has no meter of its own. So the script takes what it costs from the meter of 0. By the real clock.
local Focus: any = { slot = vise.storage.get("focus_slot"), bad = vise.storage.get("left_out_focus") == true }
if vise.storage.get("trying_focus") == true then
    Focus.bad = true
    vise.storage.set("left_out_focus", true)
    vise.storage.set("trying_focus", false)
end

function Focus.active(ped: string): number?
    for i = 0, 1 do
        if call("PLAYER::IS_SPECIAL_ABILITY_ACTIVE", "h,i32->b", ped, i) == true then
            return i
        end
    end
    return nil
end

Focus.rate = vise.storage.get("focus_rate") -- what the game's own Focus uses up in a second, once it was seen
if type(Focus.rate) ~= "number" or not (Focus.rate > 0.05 and Focus.rate < 20) then
    Focus.rate = nil
end

function Focus.meter(ped: string, checkOnly: boolean?): number?
    if (not checkOnly and not cfg.focus_costs) or call("PLAYER::IS_SPECIAL_ABILITY_ENABLED", "h,i32->b", ped, 0) ~= true then
        return nil -- this character has none: then it costs nothing
    end
    local m = call("PLAYER::_GET_PLAYER_SPECIAL_ABILITY_METER", "h,i32->f32", ped, 0)
    return if type(m) == "number" and m >= 0 and m < 1000 then m else nil
end

-- The game takes parts of a full meter (0 to 1), but tells the charge in it: set to a third for a moment, it says what full is.
function Focus.full(ped: string, m: number): number?
    call("PLAYER::_SET_PLAYER_SPECIAL_ABILITY_METER", "h,i32,f32->", ped, 0, 1 / 3)
    local full = (Focus.meter(ped) or 0) * 3
    if full < 0.1 then
        return nil
    end
    full = math.max(full, m)
    call("PLAYER::_SET_PLAYER_SPECIAL_ABILITY_METER", "h,i32,f32->", ped, 0, m / full)
    return full
end

-- Every frame: the Focus of a slide is paid for, and ends when the meter is empty. While you use the game's own, its price is learnt.
function Focus.pay(ped: string)
    local t = vise.time.clock()
    local dt = math.clamp(t - (Focus.paid or t), 0, 0.1)
    Focus.paid = t
    local own = call("PLAYER::IS_SPECIAL_ABILITY_ACTIVE", "h,i32->b", ped, 0) == true
    if own then
        local w, m = Focus.watch, Focus.meter(ped)
        if not m then
            Focus.watch = nil
        elseif not w or m > w.last + 0.001 then -- just begun, or charged in between
            Focus.watch = { at = t, from = m, last = m }
        else
            w.last = m
            if t - w.at > 1.5 and w.from - m > 0.2 and m > 0.05 then
                local rate = (w.from - m) / (t - w.at)
                if rate < 20 and math.abs(rate - (Focus.rate or 0)) > 0.1 then
                    Focus.rate = rate
                    vise.storage.set("focus_rate", rate)
                    detail(string.format("slide: the game's own Focus uses up %.2f a second", rate))
                end
                Focus.watch = { at = t, from = m, last = m }
            end
        end
        return
    end
    Focus.watch = nil
    if not Focus.owes then
        return
    elseif call("PLAYER::IS_SPECIAL_ABILITY_ACTIVE", "h,i32->b", ped, 1) ~= true then
        if t - Focus.owes.at > 0.3 then
            detail(string.format("slide: Focus took %.2f from the meter in %.1f s, %.2f of %.2f left", Focus.owes.took, t - Focus.owes.at, Focus.meter(ped) or -1, Focus.owes.full or -1))
            Focus.owes = nil
        end
        return
    end
    local o, m = Focus.owes, Focus.meter(ped)
    if not m or o.bad then
        return
    end
    o.full = o.full or Focus.full(ped, m)
    if not o.full then
        o.bad = true
        log_once("the Focus meter can't be used")
        return
    end
    local left = math.max(m - (Focus.rate or 1) * dt, 0)
    o.took += m - left
    call("PLAYER::_SET_PLAYER_SPECIAL_ABILITY_METER", "h,i32,f32->", ped, 0, math.clamp(left / o.full, 0, 1))
    if left <= 0.01 then
        call("PLAYER::_SPECIAL_ABILITY_DEACTIVATE", "h,i32,b->", ped, 1, false)
        Focus.mine = nil
    end
end

function Focus.learn(slot: number)
    if Focus.slot ~= slot then
        Focus.slot = slot
        vise.storage.set("focus_slot", slot)
        detail("slide: Focus is ability " .. slot)
    end
end

function Focus.state(ped: string): string
    local t = {}
    for i = 0, 1 do
        table.insert(t, string.format("%d %s %.2f", i, if call("PLAYER::IS_SPECIAL_ABILITY_ENABLED", "h,i32->b", ped, i) == true then "can" else "can't", call("PLAYER::_GET_PLAYER_SPECIAL_ABILITY_METER", "h,i32->f32", ped, i) or -1))
    end
    return table.concat(t, ", ")
end

function Focus.ask(ped: string, slot: number)
    Focus.asked, Focus.at = slot, vise.time.clock()
    if not Focus.safe then
        Focus.safe = Focus.at
        vise.storage.set("trying_focus", true) -- if the game dies at it, it is never done again
    end
    call("PLAYER::_SPECIAL_ABILITY_ACTIVATE", "h,i32->", ped, slot)
end

function Focus.start(ped: string)
    if Focus.bad or Focus.asked then
        return
    end
    local on = Focus.active(ped)
    if on then
        return -- it is on already: yours, so it stays on after the slide too
    end
    local m = Focus.meter(ped)
    if m and m < 0.15 then
        detail("slide: no Focus, the meter is empty")
        return
    end
    Focus.tried = 1
    Focus.ask(ped, if Focus.slot == 0 then 0 else 1)
end

-- Each frame of a slide: did it come on? If not, the other one.
function Focus.step(ped: string)
    if not Focus.asked then
        return
    end
    local on = Focus.active(ped)
    if on then
        Focus.mine, Focus.asked = on, nil
        Focus.owes = if on == 1 then { at = vise.time.clock(), took = 0 } else nil -- 0 takes it from the meter by itself
        detail(string.format("slide: Focus on after %.2f s (ability %d)", vise.time.clock() - Focus.at, on))
        Focus.learn(on)
    elseif vise.time.clock() - Focus.at > 0.15 then
        local dive=slide and slide.dive
        local charge=if dive then Focus.meter(ped,true) else nil
        if dive and (not charge or charge<0.15 or slide.rise) then
            Focus.asked=nil
        elseif dive and dive.aimStart and not dive.retried and Focus.asked==1 then
            -- Let the native aim / roll task release the ability before
            -- trying the other slot, which can be denied during a dive.
            dive.retried=true
            Focus.ask(ped,1)
        elseif Focus.tried == 1 then
            Focus.tried = 2
            Focus.ask(ped, 1 - Focus.asked)
        else
            detail("slide: Focus didn't come on (" .. Focus.state(ped) .. ")")
            Focus.asked = nil
        end
    end
end

function Focus.stop(ped: string)
    local mine = Focus.mine
    Focus.mine, Focus.asked = nil, nil
    if mine and cfg.focus_ends and call("PLAYER::IS_SPECIAL_ABILITY_ACTIVE", "h,i32->b", ped, mine) == true then
        call("PLAYER::_SPECIAL_ABILITY_DEACTIVATE", "h,i32,b->", ped, mine, false)
    end
end

function Focus.calm()
    if type(Focus.safe) == "number" and vise.time.clock() - Focus.safe > 3 then
        Focus.safe = true
        vise.storage.set("trying_focus", false)
    end
end

-- The menu waits for a key or a controller button: the next one you press, or Esc to leave it as it was. The menu asks this in
-- every picture too, so it works while the game is paused. By the real clock.
local Pick: any = { on = nil }
function Pick.look(): string?
    local c = Pick.on
    if not c then
        return nil
    end
    local t = vise.time.clock()
    if t > c.till or c.key and vise.input.is_down("ESC") then
        Pick.on = nil
        return nil
    elseif not c.key then
        return nil -- just chosen: until the key is up again it does nothing
    end
    local held, first = c.held or {}, c.held == nil
    c.held = held
    for _, k in if c.key == "pad" then PADS else KEYS do
        local down = k ~= "off" and (if c.key == "pad" then vise.input.pad_is_down(k) else vise.input.is_down(k))
        if not down then
            held[k] = nil
        elseif first then
            held[k] = true -- held since before: not meant for this
        elseif not held[k] then
            cfg[c.key], changed = k, now()
            Pick.on = { till = t + 0.5 }
            return k
        end
    end
    return nil
end

-- Its line in the menu. Answers true when it was switched off.
function Pick.row(key: string, label: string): boolean
    if Pick.on and Pick.on.key == key then
        vise.ui.button(label .. (if key == "pad" then ": press a button now (Esc: cancel)" else ": press a key now (Esc: cancel)"))
        if key == "pad" and cfg.pad ~= "off" then
            vise.ui.same_line()
            if vise.ui.button("No button") then
                Pick.on = nil
                return true
            end
        end
    elseif vise.ui.button(string.format("%s: %s  (click to change)", label, cfg[key])) then
        Pick.on = { key = key, till = vise.time.clock() + 10 }
    end
    return false
end

local function over(ped: string, s: Slide, why: string, out: number?)
    slide, ended = nil, now()
    local e = s.early
    if e and #e.body > 0 then
        detail(string.format("slide: start, m/s along it every 0.05 s, ran %.1f before: body %s | hips %s", s.run,
            table.concat(e.body, " "), table.concat(e.hips, " ")))
    end
    local d = s.dive
    if d and d.health then
        local hp=call("ENTITY::GET_ENTITY_HEALTH","h->i32",ped)
        if type(hp)=="number" then
            detail(string.format("slide: forward health %d to %d, lowest vertical speed %.2f m/s",d.health,hp,d.minVz or 0))
        end
    end
    if d and d.x0 then
        if d.minReach then
            detail(string.format("slide: forward measured gun reach %.2f to %.2f m, left sweep %.2f m",
                d.minReach,d.maxReach,(d.maxLeft or 0)-(d.minLeft or 0)))
        end
        if d.lineN then
            detail(string.format("slide: forward extension, head above hips mean %.2f m, lowest %.2f m, chest above hips mean %.2f m (%d frames)",
                d.headSum/d.lineN,d.headMin,d.chestSum/d.lineN,d.lineN))
        end
        if d.hipAir then
            detail(string.format("slide: %s hips above ground at 0.40/0.55/0.70 s: %.2f / %.2f / %.2f m",
                d.key,d.hipAir,d.hipGlide or -1,d.hipLand or -1))
        end
        if d.kneeMin then
            detail(string.format("slide: %s leg clearance %.3f m minimum, rise %s, support %.2f s",
                d.key,d.kneeMin,if d.riseMin then string.format("%.3f m",d.riseMin) else "not sampled",d.supportTime or 0))
        end
        if d.wristN then
            detail(string.format("slide: %s wrist relative to head, mean %.2f m, peak %.2f m, above head %d/%d frames",
                d.key,d.wristSum/d.wristN,d.wristPeak,d.wristHigh,d.wristN))
        end
        if d.key=="back" then
            detail(string.format("slide: back approach %.2f m, peak wrong-way travel %.2f m",d.approach,d.wrongWay or 0))
        end
        if d.flight then
            if d.impact then
                detail(string.format("slide: %s contact at %.3f s, speed %.2f m/s, stopped after %.2f m",
                    d.key,d.impact,d.contactSpeed,(d.stoppedAt or d.along)-d.impactAt))
            end
            detail(string.format("slide: %s peak lift %.2f m, airborne %.2f s, mid-flight torso along %.2f m, across %.2f m",
                d.key,d.peak or 0,d.airtime or 0,d.midAlong or 0,d.midCross or 0))
        end
        detail(string.format("slide: %s torso peak lean %.0f deg, along %.2f, across %.2f, hip drop %.2f m, mask %s",
            d.key,d.lean or 0,d.forward or 0,d.side or 0,d.drop or 0,tostring(d.mask)))
        detail(string.format("slide: %s dive path %.2f m, peak drift %.2f m, heading error %.1f deg, aim pose %s, barrel %.1f deg (%d samples)",
            d.key,d.along or 0,d.drift or 0,(d.errorSum or 0)/math.max(1,d.frames or 0),tostring(d.poseSeen),
            (d.angleSum or 0)/math.max(1,d.samples or 0),d.samples or 0))
    end
    if s.turnPeak then
        detail(string.format("slide: turned %.0f degrees from travel while aiming", math.deg(s.turnPeak)))
    end
    end_old(ped, s)
    if not s.riseFading then
        -- A stop takes 1 / seconds: "out" is in seconds, so 0.24 held a released dive in its pose for 4 s.
        anim("stop", ped, s.dict, s.clip, 1 / math.max(out or 0.5, 0.03))
    end
    detail(string.format("slide: %.1f m in %.2f s, from %.1f to %.1f m/s, went %.0f %% of the way it should (%s%s%s): %s", s.went, now() - s.at, s.v0, s.v,
        100 * s.went / math.max(s.wished, 0.01), if s.step then "moved step by step" else "pushed", (if s.rise then string.format(", got up in %.2f s", now() - s.rise) else "") .. (if s.loop then ", with the looping move" else if s.again > 0 then string.format(", move started %d times again", s.again) else "")
            .. (if s.shaken > 0 then string.format(", stumble cut short %d times", s.shaken) else "")
            .. (if s.seen then string.format(", move on after %.2f s", s.seen) else ", move never seen")
            .. (if s.cut then ", " .. s.cut else ""),
        if call("PED::IS_PED_DUCKING", "h->b", ped) == true then ", crouched after it" else "", why))
    local real = vise.time.clock() - s.real
    if real > (now() - s.at) * 1.15 + 0.05 then
        detail(string.format("slide: slow motion or a pause in it: %.1f s by the clock, %.1f s of game time", real, now() - s.at))
    end
    detail(string.format("slide: crosshair in %d pictures, gun in hand: %s, the view moved up to %.2f m", s.drawn, tostring(s.dot), View.most or 0))
    View.most = 0
    Gun.done(ped, s)
    Focus.stop(ped)
end

-- Its move from where it is now. The old one is stopped after the new one has begun; a stop goes by the name of the move.
local function play(ped: string, s: Slide, blend: number)
    local since, dict, clip = now() - s.at, s.dict, s.clip
    local o: any = { blend_in = blend, blend_out = 0.3, rate = 1, loop = true }
    if s.loop then
        local style = STYLES[if STYLES[cfg.style].clip == clip then 3 - cfg.style else cfg.style]
        s.dict, s.clip = style.dict, style.clip
    else
        s.dict, s.clip = ENTER.dict, ENTER.clip
        o.rate, o.loop, o.hold_last_frame, o.start_phase = cfg.rate, nil, true, math.min(since * cfg.rate / ENTER.s, 0.95)
    end
    s.played = since
    anim("play", ped, s.dict, s.clip, o)
    if s.clip ~= clip then
        end_old(ped, s)
        s.old = { dict = dict, clip = clip, at = now() + 0.17 }
    end
end

-- You ran into someone and stumble: the game's own move for that has the body, the slide's move is dropped and the push
-- does nothing (you glided along standing, 20 Dec). It is ended, and the slide goes on where it was, in the same frame.
local function shake_off(ped: string, s: Slide)
    s.shaken += 1
    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
    s.step, s.base = false, { now() - s.at, s.went, s.wished }
end

-- Runs at least that fast: without it the game's own run starts slowly after the slide.
local Gait: any = { on = nil }
function Gait.hold(ped: string)
    Gait.on = ped
    call("PED::SET_PED_MIN_MOVE_BLEND_RATIO", "h,f32->", ped, 3.0)
end

function Gait.free()
    if Gait.on then
        call("PED::_CLEAR_PED_MIN_MOVE_BLEND_RATIO", "h->", Gait.on)
        Gait.on = nil
    end
end

local function start(ped: string, x: number, y: number, z: number, dive: any?)
    if not ready() and not dive then
        log_once("the moves aren't loaded yet")
        return
    end
    local move = dive or ENTER
    -- Start with the planted stride. The flight pose follows the push.
    local r = anim("play", ped, move.dict, move.clip, {
        blend_in = if not dive then 0.12 elseif dive.key=="back" then 0.23 else 0.145,
        blend_out = 0.3, rate = if dive then dive.rate else cfg.rate, hold_last_frame = true,
        start_phase = if dive then dive.entry else nil,
    })
    if type(r) ~= "table" or r.status == "unavailable" then
        log_once("the slide move can't be played")
        return
    end
    local gx, _, ground = probe(x, y, z, x, y, z - 2, ped)
    local v = if dive then dive.speed else math.min(best.v * cfg.push, 11)
    -- Momentum: you go on at the speed you ran. What the speed setting adds comes in over the drop into the slide: all at
    -- once, as the legs went forward, it looked like being pulled by the feet (20 Dec).
    local first = if dive then v else math.min(best.v, v)
    slide = {
        at = now(), dx = if dive then dive.dx else best.dx, dy = if dive then dive.dy else best.dy, v = first, v0 = v, gain = v - first, slope = 0, x = x, y = y, z = z,
        hit = {}, went = 0, wished = 0, high = if dive then dive.height else if gx then z - ground else nil, step = false, air = 0, dict = move.dict, clip = move.clip, loop = false, dive = dive,
        old = nil, aim = false, run = best.v, under = false, sprint = best.v > 5.5 or call("TASK::IS_PED_SPRINTING", "h->b", ped) == true, real = vise.time.clock(),
        aimed = 0, dot = false, drawn = 0,
        shot_at = -9,
        played = 0, again = 0, base = { 0, 0, 0 }, shaken = 0, heading = call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped), rise = nil,
    }
    if armed(ped) then
        Arms.fetch(x, y, z)
    end
end

-- Everyone near you. The game's list: how many at +0x08, how big one is at +0x10, then 16-byte handles from +0x28.
local function people(ped: string): { string }
    local ref, out = buffer.create(64), {}
    call("PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", ped, ref, -1)
    local at = buffer.readu32(ref, 0) + buffer.readu32(ref, 4) * 4294967296
    local head = if at > 65536 and vise.memory then vise.memory.read(at, 0x28) else nil
    if head and buffer.readu32(head, 0x10) == 16 then
        local n = buffer.readu32(head, 8)
        local list = if n > 0 and n < 4096 then vise.memory.read(at + 0x28, math.min(n, 200) * 16) else nil
        for i = 0, (if list then math.min(n, 200) else 0) - 1 do
            table.insert(out, buffer.readstring(list, i * 16, 16))
        end
    end
    local near = buffer.create(16)
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
    if type(x) == "number" and call("PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,b->b", x, y, z, 4.0, true, true, near, false, false, false, false) == true then
        table.insert(out, buffer.readstring(near, 0, 16))
    end
    return out
end

local swept: { Swept } = {}

-- The game's request to let a body go: which kind, then the shortest and longest time in ms. "script": they try to stay
-- on their feet; "relax": limp.
local function let_go(who: string, kind: string, ms: number)
    local ask = buffer.create(128)
    buffer.writeu32(ask, 0, vise.joaat(kind))
    buffer.writei32(ask, 4, ms)
    buffer.writei32(ask, 8, math.floor(ms * 1.4))
    if kind == "script" then
        buffer.writeu32(ask, 12, 0xAEF795DB) -- which behaviour: the usual one
    end
    call("PED::_REQUEST_RAGDOLL_FOR_PED", "h,buf->b", who, ask)
end

-- One part of them, until it goes as fast as it should. Nobody knows how much a force does to it, so each push is as
-- strong as the last one showed it has to be.
local function move_limb(w: Swept, l: Limb)
    local x, y = bone_at(w.who, l.bone)
    if not x then
        return
    end
    local speed = 0
    if l.x and now() > l.at then
        speed = ((x - l.x) * w.dx + (y - l.y) * w.dy) / (now() - l.at)
        l.top = math.max(l.top, speed)
        local got = if l.add > 0 then (speed - l.was) / l.add else 0
        if got > 0.5 then
            l.gain = math.clamp(0.7 / got, l.gain * 0.25, math.min(l.gain * 2.5, 0.6))
        elseif speed < l.goal * 0.5 then
            l.gain = math.min(l.gain * 1.4, 0.6)
        end
    end
    l.x, l.y, l.at, l.was, l.add = x, y, now(), speed, 0
    if speed < l.goal then
        l.add = (l.goal - speed) * l.gain
        local cx, cy, cz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", w.who, false)
        local _, _, z = bone_at(w.who, l.bone)
        if type(cx) == "number" then
            call("ENTITY::APPLY_FORCE_TO_ENTITY", "h,i32,v3,v3,i32,b,b,b,b,b->", w.who, 1, w.dx * l.add, w.dy * l.add, 0.0, x - cx, y - cy, z - cz,
                l.part, false, false, true, false, true)
        end
    end
end

-- Their legs give way and you take them along a little. Pushing head and hips in opposite ways made them spin (20 Dec).
local function sweep(ped: string, s: Slide, x: number, y: number, z: number, dt: number)
    for _, who in people(ped) do
        if who ~= ped and not s.hit[who] and vise.native.handle_valid(who) and call("ENTITY::IS_ENTITY_A_PED", "h->b", who) == true then
            local qx, qy, qz = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", who, false)
            if type(qx) == "number" then
                local k = (qx - x) * s.dx + (qy - y) * s.dy
                local side = math.abs((qx - x) * s.dy - (qy - y) * s.dx)
                if k > -0.4 and k < 0.85 + s.v * dt * 2 and side < 0.7 and math.abs(qz - z) < 1.3 and call("PED::IS_PED_ON_FOOT", "h->b", who) == true then
                    s.hit[who] = true
                    call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", ped, who, false)
                    local was = call("PED::IS_PED_RAGDOLL", "h->b", who) == true or call("PED::IS_PED_DEAD_OR_DYING", "h,b->b", who, true) == true
                    if not PARTNER[call("PERSCHAR::_GET_PERSCHAR_INFO_HASH", "h->u32", who) or 0] then
                        call("PED::SET_PED_CAN_RAGDOLL", "h,b->", who, true)
                        if not was then
                            if cfg.sweep_hurt > 0 then
                                call("PED::APPLY_DAMAGE_TO_PED", "h,i32,i32,h,b,u32->", who, math.floor(cfg.sweep_hurt), 0, ped, false, UNARMED)
                            end
                            let_go(who, "script", 700) -- stiff at first, or their legs fold and they drop where they stand
                        end
                        local v = math.max(s.v, 3) * cfg.sweep_power
                        local limbs: { Limb } = {}
                        local function add(b: number, part: number, goal: number)
                            table.insert(limbs, { bone = b, part = part, goal = goal, gain = 0.04, x = nil, y = 0, at = 0, was = 0, add = 0, top = 0 })
                        end
                        if not was then
                            add(SHINS[1][1], SHINS[1][2], v * 0.75)
                            add(SHINS[2][1], SHINS[2][2], v * 0.75)
                        end
                        add(HIPS, 0, v * 0.3)
                        table.insert(swept, { who = who, at = now(), x = qx, y = qy, v = v, dx = s.dx, dy = s.dy, was = was, limp = nil, loose = was, limbs = limbs, tilt = nil, turned = 0, most = 0 })
                        s.v *= 0.93
                    end
                end
            end
        end
    end
end

local function update_swept()
    for i = #swept, 1, -1 do
        local w = swept[i]
        local age = now() - w.at
        if not vise.native.handle_valid(w.who) or call("ENTITY::DOES_ENTITY_EXIST", "h->b", w.who) ~= true then
            table.remove(swept, i)
        elseif age < 1.2 then
            if w.was or call("PED::IS_PED_RAGDOLL", "h->b", w.who) == true then
                w.limp = w.limp or now()
                local down = now() - w.limp
                if down < (if w.was then 0.1 else 0.2) then
                    for _, l in w.limbs do
                        move_limb(w, l)
                    end
                elseif not w.loose then
                    w.loose = true
                    let_go(w.who, "relax", 1500)
                end
                -- How far over they are: 0 = upright, below 0 = head behind, towards where you came from.
                local hx, hy, hz = bone_at(w.who, HEAD)
                local px, py, pz = bone_at(w.who, HIPS)
                if hx and px then
                    local t = math.deg(math.atan2((hx - px) * w.dx + (hy - py) * w.dy, hz - pz))
                    if w.tilt then
                        w.turned += (t - w.tilt + 180) % 360 - 180
                        if math.abs(w.turned) > math.abs(w.most) then
                            w.most = w.turned
                        end
                    end
                    w.tilt = t
                end
            end
        else
            table.remove(swept, i)
            local x, y = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", w.who, false)
            detail(string.format("slide: swept someone%s at %.1f m/s: %s, limp after %.2f s, shins up to %.1f m/s, hips %.1f, tipped over by %.0f degrees, at most %.0f, %.1f m further on",
                if w.was then " on the ground" else "", w.v, if call("PED::IS_PED_RAGDOLL", "h->b", w.who) == true then "down" else "on their feet", if w.limp then w.limp - w.at else -1,
                w.limbs[1].top, w.limbs[#w.limbs].top, w.turned, w.most, if type(x) == "number" then math.sqrt((x - w.x) ^ 2 + (y - w.y) ^ 2) else 0))
        end
    end
end

local function moving(): boolean
    local i = vise.input
    return i.is_down("W") or i.is_down("A") or i.is_down("S") or i.is_down("D") or math.abs(i.pad_axis("LX")) + math.abs(i.pad_axis("LY")) > 0.3
end

local function push(ped: string, s: Slide)
    local _, _, vz = call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", ped, -1)
    local v = s.v
    call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", ped, s.dx * v, s.dy * v, if type(vz) == "number" then math.clamp(vz, -8, 1) else 0)
end

-- Slower than this you get up. If you sprinted into it and keep going it ends while you are still fast, so that the run
-- doesn't have to start all over.
local function slowest(s: Slide): number
    return if s.sprint and moving() then math.max(END_SPEED, math.min(s.run * KEEP, s.v0 - 1)) else END_SPEED
end

-- So that it takes as long as the setting says, whatever speed it ends at.
local function drag_of(s: Slide, stretch: number): number
    return math.max(s.v0 - slowest(s), 1) / (cfg.length * stretch)
end

-- The slide is over: up again, still going forward.
local function get_up(ped: string, s: Slide, why: string)
    Focus.stop(ped)
    Arms.offer(0)
    if s.aim then s.aimUntil = now()+0.14 end
    if s.aimed > 0 then
        s.heading = call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
    end
    if cfg.rise < 0.2 or anim("has_dict_loaded", RISE.dict) ~= true then
        over(ped, s, why)
        return
    end
    -- For an ordinary sprint exit, let the running task animate the
    -- shoulders and hands. Only the legs need the get-up layer.
    local running = s.sprint and moving() and not s.aim and (s.backstep or 0) < 0.35
        and now() >= (Arms.throwUntil or -1) and Arms.on and Arms.on.low and not Arms.on.toss
    local keepHand = Arms.on and Arms.on.bare or now() < (Arms.throwUntil or -1)
    if running then
        s.runFree = true
        Arms.stop(ped, 0.21)
    elseif not keepHand or (Arms.on and not Arms.on.bare) then
        Arms.stop(ped, 0.3)
    end
    s.under = running or (moving() and not keepHand)
    local old_dict, old_clip = s.dict, s.clip
    local r = anim("play", ped, RISE.dict, RISE.clip, {
        blend_in = 0.3, blend_out = 0.45, rate = RISE.rate,
        secondary = if s.under then true else nil, movable = if s.under then true else nil,
        filter = if running then "lowerbody_filter" else nil,
    })
    if type(r) ~= "table" or r.status == "unavailable" then
        over(ped, s, why)
        return
    end
    if running then
        end_old(ped, s)
        Gait.hold(ped)
        anim("stop", ped, old_dict, old_clip, 1 / 0.32)
        detail("slide: running get-up, native arms")
    elseif s.under then
        end_old(ped, s)
        s.old = { dict = old_dict, clip = old_clip, at = now() + 0.32 }
    end
    s.rise, s.why, s.dict, s.clip = now(), why, RISE.dict, RISE.clip
    if Arms.on then
        Arms.on.rise = s.rise
    end
    Trace.start(s.run)
end

-- A car in the way: an open door is thin and can be beside the middle of you, where one line ahead goes past it. So: left,
-- middle and right, at hip and at shin height, and across in front of you for a door you meet at its edge.
local WIDE = { { -0.25, 0, -0.25, 1 }, { 0.25, 0, 0.25, 1 }, { 0, 0, 0, 1 }, { -0.15, 1, 0.15, 1 } } -- from: beside, ahead (part); to: the same
local function car_ahead(ped: string, s: Slide, x: number, y: number, z: number, ahead: number): string?
    for _, low in { 0.3, 0.62 } do
        for i, w in WIDE do
            local a, b = ahead * w[2], ahead * w[4]
            local hx, _, _, up, what, nx, ny = probe(x + s.dx * a + s.dy * w[1], y + s.dy * a - s.dx * w[1], z - low - s.slope * a,
                x + s.dx * b + s.dy * w[3], y + s.dy * b - s.dx * w[3], z - low - s.slope * b, ped)
            -- Beside you only what faces you counts: you can still slide along the side of a car.
            if hx and up < 0.6 and what and vise.native.handle_valid(what) and (i > 2 or nx * s.dx + ny * s.dy < -0.5)
                and call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", what) == true then
                return string.format("a car in the way (%s, %.1f m over the ground)", if i == 1 then "left" elseif i == 2 then "right" elseif i == 3 then "ahead" else "its edge",
                    math.max((s.high or 1) - low, 0))
            end
        end
    end
    return nil
end

-- Buffer the first tap so a jump or roll cannot start before the dive.
local Dive: any = {
    gravity=15.0, skid=0.24, drive=0.055,
    jump=vise.joaat("INPUT_JUMP"),
    roll=vise.joaat("INPUT_DIVE"),
    -- front_03 extends both legs and swings the free arm forward in a
    -- single motion. It finishes face down and never starts a get-up.
    belly="gameplay@ai_getup@male_generic@enter@to_prone",
    bellyClip="front_03",bellyPhase=0.025,bellyRate=1.06,
    prone=LOCOMOTION.."normal@prone@transition@run_to_prone_run",
    stand=LOCOMOTION.."combat@prone_front@getup@to_idle",
    walk=LOCOMOTION.."combat@prone_front@getup@to_walk",
    run=LOCOMOTION.."combat@prone_front@getup@to_run",
    sets = {
    -- Only use the opening weight shift, before the knees fold under.
    fwd = {clip="transition_l",rate=1.0,speed=8.65,entry=0.048},
    left = {clip="transition_l_turn_l1",rate=1.14,speed=7.55,entry=0.048},
    right = {clip="transition_r_turn_r1",rate=1.14,speed=7.55,entry=0.048},
    back = {clip="enter_back_left_-180",rate=0.69,speed=7.55,entry=0.40},
} }

function Dive.reset()
    Dive.tap, Dive.pending = nil, nil
end

function Dive.direction(yaw: number): (string,number,number)
    local down = vise.input.is_down
    local side = (if down("D") then 1 else 0) - (if down("A") then 1 else 0)
    local forward = if down("S") and not down("W") then -1 else 1
    local x,y = -math.sin(yaw),math.cos(yaw)
    if side ~= 0 then
        return if side < 0 then "left" else "right", side*y, -side*x
    end
    return if forward < 0 then "back" else "fwd", forward*x, forward*y
end

function Dive.load()
    Arms.load()
    for _,dict in {Dive.belly,Dive.prone,Dive.stand,Dive.walk,Dive.run} do
        if anim("has_dict_loaded",dict)~=true then anim("request_dict",dict) end
    end
    ready()
end

-- Keep launch velocity in the original camera frame. Only the heading follows
-- a new sight line. A sideways jump must never become a turn into a run.
Dive.controls = {vise.joaat("INPUT_MOVE_LR"),vise.joaat("INPUT_MOVE_UD"),SPRINT}
function Dive.wrap(a: number): number
    return (a + math.pi) % (2 * math.pi) - math.pi
end

function Dive.ease(t: number): number
    t=math.clamp(t,0,1)
    return t*t*(3-2*t)
end

-- The lateral prone variants only turn a few degrees by themselves. Rotate
-- the long axis of the falling body into travel while retaining a separate
-- sight bearing for the hand. Unwind only once the knees are under the body.
function Dive.bank(d: any,age: number): number
    if d.key=="fwd" and d.rollAt then
        -- This clip carries the head about 20 degrees to the left before
        -- straightening. Take out most of that drift, leaving the natural
        -- twist between the hips and shoulders. The sight stays independent.
        local t=age-d.rollAt
        return -math.rad(15)*Dive.ease((t-0.04)/0.22)*(1-Dive.ease((t-0.34)/0.30))
    end
    if not d.sideSign then return 0 end
    local out=1-Dive.ease(((d.recovering or 0)-0.015)/0.50)
    return d.sideSign*math.rad(78)*Dive.ease((age-0.045)/0.32)*out
end

function Dive.face(ped: string,d: any,dt: number,want: boolean)
    if not d.freeMove then
        for _,c in Dive.controls do
            call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,c,false)
        end
    end
    local fx,fy=call("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",ped)
    if type(fx)~="number" or fx*fx+fy*fy<0.01 then return end
    local facing=math.atan2(-fx,fy)
    if not d.unit then
        local h=call("ENTITY::GET_ENTITY_HEADING","h->f32",ped)
        if type(h)=="number" and math.abs(h)>0.05 then
            local r=math.abs(Dive.wrap(h-facing))
            local deg=math.abs(Dive.wrap(math.rad(h)-facing))
            if math.min(r,deg)<0.1 then d.unit=if r<=deg then 1 else 180/math.pi end
        end
    end
    d.look=d.look or d.yaw
    if want then
        local _,_,yaw=call("CAMERA::GET_GAMEPLAY_CAM_ROT","i32->v3",2)
        if type(yaw)=="number" then
            if math.abs(yaw)>6.4 then yaw=math.rad(yaw) end
            local limit=math.rad(340)*dt
            d.look+=math.clamp(Dive.wrap(yaw-d.look),-limit,limit)
        end
    end
    local bank=Dive.bank(d,now()-d.launch)
    if dt>0 then
        d.frames=(d.frames or 0)+1
        d.errorSum=(d.errorSum or 0)+math.deg(math.abs(Dive.wrap(facing-d.look-bank)))
    end
    call("ENTITY::SET_ENTITY_HEADING","h,f32->",ped,Dive.wrap(d.look+bank)*(d.unit or 1))
end

-- Convert a world-space rotation axis into a bone's current local axes.
-- Some hosts return the origin for every offset. Skip those bones.
function Dive.localAxis(ped: string,id: number,hx: number,hy: number,hz: number,
    x: number,y: number,z: number): (number?,number?,number?)
    local function project(u: number,v: number,w: number): number?
        local a,b,c=call("PED::GET_PED_BONE_COORDS","h,i32,v3->v3",ped,id,u,v,w)
        if type(a)~="number" then return nil end
        local rx,ry,rz=a-hx,b-hy,c-hz
        local length=math.sqrt(rx*rx+ry*ry+rz*rz)
        if length<0.075 or length>0.125 then return nil end
        return (rx*x+ry*y+rz*z)/length
    end
    return project(0.10,0,0),project(0,0.10,0),project(0,0,0.10)
end

-- Aim independently of the dive clip.
function Dive.align(ped: string,arm: any,dt: number,phase: number,
    bx: number,by: number,bz: number,dx: number,dy: number,dz: number)
    local pose=vise.anim.pose
    if not pose or arm.noPose then return end
    if not arm.wristPose and (not pose.is_available or not pose.is_available()) then
        arm.noPose=true
        return
    end
    local x,y,z=by*dz-bz*dy,bz*dx-bx*dz,bx*dy-by*dx
    local n=math.sqrt(x*x+y*y+z*z)
    local angle=math.atan2(n,bx*dx+by*dy+bz*dz)
    if n<0.001 or angle<0.06 then x,y,z=0,0,0
    else
        local hx,hy,hz=bone_at(ped,R_HAND)
        if not hx then return end
        local i,j,k=Dive.localAxis(ped,R_HAND,hx,hy,hz,x,y,z)
        if not i or not j or not k then return end
        local scale=math.min(0.38,0.58*(angle-0.06))/math.max(0.001,math.sqrt(i*i+j*j+k*k))
        x,y,z=i*scale,j*scale,k*scale
    end
    local r=arm.wristVector or {0,0,0}
    local t=math.min(1-math.exp(-dt*13),dt*2.9/math.max(0.001,math.sqrt((x-r[1])^2+(y-r[2])^2+(z-r[3])^2)))
    r[1]+=t*(x-r[1]);r[2]+=t*(y-r[2]);r[3]+=t*(z-r[3])
    arm.wristVector=r
    local theta=math.sqrt(r[1]^2+r[2]^2+r[3]^2)
    if theta<0.001 then return end
    local f=math.sin(theta*0.5)/theta
    local set=Arms.setPose(ped,"skel_r_hand",{additive=true,ttl=95,
        rot={x=r[1]*f,y=r[2]*f,z=r[3]*f,w=math.cos(theta*0.5)},
        weight=1-Dive.ease((phase-0.45)/0.25)})
    if not set then arm.noPose=true;return end
    if not arm.wristPose then detail("slide: steering wrist from barrel direction") end
    arm.wristPose=true
end

-- The rifle pivots about the trigger hand. Keep the support palm on the
-- same sight line as the trigger, even when the shoulders bank sideways.
function Dive.rifle(ped: string,arm: any,dt: number,x: number,y: number,z: number,
    lx: number,ly: number,lz: number,dx: number,dy: number,dz: number)
    local reach=0.28
    local tx,ty,tz=x+reach*dx-lx,y+reach*dy-ly,z+reach*dz-lz
    local k=math.min(1,0.61/math.max(0.001,math.sqrt(tx*tx+ty*ty+tz*tz)))
    call("PED::SET_IK_TARGET","h,i32,h,i32,v3,i32,i32,i32->",ped,3,Arms.NOBODY,-1,
        lx+tx*k,ly+ty*k,lz+tz*k,2,80,if arm.rise then 240 else 135)
    -- Feed a limited amount of the visible barrel error into the wrist.
    -- The target for both hands and the actual firing ray stay unchanged.
    local yaw,pitch=arm.yaw,arm.pitch
    local sy,sp=arm.trimYaw or 0,arm.trimPitch or 0
    if Arms.thing and now()-arm.at>0.10 then
        local _,_,bx,by,bz=Arms.gun(ped,dx,dy,dz)
        if bx and bx*bx+by*by+bz*bz>0.8 then
            local horizontal=math.sqrt(bx*bx+by*by)
            local yerr=if horizontal>0.12 then Dive.wrap(yaw-math.atan2(-bx,by)) else 0
            local perr=pitch-math.atan2(bz,horizontal)
            local gain=math.min(dt*4.5,0.18)
            local limit=2.5*dt
            sy=math.clamp(sy+math.clamp((yerr-0.24*sy)*gain,-limit,limit),-0.52,0.52)
            sp=math.clamp(sp+math.clamp((perr-0.24*sp)*gain,-limit,limit),-0.60,0.60)
        end
    end
    arm.trimYaw,arm.trimPitch=sy,sp
    yaw+=sy
    pitch=math.clamp(pitch+sp,-1.25,1.25)
    Arms.hand(ped,x,y,z,-math.sin(yaw)*math.cos(pitch),math.cos(yaw)*math.cos(pitch),math.sin(pitch))
end

-- Keep the target inside the shoulder's reach as the torso rolls. The mask
-- provides the finger pose. A close hand target follows the current shoulder,
-- with no travel prediction or carry-to-aim pose switch.
function Dive.reach(ped: string,s: Slide,arm: any,dt: number,headZ: number?)
    local d=s.dive
    if (d.recovering or 0)>0.80 or Arms.bad then return end
    if Arms.thing and not Arms.real(Arms.thing) then return end
    local sx,sy,sz=bone_at(ped,SHOULDER)
    local lx,ly,lz=bone_at(ped,L_SHOULDER)
    if not sx or not lx then return end
    -- The view shifts as we land. Range probes and parallax from a moving
    -- shoulder make a bad visual aim reference. Shooting keeps its own ray.
    local pitch,_,yaw=call("CAMERA::GET_GAMEPLAY_CAM_ROT","i32->v3",2)
    if type(pitch)~="number" or type(yaw)~="number" then return end
    if math.abs(pitch)>1.6 or math.abs(yaw)>6.4 then pitch,yaw=math.rad(pitch),math.rad(yaw) end
    local response=1-math.exp(-dt*18)
    local look=s.dive.look or s.dive.yaw
    local prevYaw=arm.yaw or look
    local delta=math.clamp(Dive.wrap(yaw-look),-0.7,0.7)
    arm.yaw=prevYaw+math.clamp(Dive.wrap(look+delta-prevYaw)*response,-dt*5,dt*5)
    pitch=math.clamp(pitch,-0.96,0.96)
    arm.pitch=if arm.pitch then arm.pitch+(pitch-arm.pitch)*response else pitch
    local flat=math.cos(arm.pitch)
    local dx,dy,dz=-math.sin(arm.yaw)*flat,math.cos(arm.yaw)*flat,math.sin(arm.pitch)
    if LOG_DETAILS and d.key=="fwd" and d.openAt and not s.rise and not d.impact then
        local wx,wy=bone_at(ped,R_HAND)
        if wx then
            local reach=(wx-sx)*dx+(wy-sy)*dy
            d.minReach=math.min(d.minReach or reach,reach)
            d.maxReach=math.max(d.maxReach or reach,reach)
        end
        if not arm.long then
            local ux,uy=bone_at(ped,L_HAND)
            if ux then
                local sweep=(ux-lx)*dx+(uy-ly)*dy
                d.minLeft=math.min(d.minLeft or sweep,sweep)
                d.maxLeft=math.max(d.maxLeft or sweep,sweep)
            end
        end
    end
    local r=math.sqrt((sx-lx)^2+(sy-ly)^2+(sz-lz)^2)
    if r<0.14 then return end
    local lean=math.asin(math.clamp((sz-lz)/r,-1,1))
    local cant=arm.cant or 0
    arm.cant=cant+math.clamp((math.clamp(lean*0.25,-0.24,0.24)-cant)*(1-math.exp(-dt*7)),-dt,dt)
    local extension=d.extension or 0
    local forward=d.key=="fwd"
    local drive=if forward then d.driveArm or 0 else extension
    local reach=if arm.long then 0.31 else 0.41+0.055*extension
    if forward then
        -- Start with a bent elbow, extend past the top of the arc and
        -- absorb contact before blending back to the regular aiming pose.
        local recover=Dive.ease((d.recovering or 0)/0.36)
        reach=if arm.long then 0.245+0.085*drive+0.065*recover
            else 0.30+0.17*drive+0.11*recover
    end
    local _,_,_,cx,cy,cz=Arms.around(ped,sx,sy,sz,dx,dy,dz,reach,false)
    -- Let chest clearance bend the elbow when necessary, while the arm
    -- otherwise tracks a steady point in front of the shoulder.
    local clearance=math.clamp(1-(dx*cx+dy*cy+dz*cz)/reach,0.15,0.75)
    local gx=dx*reach*(1-clearance)+cx*clearance
    local gy=dy*reach*(1-clearance)+cy*clearance
    local gz=dz*reach*(1-clearance)+cz*clearance
    -- As the chest rolls, the gun shoulder can be well above the face.
    -- Let the wrist bend for elevation while the barrel keeps the full pitch.
    local minZ=-0.20
    if d.ground and (not d.overDrop or d.floorZ) then
        local floor=d.floorZ or d.ground+(d.grade or 0)*math.clamp(d.along or 0,0,d.range)
        minZ=math.clamp(floor+0.17-sz,-0.20,0.12)
    end
    local maxZ=0.09
    if headZ and math.abs(headZ-sz)<0.55 then
        maxZ=math.min(maxZ,headZ-sz-0.075+0.055*math.max(0,dz))
        if now()-arm.at>0.16 and not s.riseFading then
            local hand,_,wz=bone_at(ped,R_HAND)
            if hand then
                local gap=wz-headZ
                d.wristN=(d.wristN or 0)+1
                d.wristSum=(d.wristSum or 0)+gap
                d.wristHigh=(d.wristHigh or 0)+(if gap>0 then 1 else 0)
                d.wristPeak=math.max(d.wristPeak or gap,gap)
            end
        end
    end
    if arm.long then
        -- Share the reach across the chest. Leave room for the support hand.
        gx+=(lx-sx)*0.23
        gy+=(ly-sy)*0.23
        gz=dz*0.23-0.015
    else
        gz=if forward then gz*0.67-0.045+0.055*drive else gz*0.48-0.045+0.055*extension
    end
    gz=math.clamp(gz,minZ,math.max(minZ,maxZ))
    local limit=if arm.long then 0.445 else 0.445+0.025*extension
    local scale=math.min(1,limit/math.max(0.001,math.sqrt(gx*gx+gy*gy+gz*gz)))
    gx,gy,gz=gx*scale,gy*scale,gz*scale
    local prev=arm.offset
    if prev then
        local dist=math.sqrt((gx-prev[1])^2+(gy-prev[2])^2+(gz-prev[3])^2)
        local k=math.min(1-math.exp(-dt*13),dt*1.45/math.max(dist,0.001))
        gx,gy,gz=prev[1]+(gx-prev[1])*k,prev[2]+(gy-prev[2])*k,prev[3]+(gz-prev[3])*k
    end
    arm.offset={gx,gy,gz}
    if forward and d.kickAt then
        -- Recoil is applied after smoothing, so it cannot build up in a burst.
        local t=now()-d.kickAt
        local pulse=Dive.ease(t/0.035)*(1-Dive.ease((t-0.035)/0.125))
        local kick=pulse*(if arm.long then 0.029 else 0.052)
        gx-=dx*kick
        gy-=dy*kick
        gz=math.clamp(gz+(0.54-dz)*kick,minZ,math.max(minZ,maxZ))
    end
    if arm.long and arm.dive then
        Dive.rifle(ped,arm,dt,sx+gx,sy+gy,sz+gz,lx,ly,lz,dx,dy,dz)
        return
    end
    Arms.hand(ped,sx+gx,sy+gy,sz+gz,dx,dy,dz)
end

-- The chest also marks the end of the landing blend.
Dive.chest=bone("SKEL_Spine3")
function Dive.stretch(d: any,age: number,lean: number)
    d.extension=0
    if d.lowCeiling or d.impact or age<0.065 then return end
    if not (d.inAir or d.deepSince or (d.flight and d.flight.at)) then return end
    -- The ground probe starts at 0.25 s. Begin guiding both arms during
    -- the launch blend so the source clip doesn't throw them overhead.
    local open=Dive.ease((age-0.065)/0.155)*Dive.ease((lean-20)/32)
    d.extension=open*Dive.ease(((d.clearance or 1)-0.065)/0.32)
end

-- Follow the actual push and height above the surface. In particular, a
-- long drop must not bring the hands back at the usual flat-road time.
function Dive.motion(d: any,age: number,dt: number)
    local arc=d.flight
    local push=if arc then arc.at else nil
    if d.lowCeiling or (not push and not d.inAir and not d.deepSince and not d.openAt) then return end
    d.openAt=d.openAt or push or age
    local t=age-d.openAt
    local gap=d.clearance or math.huge
    local brace=0
    if d.impact then
        brace=1
    elseif t>0.29 and gap<0.62 then
        local approach=if arc and arc.duration then Dive.ease((age-arc.duration+0.275)/0.245) else 1
        brace=math.max(approach*Dive.ease((0.62-gap)/0.32),Dive.ease((0.35-gap)/0.25))
    end
    local prior=d.plant or 0
    d.plant=prior+math.clamp(brace-prior,-4*dt,7*dt)
    d.driveArm=Dive.ease((t-0.025)/0.30)*(1-d.plant)
end

-- Keep the gaze up, leaving the shoulder, elbow and hand on the same
-- animation as the torso. Only rifles need a separate left-hand target.
function Dive.gaze(ped: string,s: Slide,gun: number,hx: number,hy: number,hz: number)
    local d=s.dive
    if s.rise or s.handedOff or now()<(Arms.throwUntil or -1)
        or gun==0 or gun==UNARMED or not Arms.points(gun) or not d.openAt then return end
    if not d.rollAt and (d.extension or 0)<0.025 then return end
    local fx,fy=-math.sin(d.look),math.cos(d.look)
    local high=0.10*(1-(d.plant or 0))+0.44*(d.driveArm or 0)
    call("PED::SET_IK_TARGET","h,i32,h,i32,v3,i32,i32,i32->",ped,1,Arms.NOBODY,-1,
        hx+fx*3,hy+fy*3,hz+high,0,110,155)
end

function Dive.measure(ped: string,d: any,hipZ: number,headZ: number)
    local cx,_,cz=bone_at(ped,Dive.chest)
    if not cx or math.abs(cz-hipZ)>0.56 then return end
    local gap=headZ-hipZ
    d.lineN=(d.lineN or 0)+1
    d.headSum=(d.headSum or 0)+gap
    d.headMin=math.min(d.headMin or gap,gap)
    d.chestSum=(d.chestSum or 0)+cz-hipZ
end

function Dive.pose(ped: string,s: Slide,dt: number)
    local d=s.dive
    local age=now()-s.at
    local hx,hy,hz=bone_at(ped,HIPS)
    local tx,ty,tz=bone_at(ped,HEAD)
    if hx and tx and (tx-hx)^2+(ty-hy)^2+(tz-hz)^2>0.09 then
        local x,y=tx-hx,ty-hy
        local lean=math.deg(math.atan2(math.sqrt(x*x+y*y),tz-hz))
        d.currentLean=lean
        d.startLean=d.startLean or lean
        d.leanChange=lean-d.startLean
        d.startHip=d.startHip or hz-s.z
        d.drop=math.max(d.drop or 0,d.startHip-(hz-s.z))
        local hip=hz-s.z
        d.highHip=math.max(d.highHip or hip,hip)
        d.compression=d.highHip-hip
        if s.rise then
            d.standing=lean<29 and hip>=d.highHip-0.20
        end
        if age>=0.40 and age<0.79 and d.ground then
            local floor=d.ground+d.grade*math.clamp(d.along or 0,0,d.range)
            if not d.hipAir then d.hipAir=hz-floor end
            if age>=0.55 and not d.hipGlide then d.hipGlide=hz-floor end
            if age>=0.70 and not d.hipLand then d.hipLand=hz-floor end
        end
        if not d.began and (lean>28 or d.drop>0.18) then
            d.began=age
            detail(string.format("slide: %s dive lean began %.2f s after launch, phase %.2f",d.key,age,d.entry))
        end
        if age<0.86 and lean>(d.lean or 0) then
            d.lean,d.forward,d.side=lean,x*s.dx+y*s.dy,x*s.dy-y*s.dx
        end
        if not s.rise and age>=0.33 and age<=0.46 then
            d.midAlong,d.midCross=x*s.dx+y*s.dy,x*s.dy-y*s.dx
        end
        if d.key=="fwd" then
            Dive.stretch(d,age,lean)
            Dive.motion(d,age,dt)
            if LOG_DETAILS and age>=0.36 and not d.impact and not s.rise then Dive.measure(ped,d,hz,tz) end
        end
        -- A playing flag can also mean an upright pose won the blend.
        -- Release only the overlay if the body never left its standing pose.
        if age>=0.43 and age<0.65 and (d.lean or 0)<20 and d.drop<0.13 and Arms.on and Arms.on.dive then
            d.noOverlay=true
            Arms.stop(ped,0.09)
            detail("slide: released dive arms because torso stayed upright")
        end
    end
    -- Let the primary task own the jump first. Never apply a standing
    -- upper-body layer to a dive, even briefly: that locks the spine upright.
    if age<(if d.key=="fwd" then 0.065 else 0.095) or d.noOverlay then return end
    local gun=call("WEAPON::GET_SELECTED_PED_WEAPON","h->u32",ped) or 0
    if Arms.on and Arms.on.gun~=gun then Arms.stop(ped,0.12) end
    if d.key=="fwd" and cfg.arms and tx and hx and d.look then Dive.gaze(ped,s,gun,tx,ty,tz) end
    if not cfg.aim or not cfg.arms or s.handedOff or now()<(Arms.throwUntil or -1)
        or gun==0 or gun==UNARMED or not Arms.points(gun) then
        Arms.stop(ped,0.20)
        d.attempt=nil
        return
    end
    if not Arms.on then
        if d.attempt==gun or s.riseFading or s.under then return end
        local short=Gun.SHORT[gun]
        local dict=if short then Arms.GRIP else Arms.SETS.long
        if anim("has_dict_loaded",dict)~=true then Arms.load();return end
        d.attempt,d.poseSeen=gun,false
        -- Counter the hip bank with the opposite shoulder aim.
        local clip=if short then Arms.GRIP_CLIP elseif d.key=="left" then "aim_def_right"
            elseif d.key=="right" then "aim_def_left" else Arms.CLIP
        d.mask=if short then "rightarm_nospine_filter" else "botharms_nospine_filter"
        local r=anim("play",ped,dict,clip,{filter=d.mask,secondary_flags=1,
            weight=if not short then 0.24 elseif d.key=="fwd" then 0.91 else 0.98,blend_in=0.10,blend_out=0.24,loop=true})
        if type(r)~="table" or r.status=="unavailable" then
            log_once("dive aim pose unavailable")
            return
        end
        Arms.dir,Arms.hold,Arms.last=nil,nil,nil
        Arms.on={dict=dict,clip=clip,gun=gun,at=now(),n=0,bare=false,dive=true,try=1,long=not short}
    end
    local arm=Arms.on
    Dive.reach(ped,s,arm,dt,if tx then tz else nil)
    if now()-arm.at<0.16 then return end
    if not d.poseSeen then
        d.poseSeen=call("ENTITY::IS_ENTITY_PLAYING_ANIM","h,u32,u32,i32->b",ped,vise.joaat(arm.dict),vise.joaat(arm.clip),3)==true
    end
    if not d.poseSeen or s.riseFading or not d.look then return end
    local pitch=arm.pitch or 0
    local dx,dy,dz=-math.sin(d.look)*math.cos(pitch),math.cos(d.look)*math.cos(pitch),math.sin(pitch)
    local _,angle,bx,by,bz=Arms.gun(ped,dx,dy,dz)
    if not bx then return end
    if d.recovering<0.70 then Dive.align(ped,arm,dt,d.recovering,bx,by,bz,dx,dy,dz) end
    d.samples=(d.samples or 0)+1
    d.angleSum=(d.angleSum or 0)+angle
end

function Dive.input(ped: string, x: number, y: number, z: number)
    local finishing=slide and slide.dive and slide.riseFading
    if not cfg.dive or (cfg.slides and cfg.key=="SPACE") or (slide and not finishing) or Pick.on
        or (ended~=Dive.finished and now()-ended < 0.42)
        or now() < (Arms.throwUntil or -1) or call("ENTITY::IS_ENTITY_DEAD","h->b",ped) == true then
        Dive.reset()
        return
    end
    local real = vise.time.clock()
    local aiming = vise.input.is_down("RMB") or vise.input.pad_is_down("LT")
    local a = Dive.tap
    if a and (a.ped ~= ped or real-a.at > 0.32) then
        if a.buffer and a.ped==ped and real-a.at<0.50 and able(ped) and not Busy.doing(ped,true)
            and not vise.input.just_pressed("SPACE") then
            call("PAD::SET_CONTROL_VALUE_NEXT_FRAME","i32,u32,f32->b",0,Dive.jump,1.0)
        end
        Dive.tap,a=nil,nil
    end
    if a and a.buffer then
        call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,Dive.jump,false)
        call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,Dive.roll,false)
    end
    if vise.input.just_pressed("SPACE") and not Dive.pending then
        if not a then
            if (not able(ped) and call("PED::IS_PED_JUMPING","h->b",ped) ~= true) or Busy.doing(ped,true) then return end
            local hit,_,gz,up = probe(x,y,z+0.10,x,y,z-1.8,ped)
            if not hit or up < 0.60 or z-gz < 0.35 or z-gz>1.40 then
                log_once("dive: no level ground under the first tap")
                return
            end
            Dive.load()
            local bufferTap=able(ped)
            if bufferTap then
                call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,Dive.jump,false)
                call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,Dive.roll,false)
            end
            Dive.tap = {ped=ped,at=real,height=z-gz,ground=gz,buffer=bufferTap,x=x,y=y,aim=aiming}
            return
        end
        Dive.tap = nil
        local _,_,yaw = call("CAMERA::GET_GAMEPLAY_CAM_ROT","i32->v3",2)
        if type(yaw) ~= "number" then return end
        if math.abs(yaw)>6.4 then yaw=math.rad(yaw) end
        local key,dx,dy = Dive.direction(yaw)
        local set = Dive.sets[key]
        Dive.pending = {ped=ped,at=real,key=key,dx=dx,dy=dy,yaw=yaw,height=a.height,
            aimStart=aiming or a.aim,firstGround=a.ground,
            approach=(x-a.x)*dx+(y-a.y)*dy,
            dict=if key=="back" then ENTER.dict else Dive.prone,
            clip=set.clip,rate=set.rate,speed=set.speed,entry=set.entry,
            recovery=math.clamp(cfg.rise,0.75,1.15)}
    end
    local d = Dive.pending
    if not d then return end
    call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,Dive.jump,false)
    call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,Dive.roll,false)
    if ped~=d.ped or real-d.at>0.32 or Busy.doing(ped,true) or call("PED::IS_PED_RAGDOLL","h->b",ped)
        or call("PED::IS_PED_SWIMMING","h->b",ped) or call("PED::IS_PED_CLIMBING","h->b",ped)
        or call("PED::IS_PED_VAULTING","h->b",ped) or call("PED::IS_PED_IN_ANY_VEHICLE","h,b->b",ped,false) then
        Dive.reset()
        return
    end
    if finishing or anim("has_dict_loaded",d.dict) ~= true
        or (d.key=="fwd" and anim("has_dict_loaded",Dive.belly)~=true) then
        return -- never substitute a forward slide for a requested side dive
    end
    Dive.reset()
    local gx,_,gz,up = probe(x,y,z+0.12,x,y,z-d.height-1.15,ped)
    -- The first tap was on firm ground. The second may be just past a lip.
    local pastEdge=not gx or z-gz-d.height>0.35
    if pastEdge then gz=d.firstGround elseif up<0.55 then return end
    local ahead = probe(x,y,z,x+d.dx*1.15,y+d.dy*1.15,z,ped)
    if ahead then detail("slide: dive path blocked");return end
    local land,_,floor,normal = probe(x+d.dx*2.8,y+d.dy*2.8,gz+1.2,x+d.dx*2.8,y+d.dy*2.8,gz-1.15,ped)
    if land and (floor-gz>0.9 or (floor>=gz and normal<0.55)) then detail("slide: dive landing blocked");return end
    -- Check the end of the landing skid as well as the mid-path ground.
    d.range=if d.key=="fwd" then 6.75 else d.speed*0.88
    local ex,ey=x+d.dx*d.range,y+d.dy*d.range
    local far,_,endZ,endUp=probe(ex,ey,gz+1.2,ex,ey,gz-1.15,ped)
    if far and (endZ-gz>0.9 or (endZ>=gz and endUp<0.55)) then detail("slide: dive end blocked");return end
    d.overDrop=pastEdge or not land or not far or gz-floor>0.55 or gz-endZ>0.55
    d.ground,d.grade=gz,if d.overDrop then 0 else (endZ-gz)/d.range
    carry=nil
    Gait.free()
    if d.aimStart then
        for _,control in GUN do call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,control,false) end
    end
    local height=math.max(0,z-gz-d.height)
    local vx,vy,vz=call("ENTITY::GET_ENTITY_VELOCITY","h,i32->v3",ped,-1)
    local along=if type(vx)=="number" then vx*d.dx+vy*d.dy else 0
    local grounded=not pastEdge and height<0.10 and call("ENTITY::IS_ENTITY_IN_AIR","h->b",ped)~=true
    local ceiling=grounded and probe(x,y,z+0.35,x,y,z+1.75,ped)
    local running=d.key=="fwd" and along>3.0
    if running then
        local lx,_,lz=bone_at(ped,View.BODY[2][1])
        local rx,_,rz=bone_at(ped,View.BODY[3][1])
        if lx and rx and rz<lz then d.clip="transition_r" end
    end
    start(ped,x,y,z,d)
    if not slide then return end
    d.x0,d.y0,d.launch=x,y,now()
    if LOG_DETAILS and d.key=="fwd" then d.health=call("ENTITY::GET_ENTITY_HEALTH","h->i32",ped) end
    d.sideSign=if d.key=="left" then 1 elseif d.key=="right" then -1 else nil
    Dive.face(ped,d,0,false)
    Dive.pose(ped,slide,0)
    best.v=0
    -- Begin with the weight on the ground. A jump already in progress
    -- keeps its velocity and never gets a second push.
    -- Give the rearward weight shift time to finish before the back lands.
    local apex=if d.key=="fwd" then 0.60 elseif d.key=="back" then 0.57 else 0.55
    if grounded then
        if not ceiling then
            local gravity=if d.key=="fwd" then 12.6 elseif d.key=="back" then 11.8 else Dive.gravity
            d.flight={z=z,apex=apex,running=running,gravity=gravity}
        else
            d.lowCeiling=true
        end
    end
    -- Keep existing momentum in the selected direction only. Ramp from
    -- the planted foot instead of reaching full travel speed in one frame.
    d.initial=math.clamp(along,if d.key=="back" then 2.8 else 2.15,d.speed)
    d.ramp=if d.key=="back" then 0.17 elseif d.key=="fwd" then 0.105 else 0.12
    slide.v=d.initial
    local vertical=if grounded or type(vz)~="number" then 0 else vz
    call("ENTITY::SET_ENTITY_VELOCITY","h,v3->",ped,d.dx*d.initial,d.dy*d.initial,vertical)
    local charge=Focus.meter(ped,true)
    d.focusPending=cfg.focus and charge and charge>=0.15
    -- A shot fired just before takeoff still counts towards the cooldown.
    local prior=Gun.normal
    if prior and prior.ped==ped then
        d.lastGun,d.nextShot=prior.gun,prior.at+Gun.interval(prior.gun)
    end
    if vise.input.just_pressed("LMB") or vise.input.pad_just_pressed("RT") then
        d.pressGun,d.pressUntil=call("WEAPON::GET_SELECTED_PED_WEAPON","h->u32",ped),real+0.11
        slide.shot_at=now()
    end
    detail(string.format("slide: dive %s, %s, Focus meter %.2f, aiming %s, launch arc %s",d.key,d.clip,charge or 0,tostring(d.aimStart),tostring(d.flight~=nil)))
end

-- Like the slide, overlap the landing and moving rise. Only the old clip
-- is retired after the blend. Wrist IK stays alive across both tasks.
function Dive.land(ped: string,s: Slide)
    local d=s.dive
    s.rise=now()
    -- Let the first push off the forearms cover the return to normal speed.
    -- Only delay a Focus we started, and only after confirmed contact.
    if d.key=="fwd" and d.impact and Focus.mine and cfg.focus_ends then
        d.focusExit=s.rise+0.08
    else
        Focus.stop(ped)
    end
    Arms.offer(0)
    if Arms.on then Arms.on.rise=s.rise end
    if s.aim then s.aimUntil=now()+0.14 end
    local prone=d.key~="back"
    local dict=if prone then Dive.stand else RISE.dict
    local clip=if prone then "turn_0" else RISE.clip
    local stride=moving()
    if stride and prone then
        local gait=if s.aim and not s.sprint then Dive.walk else Dive.run
        if anim("has_dict_loaded",gait)==true then dict,clip=gait,"move_0" end
    end
    if anim("has_dict_loaded",dict)~=true then
        if d.focusExit then d.focusExit=nil;Focus.stop(ped) end
        return
    end
    local blend=math.clamp(d.recovery*0.35,0.26,0.36)
    local layer=stride and now()>=(Arms.throwUntil or -1)
    if layer and Arms.on and not Arms.on.bare then
        anim("stop",ped,Arms.on.dict,Arms.on.clip,1 / 0.22)
        Arms.on.bare=true
    end
    local r=anim("play",ped,dict,clip,{blend_in=blend,blend_out=0.42,
        secondary=if layer then true else nil,movable=if layer then true else nil,
        rate=math.clamp((if clip=="move_0" then 1.38 elseif prone then 1.17 else 1.32)/d.recovery,0.94,1.72)})
    if type(r)=="table" and r.status~="unavailable" then
        d.bridge=true
        s.under=layer
        if layer then s.old={dict=s.dict,clip=s.clip,at=s.rise+blend*0.80} end
        s.dict,s.clip=dict,clip
        detail(string.format("slide: %s landing at %.2f s, %s blend %.2f s, movable %s",d.key,now()-s.at,clip,blend,tostring(layer)))
    elseif d.focusExit then
        d.focusExit=nil
        Focus.stop(ped)
    end
end

-- A banked leg can touch down at the outer thigh, knee or boot. Test
-- each joint against its own surface so a curb under one leg counts.
Dive.sideLegs={SHINS[1],SHINS[2],View.BODY[2],View.BODY[3],
    {bone("SKEL_L_Thigh")},{bone("SKEL_R_Thigh")}}
function Dive.supportLegs(ped: string,s: Slide,age: number,dt: number,vz: number): number
    local d=s.dive
    d.kneeGap=nil
    if age<(if d.sideSign then 0.39 else 0.46) or d.recovering>=0.68 then return vz end
    d.surfaces=d.surfaces or {}
    local lowest=nil
    local joints=if d.sideSign then Dive.sideLegs else SHINS
    for i,joint in joints do
        local x,y,z=bone_at(ped,joint[1])
        if not x or (x-s.x)^2+(y-s.y)^2>2.25 then continue end
        if z-s.z+d.height>0.70 then continue end
        local p=d.surfaces[i]
        if not p or age-p.at>=0.055 or (x-p.x)^2+(y-p.y)^2>0.26^2 then
            local hit,_,floor,up,what,nx,ny=probe(x,y,z+0.38,x,y,z-0.92,ped)
            if not hit or up<0.68 or (what and call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",what,ped)) then
                d.surfaces[i]=nil
                continue
            end
            p={x=x,y=y,z=floor,dx=-nx/up,dy=-ny/up,at=age}
            d.surfaces[i]=p
        end
        local gap=z-p.z-(x-p.x)*p.dx-(y-p.y)*p.dy
        if gap>=-0.22 and (not lowest or gap<lowest) then lowest=gap end
    end
    if not lowest then return vz end
    d.kneeGap,d.kneeAt=lowest,age
    d.kneeMin=math.min(d.kneeMin or lowest,lowest)
    if s.rise then d.riseMin=math.min(d.riseMin or lowest,lowest) end
    -- Ease off downward speed before contact. Only lift by the measured
    -- shortfall, fading the support as the legs take the player's weight.
    local fade=1-Dive.ease((d.recovering-0.51)/0.17)
    -- As the legs tuck under, account for the joint moving down relative
    -- to the hips. Don't add lift just because the entire body is falling.
    local tuck=0
    if s.z and d.impact then
        local relative=lowest-s.z
        if d.lastLeg and age-d.lastLegAt<=0.06 then
            tuck=math.clamp((d.lastLeg-relative)/math.max(age-d.lastLegAt,0.001),0,1.05)
        end
        d.lastLeg,d.lastLegAt=relative,age
    end
    local pad=if d.sideSign then 0.125 else 0.105
    local limit=if d.lowCeiling or d.inAir then 0 elseif d.sideSign then 0.90 else 1.15
    local support=math.clamp((pad-lowest)*16+tuck,-3.4,limit)
    if d.sideSign and d.clearance then
        -- A high curb under one boot must not suspend the root above
        -- the contact threshold. Keep a gentle descent until it is close.
        support=math.min(support,math.max(-3.4,(0.18-d.clearance)*12))
    end
    if support<=vz or lowest>0.32 then return vz end
    d.supportTime=(d.supportTime or 0)+dt
    return vz+(support-vz)*fade
end

-- Let the authored weight shift begin before lifting. At low frame rates
-- integrate over the next tick so the push still spans several poses.
function Dive.pushOff(ped: string,s: Slide,age: number,dt: number,vz: number): number
    local d=s.dive
    local arc=d.flight
    if not arc or arc.done then return vz end
    if not arc.at then
        if d.inAir then
            -- The flag flickers on a curb. Let the foot settle for a
            -- few frames, without ever re-launching a falling character.
            if age<0.16 and math.abs(vz)<0.45 and math.abs(s.z-arc.z)<0.08 then return vz end
            arc.done=true
            return vz
        end
        -- An upright or straightening pose must never be launched on a
        -- timer. Wait for actual flexion, including after the clip blend.
        local loaded=(d.compression or 0)>=(if arc.running then 0.028 else 0.035)
            or ((d.currentLean or 0)>25 and (d.leanChange or 0)>15 and (d.compression or 0)>0.012)
            or (d.key=="fwd" and (d.currentLean or 0)>39 and (d.leanChange or 0)>21)
        local earliest=if arc.running then 0.045 else 0.06
        if age<earliest or not loaded then
            if age>=0.27 then
                arc.done=true
                d.coast=0
                detail("slide: no hip compression, cancelled drive")
            end
            return 0
        end
        local hit,_,floor,up=probe(s.x,s.y,s.z+0.12,s.x,s.y,s.z-d.height-0.9,ped)
        if not hit or up<0.55 or s.z-floor-d.height>0.12 or d.inAir then
            if not hit and age<0.165 then return vz end
            arc.done=true
            return vz
        end
        arc.at,arc.z=age,s.z
        local h=arc.apex-math.max(0,s.z-floor-d.height)
        -- The leg drive adds half its duration times takeoff speed to
        -- height. Reserve that distance so we hit the requested apex.
        local half=0.5*arc.gravity*Dive.drive
        arc.v=math.sqrt(half*half+2*arc.gravity*h)-half
        arc.duration=age+Dive.drive+arc.v/arc.gravity+math.sqrt(2*arc.apex/arc.gravity)
        detail(string.format("slide: %s push at %.3f s, hip dip %.3f m, lean change %.1f deg, speed %.2f m/s",
            d.key,age,d.compression,d.leanChange or 0,s.v))
    end
    local t=age-arc.at
    if age>=arc.duration or (t>Dive.drive and t<Dive.drive+arc.v/arc.gravity and vz< -0.5) then
        arc.done=true
        return vz
    end
    local function rise(time: number): number
        if time<Dive.drive then
            local u=time/Dive.drive
            return arc.v*Dive.drive*(u^3-0.5*u^4)
        end
        local flight=time-Dive.drive
        return arc.v*(0.5*Dive.drive+flight)-0.5*arc.gravity*flight*flight
    end
    local offset=rise(t)
    local speed=(rise(t+dt)-offset)/dt
    local correction=math.clamp((arc.z+offset-s.z)*6,-0.65,0.65)
    return math.clamp(speed+correction,-4.5,4.1)
end

-- Only actual ground can start recovery. The in-air flag alone is unreliable
-- during scripted animations, and a predicted landing plane misses ledges.
function Dive.contact(ped: string,s: Slide,age: number,supported: boolean)
    local d=s.dive
    if s.rise then return end
    local arc=d.flight
    if age<0.25 or (arc and not arc.at and not arc.done) then return end
    local hit,_,floor,up,what=probe(s.x,s.y,s.z+0.12,s.x,s.y,s.z-d.height-1.20,ped)
    local solid=hit and up>=0.55 and not (what and call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",what,ped))
    d.floorZ=if solid then floor else nil
    local gap=if solid then s.z-floor-d.height else math.huge
    d.clearance=gap
    -- Curbs and one missing ray are not evidence of a long fall.
    if gap>0.85 then
        d.deepSince=d.deepSince or age
        if age-d.deepSince>=0.065 then d.overDrop=true end
    else
        d.deepSince=nil
    end
    if age<0.36 then return end
    local falling=not arc or arc.done or (arc.at and age-arc.at>Dive.drive+arc.v/arc.gravity)
    -- Supporting the knees can hold the root above its standing height.
    -- Once planted, allow for that offset through the landing blend.
    if supported then d.supportAt=age end
    local planted=supported or (d.impact and d.supportAt and age-d.supportAt<=0.08)
    local tolerance=if planted and not d.sideSign then 0.39 elseif d.impact then 0.26
        elseif planted then 0.20 else 0.055
    local descending=d.overDrop and d.probeZ and d.probeZ-s.z>2*(age-d.probeAt)
    d.probeZ,d.probeAt=s.z,age
    local touching=falling and not d.inAir and solid and gap<=tolerance and (not descending or gap<=0.001)
    if not touching then
        d.groundedSince=nil
        if d.impact and (d.inAir or gap>tolerance) then
            -- A skid can carry the player off a second lip. Keep the speed
            -- remaining at that lip without reapplying the jump impulse.
            d.coast=s.v
            d.impact,d.stoppedAt,d.held=nil,nil,nil
        end
        return
    end
    d.groundedSince=d.groundedSince or age
    if d.impact then return end
    -- Absorb the extra forward speed on contact so the knees plant at the same pace.
    local landingLimit=if d.sideSign then d.speed+0.5 else d.speed
    d.impact,d.impactAt,d.contactSpeed=age,d.along,math.min(s.v,landingLimit)
    if arc then arc.done=true end
    -- A single knee contact can bounce. Keep the plant in game time
    -- until the recovery clip is actually underway.
    if d.key=="fwd" then
        d.focusPending=nil
        local owned=Focus.mine~=nil
        detail(string.format("slide: forward touchdown %.3f s, knee %.3f m, owned Focus %s, lean %.1f deg, phase %.3f",
            age,d.kneeGap or -1,tostring(owned),d.currentLean or 0,d.lastPhase or -1))
    end
end

-- Follow the planted step into flight. Use the observed takeoff here
-- because the engine's in-air flag often stays false during a scripted arc.
function Dive.flatten(ped: string,s: Slide,age: number)
    local d=s.dive
    if s.rise or d.impact or d.lowCeiling or d.dict~=Dive.prone or age<0.16 then return end
    local pushed=d.flight and d.flight.at
    if pushed then
        if age-pushed<0.08 then return end
    elseif not d.inAir and not d.deepSince then
        return
    end
    if (d.currentLean or 0)<32 and (d.leanChange or 0)<21 then return end
    if d.advancedAt and age-d.advancedAt>0.12 then return end
    if anim("has_dict_loaded",Dive.belly)~=true then return end
    -- Crossfade on the primary track without stopping the outgoing
    -- stride. Leave the velocity, Focus clock and arm layer untouched.
    local r=anim("play",ped,Dive.belly,Dive.bellyClip,{blend_in=0.25,blend_out=0.30,
        rate=Dive.bellyRate,start_phase=Dive.bellyPhase,hold_last_frame=true,auto_request=false})
    if type(r)~="table" or r.status=="unavailable" then return end
    detail(string.format("slide: %s to belly at %.3f s, %.3f s after push, lean %.1f deg",
        d.clip,age,if pushed then age-pushed else -1,d.currentLean or 0))
    s.dict,s.clip=Dive.belly,Dive.bellyClip
    d.dict,d.clip,d.rate=s.dict,s.clip,Dive.bellyRate
    d.rollAt=age
    d.blendedAt,d.lastPhase,d.advancedAt,d.lostAt=age,nil,nil,nil
    d.holdPhase,d.held=nil,nil
end

-- Keep the extended part of the same clip through a long descent. The
-- skeleton continues to aim, while the engine owns downward velocity.
function Dive.hold(ped: string,s: Slide,age: number,lost: boolean): boolean
    local d=s.dive
    if s.rise or age<0.25 or d.impact then return false end
    if not lost then
        -- The forward clip stays flat through an entire drop on its own.
        if d.key=="fwd" then return false end
        -- Leave the authored animation uninterrupted on level ground.
        -- Extend it only when there is still a drop beneath the player.
        if not d.deepSince or age-d.deepSince<0.065 or age<0.42 then return false end
        if d.held or (d.currentLean or 0)<78 then return false end
    elseif (d.rebinds or 0)>=2 then
        return false
    end
    local phase=d.holdPhase
    if not phase or d.key=="fwd" then
        local t=call("ENTITY::GET_ENTITY_ANIM_CURRENT_TIME","h,u32,u32->f32",ped,vise.joaat(d.dict),vise.joaat(d.clip))
        local rear=d.key=="back"
        local low=if rear then 0.61 else 0.16
        local high=if rear then 0.81 else 0.28
        -- Preserve the measured pose. Only guess a phase for a lost track.
        phase=if not lost and type(t)=="number" and t>0 and t<1 then t else (low+high)*0.5
        if d.key=="fwd" then
            -- A second interruption should continue from the latest frame.
            phase=d.lastPhase or d.holdPhase or (if d.rollAt then Dive.bellyPhase else d.entry)
        end
    end
    -- Continue through the extension instead of fixing the pose in place.
    local rate=if d.key=="fwd" then d.rate elseif d.deepSince then 0.22 else 0.75
    local r=anim("play",ped,d.dict,d.clip,{start_phase=phase,rate=rate,
        blend_in=0.14,blend_out=0.28,hold_last_frame=true,auto_request=false})
    if type(r)~="table" or r.status=="unavailable" then return false end
    if lost then d.rebinds=(d.rebinds or 0)+1 end
    s.dict,s.clip=d.dict,d.clip
    d.lastPhase,d.advancedAt=nil,nil
    d.held,d.holdPhase,d.blendedAt,d.lostAt=true,phase,age,nil
    detail(string.format("slide: %s extended at %.2f s, phase %.3f, resumed %s",d.key,age,phase,tostring(lost)))
    return true
end

function Dive.step(ped: string,s: Slide,dt: number,want: boolean,age: number)
    local d = s.dive
    local x,y,z = s.x,s.y,s.z
    local cross=(x-d.x0)*s.dy-(y-d.y0)*s.dx
    d.along=(x-d.x0)*s.dx+(y-d.y0)*s.dy
    if age<0.4 then d.wrongWay=math.max(d.wrongWay or 0,-d.along) end
    if not s.riseFading then d.drift=math.max(d.drift or 0,math.abs(cross)) end
    local air = call("ENTITY::IS_ENTITY_IN_AIR","h->b",ped)==true
    d.inAir=air
    if d.flight then
        d.peak=math.max(d.peak or 0,z-d.flight.z)
        if air then d.airtime=(d.airtime or 0)+dt end
    end
    local forward=d.key=="fwd"
    local legs=forward or d.sideSign~=nil
    local supported=legs and d.kneeGap~=nil and d.kneeGap<=0.16 and age-(d.kneeAt or -1)<=0.065
    local rag=call("PED::IS_PED_RAGDOLL","h->b",ped)
    if rag or call("PED::IS_PED_SWIMMING","h->b",ped)
        or call("ENTITY::IS_ENTITY_DEAD","h->b",ped) or call("PED::IS_PED_IN_ANY_VEHICLE","h,b->b",ped,false) then
        if forward then detail(if rag then "slide: forward ragdoll" else "slide: forward left ground or became unavailable") end
        over(ped,s,"dive interrupted",0.12)
        return
    end
    Dive.contact(ped,s,age,supported)
    -- End the driven part independently of contact. A missing surface
    -- must never turn a dive into continuous forward propulsion.
    if not s.rise and (d.powerOff or age>=0.95 or d.along>=6.65) then
        d.powerOff=true
        if not d.lastZ or z<d.lastZ-0.09 then
            d.lastZ,d.descendedAt=z,age
        end
        local stalled=age-d.descendedAt
        if stalled>=0.38 and not d.groundedSince then
            -- No drop and no stable contact. Release the full-body task
            -- and controls, without playing a get-up on an unknown floor.
            local _,_,vz=call("ENTITY::GET_ENTITY_VELOCITY","h,i32->v3",ped,-1)
            call("ENTITY::SET_ENTITY_VELOCITY","h,v3->",ped,0,0,if type(vz)=="number" then math.min(0,vz) else 0)
            s.v=0
            detail(string.format("slide: released unconfirmed landing, clearance %.3f, knee %.3f, air %s",d.clearance or -1,d.kneeGap or -1,tostring(air)))
            over(ped,s,"dive released",0.24)
            return
        end
    end
    local playing=call("ENTITY::IS_ENTITY_PLAYING_ANIM","h,u32,u32,i32->b",ped,vise.joaat(s.dict),vise.joaat(s.clip),3)
    if playing then s.seen=s.seen or age;d.lostAt=nil end
    if playing==false and age-(d.blendedAt or 0)>0.13 and not s.rise then
        d.lostAt=d.lostAt or age
        -- The engine can replace the primary animation on the exact tick
        -- of touchdown. Keep the plant and crossfade even if that happens.
        if d.impact and s.seen then
            -- Don't rewind to the flight pose if the engine drops the
            -- task on touchdown. The recovery will blend from this pose.
            d.contactBlend=true
        elseif (air or (d.clearance or 0)>0.20) and Dive.hold(ped,s,age,true) then
            d.lostAt=nil
        elseif not forward or not s.seen or age-d.lostAt>=0.06 then
            if forward then detail("slide: forward primary animation stopped") end
            over(ped,s,"dive interrupted",0.15)
            return
        end
    end
    if playing and not s.rise and not d.impact then
        -- A task can stay marked "playing" while its phase is stuck.
        -- Stop driving it, but leave gravity alone if it is over a drop.
        local progress=call("ENTITY::GET_ENTITY_ANIM_CURRENT_TIME","h,u32,u32->f32",ped,vise.joaat(s.dict),vise.joaat(s.clip))
        if type(progress)=="number" then
            if not d.lastPhase or math.abs(progress-d.lastPhase)>0.002 then
                d.lastPhase,d.advancedAt=progress,age
            elseif d.rollAt and progress>=0.97 then
                -- Over a high ledge the authored motion can finish before
                -- the fall. Its held belly pose is intentional until contact.
                d.advancedAt=age
            elseif age-d.advancedAt>0.19 and age>0.28 then
                if not air and d.floorZ and d.clearance<=0.18 then
                    call("ENTITY::SET_ENTITY_VELOCITY","h,v3->",ped,0,0,0)
                    over(ped,s,"dive animation stalled",0.20)
                    return
                end
                d.powerOff=true
                d.lastZ,d.descendedAt=d.lastZ or z,d.descendedAt or age
                if not d.resumedPhase then
                    d.resumedPhase=true
                    Dive.hold(ped,s,age,true)
                end
            end
        end
        -- During a native fall the track can report playing even while
        -- the body straightens. Restore the extended pose once in flight.
        local stalled=air and age>0.43 and (d.clearance or 0)>0.20 and d.currentLean
            and d.currentLean<(if forward then 32 else 68) and (d.drop or 0)<0.35 and not d.restored
        if stalled then d.restored=true end
        Dive.hold(ped,s,age,stalled==true)
    end
    -- Let the stomach and forearms settle through the skid. A knee can
    -- make contact while the chest is still well above the ground.
    local planted=d.impact and d.groundedSince and not air
    local settled=if forward then 0.16 elseif d.key=="back" then 0.14 else 0.10
    local readyToRise=planted and age>=math.max(0.58,d.groundedSince+settled)
    if forward and readyToRise and not s.rise and d.floorZ then
        local cx,_,cz=bone_at(ped,Dive.chest)
        local wait=age-d.groundedSince
        if cx and cz-d.floorZ>0.34 and wait<0.24 then
            readyToRise=false
        else
            detail(string.format("slide: belly landing %.3f s, chest %.2f m, speed %.2f m/s",
                wait,if cx then cz-d.floorZ else -1,s.v))
        end
    end
    if not s.rise and readyToRise
        and (forward or (d.drop or 0)>0.38 or age>=0.76) then
        Dive.land(ped,s)
    end
    if d.focusExit and now()>=d.focusExit then
        d.focusExit=nil
        Focus.stop(ped)
        detail(string.format("slide: Focus handoff %.3f s into rise, speed %.2f m/s",now()-s.rise,s.v))
    end
    if s.old and now()>=s.old.at then end_old(ped,s) end
    local recovery = d.recovery
    local phase = if s.rise then (now()-s.rise)/recovery else 0
    d.recovering=math.min(phase,1)
    if s.rise and d.stoppedAt then d.freeMove=true end
    if phase>=1 then
        Dive.finished=now()
        over(ped,s,d.key.." dive",0.25)
        return
    end
    local fadeAt=if not d.bridge then 0.30 elseif moving() then 0.52 elseif d.standing then 0.63 else 0.71
    if phase>fadeAt and not s.riseFading then
        s.riseFading=true
        anim("stop",ped,s.dict,s.clip,1 / math.clamp(recovery*(1-phase),0.08,0.42))
    end
    if not s.riseFading then Dive.face(ped,d,dt,want) end
    if want then
        Gun.begin()
        if not s.aim then Gun.m.up_at=now() end
        Gun.step(ped,s,z,dt)
    end
    Dive.pose(ped,s,dt)
    if forward and playing then Dive.flatten(ped,s,age) end
    s.aim=want
    if d.freeMove then return end
    if not s.riseFading and (not s.rise or d.bridge or phase<0.25) then
        local actualX,actualY,vz=call("ENTITY::GET_ENTITY_VELOCITY","h,i32->v3",ped,-1)
        if type(vz)~="number" then vz=0 end
        if forward and d.health then d.minVz=math.min(vz,d.minVz or 0) end
        if d.powerOff and not d.impact then
            if legs and not air and (d.clearance or 0)<0.40 then
                Dive.supportLegs(ped,s,age,dt,vz)
            end
            -- Let the engine carry an actual fall. Never rewrite forward
            -- velocity in the air, and don't replay saved speed on impact.
            if type(actualX)=="number" then s.v=math.clamp(actualX*s.dx+actualY*s.dy,0,s.v) end
            -- Limit carry after a stalled descent at the higher lunge speed.
            if age-d.descendedAt>=(if forward then 0.065 else 0.10) then
                s.v=0
                call("ENTITY::SET_ENTITY_VELOCITY","h,v3->",ped,0,0,math.min(0,vz))
            end
            return
        end
        vz=Dive.pushOff(ped,s,age,dt,vz)
        local arc=d.flight
        -- Ease the final centimetres of our own jump on level ground.
        -- Leave real falls off ledges and an unknown floor to the game.
        if arc and arc.at and not d.overDrop and d.floorZ
            and d.clearance<0.18 and vz<0 and age>arc.at+Dive.drive+arc.v/arc.gravity then
            local speed=1.1+2.6*Dive.ease(d.clearance/0.18)
            vz=math.max(vz,-speed)
        end
        if d.focusPending and not s.rise and not d.impact and (not arc or arc.at or arc.done) then
            d.focusPending=nil
            if cfg.focus and not d.coast then Focus.start(ped) end
        end
        local lateral=math.clamp(-10*cross,-3,3)
        if d.impact then
            -- Friction takes speed off at contact. Don't accelerate again
            -- to recover a missing centimetre while the feet are planted.
            local left=math.clamp(1-(age-d.impact)/Dive.skid,0,1)
            s.v=d.contactSpeed*left*left
            lateral*=left
            if left==0 and not d.stoppedAt then d.stoppedAt=d.along end
        elseif d.coast then
            s.v=d.coast
            lateral=0
        elseif arc and not arc.at and not arc.done then
            s.v=d.initial
            lateral*=0.25
        else
            d.driveAt=d.driveAt or age
            d.driveFrom=d.driveFrom or d.along
            local elapsed=age-d.driveAt
            local ramp=d.ramp
            local u=math.min(elapsed/ramp,1)
            local lost=(d.speed-d.initial)*ramp*(u-u^3+0.5*u^4)
            local speed=d.initial+(d.speed-d.initial)*Dive.ease(u)
            local errorAlong=d.driveFrom+d.speed*elapsed-lost-d.along
            local gain=1-Dive.ease((elapsed-0.50)/0.30)
            -- A blocked stride should not produce a burst into the landing.
            local extra=if forward then 0.25 else 1.0
            s.v=math.clamp(speed+math.clamp(6*errorAlong,-1.0,extra)*gain,0,d.speed+extra)
            lateral*=gain
        end
        local vx,vy=s.dx*s.v+s.dy*lateral,s.dy*s.v-s.dx*lateral
        local ahead=0.55+s.v*dt
        local wall,_,_,up,what=probe(x,y,z-0.22,x+s.dx*ahead+s.dy*lateral*dt,y+s.dy*ahead-s.dx*lateral*dt,z-0.22,ped)
        if s.v>0 and wall and up<0.6 and not (what and call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",what,ped)) then
            if not d.impact and (air or (d.clearance or 0)>0.20) then
                d.coast,s.v,vx,vy=0,0,0,0
            else
                call("ENTITY::SET_ENTITY_VELOCITY","h,v3->",ped,0,0,math.min(0,vz))
                over(ped,s,"dive blocked",0.16)
                return
            end
        end
        if legs and (not d.inAir or d.impact or (d.sideSign and not d.overDrop)) and (d.clearance or 0)<0.40 then
            vz=Dive.supportLegs(ped,s,age,dt,vz)
        end
        call("ENTITY::SET_ENTITY_VELOCITY","h,v3->",ped,vx,vy,vz)
    else
        s.v=0
    end
end

local function sprint_on(ped: string, c: any)
    local age = now() - c.at
    local vx, vy, vz = call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", ped, -1)
    if type(vx) ~= "number" then
        carry = nil
        return
    end
    local v = math.sqrt(vx * vx + vy * vy)
    local goal = c.v * (1 - math.max(age - 0.4, 0) * 0.35) -- lets go bit by bit: no jolt where the game runs slower than that
    if age > 1.2 or not moving() or slide or vise.input.is_down("RMB") or vise.input.pad_is_down("LT") or not able(ped) then
        carry = nil
        Gait.free()
        return
    end
    Gait.hold(ped)
    if v < goal * 0.98 then
        if v > 1 then
            c.dx, c.dy = vx / v, vy / v -- the way you steer
        end
        call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", ped, c.dx * goal, c.dy * goal, math.clamp(vz, -8, 1))
    end
end

local function update(ped: string, s: Slide, x: number, y: number, z: number, dt: number)
    local since = now() - s.at
    local along = (x - s.x) * s.dx + (y - s.y) * s.dy
    local stretch = 1
    if not s.dive and not s.rise then
        -- Spend the remaining distance and speed more slowly only on
        -- active Focus frames. Starting or losing Focus never resets either.
        if cfg.focus and cfg.focus_slide > 0 and Focus.active(ped) ~= nil then
            stretch += cfg.focus_slide / 100
        end
        s.travel = (s.travel or 0) + math.max(0, along) / stretch
    end
    if since > dt * 1.5 then
        s.went += along
        s.wished += s.v * dt
        if along > 0.01 then
            s.slope += (math.clamp((s.z - z) / along, -0.8, 0.8) - s.slope) * math.min(dt * 8, 1)
        end
    end
    s.x, s.y, s.z = x, y, z
    local aiming = vise.input.is_down("RMB") or vise.input.pad_is_down("LT")
    local free = cfg.aim and armed(ped)
    if vise.input.is_down("LMB") or vise.input.pad_is_down("RT") or
        (s.dive and (vise.input.just_pressed("LMB") or vise.input.pad_just_pressed("RT"))) then
        s.shot_at = now()
    end
    s.dot = free
    if s.rise and aiming then s.aimUntil = now()+0.14 end
    local want = free and (aiming or now() - s.shot_at < 0.4 or now() < (s.aimUntil or -1))
    if not want and s.turnRate then
        s.turnRate = 0
        s.backstep = (s.backstep or 0) * math.exp(-dt * 7)
    end
    if not s.rise or now() - s.rise < (if s.dive then s.dive.recovery else cfg.rise) * AIM_HANDOFF then
        for _, c in OFF do
            call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, c, false)
        end
        for _, c in GUN do
            call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, c, false)
        end
    end
    if s.dive then
        Dive.step(ped,s,dt,want,since)
        return
    end
    if s.old and now() >= s.old.at then
        end_old(ped, s)
    end
    if not s.rise and since <= 0.6 then
        local e = s.early or { next = 0, body = {}, hips = {} }
        s.early = e
        if since >= e.next then
            local hx, hy = bone_at(ped, HIPS)
            if hx and e.hx and since > e.t then
                table.insert(e.body, string.format("%.1f", ((x - e.x) * s.dx + (y - e.y) * s.dy) / (since - e.t)))
                table.insert(e.hips, string.format("%.1f", ((hx - e.hx) * s.dx + (hy - e.hy) * s.dy) / (since - e.t)))
            end
            e.x, e.y, e.hx, e.hy, e.t, e.next = x, y, hx, hy, since, since + 0.05
        end
    end
    local held = since - s.base[1] > 0.08 and s.went - s.base[2] < (s.wished - s.base[3]) * 0.5 -- the push doesn't move you
    local gone = since - s.played > (if not s.rise and (held or s.shaken > 0 and not want) then 0.12 else 0.2) and call("ENTITY::IS_ENTITY_PLAYING_ANIM", "h,u32,u32,i32->b", ped, vise.joaat(s.dict), vise.joaat(s.clip), 3) == false
    if not gone and not s.seen and call("ENTITY::IS_ENTITY_PLAYING_ANIM", "h,u32,u32,i32->b", ped, vise.joaat(s.dict), vise.joaat(s.clip), 3) == true then
        s.seen = since
    end
    if gone and not s.cut and not s.riseFading then
        s.cut = string.format("%s gone at %.2f s, aiming %s", s.clip, since, tostring(aiming))
    end
    local tossing = Arms.toss(ped, s, dt)
    if s.rise then
        local phase = (now() - s.rise) / math.max(cfg.rise, 0.2)
        if not tossing and not s.under and s.sprint and moving() and Arms.on and Arms.on.bare then
            s.runningRise = true
        end
        -- Start locomotion under the existing grip. Stop takes a blend
        -- rate, so give the body time to crossfade before freeing the hand.
        if (want or s.runningRise) and not tossing and not s.under and not s.riseFading
            and Arms.on and Arms.on.bare and phase >= (if want then 0.34 else 0.41) then
            s.riseFading = true
            local blend = math.min(0.40, cfg.rise * (if want then 0.46 else 0.38))
            anim("stop", ped, s.dict, s.clip, 1 / math.max(0.06, blend))
        end
        if s.runningRise and not s.runFree and not want and not tossing and phase >= 0.68 then
            s.runFree = true
            Arms.stop(ped, math.clamp(cfg.rise * 0.24, 0.06, 0.22))
            detail(string.format("slide: running grip released %.2f s into rise", now() - s.rise))
        end
        if not want then
            s.nativeSince = nil
        end
        if tossing then
            s.nativeSince = nil
        elseif want then
            Gun.begin()
            Gun.step(ped, s, z, dt)
        elseif free and cfg.arms and not s.handedOff and not s.runFree and not s.under and Arms.TRY[Arms.pick()].weight == nil then
            Gun.low(ped, dt, true)
        else
            Arms.stop(ped, 0.2)
        end
        s.aim = want
    else
        if want then
            Gun.begin()
            if not s.aim then
                Gun.m.up_at = now() -- the arm comes up first
            end
        elseif Arms.on and (not free or not cfg.arms or s.aim and not Arms.on.bare) then
            Arms.stop(ped, 0.25)
        end
        s.aim = want
        if gone and s.again < 5 then -- something took it away: it goes on where it was
            s.again += 1
            if s.shaken < 3 and (held or not want or s.again > 2) then
                shake_off(ped, s)
            end
            play(ped, s, 0)
        elseif gone then
            over(ped, s, "something else moves you") -- better no slide than gliding along upright
            return
        end
        if tossing then
            s.dot = false
        elseif want then
            Gun.step(ped, s, z, dt)
        elseif free and Arms.TRY[Arms.pick()].weight == nil then -- a pose would look like aiming
            Gun.low(ped, dt)
        end
    end
    if s.rise then
        local goal = if not moving() then 0.6 elseif s.sprint then math.clamp(s.run, RUN_OUT, 8.5) else RUN_OUT
        -- Keep the slide's momentum until the feet start to plant. Aiming
        -- back over the slide should finish at walking speed, even with W held.
        local back = s.backstep or 0
        if want and (Arms.on or s.handedOff) and not tossing then
            -- A sprint requests the running arm swing while the wrist is
            -- still tracking the sight. Settle into aiming speed instead.
            local t = math.clamp((now()-s.rise)/math.max(0.1,cfg.rise*0.72),0,1)
            goal += (math.min(goal, 2.65)-goal)*t*t*(3-2*t)
            call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, SPRINT, false)
        end
        if back > 0 then
            local t = math.clamp((now() - s.rise) / math.max(cfg.rise * 0.66, 0.1), 0, 1)
            goal += (math.min(goal, 1.45) - goal) * back * t*t*(3-2*t)
            if back > 0.35 then
                call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, SPRINT, false)
            end
        end
        s.v += (goal - s.v) * math.min(dt * ((if s.sprint then 5 else 3.5) + 2 * back), 1)
    else
        -- Momentum: the ground slows you evenly from the first moment. A coast first and a brake at the end looked like
        -- being towed (20 Dec). What the speed setting adds comes in over the first 0.25 s, most of it early.
        local gain = 0
        if (s.gain or 0) > 0 then
            local u = math.clamp(since / 0.25, 0, 1)
            local k = 1 - (1 - u) * (1 - u)
            gain = s.gain * (k - (s.gained or 0))
            s.gained = k
        end
        s.v = math.clamp(s.v + gain + (9.8 * 0.8 * s.slope - drag_of(s, stretch)) * dt, 0, 12)
    end
    s.air = if call("ENTITY::IS_ENTITY_IN_AIR", "h->b", ped) == true then s.air + dt else 0
    if call("PED::IS_PED_RAGDOLL", "h->b", ped) == true then
        over(ped, s, "you fell")
        return
    elseif s.air > 0.2 then
        over(ped, s, "in the air")
        return
    elseif s.rise then
        if now() - s.rise >= cfg.rise then
            over(ped, s, s.why or "", 0.45)
            if not want and s.sprint and moving() and (s.backstep or 0) < 0.35 then -- resume a forward sprint only
                carry = { v = s.v, dx = s.dx, dy = s.dy, at = now() }
                -- The engine can clear velocity on the very frame a task
                -- ends. Cover this tick too, before returning to on_tick.
                sprint_on(ped, carry)
            else
                Gait.free()
            end
            return
        end
        if (s.under or s.runningRise) and s.sprint and moving() and not want and (s.backstep or 0) < 0.35 then
            Gait.hold(ped)
        elseif Gait.on then
            Gait.free()
        end
        if s.heading and not s.riseFading and not (want and s.turnRate) and (not (s.under and moving()) or now() - s.rise < 0.15) then
            call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, s.heading)
        end
    elseif cfg.distance > 0 and (s.travel or 0) >= cfg.distance then
        get_up(ped, s, "slide distance limit")
    elseif s.v < slowest(s) then
        get_up(ped, s, "slow enough")
    elseif since > cfg.length * 4 then
        get_up(ped, s, "long enough")
    end
    if slide ~= s then
        return
    end
    if cfg.sweep and not (s.rise and now() - s.rise > 0.3) then
        sweep(ped, s, x, y, z, dt)
    end
    local ahead = 0.45 + s.v * dt
    local wx, _, _, up, what = probe(x, y, z - 0.3, x + s.dx * ahead, y + s.dy * ahead, z - 0.3 - s.slope * ahead, ped)
    local yours = wx and what and vise.native.handle_valid(what) and call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", what, ped) == true -- your gun
    local someone = wx and cfg.sweep and what and vise.native.handle_valid(what) and call("ENTITY::IS_ENTITY_A_PED", "h->b", what) == true
    if wx and up < 0.6 and not yours and not someone then
        over(ped, s, "something in the way")
        return
    end
    local car = car_ahead(ped, s, x, y, z, ahead)
    if car then
        over(ped, s, car)
        return
    end
    -- The first move covers a slide on the flat to its end (its last pose is held). The looping one only comes when there is
    -- more to go, or you would see a bit of it right before getting up.
    local drag = drag_of(s, stretch) - 9.8 * 0.8 * s.slope
    local more = if drag > 0.01 then (s.v - slowest(s)) / drag else 9
    if not s.rise and not s.loop and since > ENTER.s / cfg.rate - 0.2 and more > 0.6 then
        s.loop = true
        play(ped, s, 0.15)
    end
    if not s.step and since - s.base[1] > 0.15 and s.went - s.base[2] < (s.wished - s.base[3]) * 0.5 then
        s.step = true -- the push doesn't move you during this move: then bit by bit
    end
    if not s.step then
        push(ped, s)
    elseif s.high then
        local nx, ny = x + s.dx * s.v * dt, y + s.dy * s.v * dt
        local gx, _, gz = probe(nx, ny, z, nx, ny, z - 2, ped)
        if not gx or math.abs(gz + s.high - z) > 0.4 then
            over(ped, s, "an edge")
            return
        end
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, nx, ny, gz + s.high, false, true, true, 0.0)
    else
        over(ped, s, "no ground found")
        return
    end
end

-- The game hides its crosshair while the wider view is on, so there is an own one that looks the same. Drawn by the
-- game itself (VISE's library ui_kit_draw): VISE's own drawing over the game is off for many players.
local Cross: any = { screen = -9 }
do
    local ok, lib = pcall(function()
        return require("ui_kit_draw")
    end)
    Cross.lib = if ok and type(lib) == "table" then lib else nil
end

function Cross.draw(dt: number, on: boolean): boolean
    local D = Cross.lib
    if now() - Cross.screen > 5 then
        Cross.screen = now()
        local bw, bh = buffer.create(16), buffer.create(16)
        call("GRAPHICS::GET_ACTUAL_SCREEN_RESOLUTION", "buf,buf->", bw, bh)
        local w, h = buffer.readi32(bw, 0), buffer.readi32(bh, 0)
        if w >= 320 and h >= 200 then
            D.set_screen(w, h)
        end
    end
    D.begin_frame(dt)
    local drawn = false
    if on and D.backend() == "game" then
        local x, y = D.width() / 2, D.height() / 2
        for _, p in { { -10, -0.5, 6.5, 1 }, { 3.5, -0.5, 6.5, 1 }, { -0.5, 3, 1, 6.75 } } do -- left, right, below
            D.rect(x + p[1] - 0.6, y + p[2] - 0.6, p[3] + 1.2, p[4] + 1.2, { 25, 24, 22, 0.75 })
            D.rect(x + p[1], y + p[2], p[3], p[4], { 255, 255, 255, 1 })
        end
        drawn = true
    end
    D.end_frame()
    return drawn
end

function Cross.step(dt: number, s: Slide?)
    if not Cross.lib or not s and (Cross.ready or best.v < 3) then
        return -- once while you run: what it draws with loads then, not in the first slide
    end
    local ok, drawn = pcall(Cross.draw, dt, s ~= nil and s.dot)
    if not ok then
        log_once("the crosshair can't be drawn: " .. tostring(drawn))
        Cross.lib = nil
    elseif s then
        s.drawn += if drawn then 1 else 0
    else
        Cross.ready = Cross.lib.backend() ~= nil
    end
end

-- Which controller VISE sees, in vise.log once and again when it changes, and what a press of the slide button did: for
-- reports that the button does nothing (a DualSense, 20 Dec).
local PS_NAME: { [string]: string } = { A = "Cross", B = "Circle", X = "Square", Y = "Triangle", LB = "L1", RB = "R1", LS = "L3", RS = "R3" }
local Pad: any = { seen = nil, next = 0, told = -9 }
function Pad.button(): string
    return if cfg.pad == "off" then "off" else cfg.pad .. (if PS_NAME[cfg.pad] then " / " .. PS_NAME[cfg.pad] else "")
end
function Pad.tell()
    if now() < Pad.next then
        return
    end
    Pad.next = now() + 1
    local i: any = vise.input
    if type(i.pad_connected) ~= "function" then
        if Pad.seen ~= "old" then
            Pad.seen = "old"
            vise.log("slide: this VISE reads no controller (no vise.input.pad_connected): only the keyboard key slides")
        end
        return
    end
    local function ask(f: any): string
        if type(f) ~= "function" then
            return "?"
        end
        local ok, r = pcall(f)
        return if ok and r ~= nil then tostring(r) else "?"
    end
    local seen = if ask(i.pad_connected) == "true" then string.format("%s (%s, read through %s)", ask(i.pad_name), ask(i.pad_type), ask(i.pad_backend)) else "none"
    if seen ~= Pad.seen then
        Pad.seen = seen
        vise.log(if seen == "none" then "slide: VISE sees no controller; slide button " .. Pad.button()
            else "slide: controller seen: " .. seen .. "; slide button " .. Pad.button())
    end
end

vise.on_tick(function(dt: number)
    local frame = call("MISC::GET_FRAME_TIME", "->f32")
    if type(frame) == "number" and frame > 0 and frame < 0.5 then
        dt = frame
    end
    clock += dt
    if changed and now() - changed > 1 then
        changed = nil
        vise.storage.set("settings", cfg)
    end
    dt = math.clamp(dt, 0.0002, 0.05)
    local ped = call("PLAYER::PLAYER_PED_ID", "->h")
    if not cfg.on or not (cfg.slides or cfg.dive) or not vise.native.handle_valid(ped) then
        Dive.reset()
        if slide and vise.native.handle_valid(ped) then over(ped,slide,"disabled",0.20) end
        best.v = 0
        Arms.drop()
        View.drop()
        Gait.free()
        slide, last, carry = nil, nil, nil
        return
    end
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
    if type(x) ~= "number" then
        return
    end
    if #swept > 0 then
        update_swept()
    end
    Gun.calm()
    if cfg.dive and cfg.aim and not slide then Gun.observe(ped) else Gun.normal,Gun.watchUntil=nil,nil end
    Focus.calm()
    Focus.pay(ped)
    Pad.tell()
    local padPress = cfg.slides and cfg.pad ~= "off" and vise.input.pad_just_pressed(cfg.pad)
    local pressed = cfg.slides and (vise.input.just_pressed(cfg.key) or padPress)
    Pick.look()
    if Pick.on then
        pressed = false
    end
    if not slide and vise.input.just_pressed("LMB") and not armed(ped) then
        Busy.hit = now() -- a punch: the game takes a moment to begin it
    end
    local s = slide
    if s then
        if s.dive and s.riseFading then
            -- Buffer the next double tap during the handoff. It cannot
            -- start another primary task until this one has blended out.
            Dive.input(ped,x,y,z)
        else
            Dive.reset()
        end
        last = nil
        if (s.dive and not cfg.dive) or (not s.dive and not cfg.slides) then
            over(ped,s,"disabled",0.20)
            View.drop()
            Gait.free()
            return
        end
        if pressed and cfg.focus and not s.rise and not s.dive then
            Focus.start(ped)
        end
        Focus.step(ped)
        Arms.used = now()
        Arms.look()
        update(ped, s, x, y, z, dt)
        Cross.step(dt, slide)
        Trace.step(ped, "r")
        local wide = slide == s and (cfg.zoom > 1.01 or cfg.follow) and (if s.dive then (s.dive.recovering or 0)<0.72 else not (s.rise and now() - s.rise > cfg.rise * 0.4))
        View.follow(ped, dt, wide and (s.dive~=nil or not s.rise))
        View.step(wide)
        return
    end
    if View.cam then
        View.follow(ped, dt, false)
    end
    View.step(false)
    Cross.step(dt, nil)
    Arms.compare(ped)
    if Arms.thing and now() - (Arms.used or 0) > 2 then
        Arms.drop()
    end
    Dive.input(ped,x,y,z)
    if slide then
        last=nil
        return
    end
    if not cfg.slides then
        best.v, last, carry = 0, nil, nil
        Gait.free()
        return
    end
    if carry then
        sprint_on(ped, carry)
    end
    if not carry then
        Gait.free()
    end
    Trace.step(ped, if carry then "c" else "")
    local l = last
    last = { x = x, y = y, z = z, who = ped }
    if l and l.who == ped then
        local dx, dy = x - l.x, y - l.y
        local d = math.sqrt(dx * dx + dy * dy)
        local v = d / dt
        if v < 15 and (v > best.v or now() - best.at > 0.25) then -- the game may already slow you down when you press crouch
            best = { v = v, dx = if d > 0.001 then dx / d else 0, dy = if d > 0.001 then dy / d else 1, at = now() }
        end
    end
    if best.v > 3 then
        ready() -- loaded while you start to run
    end
    if padPress and not Pick.on and now() - Pad.told > 2 then
        Pad.told = now()
        vise.log(string.format("slide: slide button %s pressed on the controller, running %.1f m/s: %s", Pad.button(), best.v,
            if now() - ended <= 0.4 then "just after a slide, not yet" elseif best.v <= 2 then "standing, no slide"
            elseif not able(ped) then "not on your feet (in the air, climbing, swimming or in a car)"
            elseif best.v < cfg.need then string.format("too slow, %.1f needed", cfg.need) else "slides if you're not busy"))
    end
    if pressed and now() - ended > 0.4 and best.v > 2 and able(ped) then
        if best.v < cfg.need then
            log_once(string.format("too slow to slide: %.1f m/s", best.v))
        elseif Busy.lets(ped) then
            start(ped, x, y, z)
        end
    end
end)

vise.ui.on_menu(function()
    Pick.look()
    vise.ui.window("Slide", function()
        local any = false
        local function took(k: string, v: any, c: boolean)
            if c then
                cfg[k], any = v, true
            end
        end
        took("on", vise.ui.checkbox("Enable mod", cfg.on))
        took("slides", vise.ui.checkbox("Enable slides", cfg.slides))
        took("dive", vise.ui.checkbox("Enable dives", cfg.dive))
        if cfg.dive then
            vise.ui.text(if cfg.slides and cfg.key=="SPACE" then "Rebind Slide to free Space for dives." else "Double-tap Space + W / A / S / D to dive.")
        end
        Pick.row("key", "Slide key")
        took("pad", "off", Pick.row("pad", "Slide button, controller"))
        if vise.ui.button("Pose downhill: " .. STYLES[cfg.style].name) then
            took("style", cfg.style % #STYLES + 1, true)
        end
        local boost, edited = vise.ui.slider_float("Slide acceleration (%)", (cfg.push - 1) * 100, -20, 100)
        took("push", 1 + boost / 100, edited)
        took("distance", vise.ui.slider_float("Slide distance limit (m)", cfg.distance, 0, 20))
        took("length", vise.ui.slider_float("Slide duration (s)", cfg.length, 0.4, 3))
        vise.ui.text("0% keeps running speed. 0 m disables the limit.")
        took("rise", vise.ui.slider_float("Getting up (s)", cfg.rise, 0, 2))
        took("aim", vise.ui.checkbox("Aim and shoot during it", cfg.aim))
        if cfg.aim then
            took("arms", vise.ui.checkbox("The gun points at the crosshair", cfg.arms))
        end
        took("zoom", vise.ui.slider_float("Zoom out, 1 = off", cfg.zoom, 1, 1.5))
        took("follow", vise.ui.checkbox("The view follows you down", cfg.follow))
        took("focus", vise.ui.checkbox("Use Focus", cfg.focus))
        if cfg.focus then
            if cfg.dive then vise.ui.text("Dives use Focus automatically when charged.") end
            if cfg.slides then
                vise.ui.text("Press " .. cfg.key .. " again during a slide for Focus.")
                took("focus_slide", vise.ui.slider_float("Extra slide in Focus (%)", cfg.focus_slide, 0, 50))
                vise.ui.text("Extends remaining time and distance in Focus.")
            end
            took("focus_costs", vise.ui.checkbox("Focus uses up the meter", cfg.focus_costs))
            took("focus_ends", vise.ui.checkbox("End Focus when getting up", cfg.focus_ends))
        end
        took("sweep", vise.ui.checkbox("Sweep people off their feet", cfg.sweep))
        took("sweep_power", vise.ui.slider_float("Sweep: how hard", cfg.sweep_power, 0.3, 2))
        took("sweep_hurt", vise.ui.slider_float("Sweep: damage", cfg.sweep_hurt, 0, 100))
        took("need", vise.ui.slider_float("Run at least (m/s)", cfg.need, 2.5, 7))
        took("rate", vise.ui.slider_float("Animation speed", cfg.rate, 0.7, 2.5))
        if vise.ui.button("Reset") then
            for k, v in DEFAULTS do
                cfg[k] = v
            end
            Pick.on = nil
            any = true
        end
        if any then
            changed = now()
        end
    end, { x = 870, y = 300, w = 390, h = 500 })
end)

vise.on_unload(function()
    if slide and slide.dive then
        pcall(function()
            local ped=vise.native.call("PLAYER::PLAYER_PED_ID","->h")
            anim("stop",ped,slide.dict,slide.clip,1 / 0.2)
        end)
    end
    if Arms.on then
        pcall(function()
            Arms.stop(vise.native.call("PLAYER::PLAYER_PED_ID", "->h"), 0.2)
        end)
    end
    if Focus.mine then
        pcall(function()
            Focus.stop(vise.native.call("PLAYER::PLAYER_PED_ID", "->h"))
        end)
    end
    pcall(Arms.drop)
    pcall(View.drop)
    pcall(Gait.free)
    if changed then
        pcall(vise.storage.set, "settings", cfg)
    end
end)
vise.log("Slide 0.36.26 loaded, slides " .. tostring(cfg.slides) .. ", dives " .. tostring(cfg.dive))
