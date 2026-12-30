# Runs every test on the addon: .\runall.ps1 [-addon <folder>] [-lua <LuaJIT executable>]
# RAIMK_WATCHED=1 also checks every comparison with hidden game values. Stress test alone:
#   luajit .\test_stress.lua <addon> [steps] [first seed] [seeds]   (RAIMK_TRACE=<object name>, RAIMK_VERBOSE=1)
param([string]$addon=(Split-Path $PSScriptRoot -Parent),[string]$lua="luajit")
$bad=0;$n=0
foreach($t in Get-ChildItem "$PSScriptRoot\*.lua"){ if($t.Name -in 'mockwow.lua','instrument.lua','stress_ui.lua'){continue}
 $sets=if($t.Name -eq 'test_compat.lua'){@(@('16001','on'),@('16002','on'),@('16100','off'))}else{@(,@('x'))}
 foreach($x in $sets){ $n++; $o=& $lua $t.FullName $addon @x; $c=$LASTEXITCODE
 if($c -ne 0){$bad++; "RED $($t.Name) $x ($c)"; $o|Where-Object{$_ -match 'FAIL|ERROR|traceback|:\d+:|PROBLEM'}|Select-Object -First 25}
 else{"ok  $($t.Name) $x  $(@($o|Where-Object{$_ -match '^ok'}).Count) checks"}}}
"runs $n, red $bad"
if($bad){exit 1}
