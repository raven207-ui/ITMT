# ITMT Enterprise GUI - IT Maintenance & Troubleshooting Tool
# Platform: Windows (PowerShell + WPF) | Mode: Enterprise
# Zero external dependencies - WPF ships with .NET Framework on every Win10/11.

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml | Out-Null

$VERSION   = "3.1"
$MODE      = "Enterprise GUI"

# Cleanup results feed the HTML report; log grid cache backs the live filter.
$script:CLEANUP_STATS = [System.Collections.Generic.List[object]]::new()
$script:logData       = @()

# Async job state
$script:jobPs = $null; $script:jobRs = $null; $script:jobOut = $null
$script:jobIdx = 0; $script:jobTimer = $null; $script:jobLabel = ""; $script:jobBox = $null; $script:jobHandle = $null

# ------ data helpers (shared by GUI + report) ---------------------------------------------------------------------------------------------------------------

function Add-Log ($category, $detail) {
    # Session tracking disabled by design - kept as no-op so call sites stay valid.
}

function Test-IsAdmin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-FolderSizeMB ($path) {
    if (-not (Test-Path $path)) { return 0 }
    [math]::Round((Get-ChildItem $path -Recurse -Force -ErrorAction SilentlyContinue |
        Measure-Object Length -Sum).Sum / 1MB, 1)
}

function Remove-WithCount {
    param([string]$Path, [string]$Label)
    if (-not (Test-Path $Path)) {
        return [PSCustomObject]@{ Label=$Label; Deleted=0; Skipped=0; FreedMB=0; Note="path not found" }
    }
    $before = Get-ChildItem $Path -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer }
    $count  = $before.Count
    $sizeMB = [math]::Round(($before | Measure-Object Length -Sum).Sum / 1MB, 1)
    if ($count -eq 0) {
        return [PSCustomObject]@{ Label=$Label; Deleted=0; Skipped=0; FreedMB=0; Note="already clean" }
    }
    Remove-Item "$Path\*" -Recurse -Force -ErrorAction SilentlyContinue
    $after   = Get-ChildItem $Path -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer }
    $deleted = $count - $after.Count
    [PSCustomObject]@{ Label=$Label; Deleted=$deleted; Skipped=$after.Count; FreedMB=$sizeMB; Note="" }
}

function Get-SystemSummary {
    $cs   = Get-CimInstance Win32_ComputerSystem
    $os   = Get-CimInstance Win32_OperatingSystem
    $cpu  = Get-CimInstance Win32_Processor | Select-Object -First 1
    $bios = Get-CimInstance Win32_BIOS
    $totalRam = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
    $freeRam  = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
    $usedRam  = [math]::Round($totalRam - $freeRam, 1)
    $ramPct   = [math]::Round(($usedRam / $totalRam) * 100, 0)
    $uptime   = (Get-Date) - $os.LastBootUpTime
    [PSCustomObject]@{
        Hostname  = $cs.Name
        Model     = "$($cs.Manufacturer) $($cs.Model)"
        OS        = "$($os.Caption) ($($os.Version))"
        BIOS      = "$($bios.Manufacturer) v$($bios.SMBIOSBIOSVersion)"
        Domain    = $cs.Domain
        CPU       = $cpu.Name
        Cores     = "$($cpu.NumberOfCores)C / $($cpu.NumberOfLogicalProcessors)T"
        RamTotal  = $totalRam
        RamUsed   = $usedRam
        RamPct    = $ramPct
        Uptime    = "$($uptime.Days)d $($uptime.Hours)h $($uptime.Minutes)m"
        LastBoot  = $os.LastBootUpTime
        User      = $env:USERNAME
        IsAdmin   = (Test-IsAdmin)
    }
}

function Get-DiskInfo {
    Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Used -ne $null } | ForEach-Object {
        $total = [math]::Round(($_.Used + $_.Free) / 1GB, 1)
        $used  = [math]::Round($_.Used / 1GB, 1)
        $free  = [math]::Round($_.Free / 1GB, 1)
        $pct   = if ($total -gt 0) { [math]::Round(($used / $total) * 100, 0) } else { 0 }
        [PSCustomObject]@{ Drive=$_.Name; "Total(GB)"=$total; "Used(GB)"=$used; "Free(GB)"=$free; "Used%"=$pct }
    }
}

function Get-BatteryInfo {
    $b = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue
    if (-not $b) { return $null }
    $map = @{1="Discharging";2="AC Power";3="Fully Charged";4="Low";5="Critical";
             6="Charging";7="Charging/High";8="Charging/Low";9="Charging/Critical";10="Undefined";11="Partially Charged"}
    $status = if ($map.ContainsKey([int]$b.BatteryStatus)) { $map[[int]$b.BatteryStatus] } else { "Unknown" }

    $designMwh=$null; $fullMwh=$null; $cycle=$null; $mfr=$null
    $ws = Get-WmiObject -Namespace "root\WMI" -Class BatteryStaticData -ErrorAction SilentlyContinue | Select-Object -First 1
    $wf = Get-WmiObject -Namespace "root\WMI" -Class BatteryFullChargedCapacity -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($ws -and $wf -and $ws.DesignedCapacity -gt 0) {
        $designMwh=$ws.DesignedCapacity; $fullMwh=$wf.FullChargedCapacity; $mfr=$ws.ManufactureName
    } else {
        $rpt = "$env:TEMP\itmt_batrpt.html"
        powercfg /batteryreport /output $rpt 2>&1 | Out-Null
        if (Test-Path $rpt) {
            $h = Get-Content $rpt -Raw -ErrorAction SilentlyContinue
            if ($h) {
                $md = [regex]::Match($h,'DESIGN CAPACITY\s*</span[^>]*>\s*<span[^>]*>\s*([\d,]+)\s*mWh')
                $mf = [regex]::Match($h,'FULL CHARGE CAPACITY\s*</span[^>]*>\s*<span[^>]*>\s*([\d,]+)\s*mWh')
                $mc = [regex]::Match($h,'CYCLE COUNT\s*</span[^>]*>\s*<span[^>]*>\s*([\d,]+)')
                $mm = [regex]::Match($h,'MANUFACTURER\s*</span[^>]*>\s*<span[^>]*>\s*([^<]+)')
                if ($md.Success){$designMwh=[int]($md.Groups[1].Value -replace ',','')}
                if ($mf.Success){$fullMwh=[int]($mf.Groups[1].Value -replace ',','')}
                if ($mc.Success){$cycle=[int]($mc.Groups[1].Value -replace ',','')}
                if ($mm.Success){$mfr=$mm.Groups[1].Value.Trim()}
            }
            Remove-Item $rpt -Force -ErrorAction SilentlyContinue
        }
    }
    $health = if ($designMwh -and $designMwh -gt 0) { [math]::Round($fullMwh/$designMwh*100,1) } else { $null }
    [PSCustomObject]@{
        Charge=$b.EstimatedChargeRemaining; Status=$status
        DesignMwh=$designMwh; FullMwh=$fullMwh; Health=$health
        Wear=if($health){[math]::Round(100-$health,1)}else{$null}
        Cycle=$cycle; Manufacturer=$mfr
    }
}

# ------ XAML ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="ITMT Enterprise" Height="700" Width="1040" MinHeight="560" MinWidth="900"
        WindowStartupLocation="CenterScreen" Background="#F3F4F6">
  <Window.Resources>
    <Style x:Key="Nav" TargetType="Button">
      <Setter Property="Height" Value="46"/>
      <Setter Property="Foreground" Value="#CDD3E1"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="HorizontalContentAlignment" Value="Left"/>
      <Setter Property="Padding" Value="20,0,0,0"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderThickness="3,0,0,0" BorderBrush="Transparent">
              <ContentPresenter VerticalAlignment="Center" HorizontalAlignment="Left" Margin="{TemplateBinding Padding}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="Background" Value="#2A2D43"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Action" TargetType="Button">
      <Setter Property="Background" Value="#0078D4"/>
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="14,8,14,8"/>
      <Setter Property="Margin" Value="0,0,8,8"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="5" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#106EBE"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Background" Value="#9CA3AF"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Danger" TargetType="Button" BasedOn="{StaticResource Action}">
      <Setter Property="Background" Value="#C0392B"/>
    </Style>
    <Style x:Key="Ghost" TargetType="Button" BasedOn="{StaticResource Action}">
      <Setter Property="Background" Value="#4B5563"/>
    </Style>
    <Style x:Key="H1" TargetType="TextBlock">
      <Setter Property="FontSize" Value="20"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Foreground" Value="#1F2937"/>
      <Setter Property="Margin" Value="0,0,0,12"/>
    </Style>
    <Style TargetType="DataGrid">
      <Setter Property="Background" Value="White"/>
      <Setter Property="BorderBrush" Value="#E5E7EB"/>
      <Setter Property="RowBackground" Value="White"/>
      <Setter Property="AlternatingRowBackground" Value="#F9FAFB"/>
      <Setter Property="GridLinesVisibility" Value="Horizontal"/>
      <Setter Property="HorizontalGridLinesBrush" Value="#F0F1F3"/>
      <Setter Property="IsReadOnly" Value="True"/>
      <Setter Property="AutoGenerateColumns" Value="True"/>
      <Setter Property="HeadersVisibility" Value="Column"/>
      <Setter Property="CanUserAddRows" Value="False"/>
      <Setter Property="FontSize" Value="12"/>
    </Style>
  </Window.Resources>

  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- Header -->
    <Border Grid.Row="0" Background="#181825" Padding="18,12">
      <Grid>
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
          <TextBlock Text="ITMT" FontSize="20" FontWeight="Bold" Foreground="#0078D4"/>
          <TextBlock Text="Enterprise" FontSize="20" FontWeight="Light" Foreground="White" Margin="6,0,0,0"/>
        </StackPanel>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
          <TextBlock x:Name="hdrInfo" VerticalAlignment="Center" Foreground="#9CA3AF" FontSize="12"/>
          <Button x:Name="btnElevate" Content="Run as Admin" Style="{StaticResource Action}"
                  Margin="14,0,0,0" Visibility="Collapsed"/>
        </StackPanel>
      </Grid>
    </Border>

    <!-- Body -->
    <Grid Grid.Row="1">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="190"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>

      <!-- Sidebar -->
      <Border Grid.Column="0" Background="#1E1E2E">
        <StackPanel Margin="0,12,0,0">
          <Button x:Name="navDashboard" Style="{StaticResource Nav}" Content="Dashboard"/>
          <Button x:Name="navNetwork"   Style="{StaticResource Nav}" Content="Network"/>
          <Button x:Name="navHealth"    Style="{StaticResource Nav}" Content="System Health"/>
          <Button x:Name="navServices"  Style="{StaticResource Nav}" Content="Services"/>
          <Button x:Name="navLogs"      Style="{StaticResource Nav}" Content="Logs and Events"/>
          <Button x:Name="navRepair"    Style="{StaticResource Nav}" Content="System Repair"/>
          <Button x:Name="navCleanup"   Style="{StaticResource Nav}" Content="Disk Cleanup"/>
          <Button x:Name="navReport"    Style="{StaticResource Nav}" Content="Report"/>
        </StackPanel>
      </Border>

      <!-- Content -->
      <Grid Grid.Column="1" Margin="20">

        <!-- Dashboard -->
        <Grid x:Name="pgDashboard">
          <StackPanel>
            <DockPanel LastChildFill="False">
              <TextBlock Text="Dashboard" Style="{StaticResource H1}"/>
              <Button x:Name="btnDashRefresh" Style="{StaticResource Ghost}" Content="Refresh" DockPanel.Dock="Right"/>
            </DockPanel>
            <WrapPanel x:Name="dashCards"/>
          </StackPanel>
        </Grid>

        <!-- Network -->
        <Grid x:Name="pgNetwork" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <TextBlock Grid.Row="0" Text="Network Diagnostics" Style="{StaticResource H1}"/>
          <StackPanel Grid.Row="1" Orientation="Horizontal" Margin="0,0,0,10">
            <TextBlock Text="Target:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="#374151"/>
            <TextBox x:Name="netTarget" Width="220" Height="30" VerticalContentAlignment="Center" Text="8.8.8.8"/>
            <Button x:Name="btnPing"  Style="{StaticResource Action}" Content="Ping" Margin="10,0,8,0"/>
            <Button x:Name="btnTrace" Style="{StaticResource Action}" Content="Traceroute"/>
            <Button x:Name="btnDns"   Style="{StaticResource Action}" Content="DNS Lookup"/>
            <Button x:Name="btnAdapters" Style="{StaticResource Ghost}" Content="Adapters"/>
            <Button x:Name="btnFlush" Style="{StaticResource Ghost}" Content="Flush DNS"/>
          </StackPanel>
          <TextBox Grid.Row="2" x:Name="netOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="#0B0F19" Foreground="#D1FAE5" Padding="10"/>
        </Grid>

        <!-- Health -->
        <Grid x:Name="pgHealth" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <TextBlock Grid.Row="0" Text="System Health" Style="{StaticResource H1}"/>
          <StackPanel Grid.Row="1" Orientation="Horizontal" Margin="0,0,0,10">
            <Button x:Name="btnBattery"  Style="{StaticResource Action}" Content="Battery and Capacity"/>
            <Button x:Name="btnHardware" Style="{StaticResource Action}" Content="Hardware"/>
            <Button x:Name="btnGpu"      Style="{StaticResource Action}" Content="GPU"/>
            <Button x:Name="btnTopProc"  Style="{StaticResource Ghost}"  Content="Top Processes"/>
            <Button x:Name="btnSoftware" Style="{StaticResource Ghost}"  Content="Installed Software"/>
          </StackPanel>
          <Grid Grid.Row="2">
            <TextBox x:Name="healthOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                     VerticalScrollBarVisibility="Auto" Background="#0B0F19" Foreground="#E0E7FF" Padding="10"/>
            <DataGrid x:Name="healthGrid" Visibility="Collapsed"/>
          </Grid>
        </Grid>

        <!-- Services -->
        <Grid x:Name="pgServices" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <TextBlock Grid.Row="0" Text="Services" Style="{StaticResource H1}"/>
          <StackPanel Grid.Row="1" Orientation="Horizontal" Margin="0,0,0,10">
            <TextBlock Text="Filter:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="#374151"/>
            <TextBox x:Name="svcFilter" Width="200" Height="30" VerticalContentAlignment="Center"/>
            <Button x:Name="btnSvcRefresh" Style="{StaticResource Ghost}"  Content="Load" Margin="10,0,8,0"/>
            <Button x:Name="btnSvcStart"   Style="{StaticResource Action}" Content="Start"/>
            <Button x:Name="btnSvcStop"    Style="{StaticResource Action}" Content="Stop"/>
            <Button x:Name="btnSvcRestart" Style="{StaticResource Action}" Content="Restart"/>
          </StackPanel>
          <DataGrid Grid.Row="2" x:Name="svcGrid"/>
        </Grid>

        <!-- Logs -->
        <Grid x:Name="pgLogs" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <TextBlock Grid.Row="0" Text="Logs and Events" Style="{StaticResource H1}"/>
          <StackPanel Grid.Row="1" Orientation="Horizontal" Margin="0,0,0,10">
            <ComboBox x:Name="logType" Width="220" Height="30" SelectedIndex="0" VerticalContentAlignment="Center">
              <ComboBoxItem Content="System errors (last 50)"/>
              <ComboBoxItem Content="Application errors (last 50)"/>
              <ComboBoxItem Content="System warnings (last 30)"/>
              <ComboBoxItem Content="Failed logins (4625)"/>
              <ComboBoxItem Content="BSOD / critical (41,1001)"/>
              <ComboBoxItem Content="Application crashes (1000)"/>
            </ComboBox>
            <Button x:Name="btnLogLoad" Style="{StaticResource Action}" Content="Load" Margin="10,0,16,0"/>
            <TextBlock Text="Filter:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="#374151"/>
            <TextBox x:Name="logFilter" Width="240" Height="30" VerticalContentAlignment="Center"/>
            <TextBlock x:Name="logCount" VerticalAlignment="Center" Margin="12,0,0,0" Foreground="#6B7280" FontSize="12"/>
          </StackPanel>
          <DataGrid Grid.Row="2" x:Name="logGrid"/>
        </Grid>

        <!-- Repair -->
        <Grid x:Name="pgRepair" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <TextBlock Grid.Row="0" Text="System Repair" Style="{StaticResource H1}"/>
          <TextBlock Grid.Row="1" x:Name="repairAdminWarn" Margin="0,0,0,10" FontSize="12"/>
          <WrapPanel Grid.Row="2" Margin="0,0,0,10">
            <Button x:Name="btnSfc"        Style="{StaticResource Action}" Content="SFC /scannow"/>
            <Button x:Name="btnDismCheck"  Style="{StaticResource Action}" Content="DISM CheckHealth"/>
            <Button x:Name="btnDismScan"   Style="{StaticResource Action}" Content="DISM ScanHealth"/>
            <Button x:Name="btnDismRestore" Style="{StaticResource Danger}" Content="DISM RestoreHealth"/>
            <Button x:Name="btnTcpReset"   Style="{StaticResource Ghost}"  Content="Reset TCP/IP"/>
            <Button x:Name="btnWinsock"    Style="{StaticResource Ghost}"  Content="Reset Winsock"/>
            <Button x:Name="btnLicense"    Style="{StaticResource Ghost}"  Content="License Status"/>
          </WrapPanel>
          <TextBox Grid.Row="3" x:Name="repairOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="#0B0F19" Foreground="#D1FAE5" Padding="10"/>
        </Grid>

        <!-- Cleanup -->
        <Grid x:Name="pgCleanup" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <TextBlock Grid.Row="0" Text="Disk Cleanup and Temp Files" Style="{StaticResource H1}"/>
          <StackPanel Grid.Row="1" Margin="0,0,0,10">
            <CheckBox x:Name="ckUserTemp" Content="User temp (%TEMP%)" Margin="0,3" IsChecked="True"/>
            <CheckBox x:Name="ckWinTemp"  Content="Windows temp (C:\Windows\Temp)" Margin="0,3" IsChecked="True"/>
            <CheckBox x:Name="ckWuCache"  Content="Windows Update cache" Margin="0,3"/>
            <CheckBox x:Name="ckThumbs"   Content="Thumbnail cache" Margin="0,3"/>
            <CheckBox x:Name="ckPrefetch" Content="Prefetch files" Margin="0,3"/>
            <CheckBox x:Name="ckRecycle"  Content="Empty Recycle Bin" Margin="0,3"/>
          </StackPanel>
          <StackPanel Grid.Row="2" Orientation="Horizontal" Margin="0,0,0,10">
            <Button x:Name="btnCalcSizes" Style="{StaticResource Ghost}"  Content="Calculate Sizes"/>
            <Button x:Name="btnClean"     Style="{StaticResource Danger}" Content="Clean Selected"/>
            <Button x:Name="btnCleanmgr"  Style="{StaticResource Ghost}"  Content="Windows Disk Cleanup"/>
          </StackPanel>
          <TextBox Grid.Row="3" x:Name="cleanOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="#0B0F19" Foreground="#FEF3C7" Padding="10"/>
        </Grid>

        <!-- Report -->
        <Grid x:Name="pgReport" Visibility="Collapsed">
          <StackPanel>
            <TextBlock Text="Session Report" Style="{StaticResource H1}"/>
            <TextBlock TextWrapping="Wrap" Foreground="#374151" Margin="0,0,0,14"
                       Text="Generates an HTML system snapshot: summary, disk space, battery health, and any cleanup performed this session. The report opens in your browser and is saved to the Desktop."/>
            <StackPanel Orientation="Horizontal">
              <Button x:Name="btnGenReport" Style="{StaticResource Action}" Content="Generate HTML Report"/>
            </StackPanel>
            <TextBox x:Name="reportOut" Margin="0,14,0,0" Height="320" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                     VerticalScrollBarVisibility="Auto" Background="#0B0F19" Foreground="#E0E7FF" Padding="10"/>
          </StackPanel>
        </Grid>

      </Grid>
    </Grid>

    <!-- Status bar -->
    <Border Grid.Row="2" Background="#E5E7EB" Padding="14,6">
      <DockPanel>
        <TextBlock x:Name="statusText" Text="Ready" Foreground="#374151" FontSize="12" VerticalAlignment="Center"/>
        <TextBlock x:Name="statusRight" DockPanel.Dock="Right" HorizontalAlignment="Right"
                   Foreground="#6B7280" FontSize="12" VerticalAlignment="Center"/>
      </DockPanel>
    </Border>
  </Grid>
</Window>
'@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$win    = [Windows.Markup.XamlReader]::Load($reader)

# Resolve controls
$ctl = {param($n) $win.FindName($n)}
$pages = @{
    Dashboard = & $ctl "pgDashboard"; Network = & $ctl "pgNetwork"; Health = & $ctl "pgHealth"
    Services  = & $ctl "pgServices";  Logs    = & $ctl "pgLogs";    Repair = & $ctl "pgRepair"
    Cleanup   = & $ctl "pgCleanup";   Report  = & $ctl "pgReport"
}

# ------ UI helpers ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

function Set-Status ($text) { (& $ctl "statusText").Text = $text }

function Show-Page ($name) {
    foreach ($k in $pages.Keys) {
        $pages[$k].Visibility = if ($k -eq $name) { "Visible" } else { "Collapsed" }
    }
}

function Add-StatCard ($title, $value, $accent) {
    $border = New-Object System.Windows.Controls.Border
    $border.Background = "White"
    $border.BorderBrush = "#E5E7EB"; $border.BorderThickness = 1
    $border.CornerRadius = 8; $border.Width = 220; $border.Height = 92
    $border.Margin = "0,0,14,14"; $border.Padding = "16,12"
    $sp = New-Object System.Windows.Controls.StackPanel
    $t1 = New-Object System.Windows.Controls.TextBlock
    $t1.Text = $title; $t1.FontSize = 12; $t1.Foreground = "#6B7280"
    $t2 = New-Object System.Windows.Controls.TextBlock
    $t2.Text = $value; $t2.FontSize = 18; $t2.FontWeight = "SemiBold"
    $t2.Foreground = $accent; $t2.Margin = "0,6,0,0"; $t2.TextTrimming = "CharacterEllipsis"
    $sp.Children.Add($t1) | Out-Null; $sp.Children.Add($t2) | Out-Null
    $border.Child = $sp
    (& $ctl "dashCards").Children.Add($border) | Out-Null
}

function Refresh-Dashboard {
    Set-Status "Loading dashboard..."
    (& $ctl "dashCards").Children.Clear()
    $s = Get-SystemSummary
    $disk = Get-DiskInfo | Where-Object Drive -eq "C" | Select-Object -First 1
    $bat  = Get-BatteryInfo
    $ramAccent  = if ($s.RamPct -gt 80) {"#C0392B"} elseif ($s.RamPct -gt 60) {"#B7791F"} else {"#2D9D78"}
    $diskAccent = if ($disk -and $disk."Used%" -gt 85) {"#C0392B"} elseif ($disk -and $disk."Used%" -gt 70) {"#B7791F"} else {"#2D9D78"}
    Add-StatCard "Hostname" $s.Hostname "#1F2937"
    Add-StatCard "Operating System" $s.OS "#1F2937"
    Add-StatCard "CPU" "$($s.Cores)" "#1F2937"
    Add-StatCard "RAM Used" "$($s.RamUsed) / $($s.RamTotal) GB ($($s.RamPct)%)" $ramAccent
    if ($disk) { Add-StatCard "Disk C:" "$($disk.'Free(GB)') GB free ($($disk.'Used%')% used)" $diskAccent }
    if ($bat) {
        $bv = if ($bat.Health) { "$($bat.Charge)%  -  health $($bat.Health)%" } else { "$($bat.Charge)%  -  $($bat.Status)" }
        $ba = if ($bat.Health -and $bat.Health -lt 80) {"#B7791F"} elseif ($bat.Health -and $bat.Health -lt 50) {"#C0392B"} else {"#2D9D78"}
        Add-StatCard "Battery" $bv $ba
    }
    Add-StatCard "Uptime" $s.Uptime "#1F2937"
    Add-StatCard "Admin Rights" $(if ($s.IsAdmin){"Yes"}else{"No"}) $(if ($s.IsAdmin){"#2D9D78"}else{"#C0392B"})
    Set-Status "Ready"
}

# Async runner for long ops (keeps UI responsive)
function Invoke-LongOp {
    param([string]$Command, $OutBox, [string]$Label)
    if ($script:jobPs) { Set-Status "A task is already running..."; return }
    $OutBox.AppendText("`r`n=== $Label ===`r`n")
    Set-Status "Running: $Label ..."
    Add-Log "Repair" "$Label started"
    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $ps.AddScript($Command) | Out-Null
    $inp = New-Object System.Management.Automation.PSDataCollection[psobject]; $inp.Complete()
    $script:jobOut = New-Object System.Management.Automation.PSDataCollection[psobject]
    $script:jobIdx = 0; $script:jobBox = $OutBox; $script:jobLabel = $Label
    $script:jobPs = $ps; $script:jobRs = $rs
    $script:jobHandle = $ps.BeginInvoke($inp, $script:jobOut)
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(350)
    $t.Add_Tick({
        while ($script:jobIdx -lt $script:jobOut.Count) {
            $line = $script:jobOut[$script:jobIdx]
            if ($null -ne $line) { $script:jobBox.AppendText($line.ToString() + "`r`n") }
            $script:jobIdx++
        }
        $script:jobBox.ScrollToEnd()
        if ($script:jobHandle.IsCompleted) {
            $script:jobTimer.Stop()
            try { $script:jobPs.EndInvoke($script:jobHandle) } catch {}
            $script:jobPs.Dispose(); $script:jobRs.Close()
            $script:jobPs = $null
            $script:jobBox.AppendText("=== $($script:jobLabel) complete ===`r`n`r`n")
            Add-Log "Repair" "$($script:jobLabel) completed"
            Set-Status "Ready"
        }
    })
    $script:jobTimer = $t; $t.Start()
}

# ------ wire: navigation ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

(& $ctl "navDashboard").Add_Click({ Show-Page "Dashboard"; Refresh-Dashboard })
(& $ctl "navNetwork").Add_Click({ Show-Page "Network" })
(& $ctl "navHealth").Add_Click({ Show-Page "Health" })
(& $ctl "navServices").Add_Click({ Show-Page "Services" })
(& $ctl "navLogs").Add_Click({ Show-Page "Logs" })
(& $ctl "navRepair").Add_Click({
    Show-Page "Repair"
    $w = & $ctl "repairAdminWarn"
    if (Test-IsAdmin) { $w.Text = "Running as Administrator - repair operations available."; $w.Foreground = "#2D9D78" }
    else { $w.Text = "NOT running as Administrator - SFC/DISM and resets will fail. Relaunch elevated."; $w.Foreground = "#C0392B" }
})
(& $ctl "navCleanup").Add_Click({ Show-Page "Cleanup" })
(& $ctl "navReport").Add_Click({ Show-Page "Report" })

# ------ wire: dashboard ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

(& $ctl "btnDashRefresh").Add_Click({ Refresh-Dashboard })

# ------ wire: network ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

(& $ctl "btnPing").Add_Click({
    $t = (& $ctl "netTarget").Text; $o = & $ctl "netOut"
    Add-Log "Network" "Ping $t"; Invoke-LongOp -Command "ping -n 4 '$t'" -OutBox $o -Label "Ping $t"
})
(& $ctl "btnTrace").Add_Click({
    $t = (& $ctl "netTarget").Text; $o = & $ctl "netOut"
    Add-Log "Network" "Traceroute $t"; Invoke-LongOp -Command "tracert '$t'" -OutBox $o -Label "Traceroute $t"
})
(& $ctl "btnDns").Add_Click({
    $t = (& $ctl "netTarget").Text; $o = & $ctl "netOut"
    Add-Log "Network" "DNS lookup $t"
    $o.AppendText("`r`n=== DNS Lookup $t ===`r`n")
    try { (Resolve-DnsName $t -ErrorAction Stop | Out-String) | ForEach-Object { $o.AppendText($_) } }
    catch { $o.AppendText("No result: $($_.Exception.Message)`r`n") }
    $o.ScrollToEnd()
})
(& $ctl "btnAdapters").Add_Click({
    $o = & $ctl "netOut"; Add-Log "Network" "View adapters"
    $o.AppendText("`r`n=== Network Adapters ===`r`n")
    $txt = Get-NetAdapter | Where-Object Status -eq Up |
        Format-Table Name, InterfaceDescription, LinkSpeed, MacAddress -AutoSize | Out-String
    $txt += Get-NetIPAddress | Where-Object AddressFamily -eq IPv4 |
        Format-Table InterfaceAlias, IPAddress, PrefixLength -AutoSize | Out-String
    $o.AppendText($txt); $o.ScrollToEnd()
})
(& $ctl "btnFlush").Add_Click({
    $o = & $ctl "netOut"; Add-Log "Network" "Flushed DNS cache"
    $o.AppendText("`r`n=== Flush DNS ===`r`n"); $o.AppendText((ipconfig /flushdns | Out-String)); $o.ScrollToEnd()
})

# ------ wire: health ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

function Show-HealthText ($text) {
    (& $ctl "healthGrid").Visibility = "Collapsed"
    $b = & $ctl "healthOut"; $b.Visibility = "Visible"; $b.Text = $text
}
function Show-HealthGrid ($data) {
    (& $ctl "healthOut").Visibility = "Collapsed"
    $g = & $ctl "healthGrid"; $g.Visibility = "Visible"; $g.ItemsSource = @($data)
}

(& $ctl "btnBattery").Add_Click({
    Add-Log "Health" "Viewed battery"
    $b = Get-BatteryInfo
    if (-not $b) { Show-HealthText "No battery detected (desktop or VM)."; return }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("BATTERY STATUS")
    [void]$sb.AppendLine("  Charge : $($b.Charge)%")
    [void]$sb.AppendLine("  Status : $($b.Status)")
    if ($b.DesignMwh) {
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("CAPACITY")
        [void]$sb.AppendLine(("  Design capacity  : {0} mWh ({1} Wh)" -f $b.DesignMwh, [math]::Round($b.DesignMwh/1000,1)))
        [void]$sb.AppendLine(("  Full charge cap. : {0} mWh ({1} Wh)" -f $b.FullMwh, [math]::Round($b.FullMwh/1000,1)))
        [void]$sb.AppendLine(("  Battery health   : {0}%  (wear {1}%)" -f $b.Health, $b.Wear))
        if ($b.Cycle)        { [void]$sb.AppendLine("  Cycle count      : $($b.Cycle)") }
        if ($b.Manufacturer) { [void]$sb.AppendLine("  Manufacturer     : $($b.Manufacturer)") }
    } else {
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("  Capacity data unavailable - relaunch as Administrator for powercfg data.")
    }
    Show-HealthText $sb.ToString()
})
(& $ctl "btnHardware").Add_Click({
    Add-Log "Health" "Viewed hardware"
    $s = Get-SystemSummary
    $t = "HARDWARE`r`n  Hostname : $($s.Hostname)`r`n  Model    : $($s.Model)`r`n  OS       : $($s.OS)`r`n  BIOS     : $($s.BIOS)`r`n  CPU      : $($s.CPU)`r`n  Cores    : $($s.Cores)`r`n  RAM      : $($s.RamTotal) GB`r`n  Domain   : $($s.Domain)`r`n  Uptime   : $($s.Uptime)"
    Show-HealthText $t
})
(& $ctl "btnGpu").Add_Click({
    Add-Log "Health" "Viewed GPU"
    $g = Get-CimInstance Win32_VideoController | Select-Object Name,
        @{N="VRAM(MB)";E={[math]::Round($_.AdapterRAM/1MB,0)}}, DriverVersion,
        @{N="Resolution";E={"$($_.CurrentHorizontalResolution)x$($_.CurrentVerticalResolution)"}}
    Show-HealthGrid $g
})
(& $ctl "btnTopProc").Add_Click({
    Add-Log "Health" "Viewed top processes"
    $p = Get-Process | Sort-Object WorkingSet -Descending | Select-Object -First 25 |
        Select-Object Id, ProcessName, @{N="RAM(MB)";E={[math]::Round($_.WorkingSet/1MB,1)}}, CPU
    Show-HealthGrid $p
})
(& $ctl "btnSoftware").Add_Click({
    Add-Log "Health" "Viewed installed software"
    $sw = @(
        Get-ItemProperty "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
        Get-ItemProperty "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
    ) | Where-Object { $_.DisplayName } | Select-Object DisplayName, DisplayVersion, Publisher |
        Sort-Object DisplayName -Unique
    Show-HealthGrid $sw
})

# ------ wire: services ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

function Load-Services {
    $f = (& $ctl "svcFilter").Text
    $svcs = Get-Service | Sort-Object Status, Name
    if ($f) { $svcs = $svcs | Where-Object { $_.Name -like "*$f*" -or $_.DisplayName -like "*$f*" } }
    (& $ctl "svcGrid").ItemsSource = @($svcs | Select-Object Name, DisplayName, Status, StartType)
    Set-Status "Loaded $(@($svcs).Count) services"
}
function Selected-Service { $row = (& $ctl "svcGrid").SelectedItem; if ($row) { $row.Name } else { $null } }

(& $ctl "btnSvcRefresh").Add_Click({ Load-Services })
(& $ctl "btnSvcStart").Add_Click({
    $n = Selected-Service; if (-not $n) { Set-Status "Select a service first"; return }
    try { Start-Service -Name $n -ErrorAction Stop; Add-Log "Services" "Started: $n"; Set-Status "Started: $n"; Load-Services }
    catch { Set-Status "Error: $($_.Exception.Message)" }
})
(& $ctl "btnSvcStop").Add_Click({
    $n = Selected-Service; if (-not $n) { Set-Status "Select a service first"; return }
    if ([System.Windows.MessageBox]::Show("Stop service '$n'?","Confirm","YesNo","Warning") -eq "Yes") {
        try { Stop-Service -Name $n -Force -ErrorAction Stop; Add-Log "Services" "Stopped: $n"; Set-Status "Stopped: $n"; Load-Services }
        catch { Set-Status "Error: $($_.Exception.Message)" }
    }
})
(& $ctl "btnSvcRestart").Add_Click({
    $n = Selected-Service; if (-not $n) { Set-Status "Select a service first"; return }
    if ([System.Windows.MessageBox]::Show("Restart service '$n'?","Confirm","YesNo","Warning") -eq "Yes") {
        try { Restart-Service -Name $n -Force -ErrorAction Stop; Add-Log "Services" "Restarted: $n"; Set-Status "Restarted: $n"; Load-Services }
        catch { Set-Status "Error: $($_.Exception.Message)" }
    }
})

# ------ wire: logs ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

function Apply-LogFilter {
    $f    = (& $ctl "logFilter").Text
    $grid = & $ctl "logGrid"
    if ([string]::IsNullOrWhiteSpace($f)) {
        $grid.ItemsSource = @($script:logData)
    } else {
        $filtered = $script:logData | Where-Object {
            $obj = $_
            @($obj.PSObject.Properties | Where-Object { $_.Value -and $_.Value.ToString() -like "*$f*" }).Count -gt 0
        }
        $grid.ItemsSource = @($filtered)
    }
    (& $ctl "logCount").Text = "$(@($grid.ItemsSource).Count) / $(@($script:logData).Count) shown"
}

(& $ctl "btnLogLoad").Add_Click({
    $idx = (& $ctl "logType").SelectedIndex
    Set-Status "Loading logs..."
    $data = switch ($idx) {
        0 { Get-EventLog -LogName System -EntryType Error -Newest 50 | Select-Object TimeGenerated, Source, EventID, Message }
        1 { Get-EventLog -LogName Application -EntryType Error -Newest 50 | Select-Object TimeGenerated, Source, EventID, Message }
        2 { Get-EventLog -LogName System -EntryType Warning -Newest 30 | Select-Object TimeGenerated, Source, EventID, Message }
        3 { Get-WinEvent -FilterHashtable @{LogName="Security";Id=4625} -MaxEvents 50 -ErrorAction SilentlyContinue |
              Select-Object TimeCreated, @{N="Info";E={$_.Message.Substring(0,[Math]::Min(200,$_.Message.Length))}} }
        4 { Get-WinEvent -FilterHashtable @{LogName="System";Id=@(41,1001)} -MaxEvents 20 -ErrorAction SilentlyContinue |
              Select-Object TimeCreated, Id, ProviderName, @{N="Message";E={$_.Message.Substring(0,[Math]::Min(200,$_.Message.Length))}} }
        5 { Get-WinEvent -FilterHashtable @{LogName="Application";Id=1000} -MaxEvents 30 -ErrorAction SilentlyContinue |
              Select-Object TimeCreated, @{N="Application";E={$_.Properties[0].Value}}, @{N="Module";E={$_.Properties[3].Value}} }
    }
    $script:logData = @($data)
    Apply-LogFilter
    Set-Status "Loaded $(@($script:logData).Count) entries"
})

(& $ctl "logFilter").Add_TextChanged({ Apply-LogFilter })

# ------ wire: repair ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

(& $ctl "btnSfc").Add_Click({ Invoke-LongOp -Command "sfc /scannow" -OutBox (& $ctl "repairOut") -Label "SFC /scannow" })
(& $ctl "btnDismCheck").Add_Click({ Invoke-LongOp -Command "DISM /Online /Cleanup-Image /CheckHealth" -OutBox (& $ctl "repairOut") -Label "DISM CheckHealth" })
(& $ctl "btnDismScan").Add_Click({ Invoke-LongOp -Command "DISM /Online /Cleanup-Image /ScanHealth" -OutBox (& $ctl "repairOut") -Label "DISM ScanHealth" })
(& $ctl "btnDismRestore").Add_Click({
    if ([System.Windows.MessageBox]::Show("Run DISM /RestoreHealth? Takes 10-30 min and needs internet.","Confirm","YesNo","Warning") -eq "Yes") {
        Invoke-LongOp -Command "DISM /Online /Cleanup-Image /RestoreHealth" -OutBox (& $ctl "repairOut") -Label "DISM RestoreHealth"
    }
})
(& $ctl "btnTcpReset").Add_Click({
    if ([System.Windows.MessageBox]::Show("Reset TCP/IP stack? Reboot recommended after.","Confirm","YesNo","Warning") -eq "Yes") {
        Invoke-LongOp -Command "netsh int ip reset" -OutBox (& $ctl "repairOut") -Label "Reset TCP/IP"
    }
})
(& $ctl "btnWinsock").Add_Click({
    if ([System.Windows.MessageBox]::Show("Reset Winsock catalog? Reboot recommended after.","Confirm","YesNo","Warning") -eq "Yes") {
        Invoke-LongOp -Command "netsh winsock reset" -OutBox (& $ctl "repairOut") -Label "Reset Winsock"
    }
})
(& $ctl "btnLicense").Add_Click({
    Invoke-LongOp -Command "cscript //Nologo `"$env:SystemRoot\System32\slmgr.vbs`" /xpr" -OutBox (& $ctl "repairOut") -Label "License Status"
})

# ------ wire: cleanup ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

(& $ctl "btnCalcSizes").Add_Click({
    $o = & $ctl "cleanOut"; $o.Text = "Calculating...`r`n"
    $o.AppendText(("  User Temp        : {0} MB`r`n" -f (Get-FolderSizeMB $env:TEMP)))
    $o.AppendText(("  Windows Temp     : {0} MB`r`n" -f (Get-FolderSizeMB "C:\Windows\Temp")))
    $o.AppendText(("  WU Cache         : {0} MB`r`n" -f (Get-FolderSizeMB "C:\Windows\SoftwareDistribution\Download")))
    $o.AppendText(("  Prefetch         : {0} MB`r`n" -f (Get-FolderSizeMB "C:\Windows\Prefetch")))
})
(& $ctl "btnClean").Add_Click({
    if ([System.Windows.MessageBox]::Show("Delete the selected cache/temp files?","Confirm cleanup","YesNo","Warning") -ne "Yes") { return }
    $o = & $ctl "cleanOut"; $o.AppendText("`r`n=== Cleanup ===`r`n")
    $results = @()
    if ((& $ctl "ckUserTemp").IsChecked) { $results += Remove-WithCount -Path $env:TEMP -Label "User Temp" }
    if ((& $ctl "ckWinTemp").IsChecked)  { $results += Remove-WithCount -Path "C:\Windows\Temp" -Label "Windows Temp" }
    if ((& $ctl "ckWuCache").IsChecked)  {
        Stop-Service wuauserv -Force -ErrorAction SilentlyContinue
        $results += Remove-WithCount -Path "C:\Windows\SoftwareDistribution\Download" -Label "WU Cache"
        Start-Service wuauserv -ErrorAction SilentlyContinue
    }
    if ((& $ctl "ckThumbs").IsChecked) {
        $tp = "$env:LOCALAPPDATA\Microsoft\Windows\Explorer"
        $bf = Get-ChildItem $tp -Filter "thumbcache_*.db" -ErrorAction SilentlyContinue
        $sz = [math]::Round(($bf | Measure-Object Length -Sum).Sum/1MB,1); $del=0;$sk=0
        foreach ($f in $bf) { try { Remove-Item $f.FullName -Force -ErrorAction Stop; $del++ } catch { $sk++ } }
        $results += [PSCustomObject]@{ Label="Thumbnail Cache"; Deleted=$del; Skipped=$sk; FreedMB=$sz; Note="" }
    }
    if ((& $ctl "ckPrefetch").IsChecked) { $results += Remove-WithCount -Path "C:\Windows\Prefetch" -Label "Prefetch" }
    if ((& $ctl "ckRecycle").IsChecked)  {
        Clear-RecycleBin -Force -ErrorAction SilentlyContinue
        Add-Log "Cleanup" "Emptied Recycle Bin"
        $o.AppendText("  Recycle Bin emptied`r`n")
    }
    foreach ($r in $results) {
        $script:CLEANUP_STATS.Add($r)
        Add-Log "Cleanup" "$($r.Label): $($r.Deleted) deleted, $($r.FreedMB) MB freed"
        if ($r.Note) { $o.AppendText(("  {0,-18}: {1}`r`n" -f $r.Label, $r.Note)) }
        else { $o.AppendText(("  {0,-18}: {1} files deleted, {2} skipped, {3} MB freed`r`n" -f $r.Label, $r.Deleted, $r.Skipped, $r.FreedMB)) }
    }
    $totDel = ($results | Measure-Object Deleted -Sum).Sum
    $totMB  = [math]::Round(($results | Measure-Object FreedMB -Sum).Sum,1)
    $o.AppendText("  ----------------------------------------`r`n")
    $o.AppendText(("  TOTAL: {0} files deleted, {1} MB freed`r`n" -f $totDel, $totMB))
    $o.ScrollToEnd()
    Set-Status "Cleanup complete: $totMB MB freed"
})
(& $ctl "btnCleanmgr").Add_Click({ Add-Log "Cleanup" "Launched cleanmgr"; Start-Process cleanmgr })

# ------ wire: report ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

function New-HtmlReport {
    $s    = Get-SystemSummary
    $disk = Get-DiskInfo
    $bat  = Get-BatteryInfo
    $now  = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'

    $diskRows = ($disk | ForEach-Object {
        $cls = if ($_."Used%" -gt 85) {"crit"} elseif ($_."Used%" -gt 70) {"warn"} else {"ok"}
        "<tr><td>$($_.Drive):</td><td>$($_.'Total(GB)')</td><td>$($_.'Used(GB)')</td><td>$($_.'Free(GB)')</td><td class='$cls'>$($_.'Used%')%</td></tr>"
    }) -join "`n"

    $batBlock = if ($bat) {
        $hcls = if ($bat.Health -and $bat.Health -lt 50) {"crit"} elseif ($bat.Health -and $bat.Health -lt 80) {"warn"} else {"ok"}
        $cap = if ($bat.DesignMwh) {
            "<tr><td>Design capacity</td><td>$($bat.DesignMwh) mWh</td></tr>
             <tr><td>Full charge capacity</td><td>$($bat.FullMwh) mWh</td></tr>
             <tr><td>Health</td><td class='$hcls'>$($bat.Health)% (wear $($bat.Wear)%)</td></tr>" +
            $(if ($bat.Cycle) {"<tr><td>Cycle count</td><td>$($bat.Cycle)</td></tr>"} else {""})
        } else { "<tr><td colspan='2'>Capacity data unavailable (needs admin)</td></tr>" }
        "<h2>Battery</h2><table><tr><td>Charge</td><td>$($bat.Charge)% ($($bat.Status))</td></tr>$cap</table>"
    } else { "" }

    $cleanRows = if ($script:CLEANUP_STATS.Count) {
        $rows = ($script:CLEANUP_STATS | ForEach-Object {
            "<tr><td>$($_.Label)</td><td>$($_.Deleted)</td><td>$($_.Skipped)</td><td>$($_.FreedMB)</td></tr>"
        }) -join "`n"
        $td = ($script:CLEANUP_STATS | Measure-Object Deleted -Sum).Sum
        $tm = [math]::Round(($script:CLEANUP_STATS | Measure-Object FreedMB -Sum).Sum,1)
        "<h2>Cleanup Summary</h2><table><tr><th>Location</th><th>Deleted</th><th>Skipped</th><th>MB Freed</th></tr>
         $rows<tr class='total'><td>TOTAL</td><td>$td</td><td></td><td>$tm</td></tr></table>"
    } else { "" }

    @"
<!DOCTYPE html><html><head><meta charset='utf-8'><title>ITMT Report - $($s.Hostname)</title>
<style>
*{box-sizing:border-box} body{font-family:'Segoe UI',Arial,sans-serif;margin:0;background:#f3f4f6;color:#1f2937}
.wrap{max-width:900px;margin:0 auto;padding:30px}
.head{background:#181825;color:#fff;padding:24px 30px;border-radius:10px;margin-bottom:24px}
.head h1{margin:0;font-size:24px} .head h1 span{color:#0078D4}
.head .meta{color:#9ca3af;font-size:13px;margin-top:6px}
.card{background:#fff;border:1px solid #e5e7eb;border-radius:10px;padding:20px 24px;margin-bottom:20px}
h2{font-size:16px;margin:0 0 12px;color:#111827;border-bottom:2px solid #0078D4;padding-bottom:6px;display:inline-block}
table{width:100%;border-collapse:collapse;margin-top:6px;font-size:13px}
th,td{text-align:left;padding:7px 10px;border-bottom:1px solid #f0f1f3}
th{background:#f9fafb;color:#374151;font-weight:600}
.ok{color:#2D9D78;font-weight:600}.warn{color:#B7791F;font-weight:600}.crit{color:#C0392B;font-weight:600}
.total td{font-weight:700;border-top:2px solid #d1d5db}
.foot{text-align:center;color:#9ca3af;font-size:12px;margin-top:10px}
</style></head><body><div class='wrap'>
<div class='head'><h1>ITMT <span>Enterprise</span> - Session Report</h1>
<div class='meta'>Host: $($s.Hostname) &nbsp;|&nbsp; User: $($s.User) &nbsp;|&nbsp; Generated: $now</div></div>

<div class='card'><h2>System Summary</h2><table>
<tr><td>Model</td><td>$($s.Model)</td></tr>
<tr><td>Operating System</td><td>$($s.OS)</td></tr>
<tr><td>BIOS</td><td>$($s.BIOS)</td></tr>
<tr><td>CPU</td><td>$($s.CPU) ($($s.Cores))</td></tr>
<tr><td>RAM</td><td>$($s.RamUsed) / $($s.RamTotal) GB used ($($s.RamPct)%)</td></tr>
<tr><td>Uptime</td><td>$($s.Uptime) (since $($s.LastBoot))</td></tr>
<tr><td>Domain</td><td>$($s.Domain)</td></tr>
<tr><td>Admin rights</td><td>$(if($s.IsAdmin){'Yes'}else{'No'})</td></tr>
</table></div>

<div class='card'><h2>Disk Space</h2><table>
<tr><th>Drive</th><th>Total GB</th><th>Used GB</th><th>Free GB</th><th>Used %</th></tr>
$diskRows</table></div>

$(if($batBlock){"<div class='card'>$batBlock</div>"})

$(if($cleanRows){"<div class='card'>$cleanRows</div>"})

<div class='foot'>Generated by ITMT Enterprise v$VERSION</div>
</div></body></html>
"@
}

(& $ctl "btnGenReport").Add_Click({
    Add-Type -AssemblyName System.Web | Out-Null
    $html = New-HtmlReport
    $path = "$env:USERPROFILE\Desktop\ITMT_Report_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
    $html | Set-Content -Path $path -Encoding UTF8
    Add-Log "Report" "Generated HTML report: $path"
    (& $ctl "reportOut").Text = "Report saved to:`r`n$path`r`n`r`nOpening in browser..."
    Start-Process $path
    Set-Status "Report generated"
})

# ------ startup ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

(& $ctl "hdrInfo").Text  = "$env:COMPUTERNAME  /  $env:USERNAME   -   v$VERSION"
(& $ctl "statusRight").Text = if (Test-IsAdmin) { "Administrator" } else { "Standard user" }
# Show the elevate button only when not running as admin
if (-not (Test-IsAdmin)) {
    (& $ctl "btnElevate").Visibility = "Visible"
    (& $ctl "btnElevate").Add_Click({
        try {
            $scriptPath = $PSCommandPath
            Start-Process powershell.exe -Verb RunAs -ArgumentList @(
                "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$scriptPath`""
            )
            $win.Close()
        } catch {
            [System.Windows.MessageBox]::Show("Elevation cancelled or failed.","Run as Admin","OK","Information") | Out-Null
        }
    })
}

Refresh-Dashboard

$win.ShowDialog() | Out-Null
