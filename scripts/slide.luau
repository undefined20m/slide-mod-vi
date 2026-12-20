-- Slide 0.31.0 for GTA VI (game build 1.0.2.1), a Luau script for VISE 0.9.0 or newer.
-- MIT licence, see slide/LICENSE.txt.
--
--   Run, then press Ctrl (B on a controller): you slide along the ground.
--
-- It uses the game's own moves for sliding down a slope. You slow down on the flat, go on for longer downhill, and stop at
-- walls and edges, sweep people off their feet, then get up with the move the game has for that, still going forward. Nothing you press cuts it short. You can
-- aim and shoot during it: the slide lies on top of the game's own controls, which go on underneath, so it is the game that
-- aims and shoots. It goes by the game's own time, so slow motion slows it down with everything else.
-- Settings: VISE menu (F4 / Insert), window "Slide". Saving this file reloads it in game.

local SET = "gameplay@locomotion@male_generic@terrain@sliding@normal@"
local ENTER = { dict = SET .. "enter@run", clip = "enter_fwd_0", s = 1.5 }
local RISE = { dict = SET .. "exit@run", clip = "start_fwd_45", rate = 1.4 } -- it turns by 45 degrees: the heading is held
local STYLES = {
    { name = "low", dict = SET .. "var_a@low_intensity", clip = "slide_low" },
    { name = "fast", dict = SET .. "var_a@high_intensity", clip = "slide_high" },
}
local KEYS = { "CTRL", "LALT", "C", "X", "Z", "V", "B" }
local PADS = { "B", "LS", "RS", "off" }
local END_SPEED = 3.2 -- m/s: slower than this you get up
local KEEP = 0.8 -- of your running speed is left at the end of a slide when you sprint on
local RUN_OUT = 3.6 -- m/s while getting up, if you hold a direction
local DEFAULTS: { [string]: any } = { on = true, key = "CTRL", pad = "B", need = 4.5, push = 1.15, length = 1.0, rate = 1.4, rise = 0.9, style = 1, aim = true, zoom = 1.15, arms = true, focus = true, focus_ends = true, sweep = true, sweep_power = 1, sweep_hurt = 5 }

-- Held off while you slide; GUN only while the game's own aiming isn't on.
local OFF: { number }, GUN: { number } = {}, {}
for _, n in { "MELEE_ATTACK", "MELEE_GRAPPLE", "MELEE_BLOCK", "JUMP", "DUCK", "COVER", "ENTER", "DIVE", "INTERACT_LOCKON", "LOOT", "PICKUP", "PHONE", "TOGGLE_HOLSTER" } do
    table.insert(OFF, vise.joaat("INPUT_" .. n))
end
for _, n in { "AIM", "AIM_IN_AIR", "ATTACK", "RELOAD" } do
    table.insert(GUN, vise.joaat("INPUT_" .. n))
end

local cfg: { [string]: any } = {}
local changed: number? = nil
local saved = vise.storage.get("settings")
for k, v in DEFAULTS do
    cfg[k] = if type(saved) == "table" and type(saved[k]) == type(v) then saved[k] else v
end
cfg.style = math.clamp(math.floor(cfg.style), 1, #STYLES)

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
local function probe(ax: number, ay: number, az: number, bx: number, by: number, bz: number, ignore: string): (number?, number, number, number, string?)
    local test = call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", ax, ay, az, bx, by, bz, -1, ignore, 4)
    if type(test) == "number" and test > 0 then
        local hit, pos, normal, ent = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
        local status = call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", test, hit, pos, normal, ent, false)
        if status == 2 and buffer.readu8(hit, 0) ~= 0 then
            return buffer.readf32(pos, 0), buffer.readf32(pos, 4), buffer.readf32(pos, 8), buffer.readf32(normal, 8), buffer.readstring(ent, 0, 16)
        end
    end
    return nil, 0, 0, 0, nil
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
local HEAD, HIPS, SHINS = bone("SKEL_Head"), bone("SKEL_Pelvis"), { { bone("SKEL_L_Calf"), 6 }, { bone("SKEL_R_Calf"), 8 } }

type Limb = { bone: number, part: number, goal: number, gain: number, x: number?, y: number, at: number, was: number, add: number, top: number }
type Swept = {
    who: string, at: number, x: number, y: number, v: number, dx: number, dy: number, was: boolean, limp: number?, loose: boolean,
    limbs: { Limb }, tilt: number?, turned: number, most: number, -- how far over the body is, and went in all (degrees)
}
type Slide = {
    hit: { [string]: boolean }, -- who was swept already
    at: number, dx: number, dy: number, v: number, v0: number, slope: number, x: number, y: number, z: number,
    went: number, wished: number, high: number?, step: boolean, air: number, dict: string, clip: string, loop: boolean,
    heading: number?, cut: string?, why: string?, rise: number?, -- since when you get up
    shot_at: number, -- when you last held the trigger
    played: number, again: number, -- when its move was last started, and how often again
    old: { dict: string, clip: string, at: number }?, -- the move before: ends once the new one covers it, or you would see the standing body through both
    aim: boolean, -- you aim or shoot now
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
    { name = "pose 97 %, a hidden thing", thing = true, flags = 66, weight = 0.97 },
    { name = "pose 45 %, a hidden thing", thing = true, flags = 66, weight = 0.45 },
    { name = "pose 97 %, a spot in the world", flags = 2, world = true, weight = 0.97 },
    { name = "no pose, a hidden thing", thing = true, flags = 66 },
}
Arms.GOOD = 24
Arms.got = vise.storage.get("arms_got2")
if type(Arms.got) ~= "table" then
    Arms.got = {}
end
Arms.turn = vise.storage.get("arms_turn")
if type(Arms.turn) ~= "table" then
    Arms.turn = {}
end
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

function Busy.doing(ped: string): string?
    if now() - Busy.hit < 0.4 or call("PED::IS_PED_PERFORMING_MELEE_ACTION", "h,i32,u32->b", ped, -1, 0) == true then
        return "attacking"
    end
    for _, c in Busy.CHECKS do
        if call(c[1], "h->b", ped) == true then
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
local View: any = { cam = nil, on = false, off_at = 0 }

function View.copy(wide: number)
    local x, y, z = call("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
    local rx, ry, rz = call("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
    local fov = call("CAMERA::GET_GAMEPLAY_CAM_FOV", "->f32")
    if type(x) ~= "number" or type(rx) ~= "number" or type(fov) ~= "number" or fov < 5 or fov > 120 then
        return false
    end
    fov = math.deg(2 * math.atan(math.tan(math.rad(fov) / 2) * wide))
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
            anim("stop", ped, o.dict, o.clip, 0.15)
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
    local x, y, z = call("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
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

-- A shot of your own gun, by the game, as if the trigger was pulled. A note is stored before the very first one and taken away
-- two seconds later: if the game dies in between it is never done again.
function Gun.shoot(ped: string, m: any)
    local i = vise.input
    local click = i.just_pressed("LMB") or i.pad_just_pressed("RT")
    local held = i.is_down("LMB") or i.pad_is_down("RT")
    local gun = call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", ped) or 0
    local since = now() - Gun.shot
    if Gun.bad or not (click and since > 0.15 or held and Gun.AUTOMATIC[gun] and since > 0.1) then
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
    local x, y, z = call("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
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
function Arms.stop(ped: string, out: number)
    if Arms.on then
        if not Arms.on.bare then
            anim("stop", ped, Arms.on.dict, Arms.CLIP, out)
        end
        Arms.on = nil
    end
end

-- The hidden thing turned so that your gun, which lies in its frame like Arms.turn says, points along dx, dy, dz, upright.
function Arms.aim_thing(h: string, gun: number, dx: number, dy: number, dz: number)
    local flat = math.max(math.sqrt(dx * dx + dy * dy), 0.05)
    local ux, uy, uz = -dx * dz / flat, -dy * dz / flat, flat -- up, square to the barrel
    local n = math.sqrt(ux * ux + uy * uy + uz * uz)
    ux, uy, uz = ux / n, uy / n, uz / n
    local fx, fy, fz = uy * dz - uz * dy, uz * dx - ux * dz, ux * dy - uy * dx
    local t = Arms.turn[tostring(gun)]
    if type(t) == "table" and #t == 9 then -- t: the gun's right, front and up side in the thing's frame
        local function axis(i: number): (number, number, number)
            return dx * t[i] + fx * t[3 + i] + ux * t[6 + i], dy * t[i] + fy * t[3 + i] + uy * t[6 + i], dz * t[i] + fz * t[3 + i] + uz * t[6 + i]
        end
        local ax, ay, az = axis(1)
        local bx, by, bz = axis(2)
        local cx, cy, cz = axis(3)
        dx, dy, dz, fx, fy, fz, ux, uy, uz = ax, ay, az, bx, by, bz, cx, cy, cz
    end
    call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", h, math.deg(math.asin(math.clamp(fz, -1, 1))), math.deg(math.atan2(-dz, uz)), math.deg(math.atan2(-fx, fy)), 2, false)
end

function Arms.axes(h: string): { number }?
    local ax, ay, az = call("ENTITY::_GET_ENTITY_RIGHT_VECTOR", "h->v3", h)
    local bx, by, bz = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", h)
    if type(ax) ~= "number" or type(bx) ~= "number" then
        return nil
    end
    return { ax, ay, az, bx, by, bz, ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx }
end

-- How your gun lies in the thing's frame, taken once the hand holds it still and the arm is where it was sent. The gun is seen as
-- the last picture showed it, so the thing (was) is too. sx..: your shoulder, dx..: the way to the crosshair.
function Arms.learn(ped: string, m: any, sx: number, sy: number, sz: number, dx: number, dy: number, dz: number)
    local o = Arms.on
    if not o or o.learned or not Arms.was or not Arms.TRY[o.try].thing then
        return
    end
    local h = call("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", "h,i32->h", ped, 0)
    local g = if h and vise.native.handle_valid(h) then Arms.axes(h) else nil
    local rx, ry, rz = bone_at(ped, R_HAND)
    if not g or not rx then
        return
    end
    local ax, ay, az = rx - sx, ry - sy, rz - sz
    local off = math.deg(math.acos(math.clamp((ax * dx + ay * dy + az * dz) / math.max(math.sqrt(ax * ax + ay * ay + az * az), 0.01), -1, 1)))
    local key = tostring(o.gun)
    local t: { number }, was, diff = {}, Arms.was, 0
    for i = 0, 2 do
        for k = 0, 2 do
            local v = g[i * 3 + 1] * was[k * 3 + 1] + g[i * 3 + 2] * was[k * 3 + 2] + g[i * 3 + 3] * was[k * 3 + 3]
            t[i * 3 + k + 1] = math.floor(v * 10000 + 0.5) / 10000
            diff = math.max(diff, if o.lies then math.abs(v - o.lies[i * 3 + k + 1]) else 9)
        end
    end
    o.lies = t
    o.still = if diff < 0.03 and off < 25 then (o.still or 0) + 1 else 0
    if o.still < 3 then
        return
    end
    o.learned = true
    local right = math.deg(math.acos(math.clamp(g[1] * dx + g[2] * dy + g[3] * dz, -1, 1)))
    if Arms.turn[key] and right < 12 then
        return -- still right
    end
    detail(string.format("slide: your gun lies in the hand's frame: right %.2f %.2f %.2f, front %.2f %.2f %.2f, up %.2f %.2f %.2f (%s, after %.2f s, it was %.0f degrees off)",
        t[1], t[2], t[3], t[4], t[5], t[6], t[7], t[8], t[9], if Arms.turn[key] then "again" else "new", now() - o.at, right))
    Arms.turn[key] = t
    vise.storage.set("arms_turn", Arms.turn)
    o.fresh = now() -- what was measured so far was without it
    m.k, m.hips, m.hands, m.point, m.along, m.across = 0, 0, 0, 0, 0, 0
end

-- The right hand (4) to a place in the world, the gun along dx, dy, dz; the two times are in ms.
function Arms.hand(ped: string, x: number, y: number, z: number, dx: number, dy: number, dz: number)
    local t = Arms.TRY[Arms.on.try]
    Arms.was = nil
    if t.world then
        call("PED::SET_IK_TARGET", "h,i32,h,i32,v3,i32,i32,i32->", ped, 4, Arms.NOBODY, -1, x, y, z, t.flags, 100, 200)
        return
    end
    Arms.was = Arms.axes(Arms.thing)
    Arms.aim_thing(Arms.thing, Arms.on.gun, dx, dy, dz)
    local ox, oy, oz = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", Arms.thing, x, y, z)
    if type(ox) == "number" then
        call("PED::SET_IK_TARGET", "h,i32,h,i32,v3,i32,i32,i32->", ped, 4, Arms.thing, -1, ox, oy, oz, t.flags, 100, 200)
    end
end

function Arms.step(ped: string, s: Slide, gun: number, sx: number, sy: number, sz: number, dx: number, dy: number, dz: number)
    if not cfg.arms or Arms.bad or now() < Arms.wait then
        return
    end
    if Arms.on and Arms.on.gun ~= gun then
        Arms.stop(ped, 0.15)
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
        if thing and not Arms.real(Arms.thing) and Arms.tat and now() - Arms.tat < 0.4 then
            return -- it comes in a moment
        end
        local try = if thing and not Arms.real(Arms.thing) then 3 else want
        local weight = Arms.TRY[try].weight
        local r: any = if not weight then {} else anim("play", ped, dict, Arms.CLIP, { weight = weight, blend_in = 0.1, blend_out = 0.25, loop = true,
            upper_body = Arms.WAYS[Arms.way].upper, secondary = Arms.WAYS[Arms.way].upper, filter = Arms.WAYS[Arms.way].filter,
            secondary_flags = 1 }) -- the game's second place: the slide goes on under it
        if type(r) ~= "table" or r.status == "unavailable" then
            log_once("the aiming pose can't be played")
            Arms.bad = true
            return
        end
        Arms.on = { dict = dict, gun = gun, long = long, at = now(), seen = false, try = try, bare = weight == nil }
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
    local fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if type(fx) == "number" and fx * dx + fy * dy < -0.35 then
        return -- behind you: the arm doesn't go there
    end
    local long = Arms.on.long
    local far = if long then 0.36 else 0.6
    local hx, hy, hz = sx + dx * far, sy + dy * far, sz + dz * far - (if long then 0.06 else 0)
    Arms.hand(ped, hx, hy, hz, dx, dy, dz)
end

-- How far two sides of your gun point away from a direction, in degrees: along it and across it.
function Arms.gun(ped: string, dx: number, dy: number, dz: number): (number?, number)
    local h = call("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", "h,i32->h", ped, 0)
    if not h or not vise.native.handle_valid(h) then
        return nil, 0
    end
    local ax, ay, az = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", h)
    local bx, by, bz = call("ENTITY::_GET_ENTITY_RIGHT_VECTOR", "h->v3", h)
    if type(ax) ~= "number" or type(bx) ~= "number" then
        return nil, 0
    end
    return math.deg(math.acos(math.clamp(ax * dx + ay * dy + az * dz, -1, 1))), math.deg(math.acos(math.clamp(bx * dx + by * dy + bz * dz, -1, 1)))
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

function Gun.step(ped: string, s: Slide, z: number, dt: number)
    local m = Gun.m
    s.aimed += dt
    m.time += dt
    m.shots += if call("PED::IS_PED_SHOOTING", "h->b", ped) == true then 1 else 0
    m.trigger += if vise.input.is_down("LMB") or vise.input.pad_is_down("RT") then 1 else 0
    if call("PLAYER::IS_PLAYER_FREE_AIMING", "i32->b", call("PLAYER::PLAYER_ID", "->i32") or 0) ~= true then
        Gun.shoot(ped, m)
    end
    local sx, sy, sz = bone_at(ped, SHOULDER)
    local tx, ty, tz = Gun.target()
    if not sx or not tx then
        return
    end
    local dx, dy, dz = tx - sx, ty - sy, tz - sz
    local d = math.max(math.sqrt(dx * dx + dy * dy + dz * dz), 0.01)
    dx, dy, dz = dx / d, dy / d, dz / d
    if not Arms.on then
        local _, _, hz = bone_at(ped, HIPS)
        m.free = hz - (z - (s.high or 1))
    end
    Arms.step(ped, s, call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", ped) or 0, sx, sy, sz, dx, dy, dz)
    Arms.learn(ped, m, sx, sy, sz, dx, dy, dz)
    if Arms.on and now() - Arms.on.at > 0.25 and now() - (Arms.on.fresh or -1) > 0.12 and now() - s.at > 0.4 then
        local hx, _, hz = bone_at(ped, HIPS)
        local lx, ly, lz = bone_at(ped, L_HAND)
        local rx, ry, rz = bone_at(ped, R_HAND)
        if hx and lx and rx and s.high then
            m.k += 1
            m.pose, m.try, m.learned = if Arms.on.long then "long" else "short", Arms.on.try, Arms.on.learned
            if m.k == 4 then -- which parts of the body the game moves this way right now
                m.parts = ""
                for i = 0, 6 do
                    m.parts ..= if call("IK::_INVERSE_KINEMATICS_IS_ACTIVE", "h,i32->b", ped, i) == true then tostring(i) else "-"
                end
            end
            m.hips += hz - (z - s.high)
            m.hands += math.sqrt((rx - lx) ^ 2 + (ry - ly) ^ 2 + (rz - lz) ^ 2)
            local ax, ay, az = rx - sx, ry - sy, rz - sz
            m.last = math.deg(math.acos(math.clamp((ax * dx + ay * dy + az * dz) / math.max(math.sqrt(ax * ax + ay * ay + az * az), 0.01), -1, 1)))
            m.point += m.last
            local along, across = Arms.gun(ped, dx, dy, dz)
            m.along += along or 0
            m.across += across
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
    detail(string.format("slide: aimed %.2f s, trigger %d, fired %d (by the script %d, not ready %d), rounds %s -> %s", m.time, m.trigger, m.shots, m.own, m.empty, tostring(m.ammo),
        if m.own > 0 then tostring(Gun.left(ped, m.gun)) else "?"))
    if not m.try then
        return
    end
    local k = math.max(m.k, 1)
    detail(string.format("slide: arm, %s, pose %d, way %d (%s), %d frames: arm %.0f degrees off (%.0f at the end), gun %.0f along, %.0f across, hands %.2f m apart, hips %.2f m up (%.2f before), moved %s", m.pose, Arms.way, m.try, Arms.TRY[m.try].name, m.k, m.point / k, m.last, m.along / k, m.across / k, m.hands / k, m.hips / k, m.free, m.parts or "?"))
    if m.k >= 6 and type(Arms.got[tostring(m.try)]) ~= "number" and (m.learned or not Arms.TRY[m.try].thing or m.point / k > 25) then
        Arms.got[tostring(m.try)] = math.floor(m.across / k + 0.5 * m.point / k)
        vise.storage.set("arms_got2", Arms.got)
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

-- Focus, the game's slow time. It is one of the player's two special abilities (slot 0 or 1; the calls look into slot * 8 + 0x70
-- without checking the number, so never any other). The game itself refuses when the meter is empty. By the real clock.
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
        Focus.learn(on)
        return -- it is on already: yours, so it stays on after the slide too
    end
    Focus.tried = 1
    Focus.ask(ped, if Focus.slot == 1 then 1 else 0)
end

-- Each frame of a slide: did it come on? If not, the other one.
function Focus.step(ped: string)
    if not Focus.asked then
        if not Focus.slot and not Focus.mine then
            local on = Focus.active(ped) -- you switched it on yourself: that tells which one it is
            if on then
                Focus.learn(on)
            end
        end
        return
    end
    local on = Focus.active(ped)
    if on then
        Focus.mine, Focus.asked = on, nil
        detail(string.format("slide: Focus on after %.2f s (ability %d)", vise.time.clock() - Focus.at, on))
        Focus.learn(on)
    elseif vise.time.clock() - Focus.at > 0.15 then
        if Focus.tried == 1 and not Focus.slot then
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

local function over(ped: string, s: Slide, why: string, out: number?)
    slide, ended = nil, now()
    end_old(ped, s)
    anim("stop", ped, s.dict, s.clip, out or 0.5)
    detail(string.format("slide: %.1f m in %.2f s, from %.1f to %.1f m/s, went %.0f %% of the way it should (%s%s%s): %s", s.went, now() - s.at, s.v0, s.v,
        100 * s.went / math.max(s.wished, 0.01), if s.step then "moved step by step" else "pushed", (if s.rise then string.format(", got up in %.2f s", now() - s.rise) else "") .. (if s.loop then ", with the looping move" else if s.again > 0 then string.format(", move started %d times again", s.again) else "")
            .. (if s.cut then ", " .. s.cut else ""),
        if call("PED::IS_PED_DUCKING", "h->b", ped) == true then ", crouched after it" else "", why))
    local real = vise.time.clock() - s.real
    if real > (now() - s.at) * 1.15 + 0.05 then
        detail(string.format("slide: slow motion or a pause in it: %.1f s by the clock, %.1f s of game time", real, now() - s.at))
    end
    detail(string.format("slide: crosshair in %d pictures, gun in hand: %s", s.drawn, tostring(s.dot)))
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

local function start(ped: string, x: number, y: number, z: number)
    if not ready() then
        log_once("the moves aren't loaded yet")
        return
    end
    local r = anim("play", ped, ENTER.dict, ENTER.clip, {
        blend_in = 0.12, blend_out = 0.3, rate = cfg.rate, hold_last_frame = true,
    })
    if type(r) ~= "table" or r.status == "unavailable" then
        log_once("the slide move can't be played")
        return
    end
    local gx, _, ground = probe(x, y, z, x, y, z - 2, ped)
    local v = math.min(best.v * cfg.push, 11)
    slide = {
        at = now(), dx = best.dx, dy = best.dy, v = v, v0 = v, slope = 0, x = x, y = y, z = z,
        hit = {}, went = 0, wished = 0, high = if gx then z - ground else nil, step = false, air = 0, dict = ENTER.dict, clip = ENTER.clip, loop = false,
        old = nil, aim = false, run = best.v, under = false, sprint = best.v > 5.5 or call("TASK::IS_PED_SPRINTING", "h->b", ped) == true, real = vise.time.clock(),
        aimed = 0, dot = false, drawn = 0,
        shot_at = -9,
        played = 0, again = 0, heading = call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped), rise = nil,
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
local function drag_of(s: Slide): number
    return math.max(s.v0 - slowest(s), 1) / cfg.length
end

-- The slide is over: up again, still going forward.
local function get_up(ped: string, s: Slide, why: string)
    if s.aimed > 0 then
        s.heading = call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
    end
    if cfg.rise < 0.2 or anim("has_dict_loaded", RISE.dict) ~= true then
        over(ped, s, why)
        return
    end
    -- If you go on running, the game's own running starts now and this move lies on top of it. Otherwise it would only
    -- start once the move is over, from standing.
    Arms.stop(ped, 0.3)
    s.under = moving()
    local old_dict, old_clip = s.dict, s.clip
    local r = anim("play", ped, RISE.dict, RISE.clip, { blend_in = 0.3, blend_out = 0.45, rate = RISE.rate, secondary = if s.under then true else nil, movable = if s.under then true else nil })
    if type(r) ~= "table" or r.status == "unavailable" then
        over(ped, s, why)
        return
    end
    if s.under then
        end_old(ped, s)
        s.old = { dict = old_dict, clip = old_clip, at = now() + 0.32 }
    end
    s.rise, s.why, s.dict, s.clip = now(), why, RISE.dict, RISE.clip
    Trace.start(s.run)
end

local function update(ped: string, s: Slide, x: number, y: number, z: number, dt: number)
    local since = now() - s.at
    local along = (x - s.x) * s.dx + (y - s.y) * s.dy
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
    if vise.input.is_down("LMB") or vise.input.pad_is_down("RT") then
        s.shot_at = now()
    end
    s.dot = free
    local want = free and (aiming or now() - s.shot_at < 0.4) -- a shot without aiming: the gun stays up for a moment
    if not s.rise or now() - s.rise < cfg.rise * 0.6 then
        for _, c in OFF do
            call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, c, false)
        end
        for _, c in GUN do
            call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, c, false)
        end
    end
    if s.old and now() >= s.old.at then
        end_old(ped, s)
    end
    local gone = since - s.played > 0.2 and call("ENTITY::IS_ENTITY_PLAYING_ANIM", "h,u32,u32,i32->b", ped, vise.joaat(s.dict), vise.joaat(s.clip), 3) == false
    if gone and not s.cut then
        s.cut = string.format("%s gone at %.2f s, aiming %s", s.clip, since, tostring(aiming))
    end
    if s.rise then
        if want then -- up with the gun ready: the move goes on, the gun still fires
            Gun.begin()
            if call("PLAYER::IS_PLAYER_FREE_AIMING", "i32->b", call("PLAYER::PLAYER_ID", "->i32") or 0) ~= true then
                Gun.shoot(ped, Gun.m)
            end
        end
        s.aim = want
    else
        if want then
            Gun.begin()
        elseif s.aim then
            Arms.stop(ped, 0.25)
        end
        s.aim = want
        if gone and s.again < 4 then -- something took it away: it goes on where it was
            s.again += 1
            play(ped, s, 0)
        end
        if want then
            Gun.step(ped, s, z, dt)
        end
    end
    if s.rise then
        local goal = if not moving() then 0.6 elseif s.sprint then math.clamp(s.run, RUN_OUT, 8.5) else RUN_OUT
        s.v += (goal - s.v) * math.min(dt * (if s.sprint then 5 else 3.5), 1)
    else
        s.v = math.clamp(s.v + (9.8 * 0.8 * s.slope - drag_of(s)) * dt, 0, 12) -- downhill it goes on for longer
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
            if s.sprint and moving() then -- you sprinted into it: on at that speed, until the game's own run has caught up
                carry = { v = s.v, dx = s.dx, dy = s.dy, at = now() }
            end
            return
        end
        if s.under and s.sprint and moving() then
            Gait.hold(ped)
        end
        if s.heading and (not (s.under and moving()) or now() - s.rise < 0.15) then
            call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, s.heading)
        end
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
    -- The first move covers a slide on the flat to its end (its last pose is held). The looping one only comes when there is
    -- more to go, or you would see a bit of it right before getting up.
    local drag = drag_of(s) - 9.8 * 0.8 * s.slope
    local more = if drag > 0.01 then (s.v - slowest(s)) / drag else 9
    if not s.rise and not s.loop and since > ENTER.s / cfg.rate - 0.2 and more > 0.6 then
        s.loop = true
        play(ped, s, 0.15)
    end
    if not s.step and since > 0.15 and s.went < s.wished * 0.5 then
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

local function sprint_on(ped: string, c: any)
    local age = now() - c.at
    local vx, vy, vz = call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", ped, -1)
    if type(vx) ~= "number" then
        carry = nil
        return
    end
    local v = math.sqrt(vx * vx + vy * vy)
    Gait.hold(ped)
    local goal = c.v * (1 - math.max(age - 0.4, 0) * 0.35) -- lets go bit by bit: no jolt where the game runs slower than that
    if age > 1.2 or not moving() or slide or vise.input.is_down("RMB") or vise.input.pad_is_down("LT") or not able(ped) then
        carry = nil
    elseif v < goal * 0.98 then
        if v > 1 then
            c.dx, c.dy = vx / v, vy / v -- the way you steer
        end
        call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", ped, c.dx * goal, c.dy * goal, math.clamp(vz, -8, 1))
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
    if not cfg.on or not vise.native.handle_valid(ped) then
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
    Focus.calm()
    local pressed = vise.input.just_pressed(cfg.key) or (cfg.pad ~= "off" and vise.input.pad_just_pressed(cfg.pad))
    if not slide and vise.input.just_pressed("LMB") and not armed(ped) then
        Busy.hit = now() -- a punch: the game takes a moment to begin it
    end
    local s = slide
    if s then
        last = nil
        if pressed and cfg.focus and not s.rise then
            Focus.start(ped)
        end
        Focus.step(ped)
        Arms.used = now()
        Arms.look()
        update(ped, s, x, y, z, dt)
        Cross.step(dt, slide)
        Trace.step(ped, "r")
        View.step(slide == s and cfg.zoom > 1.01 and not (s.rise and now() - s.rise > cfg.rise * 0.4))
        return
    end
    View.step(false)
    Cross.step(dt, nil)
    Arms.compare(ped)
    if Arms.thing and now() - (Arms.used or 0) > 2 then
        Arms.drop()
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
    if pressed and now() - ended > 0.4 and best.v > 2 and able(ped) then
        if best.v < cfg.need then
            log_once(string.format("too slow to slide: %.1f m/s", best.v))
        elseif Busy.lets(ped) then
            start(ped, x, y, z)
        end
    end
end)

local function next_of(list: { string }, v: string): string
    return list[(table.find(list, v) or 0) % #list + 1]
end

vise.ui.on_menu(function()
    vise.ui.window("Slide", function()
        vise.ui.text("Run and press " .. cfg.key .. " to slide")
        local any = false
        local function took(k: string, v: any, c: boolean)
            if c then
                cfg[k], any = v, true
            end
        end
        took("on", vise.ui.checkbox("On", cfg.on))
        if vise.ui.button("Key: " .. cfg.key) then
            took("key", next_of(KEYS, cfg.key), true)
        end
        vise.ui.same_line()
        if vise.ui.button("Controller: " .. cfg.pad) then
            took("pad", next_of(PADS, cfg.pad), true)
        end
        if vise.ui.button("Pose downhill: " .. STYLES[cfg.style].name) then
            took("style", cfg.style % #STYLES + 1, true)
        end
        took("length", vise.ui.slider_float("Length (s)", cfg.length, 0.4, 3))
        took("push", vise.ui.slider_float("Speed, 1 = as you ran", cfg.push, 0.8, 2))
        took("rise", vise.ui.slider_float("Getting up (s)", cfg.rise, 0, 2))
        took("aim", vise.ui.checkbox("Aim and shoot during it", cfg.aim))
        if cfg.aim then
            took("arms", vise.ui.checkbox("The gun points at the crosshair", cfg.arms))
        end
        took("zoom", vise.ui.slider_float("Zoom out, 1 = off", cfg.zoom, 1, 1.5))
        took("focus", vise.ui.checkbox("Focus: press " .. cfg.key .. " again in the slide", cfg.focus))
        if cfg.focus then
            took("focus_ends", vise.ui.checkbox("Focus ends with the slide", cfg.focus_ends))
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
            any = true
        end
        if any then
            changed = now()
        end
    end, { x = 870, y = 300, w = 360, h = 420 })
end)

vise.on_unload(function()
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
vise.log("slide 0.31.0 loaded: run and press " .. cfg.key)
