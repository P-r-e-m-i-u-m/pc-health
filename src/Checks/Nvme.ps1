# NVMe SMART/Health log (page 02h) via IOCTL_STORAGE_QUERY_PROPERTY.
# Experimental: few drives tested, and CI VMs have no NVMe drives.
# Struct per Microsoft Learn: STORAGE_PROTOCOL_DATA_DESCRIPTOR holds
# STORAGE_PROTOCOL_SPECIFIC_DATA (ProtocolTypeNvme=3, DataType LogPage=2,
# RequestValue = log page id). PropertyId 50 is
# StorageDeviceProtocolSpecificProperty, QueryType 0 is standard.

$script:PcNvmeCSharp = @'
using System;
using System.IO;
using System.Runtime.InteropServices;

public static class PcNvmeNative
{
    [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    static extern IntPtr CreateFile(string lpFileName, uint dwAccess, uint shareMode, IntPtr secAttrs, uint creationDisposition, uint flagsAndAttrs, IntPtr hTemplate);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool CloseHandle(IntPtr hObject);

    [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    static extern bool DeviceIoControl(IntPtr hDevice, uint ioControlCode, byte[] inBuffer, uint inBufferSize, byte[] outBuffer, uint outBufferSize, out uint bytesReturned, IntPtr overlapped);

    public static byte[] QueryNvmeHealthLog(int physicalDriveIndex)
    {
        IntPtr handle = CreateFile(@"\\.\PhysicalDrive" + physicalDriveIndex, 0x80000000 /*GENERIC_READ*/, 3 /*FILE_SHARE_READ|WRITE*/, IntPtr.Zero, 3 /*OPEN_EXISTING*/, 0, IntPtr.Zero);
        if (handle == IntPtr.Zero || handle.ToInt64() == -1)
        {
            throw new IOException("Cannot open drive " + physicalDriveIndex + " (error " + Marshal.GetLastWin32Error() + ")");
        }
        try
        {
            // Input: STORAGE_PROPERTY_QUERY (8 bytes) + STORAGE_PROTOCOL_SPECIFIC_DATA (40 bytes).
            byte[] inBuf = new byte[48];
            BitConverter.GetBytes(50).CopyTo(inBuf, 0);   // PropertyId = StorageDeviceProtocolSpecificProperty
            BitConverter.GetBytes(0).CopyTo(inBuf, 4);    // QueryType = PropertyStandardQuery
            BitConverter.GetBytes(3).CopyTo(inBuf, 8);    // ProtocolType = ProtocolTypeNvme
            BitConverter.GetBytes(2).CopyTo(inBuf, 12);   // DataType = NVMeDataTypeLogPage
            BitConverter.GetBytes(2).CopyTo(inBuf, 16);   // RequestValue = log page 02h (SMART/Health)
            BitConverter.GetBytes(0).CopyTo(inBuf, 20);   // RequestSubValue
            BitConverter.GetBytes(48).CopyTo(inBuf, 24);  // ProtocolDataOffset (from start of specific data)
            BitConverter.GetBytes(512).CopyTo(inBuf, 28); // ProtocolDataLength

            // Output: descriptor header (8) + specific data (40) + 512 bytes of log page.
            byte[] outBuf = new byte[48 + 512];
            uint bytesReturned;
            bool ok = DeviceIoControl(handle, 0x2D1400 /*IOCTL_STORAGE_QUERY_PROPERTY*/, inBuf, (uint)inBuf.Length, outBuf, (uint)outBuf.Length, out bytesReturned, IntPtr.Zero);
            if (!ok)
            {
                throw new IOException("IOCTL_STORAGE_QUERY_PROPERTY failed (error " + Marshal.GetLastWin32Error() + ")");
            }
            if (bytesReturned < 48 + 512)
            {
                throw new IOException("Short NVMe response: " + bytesReturned + " bytes");
            }
            byte[] logPage = new byte[512];
            Array.Copy(outBuf, 48, logPage, 0, 512);
            return logPage;
        }
        finally
        {
            CloseHandle(handle);
        }
    }
}
'@

function Invoke-PcNvmeHealthLogRaw {
    param([Parameter(Mandatory = $true)][int]$PhysicalDriveIndex)
    if (-not ([System.Management.Automation.PSTypeName]'PcNvmeNative').Type) {
        Add-Type -TypeDefinition $script:PcNvmeCSharp -ErrorAction Stop
    }
    return [PcNvmeNative]::QueryNvmeHealthLog($PhysicalDriveIndex)
}

function ConvertFrom-PcNvmeHealthLog {
    # NVMe SMART/Health log page 02h offsets (512 bytes). Fields used:
    #   0   Critical Warning (byte)
    #   1   Composite Temperature (UInt16, Kelvin)
    #   3   Available Spare (byte, percent)
    #   4   Available Spare Threshold (byte, percent)
    #   5   Percentage Used (byte, percent, may exceed 100)
    #   32  Data Units Read (128-bit, in 512000-byte units)
    #   48  Data Units Written (128-bit, in 512000-byte units)
    #   112 Power On Hours (UInt64)
    #   128 Unsafe Shutdowns (UInt64)
    #   176 Media and Data Integrity Errors (UInt64)
    param([Parameter(Mandatory = $true)][byte[]]$Bytes)
    if ($Bytes.Length -lt 512) { throw 'NVMe health log is too short.' }
    $tempK = [int][System.BitConverter]::ToUInt16($Bytes, 1)
    $tempC = $null
    if ($tempK -gt 0) { $tempC = [math]::Round($tempK - 273.15, 0) }
    $readUnits = ConvertFrom-PcNvme128 -Bytes $Bytes -Offset 32
    $writeUnits = ConvertFrom-PcNvme128 -Bytes $Bytes -Offset 48
    return [PSCustomObject]@{
        CriticalWarning    = [int]$Bytes[0]
        TemperatureC       = $tempC
        AvailableSpare     = [int]$Bytes[3]
        SpareThreshold     = [int]$Bytes[4]
        PercentageUsed     = [int]$Bytes[5]
        DataUnitsRead      = $readUnits
        DataUnitsWritten   = $writeUnits
        TotalWrittenTB     = [math]::Round(($writeUnits * 512000) / 1000000000000, 1)
        PowerOnHours       = [long][System.BitConverter]::ToUInt64($Bytes, 112)
        UnsafeShutdowns    = [long][System.BitConverter]::ToUInt64($Bytes, 128)
        MediaErrors        = [long][System.BitConverter]::ToUInt64($Bytes, 176)
    }
}

function ConvertFrom-PcNvme128 {
    param(
        [Parameter(Mandatory = $true)][byte[]]$Bytes,
        [Parameter(Mandatory = $true)][int]$Offset
    )
    $low = [System.BitConverter]::ToUInt64($Bytes, $Offset)
    $high = [System.BitConverter]::ToUInt64($Bytes, $Offset + 8)
    if ($high -eq 0) { return [double]$low }
    return [double]$low + ([double]$high * 18446744073709551616.0)
}

function Get-PcNvmeHealth {
    # Tries physical drives 0..7. Returns the first good healthy NVMe
    # drive found. Records the last failure reason for the caller so
    # -Details can always show one NVMe line, values or a skip reason.
    foreach ($index in 0..7) {
        try {
            $raw = Invoke-PcNvmeHealthLogRaw -PhysicalDriveIndex $index
            if (($null -ne $raw) -and ($raw.Length -ge 512)) {
                $info = ConvertFrom-PcNvmeHealthLog -Bytes ([byte[]]$raw)
                $script:PcNvmeLastError = ''
                return $info
            }
            $script:PcNvmeLastError = 'No NVMe log data was returned.'
        }
        catch {
            $msg = ''
            $typeName = ''
            try { $typeName = $_.Exception.GetType().Name } catch { $typeName = 'Error' }
            try { $msg = ConvertTo-PcSafeText $_.Exception.Message } catch { $msg = '' }
            if ([string]::IsNullOrWhiteSpace($msg)) { $msg = 'query failed' }
            $script:PcNvmeLastError = ($typeName + ': ' + $msg)
        }
    }
    if ([string]::IsNullOrWhiteSpace([string]$script:PcNvmeLastError)) {
        $script:PcNvmeLastError = 'No NVMe drive was found.'
    }
    return $null
}
