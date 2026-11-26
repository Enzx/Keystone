KeystoneSpec("Layout: visibility rules", function(T, ns)
  local L = ns.Layout
  T.eq(L.ParseVisibility("[combat] show; [mod:alt] show; fade"), {
    { conds = { "combat" }, action = "show" },
    { conds = { "mod:alt" }, action = "show" },
    { conds = {}, action = "fade" },
  })
  T.eq(L.ParseVisibility("[group, nocombat] hide; show"), {
    { conds = { "group", "nocombat" }, action = "hide" },
    { conds = {}, action = "show" },
  })
  T.eq(L.ParseVisibility(""), { { conds = {}, action = "show" } })
  T.eq((L.ParseVisibility("[combat] explode")), nil)
  T.ok(L.ValidateVisibility("[nocombat,mouseover] show; fade"))
  T.ok(not L.ValidateVisibility("[flying] show"))
  T.ok(L.IsDynamic(L.ParseVisibility("[mouseover] show; hide")))
  T.ok(not L.IsDynamic(L.ParseVisibility("[combat] show; hide")))
end)

KeystoneSpec("Layout: visibility picker", function(T, ns)
  local L = ns.Layout
  local function set(...)
    local t = {}
    for _, k in ipairs({ ... }) do t[k] = true end
    return t
  end
  local pick, rule = L.VisibilityPick, L.VisibilityRule

  -- What the plugins ship with reads as the picker, not as custom rules.
  T.eq(pick("show"), { mode = "always", conds = {}, fade = false })
  T.eq(pick("[combat] show; [mod:alt] show; fade"), { mode = "always", conds = set("combat", "mod:alt"), fade = true },
    "the XP bar's default: fades when idle, full in combat and with Alt")
  T.eq(pick("fade"), { mode = "always", conds = {}, fade = true })
  T.eq(pick(""), { mode = "always", conds = {}, fade = false }, "no rule shows")

  T.eq(pick("[combat] show; hide"), { mode = "only", conds = set("combat"), fade = false })
  T.eq(pick("[group] fade; [raid] fade; hide"), { mode = "only", conds = set("group", "raid"), fade = true })
  T.eq(pick("hide"), { mode = "only", conds = {}, fade = false }, "never shown: only when, nothing ticked")
  T.eq(pick("[combat] hide; show"), { mode = "except", conds = set("combat"), fade = false })
  T.eq(pick("[mounted] hide; [resting] hide; fade"), { mode = "except", conds = set("mounted", "resting"), fade = true })
  T.eq(pick("[Combat] Show;  Hide"), { mode = "only", conds = set("combat"), fade = false }, "case and spaces")
  T.eq(pick("[mod:alt] show; [combat] show; hide"), { mode = "only", conds = set("combat", "mod:alt"), fade = false },
    "any order")

  -- What it can't express opens as custom rules (and the rule is left as typed).
  for _, r in ipairs({
    "[group, nocombat] hide; show", -- two conditions in one clause
    "[nocombat] show; hide",        -- a negated condition
    "[combat] show; [group] hide; fade", -- mixed actions
    "[combat] fade; show",          -- fading while a condition holds, full otherwise
    "[combat] show; show",          -- the same action twice
    "[combat] show",                -- nothing for the rest
    "show; [combat] hide; fade",    -- an unconditional clause before the last
    "[combat] show; [combat] show; hide", -- a condition twice
    "[flying] show; hide",          -- unknown condition
    "[combat] explode",             -- unreadable
  }) do
    T.eq(pick(r).mode, "custom", r)
  end

  -- And back: one clause per condition, in the picker's order.
  T.eq(rule({ mode = "always", conds = set("combat"), fade = false }), "show", "always without fade ignores conditions")
  T.eq(rule({ mode = "always", conds = {}, fade = true }), "fade")
  T.eq(rule({ mode = "always", conds = set("mod:alt", "combat"), fade = true }), "[combat] show; [mod:alt] show; fade")
  T.eq(rule({ mode = "only", conds = set("target"), fade = false }), "[target] show; hide")
  T.eq(rule({ mode = "only", conds = set("target"), fade = true }), "[target] fade; hide")
  T.eq(rule({ mode = "only", conds = {}, fade = true }), "hide")
  T.eq(rule({ mode = "except", conds = set("instance", "mounted"), fade = false }), "[instance] hide; [mounted] hide; show")
  T.eq(rule({ mode = "except", conds = {}, fade = true }), "fade")
  T.eq(rule({ mode = "custom", conds = set("combat"), fade = true }), nil, "custom: the typed rule stands")

  -- Every rule the picker makes reads back as the same state and the same rule, and passes validation.
  local all = {}
  for _, c in ipairs(L.VISIBILITY_CONDITIONS) do all[c.key] = true end
  for _, mode in ipairs({ "always", "only", "except" }) do
    for _, fade in ipairs({ false, true }) do
      for _, conds in ipairs({ set("combat"), set("group", "mouseover", "mod:ctrl"), all }) do
        local r = rule({ mode = mode, conds = conds, fade = fade })
        T.ok(L.ValidateVisibility(r), r)
        T.eq(rule(pick(r)), r, "round trip " .. r)
        if mode ~= "always" or fade then T.eq(pick(r), { mode = mode, conds = conds, fade = fade }, r) end
      end
    end
  end
  for _, m in ipairs(L.VISIBILITY_MODES) do T.ok(type(m.text) == "string" and m.text ~= "", m.value) end
end)
