-- The design language's shared parts (docs/DESIGN-LANGUAGE.md): formats, tooltip order and anchors, tooltip
-- colors in every theme, and the option presets. Runs offline and in-game.
local function withUI(ns, ui, fn)
  local Storage = ns.Storage
  local saved = Storage.profile
  Storage.profile = { ui = ui }
  local ok, err = pcall(fn)
  Storage.profile = saved
  if not ok then error(err, 0) end
end

-- Offline there is no BreakUpLargeNumbers; in-game the client's separators may differ, so compare digits.
local function digits(s) return (s:gsub("[^%d%-]", "")) end

KeystoneSpec("Design: numbers", function(T, ns)
  local F = ns.Format
  T.eq(digits(F.Number(1234567.4)), "1234567")
  T.eq(F.Short(987), "987")
  T.eq(F.Short(1000), "1K")
  T.eq(F.Short(1234), "1.23K")
  T.eq(F.Short(12345), "12.3K")
  T.eq(F.Short(100000), "100K", "whole hundreds keep their zeros")
  T.eq(F.Short(4560000), "4.56M")
  T.eq(F.Short(-2500), "-2.5K")
  T.eq(F.Percent(42.4), "42%")
  T.eq(F.Percent(9.46), "9.5%")
  T.eq(F.Percent(5), "5%")
  T.eq(F.Percent(99.7), "99%", "never 100% before full")
  T.eq(F.Percent(100), "100%")
  T.eq(F.Percent(42.37, 1), "42.3%", "fixed decimals, cut")
  T.eq(F.Percent(99.99, 1), "99.9%")
  T.eq(digits(F.Delta(1240)), "1240")
  T.ok(F.Delta(1240):sub(1, 1) == "+", "gains get a plus")
  T.ok(F.Delta(-20):find(F.MINUS, 1, true) == 1, "losses get a true minus")
  T.eq(F.Delta(5, "00ff00"), "|cff00ff00+5|r")
  T.eq(F.Approx(12), "~12")
end)

KeystoneSpec("Design: time and money", function(T, ns)
  local F = ns.Format
  T.eq(F.Duration(45), "45s")
  T.eq(F.Duration(720), "12m")
  T.eq(F.Duration(3900), "1h 05m")
  T.eq(F.Duration(2 * 86400 + 3 * 3600), "2d 3h")
  T.eq(F.Countdown(45), "0:45")
  T.eq(F.Countdown(3725), "1:02:05")
  T.eq(F.Clock(14, 5, true), "14:05")
  T.eq(F.Clock(0, 5, false, true), "12:05 AM")
  T.eq(F.Clock(14, 5, false, true), "2:05 PM")
  T.eq(F.Money(123456), "12|cffffd700g|r 34|cffc7c7cfs|r 56|cffeda55fc|r")
  T.eq(F.Money(123456, true), "12|cffffd700g|r 34|cffc7c7cfs|r")
  T.eq(F.Money(5), "5|cffeda55fc|r")
  local function plain(t) return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  T.eq(plain(F.Money(12345678)), "1,234g 56s 78c")
  T.eq(plain(F.Money(505)), "5s 05c")
  T.eq(plain(F.Money(-150)), "-1s 50c")
  T.eq(F.Countdown(125), "2:05")
end)

KeystoneSpec("Design: tooltip hints come last, in a fixed order", function(T, ns)
  local tip = ns.Tooltip:New(nil)
  tip:Title("Experience")
  tip:Hint("RightButton", nil, "Settings")
  tip:Row("XP", "10 / 20")
  tip:Hint("LeftButton", "Ctrl", "Reset session")
  tip:Hint("Wheel", nil, "Volume")
  tip:Hint("LeftButton", nil, "Info line")
  tip:Gap()
  local kinds, texts = {}, {}
  for _, l in ipairs(tip:Lines()) do
    kinds[#kinds + 1] = l.kind
    if l.kind == "hint" then texts[#texts + 1] = l.text end
  end
  T.eq(kinds, { "title", "row", "gap", "hint", "hint", "hint", "hint" }, "one gap before the hints")
  T.eq(texts, { "Info line", "Reset session", "Volume", "Settings" })
  T.eq(ns.Tooltip:New(nil):Gap():Lines(), {}, "no leading or trailing gaps")
end)

KeystoneSpec("Design: hint text and tooltip sides", function(T, ns)
  local Tip = ns.Tooltip
  T.eq(Tip.HintText("LeftButton", "Ctrl", "Reset session", "[L]"), "Ctrl + [L]  Reset session")
  T.eq(Tip.HintText("RightButton", nil, "Settings"), "Right-click: Settings", "text when the icon is missing")
  T.eq(Tip.Side(500, 750, 1000, 800), "below", "top edge: below")
  T.eq(Tip.Side(500, 20, 1000, 800), "above", "bottom edge: above")
  T.eq(Tip.Side(30, 400, 1000, 800), "right", "left edge, middle band")
  T.eq(Tip.Side(980, 400, 1000, 800), "left")
end)

KeystoneSpec("Design: every theme has readable tooltip colors", function(T, ns)
  for name in pairs(ns.Theme.themes) do
    withUI(ns, { theme = name }, function()
      for _, role in ipairs(ns.Theme.HUD_ROLES) do
        T.ok(ns.Util.IsHex(ns.Theme:HudHex(role)), name .. " " .. role)
      end
    end)
  end
  withUI(ns, { theme = "Parchment" }, function()
    T.eq(ns.Theme:HudHex("label"), "FFD100", "light themes keep tooltip text for the dark tooltip")
  end)
  withUI(ns, { theme = "Modern Dark", colorblind = true }, function()
    T.ok(ns.Theme:HudHex("good") ~= "3DDC97", "colorblind swaps good")
  end)
end)

KeystoneSpec("Design: option presets", function(T, ns)
  local O = ns.Presets
  local f = O.FontSize({ default = 11 })
  T.eq({ f.key, f.label, f.min, f.max, f.default }, { "fontSize", "Font size", 8, 20, 11 })
  local v = O.Visibility("[combat] show; fade")
  T.eq({ v.key, v.default }, { "visibility", "[combat] show; fade" })
  T.ok(v.validate("show"), "valid rule")
  T.ok(not v.validate("[nonsense] show"), "invalid rule")
  T.eq(O.Tooltip().key, "showTooltip")
  T.eq(O.ResetPosition("a", "b").type, "execute")
end)
