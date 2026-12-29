param([switch]$DisplayOnly)
$ErrorActionPreference = 'Stop'
Push-Location (Split-Path $PSScriptRoot -Parent)
try {
    if (!(Test-Path work)) {
        vlib work
        if ($LASTEXITCODE -ne 0) { throw 'Questa library creation failed' }
    }
    vlog -sv rtl/am_source.v rtl/iq_core.v rtl/iq_am.v rtl/tri_tracker.v rtl/triangle_lead.v rtl/lag_meter.v rtl/touch_bus.v rtl/touch_panel.v rtl/controls.sv rtl/display.sv rtl/scope.sv sim/slider_tb.sv sim/lag_tb.sv sim/track_tb.sv sim/trio_tb.sv sim/scope_tb.sv sim/ext_tb.sv sim/sync_tb.sv
    if ($LASTEXITCODE -ne 0) { throw 'RTL compilation failed' }
    vlog -sv sim/iq_pair_tb.sv sim/low_tb.sv sim/keys_tb.sv
    if ($LASTEXITCODE -ne 0) { throw 'Test compilation failed' }
    $tests = @('keys','slider','lag','low','iq_pair','trio')
    if (!$DisplayOnly) { $tests += @('track','scope','ext','sync') }
    foreach ($test in $tests) {
        $log="sim/$test.log"
        vsim -batch -do 'do sim/run.do' -l $log "work.$($test)_tb"
        if ($LASTEXITCODE -ne 0 -or !(Select-String -Path $log -Pattern 'PASS:' -Quiet)) {
            throw "Check $log"
        }
    }
    vsim -batch -do 'do sim/run.do' -l sim/slow_demo.log work.trio_tb +slow_demo
    if ($LASTEXITCODE -ne 0 -or !(Select-String sim/slow_demo.log -Pattern 'PASS:' -Quiet)) { throw 'Check sim/slow_demo.log' }
    & ./sim/render.ps1 -Names iq_pair,adc500,trio375,trio750,trio_off,trio_ext,overlay375,overlay563,overlay100,overlay_off,overlay_ext
} finally {
    Pop-Location
}
