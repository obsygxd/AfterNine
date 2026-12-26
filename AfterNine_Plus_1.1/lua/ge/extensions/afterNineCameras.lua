local M = {}

-- IDs are part of saved Studio settings. The groups only change how they are presented.
local groups = {
  {id = "motion", label = "Motion", presets = {
    {id = "orbit", label = "Slow Orbit", description = "A continuous lap, low at the nose and higher at the tail."},
    {id = "reveal", label = "Cinematic Reveal", description = "Rise off the front wing and open up to the silhouette."},
    {id = "sideSlider", label = "Side Slider", description = "Follow the beltline, then return low along the doors."},
    {id = "noseDolly", label = "Nose Dolly", description = "Curve past the grille from one headlight to the other."},
    {id = "floorSkim", label = "Floor Skim", description = "Trace the wheels and side skirt just above the floor."},
    {id = "craneDrop", label = "Crane Drop", description = "Descend diagonally from the roof to the front corner."},
    {id = "tailPullback", label = "Tail Pullback", description = "Uncover the rear silhouette from beside the tail lamp."},
    {id = "galleryGlide", label = "Gallery Glide", description = "A smooth architectural orbit with restrained height changes."},
    {id = "roofSweep", label = "Roof Sweep", description = "Float over the glass, roof and rear deck."},
  }},
  {id = "cuts", label = "Edits", presets = {
    {id = "showreel", label = "Showreel", description = "Nine shots. Low tracking, tight details and wide reveals."},
    {id = "details", label = "Detail Pass", description = "Slow close-ups of the lights, rims, glass and bodywork."},
    {id = "fourCorners", label = "Four Corners", description = "Four sweeping arcs, each at a different height."},
    {id = "walkaround", label = "Walkaround", description = "A steady walk with a closer look down each side."},
    {id = "rimStudy", label = "Wheel Study", description = "Front and rear rim close-ups, then a low profile."},
    {id = "glasshouse", label = "Glasshouse", description = "Trace the windshield, mirror, roof and rear glass."},
    {id = "streetLines", label = "Street Lines", description = "Ground-level passes along the bumpers and skirts."},
    {id = "aerial", label = "Aerial Ballet", description = "High diagonals, a roof crossing and a descending arc."},
    {id = "portraits", label = "Cover Story", description = "Five full-car compositions with restrained movement."},
  }},
  {id = "static", label = "Portraits", presets = {
    {id = "longLens", label = "Long Lens Portrait", description = "A calm, compressed three-quarter composition."},
    {id = "fixed", label = "Fixed View", description = "A locked front three-quarter composition."},
    {id = "sideProfile", label = "Side Profile", description = "A long-lens portrait with a slow lateral drift."},
    {id = "headOn", label = "Head-On", description = "A symmetrical front view with a gentle lift."},
    {id = "rearPortrait", label = "Rear Portrait", description = "Follow the rear lines from just off center."},
    {id = "highAngle", label = "High Angle", description = "An elevated arc over the front shoulder."},
    {id = "topDown", label = "Top Down", description = "A bird's-eye view with a slow diagonal glide."},
    {id = "lowFront", label = "Low Front", description = "A ground-level portrait from the front wheel."},
  }},
}

local valid = {}
for _, group in ipairs(groups) do
  for _, preset in ipairs(group.presets) do valid[preset.id] = group.id end
end

function M.getGroups() return groups end
function M.normalize(id) return valid[id] and id or "orbit" end

local min, max, abs = math.min, math.max, math.abs
local sin, cos, tan, rad, deg = math.sin, math.cos, math.tan, math.rad, math.deg
local tau = 2 * math.pi
local up = vec3(0, 0, 1)
local function limit(x, low, high) return max(low, min(x, high)) end

-- Read the hubs once. Some custom cars have no wheel data, or name their axles
-- differently. Project actual node positions onto the level showroom axes.
local function measureHubs(car, rig)
  local base = car:getPosition() - rig.origin
  local front, rear
  for index = 0, car:getWheelCount() - 1 do
    local nodes = car:getWheelAxisNodes(index)
    if nodes and nodes[1] then
      local a = car:getNodePosition(nodes[1])
      local b = nodes[2] and car:getNodePosition(nodes[2]) or a
      if a and b then
        local hub = base + (a + b) * .5
        local x, y, z = hub:dot(rig.front), abs(hub:dot(rig.side)), hub.z
        if abs(x) < rig.l and y > .25 * rig.w and y < 1.15 * rig.w and z > .095 and z < rig.h * .57 then
          local wheel = vec3(x, limit(y + .095, .72 * rig.w, rig.w), z)
          if x > .14 * rig.l and (not front or x > front.x) then front = wheel end
          if x < -.14 * rig.l and (not rear or x < rear.x) then rear = wheel end
        end
      end
    end
  end
  return front, rear
end

local function makeRig(car, studio)
  local id = car:getID()
  local center = vec3(be:getObjectOOBBCenterXYZ(id))
  local extents = vec3(be:getObjectOOBBHalfExtentsXYZ(id))
  local front = vec3(car:getDirectionVector())
  front.z = 0
  if front:squaredLength() < .001 then front = vec3(0, 1, 0) end
  front:normalize()
  local l = max(1.0, extents.x, extents.y)
  local w = max(.45, min(extents.x, extents.y))
  local h = max(.75, extents.z * 2)
  local ground = h * .5
  local hit = castRayStatic(center, -up, ground + .5)
  if hit > ground - .16 and hit < ground + .45 then ground = hit end
  local vm = GFXDevice and GFXDevice.getVideoMode and GFXDevice.getVideoMode()
  local aspect = vm and vm.width and vm.height and vm.height > 0 and vm.width / vm.height or 16 / 9
  local rig = {
    center = center, origin = center - up * ground, front = front, side = front:cross(up),
    l = l, w = w, h = h, ground = ground, aspect = limit(aspect, 1.1, 3.6), studio = studio,
  }
  local ok, a, b = pcall(measureHubs, car, rig)
  local z = limit(.22 * h, .24, .60)
  rig.a = ok and a or vec3(.59 * l, .93 * w, z)
  rig.b = ok and b or vec3(-.60 * l, .93 * w, z)
  return rig
end

-- A frame describes both ends of a line of sight. A rail is a periodic cubic
-- B-spline. A take is an open Bezier with a fixed lens and a separate aim curve.
local function rail(seconds, lens, keys, wide, overhead)
  return {duration = seconds, lens = lens, keys = keys, rail = true, wide = wide, overhead = overhead}
end

-- Ramp changes travel speed, never the focal length. Every cut is masked,
-- including the last shot returning to the first.
local function take(seconds, lens, ramp, dip, a, b, c, wide, overhead)
  return {duration = seconds, lens = lens, keys = {a, b, c}, ramp = ramp, dip = dip, wide = wide, overhead = overhead}
end

local function choreography(r, mode)
  local l, w, h, a, b = r.l, r.w, r.h, r.a, r.b
  local s = max(l / 2.22, w / 1.05, h / 1.95, .76)
  local d = limit((a.z + b.z) / .66, .83, 1.55)
  local function at(x, y, z) return vec3(l * x, w * y, h * z) end
  local function key(x, y, z, focus, bias)
    return {eye = vec3(x, y, max(.18, z)), target = focus, bias = bias or .12}
  end
  -- Angles are measured from the nose. Wide distances scale with the whole
  -- vehicle, while close-ups use a physical stand-off from the panel or rim.
  local function arc(angle, radius, height, focus, bias)
    local t = rad(angle)
    local distance = radius * s + (r.studio and .18 or 0)
    return key(distance * cos(t), distance * sin(t), height, focus or at(0, 0, .48), bias)
  end
  local nose, tail = at(.96, 0, .39), at(-.97, 0, .46)
  local lamp, brake = at(.91, .68, .44), at(-.92, .68, .54)
  local glass, mirror = at(.22, .37, .76), at(.24, .91, .68)
  local hood, roof, deck = at(.65, 0, .54), at(-.08, 0, .94), at(-.70, 0, .63)
  local shoulder, belt = at(.46, .74, .52), at(-.32, .88, .53)
  local front, back = at(.11, .03, .46), at(-.11, .03, .47)
  -- Keep the mezzanine and both bays in frame behind the vehicle.
  local function workshop(angle, radius, elevation)
    return arc(angle, radius, elevation, vec3(.02, 0, max(1.48, .98*h)), .073)
  end
  local function wheel(hub, along, distance, height, bias)
    return key(hub.x + along * d, w + distance * d, hub.z + height * d, hub, bias)
  end

  if mode == "orbit" then
    local lap = {}
    for i = 0, 15 do
      local angle = 33 + i * 22.5
      local t = rad(angle)
      local height = h * (.70 - .18 * cos(t) + .08 * sin(2*t))
      local target = at(.115 * cos(t), .10 * sin(t), .48 - .025 * cos(t))
      if r.tiber then
        -- Rise along the inland half of the orbit to see over the riverbank.
        local river = .5 + .5 * sin(t + .14)
        height = max(.83, .67*h) + (.89 - .05*cos(2*t))*river
        target = at(.07*cos(t), .05*sin(t), .49 + .19*river)
        target.z = max(target.z, .63 + .37*river)
      end
      lap[#lap+1] = arc(angle, 6.25 - .45 * cos(2*t), height, target, .115)
    end
    return {rail(84, 37, lap, true)}
  elseif mode == "galleryGlide" then
    local lap = {}
    for i=0,15 do
      local angle=28+i*22.5
      local t=rad(angle)
      lap[#lap+1]=arc(angle,7.3-.22*cos(2*t),max(.70,h*(.78+.12*sin(t))),at(0,0,.53),.08)
    end
    return {rail(104,34,lap,true)}
  elseif mode == "reveal" then
    return {rail(41, 36, {
      key(l + 1.32*d, w + .83*d, .32*h, lamp),
      arc(26, 4.80, .73*h, shoulder), arc(40, 6.40, 1.32*h, front),
      arc(62, 7.30, 1.55*h, at(.04, .02, .50)), arc(81, 7.20, .92*h),
      arc(75, 6.25, .48*h, front), arc(57, 5.15, .30*h, shoulder),
      key(l + .45*d, w + 2.05*d, .23*h, at(.72, .79, .29)),
    })}
  elseif mode == "sideSlider" then
    return {rail(33, 33, {
      key(a.x+.65*d,w+2.55*d,.57*h,shoulder), key(a.x,w+2.18*d,.77*h,mirror),
      key(.05*l,w+2.17*d,.81*h,at(.04,.84,.64)), key(b.x,w+2.48*d,.68*h,belt),
      key(b.x-.72*d,w+2.90*d,.46*h,at(-.68,.78,.42)),
      key(b.x,w+3.06*d,.24*h,b), key(0,w+3.40*d,.28*h,at(0,.82,.33)),
      key(a.x,w+3.05*d,.30*h,a),
    })}
  elseif mode == "noseDolly" then
    return {rail(29, 34, {
      key(l+1.85*d,1.94*w,.40*h,lamp), key(l+1.56*d,.90*w,.46*h,at(.95,.47,.42)),
      key(l+1.52*d,0,.39*h,nose), key(l+1.75*d,-1.12*w,.32*h,at(.94,-.55,.37)),
      key(l+2.48*d,-2.14*w,.39*h,at(.84,-.53,.39)), key(l+3.35*d,-1.55*w,.67*h,at(.62,-.22,.47)),
      key(l+3.70*d,.04*w,.83*h,at(.56,0,.48)), key(l+3.12*d,1.69*w,.68*h,at(.72,.40,.44)),
    })}
  elseif mode == "floorSkim" then
    return {rail(26, 35, {
      wheel(a,.58,1.50,-.13), wheel(a,-.08,1.21,-.10),
      key(.02*l,w+1.35*d,.18,at(.02,.90,.19)), wheel(b,.08,1.41,-.14),
      wheel(b,-.78,1.72,-.09), key(b.x,w+2.32*d,.27*h,at(-.41,.84,.28)),
      key(0,w+2.68*d,.24*h,at(0,.84,.25)), key(a.x,w+2.23*d,.19,at(.41,.84,.21)),
    })}
  elseif mode == "craneDrop" then
    return {rail(36, 39, {
      arc(-61, 4.72, h+2.85*s, at(.08,-.12,.60)), arc(-44, 5.16, h+2.40*s, glass),
      arc(-30, 5.54, h+.60*s, hood), arc(-24, 5.21, .46*h, at(.72,-.25,.36)),
      arc(-36, 4.95, .18, at(.48,-.38,.36)), arc(-52, 5.82, .35*h, front),
      arc(-68, 6.54, 1.05*h), arc(-72, 5.90, h+1.89*s, at(0,-.08,.56)),
    })}
  elseif mode == "tailPullback" then
    return {rail(39, 36, {
      key(-l-1.42*d,w+.95*d,.48*h,brake), arc(147, 4.53, .78*h, at(-.77,.41,.53)),
      arc(137, 6.05, 1.02*h, at(-.42,.22,.52)), arc(118, 7.14, 1.07*h, back),
      arc(128, 7.20, .60*h, back), arc(151, 6.32, .31*h, at(-.27,.05,.41)),
      arc(172, 5.24, .29*h, at(-.63,0,.40)), key(-l-1.66*d,.42*w,.43*h,tail),
    })}
  elseif mode == "roofSweep" then
    return {rail(32, 38, {
      key(1.29*l,1.12*w,h+1.64*s,hood), key(.57*l,.75*w,h+1.84*s,glass),
      key(-.27*l,.44*w,h+2.09*s,roof), key(-1.04*l,.69*w,h+2.20*s,deck),
      key(-1.20*l,1.44*w,h+2.76*s,deck), key(-.52*l,1.94*w,h+3.16*s,at(-.21,0,.76)),
      key(.32*l,2.13*w,h+3.04*s,at(.16,0,.69)), key(1.11*l,1.83*w,h+2.58*s,hood),
    }, false, true)}
  end
  -- One slider move with a soft return at the loop point. The camera and the
  -- focus travel together. Extra knots at the hubs let each rim fill the frame
  -- without a punch-in, a hold or a change of lens.
  if mode == "details" then
    local keys = {
      key(l+1.66*d,-.28*w,.44*h,at(.96,-.24,.41)),
      key(l+1.58*d,.34*w,.43*h,at(.96,.22,.41)),
      key(l+1.48*d,1.12*w,.46*h,at(.94,.59,.44)),
      key(l+1.19*d,w+.82*d,.47*h,lamp),
      key(l+.65*d,w+1.29*d,.40*h,at(.84,.80,.39)),
      key(l-.08*d,w+1.45*d,.31*h,at(.74,.87,.31)),
      wheel(a,.27,1.39,.04), wheel(a,-.08,1.33,-.02), wheel(a,-.41,1.40,.17),
      key(.31*l,w+1.49*d,.62*h,at(.32,.85,.58)),
      key(.19*l,w+1.45*d,.81*h,mirror),
      key(-.03*l,w+1.50*d,.75*h,at(.02,.85,.62)),
      key(-.27*l,w+1.62*d,.48*h,at(-.26,.86,.43)),
      wheel(b,.35,1.47,.11), wheel(b,.01,1.35,.01), wheel(b,-.32,1.40,.08),
      key(-l+.12*d,w+1.51*d,.38*h,at(-.76,.86,.42)),
      key(-l-.59*d,w+1.39*d,.50*h,at(-.84,.81,.50)),
      key(-l-1.11*d,w+.96*d,.59*h,brake),
      key(-l-1.48*d,w+.38*d,.56*h,at(-.93,.61,.54)),
      key(-l-1.62*d,.55*w,.50*h,at(-.96,.29,.49)),
      key(-l-1.59*d,-.10*w,.45*h,tail),
      key(-l-1.61*d,-.68*w,.43*h,at(-.96,-.52,.46)),
    }
    return {{duration = 52, lens = 31, keys = keys, sweep = true, dip = .32}}
  elseif mode == "fourCorners" then
    return {
      take(7.5, 37, .22, nil, arc(17,5.74,.32*h,front), arc(35,6.42,.42*h,front), arc(55,6.56,.69*h,front), true),
      take(8.0, 38, .20, .21, arc(115,6.85,.86*h,back), arc(135,6.58,1.21*h,back), arc(152,6.34,1.37*h,back), true),
      take(7.7, 36, .24, nil, arc(203,6.30,1.15*h,back), arc(224,6.93,.77*h,back), arc(242,6.69,.44*h,back), true),
      take(7.2, 38, .25, .26, arc(300,6.78,.53*h,front), arc(321,6.27,.20,front), arc(341,5.94,.39*h,front), true),
    }
  elseif mode == "walkaround" then
    local eye = limit(h*.42+.82, 1.28, 1.68)
    return {
      take(8.7, 40, .12, nil,
        arc(6,5.24,eye,at(.47,0,.46)), arc(31,5.96,eye+.06,front), arc(59,5.31,eye-.06,shoulder)),
      take(9.4, 37, .16, .21,
        key(a.x+.58*d,w+2.35*d,eye-.05,shoulder), key(0,w+2.58*d,eye-.14,at(0,.61,.48)),
        key(b.x-.63*d,w+2.48*d,eye-.07,at(-.51,.63,.49))),
      take(10.2, 39, .14, .21,
        arc(139,5.45,eye-.06,at(-.60,.31,.47)), arc(175,5.80,eye+.05,at(-.55,0,.43)),
        arc(209,5.44,eye-.09,at(-.49,-.41,.49))),
      take(10.6, 38, .15, .26,
        arc(241,5.68,eye-.10,at(-.44,-.48,.46)), arc(273,5.34,eye,at(0,-.50,.50)),
        arc(303,5.77,eye+.03,at(.32,-.34,.49))),
    }
  elseif mode == "rimStudy" then
    return {
      take(5.2, 30, .12, nil, wheel(a,.62,1.58,-.09), wheel(a,.15,1.34,.01), wheel(a,-.42,1.44,.14)),
      take(5.6, 32, .15, nil, key(a.x,w+1.93*d,.58*h,shoulder), wheel(a,-.48,1.97,.23), wheel(a,-.78,1.71,-.09)),
      take(5.5, 29, .12, nil, wheel(b,.48,1.43,.15), wheel(b,.08,1.34,.02), wheel(b,-.43,1.48,-.10)),
      take(7, 33, .10, nil, arc(102,7.44,.29,back), arc(90,7.78,.37), arc(78,7.55,.47,front),true),
    }
  elseif mode == "glasshouse" then
    return {
      take(6, 31, .12, nil, key(l+.85*d,-.8*w,h+.26*d,at(.26,-.37,.75)), key(l+.65*d,0,h+.5*d,at(.29,0,.79)), key(l+.53*d,.92*w,h+.4*d,glass)),
      take(5, 28, .10, nil, key(.52*l,w+1.40*d,.66*h,mirror),key(.30*l,w+1.25*d,.75*h,mirror),key(.12*l,w+1.43*d,.85*h,at(.21,.85,.70))),
      take(6.6, 35, .15, nil, key(.58*l,w,h+1.8*s,glass),key(0,.82*w,h+2.04*s,roof),key(-.50*l,w,h+2.16*s,at(-.38,0,.77)),false,true),
      take(6, 32, .12, nil, key(-l-1.23*d,1.55*w,h+.54*s,deck),key(-l-1.35*d,.52*w,h+.69*s,at(-.58,.16,.71)),key(-l-1.49*d,-.56*w,h+.57*s,at(-.54,-.27,.73))),
    }
  elseif mode == "streetLines" then
    return {
      take(5.7,34,.18,nil,key(l+1.86*d,-1.34*w,.22,at(.95,-.57,.28)),key(l+1.64*d,0,.18,at(.96,0,.23)),key(l+1.88*d,1.28*w,.27,at(.95,.58,.29))),
      take(7,36,.14,nil,wheel(a,.12,1.87,-.09),key(0,w+1.84*d,.18,at(0,.84,.18)),wheel(b,-.12,1.91,-.08)),
      take(6,35,.14,nil,key(-l-1.85*d,1.2*w,.28,at(-.88,.55,.31)),key(-l-1.94*d,0,.21,at(-.94,0,.23)),key(-l-1.96*d,-1.16*w,.31,at(-.9,-.51,.31))),
      take(7.4,38,.12,nil,arc(-67,6.52,.23,front),arc(-48,6.68,.19,front),arc(-30,6.02,.36*h,front),true),
    }
  elseif mode == "aerial" then
    return {
      take(7.4,39,.14,nil,arc(33,5.75,h+1.30*s,front),arc(48,5.15,h+2.61*s,front),arc(65,4.90,h+3.54*s,front),true),
      take(7.6,40,.16,nil,key(.56*l,.88*w,h+4.90*s,at(.31,0,.61)),key(0,.56*w,h+5.33*s,at(0,0,.61)),key(-.58*l,.83*w,h+4.89*s,at(-.3,0,.61)),true,true),
      take(6.6,35,.12,nil,key(-1.3*l,1.3*w,h+1.70*s,deck),key(-.87*l,1.93*w,h+2.10*s,at(-.61,.14,.64)),key(-.39*l,2.1*w,h+2.26*s,roof),false,true),
      take(8,39,.18,nil,arc(-117,5.25,h+2.53*s,back),arc(-138,6.19,h+1.12*s,back),arc(-155,6.03,.54*h,back),true),
    }
  elseif mode == "portraits" then
    local shots = {}
    for _, plan in ipairs({{0,.50,front},{48,.83,front},{90,.47,at(0,0,.47)},{146,.94,back},{188,.52,back}}) do
      local angle, z, focus = unpack(plan)
      shots[#shots+1] = take(6.5,32,.08,nil,arc(angle-5,7.18,(z-.07)*h,focus),
        arc(angle,7.04,z*h,focus),arc(angle+5,7.10,(z+.07)*h,focus),true)
    end
    return shots
  elseif mode == "showreel" then
    local opening
    if r.tiber then
      local river = vec3(.04, 0, max(1.03, .72*h))
      opening = take(4.5, 33, .28, nil, arc(30,6.65,max(1.86,1.08*h),river,.095),
        arc(39,6.46,max(1.69,.99*h),river,.095), arc(49,6.50,max(1.37,.9*h),river,.095), true)
    elseif r.officina then
      opening = take(4.5, 41, .32, nil, workshop(33,5.91,.83*h), workshop(42,5.60,.71*h), workshop(49,5.77,.68*h), true)
    else
      opening = take(4.5, 37, .32, nil, arc(25,6.02,.37*h,front), arc(38,6.58,.47*h,front), arc(51,6.51,.66*h,front), true)
    end
    return {
      opening,
      take(2.9, 28, .38, nil,
        key(l+1.54*d,w+.44*d,.51*h,at(.94,.53,.45),.14),
        key(l+1.35*d,w+.78*d,.45*h,lamp,.14),
        key(l+1.06*d,w+1.01*d,.39*h,at(.86,.78,.42),.14)),
      take(3.0, 29, .36, nil, wheel(a,.36,1.34,.08,.14), wheel(a,.06,1.20,0,.14), wheel(a,-.25,1.28,-.07,.14)),
      take(4.1, 34, .29, .19,
        key(.47*l,w+2.11*d,.25*h,at(.38,.85,.25)),
        key(-.02*l,w+2.26*d,.33*h,at(-.04,.85,.34)),
        key(-.52*l,w+2.36*d,.48*h,at(-.49,.81,.46))),
      take(3.9, 36, .30, .20,
        key(.62*l,1.14*w,h+1.86*s,glass), key(.12*l,.83*w,h+2.07*s,roof),
        key(-.53*l,.88*w,h+2.27*s,at(-.36,0,.83)), false, true),
      take(3.0, 30, .32, nil, wheel(b,.35,1.35,-.06,.14), wheel(b,.07,1.26,.04,.14), wheel(b,-.22,1.29,.15,.14)),
      take(3.1, 29, .34, nil,
        key(-l-1.06*d,w+1.12*d,.52*h,at(-.87,.76,.53),.14),
        key(-l-1.37*d,w+.95*d,.56*h,brake,.14),
        key(-l-1.61*d,w+.59*d,.62*h,at(-.93,.57,.53),.14)),
      take(4.6, 36, .28, .22, arc(137,6.36,.98*h,back), arc(150,6.71,.78*h,back), arc(164,6.09,.53*h,back), true),
      take(5.0, 38, .24, .27, arc(-52,6.73,.65*h,front), arc(-38,6.73,.28*h,front), arc(-24,5.97,.28,front), true),
    }
  end

  -- Portraits have their own restrained camera moves. Fixed View remains a
  -- genuine tripod option, including when returning from another menu.
  if mode == "longLens" then
    return {rail(38,28,{
      arc(34,8.35,.76*h,at(0,0,.51),.07), arc(40,8.45,.82*h,at(0,0,.51),.07),
      arc(46,8.35,.76*h,at(0,0,.51),.07), arc(40,8.25,.70*h,at(0,0,.51),.07),
    },true)}
  elseif mode == "sideProfile" then
    return {rail(25, 30, {
      arc(84,7.90,.57*h,at(.04,0,.47)), arc(90,7.94,.68*h), arc(96,7.89,.52*h,at(-.04,0,.47)), arc(90,7.81,.39*h),
    }, true)}
  elseif mode == "headOn" then
    return {rail(23, 31, {
      arc(0,6.31,.26*h,at(.24,0,.42)), arc(1.7,6.43,.54*h,at(.22,0,.46)),
      arc(0,6.29,.91*h,at(.28,0,.49)), arc(-1.7,6.17,.54*h,at(.29,0,.46)),
    }, true)}
  elseif mode == "rearPortrait" then
    return {rail(26, 32, {
      arc(169,6.67,.66*h,back), arc(180,6.61,.53*h,back), arc(191,6.53,.61*h,back), arc(180,6.58,.83*h,back),
    }, true)}
  elseif mode == "highAngle" then
    local shoulderLine = at(.19, .23, .34)
    return {rail(32, 38, {
      arc(34,5.32,h+2.70*s,shoulderLine), arc(48,5.62,h+3.03*s,shoulderLine),
      arc(66,5.73,h+2.57*s,shoulderLine), arc(48,5.52,h+2.03*s,shoulderLine),
    }, true)}
  elseif mode == "topDown" then
    return {rail(29, 42, {
      key(.19*l,.80*w,h+5.25*s,at(.10,0,.61)), key(.04*l,.41*w,h+5.32*s,at(.01,0,.61)),
      key(-.18*l,.64*w,h+5.26*s,at(-.08,0,.61)), key(-.01*l,1.00*w,h+5.18*s,at(0,0,.61)),
    }, true, true)}
  elseif mode == "lowFront" then
    return {rail(28, 37, {
      arc(-56,6.38,.22,front), arc(-44,6.50,.35*h,front), arc(-33,6.16,.27,front), arc(-44,6.11,.18,front),
    }, true)}
  end
  if r.tiber then return {rail(0, 33, {arc(39,6.48,max(1.64,.98*h),vec3(.04,0,max(1.02,.72*h)),.095)}, true)} end
  if r.officina then return {rail(0, 41, {workshop(41,5.78,.74*h)}, true)} end
  return {rail(0, 35, {arc(39,6.55,.72*h,front)}, true)}
end

local function evaluate(shot, u)
  if shot.director then
    -- Interpolate in polar coordinates so opposite points never cut through the cabin.
    local a, b, r = shot.a, shot.b, shot.rig
    local t = u*u*(3-2*u)
    local angle = rad(a.angle + shot.arc*t)
    local radius = (a.distance + (b.distance-a.distance)*t)*.01*(r.l+r.w)
    local z = (a.height+(b.height-a.height)*t)*.01
    local pos = r.origin + (r.front*cos(angle)+r.side*sin(angle))*radius + up*z
    local target = r.origin + up*((a.aim+(b.aim-a.aim)*t)*.01*r.h)
    local delta = pos-r.center
    local scale = min(1, shot.limit or 1)
    return r.center + delta*scale, target, .07
  end
  local k, n = shot.keys, #shot.keys
  if n == 1 then return k[1].eye, k[1].target, k[1].bias end
  if shot.rail or shot.sweep then
    -- Cyclic support gives identical position, velocity and acceleration at
    -- the loop seam. Open sweeps use only the interior spans of the spline.
    local v = shot.rail and u * n or 1 + u * (n - 3)
    local i = math.floor(v)
    local t = v - i
    local a, b, c, d = k[(i-1)%n+1], k[i%n+1], k[(i+1)%n+1], k[(i+2)%n+1]
    local w0 = (1-t)^3 / 6
    local w1 = (4-6*t*t+3*t*t*t) / 6
    local w3 = t*t*t / 6
    local w2 = 1 - w0 - w1 - w3
    return a.eye*w0 + b.eye*w1 + c.eye*w2 + d.eye*w3,
      a.target*w0 + b.target*w1 + c.target*w2 + d.target*w3,
      a.bias*w0 + b.bias*w1 + c.bias*w2 + d.bias*w3
  end
  local t = u + shot.ramp * sin(tau * u) / tau
  local a, b, c = (1-t)^2, 2*t*(1-t), t*t
  return k[1].eye*a + k[2].eye*b + k[3].eye*c,
    k[1].target*a + k[2].target*b + k[3].target*c,
    k[1].bias*a + k[2].bias*b + k[3].bias*c
end

local function world(r, p)
  return r.origin + r.front * p.x + r.side * p.y + up * p.z
end

-- Clear space inside each gallery, relative to the level origin. The floor
-- and the turntable still use real collision geometry for low passes.
local cameraBounds = {
  tiber = {x = 13.5, y = 6.52, ceiling = 9.5},
  officina = {x = 6.46, y = 7.72, ceiling = 7.05},
}
local function cameraRayDistance(r, ray, length)
  local hit = castRayStatic(r.center, ray, length)
  local bounds = r.cameraBounds
  if not bounds then return hit end
  local p = r.center
  if abs(ray.x) > 1e-6 then hit = min(hit, ((ray.x > 0 and bounds.x or -bounds.x) - p.x) / ray.x) end
  if abs(ray.y) > 1e-6 then hit = min(hit, ((ray.y > 0 and bounds.y or -bounds.y) - p.y) / ray.y) end
  if ray.z > 1e-6 then hit = min(hit, (bounds.ceiling - p.z) / ray.z) end
  -- Cut across the stair landing in the north-east corner.
  if r.officina and ray.x + ray.y > 1e-6 then hit = min(hit, (9.62 - p.x - p.y) / (ray.x + ray.y)) end
  return max(0, hit)
end

local function clearance(r, delta)
  local dist = delta:length()
  if dist < .1 then return 0 end
  local hit = cameraRayDistance(r, delta / dist, dist + .32)
  return limit((hit - .32) / dist, 0, 1)
end

local function outside(r, delta)
  return abs(delta:dot(r.front)) > r.l + .32 or abs(delta:dot(r.side)) > r.w + .32
    or delta.z > r.h - r.ground + .36
end

local function view(shot, pos, target, bias, vertical)
  local line = (target - pos):normalized()
  local right = line:cross(shot.sky):normalized()
  -- Reserve the left of the frame for the menu. At steep angles use the
  -- vehicle's transverse axis instead of letting the horizon flip at zenith.
  local offset = min(.245, 2 * shot.halfWidth * bias)
  local sky = shot.overhead and right:cross(line) or up
  return (line - right * offset + sky * vertical):normalized(), sky
end

-- Fit one lens to the entire wide shot. Never breathe the FOV in response to
-- passing a wheel, a wall, or a changing angle of the vehicle.
local function fitWide(r, shot, samples)
  local corners = {}
  for _, x in ipairs({-1, 1}) do
    for _, y in ipairs({-1, 1}) do
      for _, z in ipairs({.035, .63, .99}) do
        local roof = z > .7
        corners[#corners+1] = world(r, vec3(x*r.l*(roof and .68 or 1), y*r.w*(roof and .88 or 1), z*r.h))
      end
    end
  end
  local half = tan(rad(shot.lens) * .5)
  for _ = 1, 4 do
    local needed = half
    shot.halfWidth = half * r.aspect
    for i = 0, samples do
      local pos, target, bias = evaluate(shot, i / samples)
      local dir, sky = view(shot, pos, target, bias, 0)
      local right = dir:cross(sky):normalized()
      local top = right:cross(dir)
      for _, corner in ipairs(corners) do
        local v = corner - pos
        local depth = max(.1, v:dot(dir))
        local x = v:dot(right)
        local edge = x > 0 and .91 or .78
        needed = max(needed, abs(v:dot(top)) / (.79*depth), abs(x) / (r.aspect * edge*depth))
      end
    end
    if needed <= half + .0005 then break end
    half = needed
  end
  shot.lens = min(68, deg(2 * math.atan(half)))
end

local function prepare(r, shot)
  shot.sky = shot.overhead and -r.side or up
  local stretch = shot.wide and limit(1.70/r.aspect, 1, 1.30) or 1
  for _, k in ipairs(shot.keys) do
    if shot.wide and not shot.overhead then
      -- At a three-quarter angle the near end projects larger than the far
      -- end. Leave it space instead of widening the lens for the whole lap.
      local x, y = k.eye.x, k.eye.y
      k.bias = k.bias - .016 * (1 + 2*x*y / max(.01, x*x+y*y))
    end
    k.eye = r.center + (world(r,k.eye) - r.center) * stretch
    if k.eye.z < r.origin.z + .18 then k.eye.z = r.origin.z + .18 end
    k.target = world(r, k.target)
  end

  -- Check the curved trajectory, not just its control points. If a ceiling
  -- or wall is close, bring the WHOLE take in rather than snapping one frame.
  local samples = #shot.keys == 1 and 1 or ((shot.rail or shot.sweep) and #shot.keys * 6 or 16)
  local scale = 1
  for i = 0, samples do
    local pos = evaluate(shot, i / samples)
    scale = min(scale, clearance(r, pos - r.center))
  end
  if scale < .35 then return false end
  if scale < 1 then
    for _, k in ipairs(shot.keys) do k.eye = r.center + (k.eye - r.center) * scale end
  end
  for i = 0, samples do
    local pos, target = evaluate(shot, i / samples)
    if not outside(r, pos - r.center) or (target - pos):squaredLength() < .36 then return false end
  end
  if shot.wide then
    fitWide(r, shot, min(32, samples))
  else
    shot.lens = min(59, deg(2*math.atan(tan(rad(shot.lens)*.5) * limit(1.64/r.aspect,1,1.22)/scale)))
  end
  shot.halfWidth = tan(rad(shot.lens) * .5) * r.aspect
  return true
end

local function overview(r)
  -- Find the clearest line of sight when a very large mod fills the room.
  local radius = max(3.2*r.l, 5*r.w, 2.8*r.h)
  local best, score = nil, -math.huge
  for i = 0, 15 do
    local angle = (i+1.5) * tau/16
    local x, y = cos(angle), sin(angle)
    local ray = (r.front*x + r.side*y + up*.11):normalized()
    local free = min(radius, cameraRayDistance(r, ray, radius+.32) - .32)
    local exit = min(r.l / max(abs(x),.001), r.w / max(abs(y),.001)) / ray:dot(r.front*x+r.side*y)
    if free - exit > score then
      best, score = ray * max(exit+.34,free), free - exit
    end
  end
  local shot = rail(0,42,{{eye = r.center+best, target = r.center, bias = .08}},true)
  shot.sky = up
  fitWide(r,shot,1)
  shot.halfWidth = tan(rad(shot.lens)*.5) * r.aspect
  return shot
end

local function directorPath(r, points, lens)
  local path = {shots={}, duration=0, rig=r}
  local scale = 1
  for i,a in ipairs(points) do
    local b = points[i%#points+1]
    local arc = (b.angle-a.angle+180)%360-180
    if arc == -180 and b.angle>a.angle then arc=180 end
    local shot = {director=true, rig=r, a=a, b=b, arc=arc, lens=lens,
      duration=#points==1 and 0 or a.seconds, start=path.duration, sky=up,
      halfWidth=tan(rad(lens)*.5)*r.aspect}
    path.shots[i]=shot
    path.duration=path.duration+shot.duration
    for j=0,32 do
      local pos=evaluate(shot,j/32)
      scale=min(scale,clearance(r,pos-r.center))
    end
  end
  for _,shot in ipairs(path.shots) do
    shot.limit=scale
    for j=0,32 do
      local pos,target=evaluate(shot,j/32)
      if not outside(r,pos-r.center) or (target-pos):squaredLength()<.36 then return nil end
    end
  end
  return path
end

function M.buildPath(car, mode, studio, settings, locationId)
  local rig = makeRig(car, studio)
  rig.cameraBounds = cameraBounds[locationId]
  rig.officina = locationId == "officina"
  rig.tiber = locationId == "tiber"
  settings = settings or {}
  if mode=="director" and settings.director and #settings.director>0 then
    local custom=directorPath(rig, settings.director, settings.directorLens or 34)
    if custom then return custom end
    mode="orbit"
  end
  local path = {shots = {}, duration = 0, rig = rig}
  local edits = choreography(rig, M.normalize(mode))
  for _, shot in ipairs(edits) do
    if valid[mode] == "cuts" then
      shot.duration = shot.duration * 100 / limit(tonumber(settings.editSpeed) or 80, 50, 100)
      shot.dip = .44 + (shot.dip or .12) * .5

    end
    if prepare(rig, shot) then
      shot.start = path.duration
      path.duration = path.duration + shot.duration
      path.shots[#path.shots+1] = shot
    end
  end
  if #path.shots == 0 then
    path.shots[1] = overview(rig)
    path.shots[1].start = 0
  elseif #path.shots < #edits then
    -- If a take is missing the original match cuts no longer line up.
    for _, shot in ipairs(path.shots) do shot.dip = .56 end
  end
  return path
end

-- Project the parked car onto the actual viewing axis. The lens may aim
-- at a headlamp or a rim while the other end is several metres farther away.
-- Round the absolute value near zero to smooth the focus during side passes.
local function projectedExtent(dot, halfSize)
  return halfSize * math.sqrt(dot * dot + .0004)
end

function M.focusLimit(path, eye, direction)
  local r = path.rig
  local back = (r.center - eye):dot(direction)
    + projectedExtent(direction:dot(r.front), r.l)
    + projectedExtent(direction:dot(r.side), r.w)
    + projectedExtent(direction.z, .5 * r.h)
  return max(.3, back + .14)
end

function M.sample(path, elapsed, horizontal, vertical)
  local t = path.duration > 0 and elapsed % path.duration or 0
  local index = #path.shots
  while index > 1 and t < path.shots[index].start do index = index - 1 end
  local shot = path.shots[index]
  local u = shot.duration > 0 and (t - shot.start) / shot.duration or 0
  local pos, target, bias = evaluate(shot, u)
  local dir, sky = view(shot, pos, target, bias + (horizontal or 0), vertical or 0)
  local yaw = deg(math.atan2(dir.x, dir.y))
  local pitch = deg(math.asin(limit(-dir.z, -1, 1)))
  local roll = 0
  if shot.overhead then
    local right = dir:cross(up):normalized()
    roll = deg(math.atan2(sky:dot(right), sky:dot(right:cross(dir))))
  end
  return pos, yaw, pitch, roll, shot.lens, shot, shot.duration * (1-u), dir, sky, (target-pos):length()
end

-- Older builds without a scripted pose camera can follow the same sampled
-- trajectories through the game's path camera. Keep cuts on separate markers.
function M.nativePath(path)
  local markers, gap = {}, .25
  for _, shot in ipairs(path.shots) do
    local duration = shot.duration > 0 and shot.duration or 1
    local count = max(4, math.ceil(duration * 4))
    gap = shot.rail and duration/count or .01
    for i = 0, shot.rail and count-1 or count do
      local time = shot.start + min(duration-gap, i*duration/count)
      local pos, _, _, _, lens, _, _, dir, sky = M.sample(path, time)
      markers[#markers+1] = {
        time = time, pos = pos, rot = quatFromDir(dir, sky), fov = lens,
        positionSmooth = .5, cut = not shot.rail and i == count,
      }
    end
  end
  return {name = "afterNineStartup", markers = markers, looped = true, loopTime = gap, manualFov = false}
end

return M
