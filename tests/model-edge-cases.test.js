const test = require("node:test")
const assert = require("node:assert/strict")

const Model = require("../Model.js")

test("unit formatters reject blank, boolean, non-finite, and negative-zero inputs", () => {
  assert.equal(Model.formatTemp("", "C"), "--")
  assert.equal(Model.formatTemp("   ", "C"), "--")
  assert.equal(Model.formatTemp(false, "C"), "--")
  assert.equal(Model.formatTemp(NaN, "C"), "--")
  assert.equal(Model.formatTemp(Infinity, "F"), "--")
  assert.equal(Model.formatTemp([], "C"), "--")
  assert.equal(Model.formatTemp(-0.1, "C"), "0°C")
  assert.equal(Model.formatTemp(-10, "C"), "-10°C")
  assert.equal(Model.formatTemp(0, " f "), "32°F")

  assert.equal(Model.formatWatts(""), "--")
  assert.equal(Model.formatWatts("   "), "--")
  assert.equal(Model.formatWatts(false), "--")
  assert.equal(Model.formatWatts(NaN), "--")
  assert.equal(Model.formatWatts(-0.04), "0.0W")
  assert.equal(Model.formatWatts(-0.01), "0.0W")
  assert.equal(Model.formatWatts(-0), "0.0W")
  assert.equal(Model.formatWatts(-12.34), "-12.3W")
  assert.equal(Model.formatWatts(9.96), "10.0W")

  assert.equal(Model.formatFreqMhz(""), "--")
  assert.equal(Model.formatFreqMhz(true), "--")
  assert.equal(Model.formatFreqMhz(0), "--")
  assert.equal(Model.formatFreqMhz(-600000000), "--")
  assert.equal(Model.formatFreqMhz(NaN), "--")
  assert.equal(Model.formatFreqMhz(999600000), "1 GHz")
  assert.equal(Model.formatFreqMhz(999400000), "999 MHz")
  assert.equal(Model.formatFreqMhz(1000000000), "1 GHz")
  assert.equal(Model.formatFreqMhz(10000000000), "10 GHz")
  assert.equal(Model.formatFreqMhz(600000), "600 MHz")

  assert.equal(Model.formatGib(""), "--")
  assert.equal(Model.formatGib("  "), "--")
  assert.equal(Model.formatGib(false), "--")
  assert.equal(Model.formatGib(-0.5), "--")
  assert.equal(Model.formatGib(NaN), "--")
  assert.equal(Model.formatGib(0), "0.0 GiB")
  assert.equal(Model.formatGib(16.25), "16.3 GiB")

  assert.equal(Model.clampRefreshIntervalSec(0), 2)
  assert.equal(Model.clampRefreshIntervalSec("0"), 2)
  assert.equal(Model.clampRefreshIntervalSec(-10), 2)
  assert.equal(Model.clampRefreshIntervalSec(120), 60)
  assert.equal(Model.clampRefreshIntervalSec(""), 5)
  assert.equal(Model.clampRefreshIntervalSec(null), 5)
  assert.equal(Model.clampRefreshIntervalSec(undefined), 5)
  assert.equal(Model.clampRefreshIntervalSec("abc"), 5)
})

test("thermal zone parsing rejects blank, missing-id, and out-of-range sentinel readings", () => {
  assert.equal(Model.parseThermalZone(null), null)
  assert.equal(Model.parseThermalZone(["", "soc", "42000"]), null)
  assert.equal(Model.parseThermalZone(["thermal_zone0", "soc", ""]), null)
  assert.equal(Model.parseThermalZone(["thermal_zone0", "soc", "   "]), null)
  assert.equal(Model.parseThermalZone(["thermal_zone0", "soc", "-273000"]), null)
  assert.equal(Model.parseThermalZone(["thermal_zone0", "soc", "200000"]), null)

  const subZero = Model.parseThermalZone(["thermal_zone1", "ambient", "-10500"])
  assert.deepEqual(subZero, { id: "thermal_zone1", type: "ambient", tempC: -10.5 })

  const tinyNeg = Model.parseThermalZone(["thermal_zone2", "soc", "-0.01"])
  assert.equal(Object.is(tinyNeg.tempC, -0), false)
  assert.equal(tinyNeg.tempC, 0)

  const empty = Model.parseTelemetryOutput("")
  assert.equal(empty.thermals.socC, null)
  assert.equal(empty.thermals.peakC, null)
  assert.equal(empty.thermals.status, "unknown")
})

test("power supply parsing handles cold/millidegree temps, zero power_now, whitespace, and multi-battery selection", () => {
  // Cold battery temperature in Linux power_supply tenths-of-C ABI (14.5C, 5.0C, -5.0C)
  const cold = Model.parsePowerSupply(["BAT0", "Battery", "Discharging", "50", "145", "5000000", "", "", ""])
  assert.equal(cold.tempC, 14.5)
  assert.equal(cold.watts, -5)

  const freezing = Model.parsePowerSupply(["BAT0", "Battery", "Full", "100", "-50", "0", "", "", ""])
  assert.equal(freezing.tempC, -5)
  assert.equal(freezing.watts, 0)

  // Millidegree fallback and invalid sentinel rejection
  const milli = Model.parsePowerSupply(["BAT0", "Battery", "Charging", "105", "31200", "", "", "", ""])
  assert.equal(milli.capacity, 100)
  assert.equal(milli.tempC, 31.2)

  const badTemp = Model.parsePowerSupply(["BAT0", "Battery", "Unknown", " ", "-2730", " ", " ", " ", " "])
  assert.equal(badTemp.capacity, null)
  assert.equal(badTemp.tempC, null)
  assert.equal(badTemp.watts, null)
  assert.equal(badTemp.online, null)

  // Primary battery selection prefers a battery with readable capacity
  const sample = [
    "@@POWER",
    "hidpp_battery_0\tBattery\tUnknown\t\t\t\t\t\t",
    "BAT0\tBattery\tDischarging\t63\t290\t7500000\t\t\t"
  ].join("\n")
  const t = Model.parseTelemetryOutput(sample)
  assert.equal(t.power.present, true)
  assert.equal(t.power.batteryPercent, 63)
  assert.equal(t.power.watts, -7.5)
})

test("devfreq parsing guards division-by-zero, missing cur_freq, negative values, and load strings", () => {
  // Missing cur_freq must not fabricate 0% utilization
  const missingCur = Model.parseDevfreqRow(["gpu0", "gpu", "", "100000000", "900000000", "simple_ondemand", ""])
  assert.equal(missingCur.curHz, 0)
  assert.equal(missingCur.utilPercent, null)

  // Explicit 0 Hz cur_freq with valid max_freq reports 0%
  const gated = Model.parseDevfreqRow(["gpu0", "gpu", "0", "0", "900000000", "simple_ondemand", ""])
  assert.equal(gated.curHz, 0)
  assert.equal(gated.utilPercent, 0)

  // max_freq == 0 avoids division-by-zero / NaN / Infinity
  const zeroMax = Model.parseDevfreqRow(["gpu0", "gpu", "600000000", "0", "0", "performance", ""])
  assert.equal(zeroMax.utilPercent, null)

  // Load strings with suffix, out-of-range, and negative values
  const suffixed = Model.parseDevfreqRow(["gpu0", "gpu", "600000000", "0", "900000000", "ondemand", "44@600000000Hz"])
  assert.equal(suffixed.utilPercent, 44)

  const overLoad = Model.parseDevfreqRow(["gpu0", "gpu", "600000000", "0", "900000000", "ondemand", "150"])
  assert.equal(overLoad.utilPercent, null)

  const negLoad = Model.parseDevfreqRow(["gpu0", "gpu", "600000000", "0", "900000000", "ondemand", "-5"])
  assert.equal(negLoad.utilPercent, null)

  assert.equal(Model.parseDevfreqRow(["", "gpu", "600000000"]), null)
})

test("nvidia-smi parsing treats empty/N/A fields as null and contributes to peak thermal alerts", () => {
  assert.equal(Model.parseNvidiaLine(", , , , , , , "), null)

  const partial = Model.parseNvidiaLine("NVIDIA GB10, 56, , 1800, 2400, [N/A], [Not Supported], ")
  assert.equal(partial.name, "NVIDIA GB10")
  assert.equal(partial.tempC, 56)
  assert.equal(partial.utilPercent, null)
  assert.equal(partial.curMhz, 1800)
  assert.equal(partial.memUsedMib, null)
  assert.equal(partial.memTotalMib, null)
  assert.equal(partial.powerWatts, null)

  const invalidMetrics = Model.parseNvidiaLine("NVIDIA GPU, 999, 140, -10, -20, -1, -2, 45.5")
  assert.equal(invalidMetrics.tempC, null)
  assert.equal(invalidMetrics.utilPercent, 100)
  assert.equal(invalidMetrics.curMhz, null)
  assert.equal(invalidMetrics.maxMhz, null)
  assert.equal(invalidMetrics.memUsedMib, null)
  assert.equal(invalidMetrics.memTotalMib, null)
  assert.equal(invalidMetrics.powerWatts, 45.5)

  // Hot NVIDIA GPU elevates peakC & thermalStatus even when SoC thermal zone is cool
  const hotGpuSample = [
    "@@META",
    "arch\tx86_64",
    "@@THERMAL",
    "thermal_zone0\tsoc-thermal\t48000",
    "@@NVIDIA",
    "GPU0, [N/A], 10, 1500, 2000, 1024, 8192, 40",
    "GPU1, 86, 95, 2100, 2400, 7000, 8192, 220"
  ].join("\n")
  const t = Model.parseTelemetryOutput(hotGpuSample)
  assert.equal(t.thermals.socC, 48)
  assert.equal(t.thermals.peakC, 86)
  assert.equal(t.thermals.status, "hot")
})

test("memory, DRM, and accelerator parsing handle zero totals, small RAM, and blank lines", () => {
  const zeroMem = Model.parseTelemetryOutput([
    "@@DRM",
    "   \t/dev/dri/bad\t",
    "@@ACCEL",
    "   ",
    "@@MEMINFO",
    "MemTotal:        0 kB",
    "MemAvailable:    0 kB"
  ].join("\n"))
  assert.equal(zeroMem.drm.devices.length, 0)
  assert.equal(zeroMem.accelerators.nodes.length, 0)
  assert.equal(zeroMem.memory.totalGib, null)
  assert.equal(zeroMem.memory.usedGib, null)
  assert.equal(zeroMem.memory.usedPercent, null)

  // Small non-zero memory (40 MiB total, 20 MiB available) still calculates 50% without NaN
  const tinyMem = Model.parseTelemetryOutput([
    "@@MEMINFO",
    "MemTotal:       40960 kB",
    "MemFree:        20480 kB"
  ].join("\n"))
  assert.equal(tinyMem.memory.usedPercent, 50)

  // Corrupt procfs where MemAvailable > MemTotal clamps cleanly to 0
  const overAvail = Model.parseTelemetryOutput([
    "@@MEMINFO",
    "MemTotal:       1048576 kB",
    "MemAvailable:   2097152 kB"
  ].join("\n"))
  assert.equal(overAvail.memory.usedGib, 0)
  assert.equal(overAvail.memory.usedPercent, 0)
})

test("models and dictation status parsers handle malformed structures and whitespace states", () => {
  for (const raw of ["", "{bad", '{"installed":false}', "[]", "null"]) {
    const m = Model.parseModelsStatus(raw)
    assert.equal(m.ramTotalGib, null)
    assert.equal(m.vramTotalGib, null)
    assert.equal(m.vramFreeGib, null)
  }

  const negMem = Model.parseModelsStatus(JSON.stringify({
    models: {},
    ram_total_gib: -1,
    vram_total_gib: -2,
    vram_free_gib: -3
  }))
  assert.equal(negMem.ramTotalGib, null)
  assert.equal(negMem.vramTotalGib, null)
  assert.equal(negMem.vramFreeGib, null)

  const wsState = Model.parseDictationStatus("backend\tearwig\navailable\t1 \nstate\t   \n")
  assert.equal(wsState.configured, true)
  assert.equal(wsState.available, true)
  assert.equal(wsState.state, "unknown")

  const missingState = Model.parseDictationStatus("backend\tvoxtype\navailable\t1\n")
  assert.equal(missingState.configured, true)
  assert.equal(missingState.state, "unknown")
})

test("formatBarPill and formatTooltip survive partial, missing, and NaN telemetry objects", () => {
  assert.equal(Model.formatBarPill(null, null, null, null), "Vitals")
  assert.equal(Model.formatTooltip(null, null, null, null), "Silicon Vitals")

  const partialTelemetry = {
    platform: {},
    thermals: { socC: NaN },
    power: { present: true },
    nvidia: { available: true, gpus: [{}] },
    devfreq: { gpu: { curHz: 0 } },
    accelerators: { nodes: [{}] }
  }
  assert.equal(Model.formatBarPill(partialTelemetry, {}, {}, {}), "Vitals")
  assert.equal(Model.formatTooltip(partialTelemetry, {}, {}, {}), "Silicon Vitals")

  const missingGpusArray = {
    platform: { formFactor: "desktop" },
    power: { present: false, watts: undefined },
    nvidia: { available: true }
  }
  assert.equal(Model.formatBarPill(missingGpusArray, {}, {}, {}), "Vitals")
  assert.equal(Model.formatTooltip(missingGpusArray, {}, {}, {}), "Silicon Vitals")
})
