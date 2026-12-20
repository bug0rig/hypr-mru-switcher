-- KDE / driftwm style MRU window switcher:
--   Alt+Tab        cycle forward through the frozen MRU list
--   Alt+Shift+Tab  cycle backward
--   release Alt    commit the highlighted window
--   Alt+Escape     cancel without changing focus
--
-- The overlay only appears after Alt has been held for SHOW_DELAY_MS, so a
-- quick Alt+Tab tap switches silently without flashing the switcher.
--
-- Focus is NOT changed while cycling. The overlay shows the selection and the
-- switch happens once on commit. That avoids workspace-switch flicker while
-- tabbing and keeps the MRU order intact: the committed window moves to the
-- front and the window you came from stays second, so Alt+Tab then toggles
-- straight back (bunny-hopping between any two windows).
--
-- The overlay is a small Quickshell daemon that watches the state file.

local statePath = (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/hypr-switcher.state"
local SHOW_DELAY_MS = 120

local session = {
  active = false,
  shown = false,
  order = {},
  index = 1,
  anchor = nil,
}

local releaseTimer
local showTimer

local function writeState(mode, order, selected)
  local f = io.open(statePath, "w")
  if not f then return end
  if mode == "show" and order and #order > 0 then
    f:write("show\n", table.concat(order, ","), "|", selected or "", "\n")
  else
    f:write("hide\n")
  end
  f:close()
end

-- Clear any stale overlay state left over from a previous config.
writeState("hide")

local function altHeld()
  return hl.is_key_down("Alt_L") == true or hl.is_key_down("Alt_R") == true
end

local function cancelShowTimer()
  if showTimer then
    showTimer:set_enabled(false)
    showTimer = nil
  end
end

local function resetSession()
  session.active = false
  session.shown = false
  session.order = {}
  session.index = 1
  session.anchor = nil
  cancelShowTimer()
  if releaseTimer then releaseTimer:set_enabled(false) end
  writeState("hide")
end

local function collectOrder()
  local wins = {}
  local active = hl.get_active_window()
  local activeAddr = active and active.address or nil
  local activePresent = false

  for _, w in ipairs(hl.get_windows()) do
    if w.address and w.mapped ~= false and w.hidden ~= true then
      wins[#wins + 1] = w
    end
  end

  table.sort(wins, function(a, b)
    local ha = tonumber(a.focus_history_id) or 1e9
    local hb = tonumber(b.focus_history_id) or 1e9
    if ha == hb then return tostring(a.address) < tostring(b.address) end
    return ha < hb
  end)

  local order = {}
  for i, w in ipairs(wins) do
    if w.address == activeAddr then activePresent = true end
    order[i] = w.address
  end

  -- The active window is the anchor; make sure it sits at the head.
  if activePresent and activeAddr and order[1] ~= activeAddr then
    for i = 2, #order do
      if order[i] == activeAddr then
        table.remove(order, i)
        table.insert(order, 1, activeAddr)
        break
      end
    end
  end

  return order, activePresent
end

local function aliveWindow(addr)
  if not addr then return nil end
  for _, w in ipairs(hl.get_windows()) do
    if w.address == addr and w.mapped ~= false and w.hidden ~= true then
      return w
    end
  end
  return nil
end

local function focusAddress(addr)
  local w = aliveWindow(addr)
  if w then hl.dispatch(hl.dsp.focus({ window = w })) end
end

local function resolveSelection()
  local n = #session.order
  if n == 0 then return nil end
  local tries = 0
  while tries < n do
    local addr = session.order[session.index]
    if aliveWindow(addr) then return addr end
    session.index = (session.index % n) + 1
    tries = tries + 1
  end
  return nil
end

local function renderSelection()
  local addr = resolveSelection()
  if not addr then
    resetSession()
    return nil
  end
  writeState("show", session.order, addr)
  return addr
end

local function commit()
  if not session.active then return end
  local selected = resolveSelection()
  local anchor = session.anchor
  resetSession()
  if selected and selected ~= anchor then
    focusAddress(selected)
  end
end

local function cancel()
  if not session.active then return end
  -- Focus never moved, so cancelling is just closing the overlay.
  resetSession()
end

releaseTimer = hl.timer(function()
  if session.active and not altHeld() then
    commit()
  end
end, { timeout = 10, type = "repeat" })
releaseTimer:set_enabled(false)

local function startSession(backward)
  local order, activePresent = collectOrder()
  local n = #order
  if n < 2 then return end

  session.active = true
  session.shown = false
  session.order = order
  session.anchor = activePresent and order[1] or nil
  if activePresent then
    session.index = backward and n or 2
  else
    session.index = backward and n or 1
  end

  releaseTimer:set_enabled(true)

  -- Defer the overlay so a quick tap switches without ever showing it.
  cancelShowTimer()
  showTimer = hl.timer(function()
    showTimer = nil
    if not session.active or session.shown then return end
    if altHeld() then
      session.shown = true
      renderSelection()
    else
      commit()
    end
  end, { timeout = SHOW_DELAY_MS, type = "oneshot" })
  showTimer:set_enabled(true)
end

local function step(delta)
  if not session.active then
    startSession(delta < 0)
    return
  end

  local n = #session.order
  if n == 0 then
    resetSession()
    return
  end

  session.index = ((session.index - 1 + delta) % n) + 1
  if session.shown then
    renderSelection()
  end
end

hl.bind("ALT + Tab", function() step(1) end, {
  repeating = true,
  description = "Switch windows (most recently used)",
})

hl.bind("ALT + SHIFT + Tab", function() step(-1) end, {
  repeating = true,
  description = "Switch windows backward (most recently used)",
})

hl.bind("ALT + Escape", function() cancel() end, {
  description = "Cancel window switch",
})

-- Debug hook used while setting this up; harmless to keep.
_G.__hypr_switcher = {
  step = step,
  cancel = cancel,
  close = resetSession,
  start = startSession,
  commit = commit,
}
