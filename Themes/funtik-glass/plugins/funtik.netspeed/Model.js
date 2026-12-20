.pragma library

function parseNetDev(text) {
  var stats = {}
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i]
    var colon = line.indexOf(":")
    if (colon < 0) continue
    var name = line.slice(0, colon).trim()
    if (!name || name === "lo") continue
    var fields = line.slice(colon + 1).trim().split(/\s+/)
    if (fields.length < 16) continue
    var rx = Number(fields[0])
    var tx = Number(fields[8])
    if (!isFinite(rx) || !isFinite(tx)) continue
    stats[name] = { rx: rx, tx: tx }
  }
  return stats
}

function parseDefaultRoute(text) {
  var lines = String(text || "").split("\n")
  var best = ""
  var bestMetric = Infinity
  for (var i = 1; i < lines.length; i++) {
    var parts = lines[i].trim().split(/\s+/)
    if (parts.length < 8) continue
    var destination = parts[1].toUpperCase()
    var flags = parseInt(parts[3], 16)
    var metric = parseInt(parts[6], 10)
    var mask = parts[7].toUpperCase()
    if (destination !== "00000000" || mask !== "00000000") continue
    if (!isFinite(flags) || (flags & 1) !== 1) continue
    if (!isFinite(metric)) metric = 0
    if (metric < bestMetric) {
      bestMetric = metric
      best = parts[0]
    }
  }
  return best
}

function parseDefaultRoute6(text) {
  var lines = String(text || "").split("\n")
  var best = ""
  var bestMetric = Infinity
  for (var i = 0; i < lines.length; i++) {
    var parts = lines[i].trim().split(/\s+/)
    if (parts.length < 10) continue
    if (/^0{32}$/.test(parts[0]) === false || parts[1].toLowerCase() !== "00") continue
    if (!parts[9] || parts[9] === "lo") continue
    var metric = parseInt(parts[5], 16)
    if (!isFinite(metric)) metric = 0
    if (metric < bestMetric) {
      bestMetric = metric
      best = parts[9]
    }
  }
  return best
}

// `ip -o link show` output → ordered [{ name, state, isUp }]
function parseLinks(text) {
  var links = []
  var seen = {}
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i]
    var match = line.match(/^\d+:\s+([^:@\s]+)(?:@[^:\s]+)?:\s+<([^>]*)>(.*)$/)
    if (!match) continue
    var name = match[1]
    if (!name || name === "lo" || seen[name]) continue
    seen[name] = true
    var flags = match[2].split(",")
    var stateMatch = match[3].match(/\bstate\s+(\S+)/)
    var state = stateMatch ? stateMatch[1] : ""
    var isUp = flags.indexOf("UP") !== -1 && state !== "DOWN"
    links.push({ name: name, state: state, isUp: isUp })
  }
  return links
}

// `ip -o -4 addr show` output → { iface: "ip/prefix" }
function parseAddrs(text) {
  var addrs = {}
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var match = lines[i].match(/^\d+:\s+([^:@\s]+)(?:@[^:\s]+)?\s+inet\s+(\d+\.\d+\.\d+\.\d+)\/(\d+)/)
    if (!match) continue
    if (!addrs[match[1]]) addrs[match[1]] = match[2] + "/" + match[3]
  }
  return addrs
}

function resolveInterface(preferred, stats, route4, route6) {
  var name = String(preferred || "")
  if (name !== "") return name
  if (route4 && stats[route4]) return route4
  if (route6 && stats[route6]) return route6

  var best = ""
  var bestTotal = -1
  for (var iface in stats) {
    if (!Object.prototype.hasOwnProperty.call(stats, iface)) continue
    var total = stats[iface].rx + stats[iface].tx
    if (total > bestTotal) {
      bestTotal = total
      best = iface
    }
  }
  return best
}

function rate(prevBytes, currBytes, seconds) {
  if (!(seconds > 0)) return 0
  var delta = Number(currBytes) - Number(prevBytes)
  if (!isFinite(delta) || delta < 0) return 0
  return delta / seconds
}

function formatRate(bytesPerSec) {
  var value = Number(bytesPerSec)
  if (!isFinite(value) || value < 0) value = 0
  var units = ["Б/с", "КБ/с", "МБ/с", "ГБ/с"]
  var index = 0
  while (value >= 1024 && index < units.length - 1) {
    value = value / 1024
    index++
  }
  var rounded = Math.round(value)
  // Keep the label at three digits: 1023 КБ/с reads as 1 МБ/с.
  if (rounded >= 1000 && index < units.length - 1) {
    rounded = Math.round(rounded / 1024)
    index++
  }
  return { value: String(rounded), unit: units[index] }
}

function formatRateText(bytesPerSec) {
  var formatted = formatRate(bytesPerSec)
  return formatted.value + " " + formatted.unit
}

// Compact form for a vertical bar: "0", "850K", "1M".
function formatShort(bytesPerSec) {
  var formatted = formatRate(bytesPerSec)
  if (formatted.unit === "Б/с") return formatted.value
  if (formatted.unit === "КБ/с") return formatted.value + "K"
  if (formatted.unit === "МБ/с") return formatted.value + "M"
  return formatted.value + "G"
}

if (typeof module !== "undefined") {
  module.exports = {
    parseNetDev: parseNetDev,
    parseDefaultRoute: parseDefaultRoute,
    parseDefaultRoute6: parseDefaultRoute6,
    parseLinks: parseLinks,
    parseAddrs: parseAddrs,
    resolveInterface: resolveInterface,
    rate: rate,
    formatRate: formatRate,
    formatRateText: formatRateText,
    formatShort: formatShort
  }
}
