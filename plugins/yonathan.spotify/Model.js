.pragma library

function clamp(value, min, max) {
  var n = Number(value)
  if (!isFinite(n)) return min
  if (n < min) return min
  if (n > max) return max
  return n
}

function formatMs(ms) {
  var totalSec = Math.max(0, Math.floor(Number(ms || 0) / 1000))
  var hours = Math.floor(totalSec / 3600)
  var minutes = Math.floor((totalSec % 3600) / 60)
  var seconds = totalSec % 60
  var secStr = seconds < 10 ? "0" + seconds : String(seconds)
  if (hours > 0) {
    var minStr = minutes < 10 ? "0" + minutes : String(minutes)
    return hours + ":" + minStr + ":" + secStr
  }
  return minutes + ":" + secStr
}

function formatRemaining(progressMs, durationMs) {
  var dur = Math.max(0, Number(durationMs || 0))
  var prog = clamp(progressMs, 0, dur)
  return "-" + formatMs(dur - prog)
}

function progressRatio(progressMs, durationMs) {
  var dur = Number(durationMs || 0)
  if (!isFinite(dur) || dur <= 0) return 0
  return clamp(Number(progressMs || 0) / dur, 0, 1)
}

function nextRepeatState(current) {
  if (current === "off") return "context"
  if (current === "context") return "track"
  return "off"
}

function repeatIcon(state) {
  if (state === "track") return "󰑘"
  return "󰑖"
}

function deviceIcon(type) {
  var t = String(type || "").toLowerCase()
  if (t === "smartphone") return "󰄜"
  if (t === "tablet") return "󰓷"
  if (t === "computer") return "󰌢"
  if (t === "tv" || t === "castvideo") return "󰟴"
  if (t === "castgroup") return "󰐰"
  if (t === "castaudio" || t === "avr" || t === "stb") return "󰓃"
  return "󰓃"
}

function elideText(text, maxChars) {
  var s = String(text || "").replace(/\s+/g, " ").trim()
  var limit = Math.max(6, Number(maxChars || 28))
  if (s.length <= limit) return s
  return s.slice(0, limit - 1).trim() + "…"
}

function stripMarkup(text) {
  return String(text || "").replace(/[<>&]/g, function(ch) {
    if (ch === "<") return "‹"
    if (ch === ">") return "›"
    return "&"
  })
}
