param(
    [int]$Runs = 5,
    [int]$SingleIterations = 800000000,
    [int]$ParallelIterationsPerWorker = 200000000
)

$ErrorActionPreference = 'Stop'

$code = @'
using System;
using System.Diagnostics;
using System.Threading.Tasks;

public static class VmCpuBench
{
    private static ulong Work(int iterations, ulong seed)
    {
        ulong x = seed;
        for (int i = 0; i < iterations; i++)
        {
            x ^= x << 13;
            x ^= x >> 7;
            x ^= x << 17;
            x += 0x9E3779B97F4A7C15UL;
        }
        return x;
    }

    public static object Run(int workers, int singleIterations, int parallelIterationsPerWorker)
    {
        Work(1000000, 0x123456789ABCDEF0UL);

        var singleWatch = Stopwatch.StartNew();
        ulong singleChecksum = Work(singleIterations, 0x123456789ABCDEF0UL);
        singleWatch.Stop();

        ulong[] checksums = new ulong[workers];
        var parallelWatch = Stopwatch.StartNew();
        Parallel.For(0, workers, i =>
        {
            checksums[i] = Work(parallelIterationsPerWorker, 0x123456789ABCDEF0UL + (ulong)i);
        });
        parallelWatch.Stop();

        ulong parallelChecksum = 0;
        foreach (ulong value in checksums)
        {
            parallelChecksum ^= value;
        }

        return new
        {
            singleSeconds = singleWatch.Elapsed.TotalSeconds,
            singleMops = singleIterations / singleWatch.Elapsed.TotalSeconds / 1000000.0,
            parallelSeconds = parallelWatch.Elapsed.TotalSeconds,
            parallelMops = ((double)workers * parallelIterationsPerWorker) / parallelWatch.Elapsed.TotalSeconds / 1000000.0,
            workers = workers,
            checksum = singleChecksum ^ parallelChecksum
        };
    }
}
'@

Add-Type -TypeDefinition $code -Language CSharp

$results = for ($i = 1; $i -le $Runs; $i++) {
    [VmCpuBench]::Run([Environment]::ProcessorCount, $SingleIterations, $ParallelIterationsPerWorker)
}

$medianIndex = [Math]::Floor(($results.Count - 1) / 2)

[pscustomobject]@{
    timestamp = (Get-Date).ToString('o')
    activePowerScheme = ((powercfg /GETACTIVESCHEME) -join "`n").Trim()
    processor = Get-CimInstance Win32_Processor |
        Select-Object Name, Manufacturer, NumberOfCores, NumberOfLogicalProcessors, MaxClockSpeed, CurrentClockSpeed
    runs = $results
    medianSingleMops = ($results.singleMops | Sort-Object)[$medianIndex]
    medianParallelMops = ($results.parallelMops | Sort-Object)[$medianIndex]
} | ConvertTo-Json -Depth 5
