param(
    [int]$Samples = 25,
    [int]$SleepMilliseconds = 50
)

$ErrorActionPreference = "Stop"

Add-Type @"
using System;
using System.Runtime.InteropServices;

public static class RdtscNative {
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr VirtualAlloc(IntPtr lpAddress, UIntPtr dwSize, UInt32 flAllocationType, UInt32 flProtect);

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    public delegate UInt64 Probe();
}
"@

function New-Probe {
    param([byte[]]$Code)

    $size = [UIntPtr]::new([uint64]$Code.Length)
    $ptr = [RdtscNative]::VirtualAlloc(
        [IntPtr]::Zero,
        $size,
        0x3000,
        0x40
    )
    if ($ptr -eq [IntPtr]::Zero) {
        throw "VirtualAlloc failed"
    }

    [Runtime.InteropServices.Marshal]::Copy($Code, 0, $ptr, $Code.Length)
    [Runtime.InteropServices.Marshal]::GetDelegateForFunctionPointer(
        $ptr,
        [RdtscNative+Probe]
    )
}

# return rdtsc2 - rdtsc1
$rdtscCode = [byte[]]@(
    0x0f,0x31,
    0x48,0xc1,0xe2,0x20,
    0x48,0x09,0xd0,
    0x49,0x89,0xc0,
    0x0f,0x31,
    0x48,0xc1,0xe2,0x20,
    0x48,0x09,0xd0,
    0x4c,0x29,0xc0,
    0xc3
)

# return rdtsc_after_cpuid - rdtsc_before_cpuid
$cpuidCode = [byte[]]@(
    0x53,
    0x0f,0x31,
    0x48,0xc1,0xe2,0x20,
    0x48,0x09,0xd0,
    0x49,0x89,0xc0,
    0x31,0xc0,
    0x0f,0xa2,
    0x0f,0x31,
    0x48,0xc1,0xe2,0x20,
    0x48,0x09,0xd0,
    0x4c,0x29,0xc0,
    0x5b,
    0xc3
)

$rdtscProbe = New-Probe $rdtscCode
$cpuidProbe = New-Probe $cpuidCode

$rows = for ($i = 0; $i -lt $Samples; $i++) {
    $plain = $rdtscProbe.Invoke()
    $cpuid = $cpuidProbe.Invoke()

    [pscustomobject]@{
        sample = $i
        rdtscCycles = $plain
        cpuidLeaf0Cycles = $cpuid
    }

    if ($SleepMilliseconds -gt 0) {
        Start-Sleep -Milliseconds $SleepMilliseconds
    }
}

$rdtscAvg = [Math]::Round((($rows | Measure-Object rdtscCycles -Average).Average), 2)
$cpuidAvg = [Math]::Round((($rows | Measure-Object cpuidLeaf0Cycles -Average).Average), 2)

$rows
[pscustomobject]@{
    sample = "avg"
    rdtscCycles = $rdtscAvg
    cpuidLeaf0Cycles = $cpuidAvg
}
