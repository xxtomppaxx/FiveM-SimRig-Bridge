local function num(x) x=tonumber(x) or 0.0; return (x==x and x~=math.huge and x~=-math.huge) and x or 0.0 end
SetNuiFocus(false, false)
local steerMult = 2.45
RegisterNUICallback("steer_cfg", function(d, cb) if d.deg then steerMult = 2.45 * (900.0 / math.max(180.0, tonumber(d.deg))) end cb("ok") end)
local inp = {active=false, steer=0.0, throt=0.0, brake=0.0, clutch=0.0, hb=0.0}
local manualMode, targetGear, origHighGear, lastVeh, uiOpen = true, -1, nil, 0, false
RegisterCommand("ffb", function() uiOpen = not uiOpen; SetNuiFocus(uiOpen, uiOpen); SetNuiFocusKeepInput(uiOpen); SendNUIMessage({type="ui", open=uiOpen}) end, false)
RegisterKeyMapping("ffb", "Avaa SimRig FFB -säädöt", "keyboard", "F10")
RegisterNUICallback("gmode",function(d,cb) manualMode=(d.mode~="auto");cb("ok") end)
RegisterNUICallback("close", function(_, cb) uiOpen = false; SetNuiFocus(false, false); SetNuiFocusKeepInput(false); cb("ok") end)
RegisterCommand("gear_up", function() local v = GetVehiclePedIsIn(PlayerPedId(), false); if v ~= 0 then manualMode = true; targetGear = math.min(origHighGear or GetVehicleHighGear(v), targetGear + 1) end end, false)
RegisterCommand("gear_down", function() local v = GetVehiclePedIsIn(PlayerPedId(), false); if v ~= 0 then manualMode = true; targetGear = math.max(0, targetGear - 1) end end, false)
RegisterCommand("gear_auto", function() manualMode = false; local v = GetVehiclePedIsIn(PlayerPedId(), false); if v ~= 0 and origHighGear then SetVehicleHighGear(v, origHighGear) end end, false)
RegisterCommand("gear_r", function() manualMode = true; targetGear = 0 end, false)
RegisterCommand("gear_n", function() manualMode = true; targetGear = -1 end, false)
for i = 1, 6 do RegisterCommand("gear_" .. i, function() manualMode = true; targetGear = i end, false) end
RegisterNUICallback("input", function(d, cb) inp = d; if d.cmds then for _, c in ipairs(d.cmds) do ExecuteCommand(c) end end; cb("ok") end)
local lastTel, c0, c1, c2, c3 = 0, 0.0, 0.0, 0.0, 0.0
CreateThread(function()
    while true do
        local p = PlayerPedId(); local v = GetVehiclePedIsIn(p, false)
        if v ~= 0 and GetPedInVehicleSeat(v, -1) == p then
            if v ~= lastVeh then lastVeh = v; origHighGear = GetVehicleHighGear(v); manualMode = true; c0,c1,c2,c3 = 0,0,0,0 end
            if not uiOpen then
                DisableControlAction(0, 1, true)
                DisableControlAction(0, 2, true)
                SetGameplayCamRelativeHeading(0.0)
            end
            if inp.active then
                local spd = GetEntitySpeed(v); local fwdSpd = GetEntitySpeedVector(v, true).y
                local fwdSpd = GetEntitySpeedVector(v, true).y
                local hbVal = inp.hb or 0.0
                local speedBoost = 1.0 + math.min(0.65, spd * 0.018)
                local st = math.max(-1.0, math.min(1.0, inp.steer * steerMult * speedBoost))
                if math.abs(st) > 0.003 then
                    local s = math.abs(st)
                    local shaped = s ^ 0.7
                    local padSt = (st > 0 and 1 or -1) * (0.24 + shaped * 0.66)
                    SetControlNormal(0, 59, padSt)
                end
                if inp.throt > 0.02 and inp.brake <= 0.02 then
                    local fwdSpd = GetEntitySpeed(v) * 3.6 -- km/h
                    local throtScale = 1.0
                    local forceScale = 1.0
                    
                    -- Määritetään vaihteen "heräämisnopeus" (km/h)
                    -- 1. vaihde: herää heti (0 km/h)
                    -- 2. vaihde: 20 km/h, 3: 40, 4: 60, 5: 80, 6: 100
                    local gearWakeSpeed = {0, 20, 40, 60, 80, 100}
                    local wakeSpd = gearWakeSpeed[targetGear] or 0
                    
                    if targetGear >= 1 and targetGear <= 6 then
                        if fwdSpd < wakeSpd then
                            -- Auto on "liian hitaassa" vauhdissa tälle vaihteelle -> tukehdutetaan kaasua
                            local deficit = wakeSpd - fwdSpd
                            local scaleFactor = math.max(0.05, 1.0 - (deficit / wakeSpd))
                            throtScale = scaleFactor * 0.3 -- Max 30% kaasusta, jos täysi puute
                            forceScale = scaleFactor * 0.1 -- Max 10% työnnöstä
                        else
                            -- Auto on tarpeeksi kovassa vauhdissa -> täysi kaasu sallitaan
                            throtScale = 1.0
                            forceScale = 1.0
                        end
                    end
                    
                    -- Syötetään skaalattu kaasu pelille
                    SetControlNormal(0, 71, inp.throt * throtScale)
                    
                    -- Syötetään skaalattu ApplyForce
                    if IsVehicleOnAllWheels(v) and not IsEntityInAir(v) and math.abs(GetEntityRoll(v)) < 25.0 and math.abs(GetEntityPitch(v)) < 25.0 and hbVal <= 0.05 and (inp.clutch or 0) < 0.7 and targetGear ~= -1 then
                        local d = (targetGear == 0) and -1.0 or 1.0
                        local steerDamp = math.max(0.25, 1.0 - math.abs(st) * 0.75)
                        ApplyForceToEntityCenterOfMass(v, 1, 0.0, d * inp.throt * 0.28 * steerDamp * forceScale, 0.0, false, true, true, false)
                    end
                end
                if inp.brake > 0.02 then
                    if IsVehicleOnAllWheels(v) and spd > 0.8 then
                        local sv = GetEntitySpeedVector(v, true)
                        local inv = 1.0 / math.max(0.8, spd)
                        ApplyForceToEntityCenterOfMass(v, 1, -sv.x * inv * inp.brake * 0.28, -sv.y * inv * inp.brake * 0.28, 0.0, false, true, true, false)
                    end
                    if manualMode and targetGear ~= 0 and fwdSpd <= 0.8 then
                        SetVehicleHandbrake(v, true)
                    else
                        SetControlNormal(0, 72, math.min(0.78, inp.brake))
                    end
                elseif hbVal <= 0.05 then
                    SetVehicleHandbrake(v, false)
                end
                if hbVal > 0.05 then SetControlNormal(0, 76, hbVal) end
                local clutch = inp.clutch or 0.0
                if manualMode then
                    if targetGear ~= 0 and GetVehicleCurrentGear(v) == 0 then SetVehicleCurrentGear(v, 1) end
                    if targetGear == -1 then
                        SetVehicleClutch(v, 0.0)
                        if inp.throt > 0.05 then SetVehicleCurrentRpm(v, 0.2 + (inp.throt * 0.8)) end
                    elseif targetGear == 0 then
                        if GetVehicleCurrentGear(v) ~= 0 then SetVehicleCurrentGear(v, 0) end
                        if inp.throt > 0.05 and clutch < 0.5 then SetControlNormal(0, 72, inp.throt) end
                    else
                        local caps = {15.0, 26.0, 39.0, 52.0, 65.0, 999.0}
                        SetEntityMaxSpeed(v, caps[targetGear] or 999.0)
                    end
                else
                    SetEntityMaxSpeed(v, 999.0)
                end
                if clutch > 0.1 then
                    SetVehicleClutch(v, math.max(0.0, 1.0 - clutch))
                    if clutch > 0.75 then SetVehicleCurrentRpm(v, 0.2 + (inp.throt * 0.8)) end
                end
            end
            local now = GetGameTimer()
            if now - lastTel >= 16 then
                lastTel = now
                local vel, fwd = GetEntityVelocity(v), GetEntityForwardVector(v)
                local spd = GetEntitySpeed(v)
                local w0,w1,w2,w3 = num(GetVehicleWheelSuspensionCompression(v,0)), num(GetVehicleWheelSuspensionCompression(v,1)), num(GetVehicleWheelSuspensionCompression(v,2)), num(GetVehicleWheelSuspensionCompression(v,3))
                local d0, d1, d2, d3 = (w0 - c0), (w1 - c1), (w2 - c2), (w3 - c3)
                c0, c1, c2, c3 = w0, w1, w2, w3
                local svZ = GetEntitySpeedVector(v, true).z; local roll = GetEntityRoll(v); local dRoll = roll - (prevRoll or roll); prevRoll = roll; local bumpPulse = math.sin(now * 0.35); local fLoad = math.max(-0.5, math.min(0.5, (math.abs(svZ) * 0.45 + (math.abs(d0)+math.abs(d1)+math.abs(d2)+math.abs(d3)) * 12.0) * bumpPulse));
                local fDiff = math.max(-0.5, math.min(0.5, ((d0 - d1) + (d2 - d3)) * 28.0 + dRoll * 0.25));
                local m0, m1, m2, m3 = GetVehicleWheelSurfaceMaterial(v, 0), GetVehicleWheelSurfaceMaterial(v, 1), GetVehicleWheelSurfaceMaterial(v, 2), GetVehicleWheelSurfaceMaterial(v, 3)
                local curb = 0.0
                if m0 == 64 or m0 == 65 or m1 == 64 or m1 == 65 or m2 == 64 or m2 == 65 or m3 == 64 or m3 == 65 then
                    curb = 1.0
                elseif m0 ~= m1 or m2 ~= m3 then
                    local side = (m0 ~= m1) and 1.0 or -1.0
                    curb = 1.0
                end
                local skidF = (num(GetVehicleWheelTractionVectorLength(v, 0)) + num(GetVehicleWheelTractionVectorLength(v, 1))) * 0.5
                local skidR = (num(GetVehicleWheelTractionVectorLength(v, 2)) + num(GetVehicleWheelTractionVectorLength(v, 3))) * 0.5
                local velX, velY, fwdX, fwdY = vel.x, vel.y, fwd.x, fwd.y
                local speedMag = math.sqrt(velX*velX + velY*velY)
                local slip = 0.0
                if speedMag > 1.0 then
                    local dot = math.max(-1.0, math.min(1.0, (fwdX*velX + fwdY*velY) / speedMag))
                    slip = math.acos(dot)
                    if (fwdX*velY - fwdY*velX) < 0 then slip = -slip end
                end
                SendNUIMessage({type="telemetry", active=true, speed=num(spd), lateral=num((velX*fwdY)+(velY*-fwdX)), steer=num(GetVehicleSteeringAngle(v)), rpm=num(GetVehicleCurrentRpm(v)), gear=num(GetVehicleCurrentGear(v)), skidF=num(skidF), skidR=num(skidR), slip=num(slip), fLoad=num(fLoad), fDiff=num(fDiff), curb=num(curb), inAir=IsEntityInAir(v)})
            end
            Wait(0)
        else lastVeh = 0; SendNUIMessage({type="telemetry", active=false}); Wait(250) end
    end
end)
