# ITMT Personal GUI - IT Maintenance & Troubleshooting Tool
# Platform: Windows (PowerShell + WPF) | Mode: Personal
# Zero external dependencies - WPF ships with .NET Framework on every Win10/11.
# Built on the Enterprise GUI foundation, minus managed-device features
# (no Intune/dsregcmd/BitLocker), plus home-user extras: browser-cache cleanup,
# app debloat, WiFi passwords / speed test / public IP, power plans & quick fixes.
#
# This is the ENTRY script: window definition + event wiring. It dot-sources, from the
# same folder:
#   itmt-lib.ps1       - pure renderers + validators      (shared, unit-tested)
#   itmt-triage.ps1    - deep triage reads                (shared)
#   itmt-data.ps1      - live reads + cleanup actions     (shared)
#   itmt-per-data.ps1  - Personal-only reads and actions
#   itmt-ui.ps1        - WPF helpers + async engine       (shared)

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml | Out-Null
# Microsoft.VisualBasic ships in the .NET Framework GAC on every Windows (inbox) -
# its InputBox is the guarded trio's simple path/drive prompt (v1.15).
Add-Type -AssemblyName Microsoft.VisualBasic | Out-Null

# Modules. Fail clearly when the package was only partly extracted.
$script:ModuleDir   = $PSScriptRoot
$script:ReadModules = [string[]]('itmt-lib.ps1','itmt-triage.ps1','itmt-data.ps1','itmt-per-data.ps1')   # loaded by every async runspace too
foreach ($m in ($script:ReadModules + 'itmt-ui.ps1')) {
    $mp = Join-Path $PSScriptRoot $m
    if (-not (Test-Path -LiteralPath $mp)) {
        [System.Windows.MessageBox]::Show("Required file not found:`r`n$mp`r`n`r`nRe-extract the full ITMT package.","ITMT - missing file","OK","Error") | Out-Null
        exit 1
    }
    . $mp
}

$VERSION   = "1.20"
$MODE      = "Personal GUI"

# ------ theme state ------------------------------------------------------------
# The shared palette ($script:THEMES), the level->color mappers (Get-PillColors /
# Get-LevelColor) and the threshold classifier (Get-MetricLevel) all live in
# itmt-lib.ps1 - one unit-tested source for both editions.
$script:T         = $script:THEMES.Dark
$script:ThemeName = 'Dark'
$script:ThemeFile = Join-Path $env:APPDATA 'ITMT\theme.txt'
$script:ToolViewFile = Join-Path $env:APPDATA 'ITMT\alltools-personal.txt'   # 'Show all tools' switch
$script:AllTools = $false                          # default until the user changes it

# Brushes that the XAML references via DynamicResource and we swap at runtime.
$script:ThemeBrushKeys = 'ContentBg','CardBg','CardBorder','TextPrimary','TextMuted','Divider','StatusBg','GridBg','GridAltRow','GridLine'

$script:BrushConv = New-Object System.Windows.Media.BrushConverter

# Cleanup results feed the HTML report; log grid cache backs the live filter.
$script:CLEANUP_STATS = [System.Collections.Generic.List[object]]::new()
$script:logData       = @()
$script:DIAG          = $null   # set by the Collect handler (Get-PersonalDiagnostics); feeds report
$script:SNAP_A        = $null   # before/after baseline snapshot
$script:startupItems  = @()     # Optimize tab: startup manager cache
$script:appxItems     = @()     # Apps tab: installed packages cache

# The shared UI module logs state changes; Personal keeps no action log (it is the
# Enterprise ticket trail), so this is deliberately a no-op.
function Write-ActionLog ($message) { }

# ------ XAML ------------------------------------------------------------------

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="ITMT Personal" Height="700" Width="1040" MinHeight="560" MinWidth="900"
        WindowStartupLocation="CenterScreen" Background="{DynamicResource ContentBg}">
  <Window.Resources>
    <!-- design tokens. Type ramp: 10.5 section labels / 11 grid headers / 12 body,
         consoles, status bar / 13 controls, KV rows / 15 nav icons / 18 titles /
         21 stat-card values. Status colors live in itmt-lib.ps1 ($script:THEMES). -->
    <!-- nav rail: static - the rail stays dark in both themes -->
    <SolidColorBrush x:Key="SideBg"        Color="#0F1117"/>
    <SolidColorBrush x:Key="SideText"      Color="#8B93A7"/>
    <SolidColorBrush x:Key="SideTextOn"    Color="#E6ECF7"/>
    <SolidColorBrush x:Key="SideHover"     Color="#161A22"/>
    <SolidColorBrush x:Key="SideDivider"   Color="#1B1F2A"/>
    <SolidColorBrush x:Key="Accent"        Color="#4F8EF7"/>
    <SolidColorBrush x:Key="AccentTint"    Color="#172238"/>
    <!-- button fills: darker than Accent so 13px white text passes WCAG 4.5:1.
         The three fills ARE the safety code the Dashboard legend documents:
         BtnGhost = supporting, BtnPrimary = primary action, BtnDanger = changes your PC. -->
    <SolidColorBrush x:Key="BtnPrimary"    Color="#3565D6"/>
    <SolidColorBrush x:Key="BtnDanger"     Color="#C0392B"/>
    <SolidColorBrush x:Key="BtnGhost"      Color="#5B6472"/>
    <!-- sidebar dot states (on the always-dark rail, so they stay static) -->
    <SolidColorBrush x:Key="Ok"            Color="#2D9D78"/>
    <SolidColorBrush x:Key="Warn"          Color="#C08A1E"/>
    <!-- consoles: deliberately terminal-dark in BOTH themes -->
    <SolidColorBrush x:Key="ConsoleBg"     Color="#0B0F19"/>
    <SolidColorBrush x:Key="ConsoleFg"     Color="#E0E7FF"/>
    <!-- content-zone tokens: dark defaults; Apply-Theme swaps these at runtime -->
    <SolidColorBrush x:Key="ContentBg"     Color="#0E1016"/>
    <SolidColorBrush x:Key="CardBg"        Color="#171A23"/>
    <SolidColorBrush x:Key="CardBorder"    Color="#242938"/>
    <SolidColorBrush x:Key="Divider"       Color="#242938"/>
    <SolidColorBrush x:Key="TextPrimary"   Color="#E6E9EF"/>
    <SolidColorBrush x:Key="TextMuted"     Color="#9AA3B5"/>
    <SolidColorBrush x:Key="StatusBg"      Color="#0B0D12"/>
    <SolidColorBrush x:Key="GridBg"        Color="#171A23"/>
    <SolidColorBrush x:Key="GridAltRow"    Color="#1B1F2A"/>
    <SolidColorBrush x:Key="GridLine"      Color="#242938"/>
    <FontFamily x:Key="UiFont">Segoe UI</FontFamily>

    <Style x:Key="Nav" TargetType="Button">
      <Setter Property="Height" Value="36"/>
      <Setter Property="ToolTipService.InitialShowDelay" Value="400"/>
      <Setter Property="ToolTipService.ShowDuration" Value="20000"/>
      <Setter Property="Foreground" Value="{StaticResource SideText}"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderBrush" Value="Transparent"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderThickness="3,0,0,0" BorderBrush="{TemplateBinding BorderBrush}">
              <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="17,0,0,0">
                <TextBlock Text="{TemplateBinding Tag}" FontFamily="Segoe MDL2 Assets" FontSize="15" Width="26"
                           Foreground="{TemplateBinding Foreground}" VerticalAlignment="Center"/>
                <ContentPresenter VerticalAlignment="Center"/>
              </StackPanel>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="{StaticResource SideHover}"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="NavActive" TargetType="Button" BasedOn="{StaticResource Nav}">
      <Setter Property="Foreground" Value="{StaticResource SideTextOn}"/>
      <Setter Property="Background" Value="{StaticResource AccentTint}"/>
      <Setter Property="BorderBrush" Value="{StaticResource Accent}"/>
    </Style>
    <Style x:Key="NavSection" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#7A8296"/>
      <Setter Property="FontSize" Value="10.5"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="Margin" Value="20,12,0,4"/>
    </Style>
    <!-- toolbar category caption: left column of the grouped button rows -->
    <Style x:Key="ToolCap" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{DynamicResource TextMuted}"/>
      <Setter Property="FontSize" Value="10.5"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="Margin" Value="0,9,14,0"/>
      <Setter Property="VerticalAlignment" Value="Top"/>
    </Style>

    <Style x:Key="Action" TargetType="Button">
      <Setter Property="Background" Value="{StaticResource BtnPrimary}"/>
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Padding" Value="14,8,14,8"/>
      <Setter Property="Margin" Value="0,0,8,8"/>
      <Setter Property="ToolTipService.InitialShowDelay" Value="400"/>
      <Setter Property="ToolTipService.ShowDuration" Value="20000"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.88"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Background" Value="#9CA3AF"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Danger" TargetType="Button" BasedOn="{StaticResource Action}">
      <Setter Property="Background" Value="{StaticResource BtnDanger}"/>
    </Style>
    <Style x:Key="Ghost" TargetType="Button" BasedOn="{StaticResource Action}">
      <Setter Property="Background" Value="{StaticResource BtnGhost}"/>
    </Style>
    <!-- Home page problem tile -->
    <Style x:Key="Tile" TargetType="Button">
      <Setter Property="Background" Value="{DynamicResource CardBg}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource CardBorder}"/>
      <Setter Property="Width" Value="176"/>
      <Setter Property="Height" Value="78"/>
      <Setter Property="Margin" Value="0,0,10,10"/>
      <Setter Property="ToolTipService.InitialShowDelay" Value="400"/>
      <Setter Property="ToolTipService.ShowDuration" Value="20000"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="1" CornerRadius="10" Padding="13,8,8,8">
              <ContentPresenter HorizontalAlignment="Left" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="{StaticResource Accent}"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="{StaticResource Accent}"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.6"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- themed tooltip: dark/light card following Apply-Theme via DynamicResource tokens.
         Implicit style, so grid full-text tooltips pick it up too. (Ported from Enterprise v4.13.) -->
    <Style TargetType="ToolTip">
      <Setter Property="Background" Value="{DynamicResource CardBg}"/>
      <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource CardBorder}"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Padding" Value="10,7,10,7"/>
      <Setter Property="HasDropShadow" Value="True"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ToolTip">
            <Border Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="1" CornerRadius="6" Padding="{TemplateBinding Padding}">
              <ContentPresenter>
                <ContentPresenter.Resources>
                  <Style TargetType="TextBlock">
                    <Setter Property="TextWrapping" Value="Wrap"/>
                    <Setter Property="MaxWidth" Value="340"/>
                  </Style>
                </ContentPresenter.Resources>
              </ContentPresenter>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="GridHeader" TargetType="DataGridColumnHeader">
      <Setter Property="Background" Value="{DynamicResource GridAltRow}"/>
      <Setter Property="Foreground" Value="{DynamicResource TextMuted}"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="Padding" Value="10,6,10,6"/>
      <Setter Property="BorderBrush" Value="{DynamicResource GridLine}"/>
      <Setter Property="BorderThickness" Value="0,0,0,1"/>
      <Setter Property="HorizontalContentAlignment" Value="Left"/>
    </Style>
    <Style TargetType="DataGrid">
      <Setter Property="Background" Value="{DynamicResource GridBg}"/>
      <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource CardBorder}"/>
      <Setter Property="RowBackground" Value="{DynamicResource GridBg}"/>
      <Setter Property="AlternatingRowBackground" Value="{DynamicResource GridAltRow}"/>
      <Setter Property="GridLinesVisibility" Value="Horizontal"/>
      <Setter Property="HorizontalGridLinesBrush" Value="{DynamicResource GridLine}"/>
      <Setter Property="ColumnHeaderStyle" Value="{StaticResource GridHeader}"/>
      <Setter Property="IsReadOnly" Value="True"/>
      <Setter Property="AutoGenerateColumns" Value="True"/>
      <Setter Property="HeadersVisibility" Value="Column"/>
      <Setter Property="CanUserAddRows" Value="False"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="RowHeight" Value="26"/>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="FontSize" Value="13"/>
    </Style>
  </Window.Resources>

  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- Header -->
    <Border Grid.Row="0" Background="{StaticResource SideBg}" Padding="18,12">
      <Grid>
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
          <TextBlock Text="ITMT" FontSize="18" FontWeight="Medium" Foreground="{StaticResource Accent}"/>
          <TextBlock Text="Personal" FontSize="18" FontWeight="Normal" Foreground="White" Margin="6,0,0,0"/>
        </StackPanel>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
          <TextBlock x:Name="hdrInfo" VerticalAlignment="Center" Foreground="{StaticResource SideText}" FontSize="12"/>
          <Button x:Name="btnTheme" Content="Light" Style="{StaticResource Ghost}" Margin="14,0,0,0" ToolTip="Switch between dark and light theme. Your choice is remembered."/>
          <Button x:Name="btnElevate" Content="Run as Admin" Style="{StaticResource Action}"
                  Margin="8,0,0,0" Visibility="Collapsed"
                  ToolTip="Relaunch ITMT elevated (UAC prompt). Needed for SFC/DISM, chkdsk, Winsock/TCP-IP reset, WiFi passwords and the powercfg battery fallback."/>
        </StackPanel>
      </Grid>
    </Border>

    <!-- Body -->
    <Grid Grid.Row="1">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="208"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>

      <!-- Sidebar -->
      <Border Grid.Column="0" Background="{StaticResource SideBg}">
        <Grid>
          <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
          <ScrollViewer Grid.Row="0" VerticalScrollBarVisibility="Auto">
            <StackPanel Margin="0,8,0,0">
              <Button x:Name="navDashboard" Style="{StaticResource Nav}" Content="Home" Tag="&#xE80F;" ToolTip="Pick a problem and let ITMT check it, or see this PC at a glance."/>
              <TextBlock Style="{StaticResource NavSection}" Text="CHECK"/>
              <Button x:Name="navNetwork"   Style="{StaticResource Nav}" Content="Internet and network" Tag="&#xE701;" ToolTip="Ping, traceroute, DNS, pathping, port test, ARP, routes, adapters, WiFi passwords, public IP, speed test."/>
              <Button x:Name="navHealth"    Style="{StaticResource Nav}" Content="This PC" Tag="&#xE95E;" ToolTip="Battery, hardware, GPU, disk SMART, problem devices, crashes, processes, software, power plan, env vars."/>
              <Button x:Name="navTriage" Uid="adv"    Style="{StaticResource Nav}" Content="Deep checks" Tag="&#xE9D9;" ToolTip="Guided deep diagnostics: memory pressure, slow-boot, software timeline, recurring errors, crash detail, network config - or collect everything at once."/>
              <Button x:Name="navLogs" Uid="adv"      Style="{StaticResource Nav}" Content="Event logs" Tag="&#xE7C3;" ToolTip="Event-log presets: errors, warnings, failed logins, BSOD, app crashes."/>
              <TextBlock Style="{StaticResource NavSection}" Text="FIX"/>
              <Button x:Name="navOptimize"  Style="{StaticResource Nav}" Content="Speed up" Tag="&#xE945;" ToolTip="Slowness triage, one-click cleanup, restart Explorer, and the startup manager."/>
              <Button x:Name="navCleanup"   Style="{StaticResource Nav}" Content="Free up space" Tag="&#xE74D;" ToolTip="Reclaim disk space: temp files, WU cache, thumbnails, prefetch, browser caches, recycle bin."/>
              <Button x:Name="navPrinters"  Style="{StaticResource Nav}" Content="Printers" Tag="&#xE749;" ToolTip="Printers and queues, test page, spooler restart, stuck-job cleanup."/>
              <Button x:Name="navRepair"    Style="{StaticResource Nav}" Content="Repair Windows" Tag="&#xE90F;" ToolTip="SFC, DISM, chkdsk, TCP/IP and Winsock reset, license status. Most actions need admin."/>
              <TextBlock Style="{StaticResource NavSection}" Text="MANAGE"/>
              <Button x:Name="navApps"      Style="{StaticResource Nav}" Content="Apps" Tag="&#xECAA;" ToolTip="List installed Store / UWP apps and remove selected ones (debloat)."/>
              <Button x:Name="navServices" Uid="adv"  Style="{StaticResource Nav}" Content="Windows services" Tag="&#xE713;" ToolTip="List and filter Windows services; start, stop or restart the selected one."/>
              <TextBlock Style="{StaticResource NavSection}" Text="SHARE"/>
              <Button x:Name="navReport"    Style="{StaticResource Nav}" Content="Report" Tag="&#xE9F9;" ToolTip="Collect diagnostics, generate the HTML report, copy a ticket summary, before/after baseline."/>
            </StackPanel>
          </ScrollViewer>
          <Border Grid.Row="1" BorderBrush="{StaticResource SideDivider}" BorderThickness="0,1,0,0" Padding="20,12">
            <StackPanel>
            <CheckBox x:Name="chkAllTools" Content="Show all tools" Foreground="{StaticResource SideTextOn}" FontSize="12" Margin="0,0,0,10"
                      ToolTip="Off: only the everyday tools. On: also the expert pages and buttons. Your choice is remembered."/>
            <StackPanel Orientation="Horizontal">
              <Ellipse x:Name="sideDot" Width="8" Height="8" Fill="{StaticResource Ok}" VerticalAlignment="Center"
                       ToolTip="Health beacon: green = all clear, amber = reboot pending. Updated with the dashboard."/>
              <TextBlock x:Name="sideHost" Margin="9,0,0,0" Foreground="{StaticResource SideText}" FontSize="12" VerticalAlignment="Center"/>
            </StackPanel>
            </StackPanel>
          </Border>
        </Grid>
      </Border>

      <!-- Content -->
      <Grid Grid.Column="1" Background="{DynamicResource ContentBg}">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>

        <!-- Top bar -->
        <Border Grid.Row="0" Padding="24,16,24,8">
          <DockPanel>
            <TextBlock x:Name="pageTitle" Text="Home" DockPanel.Dock="Left" VerticalAlignment="Center"
                       FontSize="18" FontWeight="Medium" Foreground="{DynamicResource TextPrimary}"/>
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
              <Button x:Name="btnTopStop"    Style="{StaticResource Danger}" Content="Stop task" Margin="0,0,8,0" Visibility="Collapsed" ToolTip="Stop the running background task."/>
              <Button x:Name="btnTopRefresh" Style="{StaticResource Ghost}"  Content="Refresh" Margin="0,0,8,0" ToolTip="Refresh the current page (dashboard cards, services, apps, printers or the startup list)."/>
              <Button x:Name="btnTopExport"  Style="{StaticResource Action}" Content="Save report" Margin="0" ToolTip="Collect diagnostics and save the HTML report to the Desktop."/>
            </StackPanel>
          </DockPanel>
        </Border>

        <Grid Grid.Row="1" Margin="24,4,24,16">

        <!-- Dashboard -->
        <Grid x:Name="pgDashboard">
          <ScrollViewer VerticalScrollBarVisibility="Auto">
            <StackPanel>
              <!-- Tiles and results are filled by Initialize-Home / Show-HomeResult (itmt-ui.ps1) -->
              <TextBlock Text="What's the problem?" FontSize="18" FontWeight="SemiBold"
                         Foreground="{DynamicResource TextPrimary}" Margin="4,0,0,2"/>
              <TextBlock Text="Pick the closest one. ITMT checks this PC and tells you what it found."
                         FontSize="12.5" Foreground="{DynamicResource TextMuted}" Margin="4,0,0,10"/>
              <WrapPanel x:Name="homeTiles"/>
              <TextBlock x:Name="homeHeadline" FontSize="16" FontWeight="SemiBold" Text="Not checked yet"
                         Foreground="{DynamicResource TextPrimary}" Margin="4,8,0,2"/>
              <TextBlock x:Name="homeHint" FontSize="12.5" TextWrapping="Wrap" Text="Checking only reads information. Nothing is changed."
                         Foreground="{DynamicResource TextMuted}" Margin="4,0,0,8"/>
              <StackPanel x:Name="homeResults"/>
              <TextBlock Text="At a glance" FontSize="15" FontWeight="SemiBold"
                         Foreground="{DynamicResource TextPrimary}" Margin="4,16,0,6"/>
              <DockPanel Margin="4,0,4,8" LastChildFill="False">
                <CheckBox x:Name="chkDashAuto" IsChecked="True" DockPanel.Dock="Left" VerticalAlignment="Center"
                          Foreground="{DynamicResource TextMuted}" FontSize="12"
                          Content="Auto-refresh (every ~5 s while this page is visible)"
                          ToolTip="Re-polls the tiles in a background runspace - never blocks the window. Untick to freeze the numbers."/>
                <TextBlock x:Name="dashUpdated" DockPanel.Dock="Right" VerticalAlignment="Center"
                           Foreground="{DynamicResource TextMuted}" FontSize="12" Text=""/>
              </DockPanel>
              <WrapPanel x:Name="dashCards"/>
              <TextBlock Text="Quick diagnostic guides" Uid="adv" FontSize="15" FontWeight="SemiBold"
                         Foreground="{DynamicResource TextPrimary}" Margin="4,18,0,2"/>
              <TextBlock Uid="adv" Text="Step-by-step checklists. Each step names the page and the button."
                         FontSize="12" Foreground="{DynamicResource TextMuted}" Margin="4,0,0,10"/>

              <Expander x:Name="guideSlow" Uid="adv" Foreground="{DynamicResource TextPrimary}" Margin="4,0,4,8"
                        Header="Slow PC / performance">
                <TextBlock Foreground="{DynamicResource TextMuted}" FontSize="13" TextWrapping="Wrap" Margin="26,6,0,10"
                           xml:space="preserve">1.  Deep checks &#8594; Run all deep checks - one report: memory, boot, recurring errors, crashes.
2.  Speed up &#8594; Find what slows this PC - the OK / WARN / FAIL checklist (RAM, disk, uptime, startup count).
3.  This PC &#8594; Running apps - what is actually eating CPU and RAM right now.
4.  Deep checks &#8594; Memory use - is the PC paging to disk? (a sign it needs more RAM)
5.  Deep checks &#8594; Slow startup - the app / driver / service that slows startup.
6.  Speed up &#8594; Apps that start with Windows - disable what you don't need at boot.</TextBlock>
              </Expander>

              <Expander x:Name="guideSignin" Uid="adv" Foreground="{DynamicResource TextPrimary}" Margin="4,0,4,8"
                        Header="Can't reach a website / network drive">
                <TextBlock Foreground="{DynamicResource TextMuted}" FontSize="13" TextWrapping="Wrap" Margin="26,6,0,10"
                           xml:space="preserve">1.  Internet and network &#8594; Test connection (try 1.1.1.1) - is the internet reachable at all?
2.  Internet and network &#8594; DNS lookup - can names resolve? (works by IP but not by name = DNS)
3.  Deep checks &#8594; Network settings - proxy / DNS / hosts overrides behind 'one site won't load'.
4.  Internet and network &#8594; Network drives, then Shared folder test - for a missing network drive.
5.  Internet and network &#8594; Clear DNS cache - clear stale / wrong cached lookups.
6.  Internet and network &#8594; Clock sync status - a wrong clock breaks HTTPS and sign-in.</TextBlock>
              </Expander>

              <Expander x:Name="guideCrash" Uid="adv" Foreground="{DynamicResource TextPrimary}" Margin="4,0,4,8"
                        Header="App crashing / freezing / BSOD">
                <TextBlock Foreground="{DynamicResource TextMuted}" FontSize="13" TextWrapping="Wrap" Margin="26,6,0,10"
                           xml:space="preserve">1.  Deep checks &#8594; Crash details - the 0x bugcheck code + minidump count names the culprit.
2.  Deep checks &#8594; Repeated errors - which error event repeats most over the last 7 days.
3.  Event logs &#8594; Show around this time - type the crash time, read what happened around it.
4.  Deep checks &#8594; Recent installs and updates - did it start right after an install or update?
5.  Repair Windows &#8594; Repair system files, then Repair Windows image - repair corrupted system files if Windows itself is suspect.
6.  This PC &#8594; Disk health / Disk wear - a failing disk causes freezes and crashes.</TextBlock>
              </Expander>

              <!-- Button colour legend: the three button fills are a safety code.
                   Swatches bind the same StaticResource brushes the buttons use,
                   so this legend cannot drift from the real buttons. -->
              <TextBlock Text="Button colours" FontSize="15" FontWeight="SemiBold"
                         Foreground="{DynamicResource TextPrimary}" Margin="4,10,0,2"/>
              <TextBlock Text="The colour tells you what a button does."
                         FontSize="12" Foreground="{DynamicResource TextMuted}" Margin="4,0,0,10"/>
              <Border Background="{DynamicResource CardBg}" BorderBrush="{DynamicResource CardBorder}"
                      BorderThickness="1" CornerRadius="8" Padding="16,14,16,14" Margin="4,0,4,12">
                <StackPanel>
                  <Grid Margin="0,0,0,13">
                    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                    <Border Grid.Column="0" Background="{StaticResource BtnGhost}" CornerRadius="8"
                            Width="54" Height="26" Margin="0,2,14,0" VerticalAlignment="Top"/>
                    <StackPanel Grid.Column="1">
                      <TextBlock Text="Gray - shows information" FontSize="13" FontWeight="SemiBold"
                                 Foreground="{DynamicResource TextPrimary}"/>
                      <TextBlock TextWrapping="Wrap" FontSize="12" Margin="0,3,0,0"
                                 Foreground="{DynamicResource TextMuted}"
                                 Text="Looks something up or does a small, safe job, like clearing the DNS cache."/>
                    </StackPanel>
                  </Grid>
                  <Grid Margin="0,0,0,13">
                    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                    <Border Grid.Column="0" Background="{StaticResource BtnPrimary}" CornerRadius="8"
                            Width="54" Height="26" Margin="0,2,14,0" VerticalAlignment="Top"/>
                    <StackPanel Grid.Column="1">
                      <TextBlock Text="Blue - start here" FontSize="13" FontWeight="SemiBold"
                                 Foreground="{DynamicResource TextPrimary}"/>
                      <TextBlock TextWrapping="Wrap" FontSize="12" Margin="0,3,0,0"
                                 Foreground="{DynamicResource TextMuted}"
                                 Text="The main button of each group. Most only look. Some repair, start or update something."/>
                    </StackPanel>
                  </Grid>
                  <Grid>
                    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                    <Border Grid.Column="0" Background="{StaticResource BtnDanger}" CornerRadius="8"
                            Width="54" Height="26" Margin="0,2,14,0" VerticalAlignment="Top"/>
                    <StackPanel Grid.Column="1">
                      <TextBlock Text="Red - think first" FontSize="13" FontWeight="SemiBold"
                                 Foreground="{DynamicResource TextPrimary}"/>
                      <TextBlock TextWrapping="Wrap" FontSize="12" Margin="0,3,0,0"
                                 Foreground="{DynamicResource TextMuted}"
                                 Text="Deletes, resets, stops or disconnects something. It asks before it starts. Stop task is red too, and stops the running task at once."/>
                    </StackPanel>
                  </Grid>
                </StackPanel>
              </Border>
            </StackPanel>
          </ScrollViewer>
        </Grid>

        <!-- Network -->
        <Grid x:Name="pgNetwork" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <Grid Grid.Row="0" Margin="0,0,0,2">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <TextBlock Grid.Row="0" Grid.Column="0" Style="{StaticResource ToolCap}" Text="WHERE"/>
            <WrapPanel Grid.Row="0" Grid.Column="1">
              <TextBlock Text="Website or address:" VerticalAlignment="Center" Margin="0,0,8,8" Foreground="{DynamicResource TextPrimary}"/>
              <TextBox x:Name="netTarget" Width="180" Height="30" VerticalContentAlignment="Center" Text="8.8.8.8" Margin="0,0,8,8"
                       ToolTip="Hostname, FQDN or IP for ping / traceroute / DNS / pathping / port test. Validated: letters, digits, dots, dashes and colons only."/>
              <TextBlock Text="Port:" Uid="adv" VerticalAlignment="Center" Margin="0,0,8,8" Foreground="{DynamicResource TextPrimary}"/>
              <TextBox x:Name="netPort" Uid="adv" Width="52" Height="30" VerticalContentAlignment="Center" Text="443" Margin="0,0,8,8"
                       ToolTip="TCP port for the port test, 1-65535. Empty defaults to 443 (HTTPS)."/>
              <TextBlock Uid="adv" Text="Shared folder:" VerticalAlignment="Center" Margin="0,0,8,8" Foreground="{DynamicResource TextPrimary}"/>
              <TextBox x:Name="shareUnc" Uid="adv" Width="200" Height="30" VerticalContentAlignment="Center" Margin="0,0,8,8"
                       ToolTip="UNC path for the shared folder test, e.g. \\server\share or \\nas.local\media\films. Validated."/>
            </WrapPanel>
            <TextBlock Grid.Row="1" Grid.Column="0" Style="{StaticResource ToolCap}" Text="TEST"/>
            <WrapPanel Grid.Row="1" Grid.Column="1">
              <Button x:Name="btnPing"  Style="{StaticResource Action}" Content="Test connection (Ping)" ToolTip="Ping the target 4 times (ping -n 4). Runs in the background."/>
              <Button x:Name="btnTrace" Uid="adv" Style="{StaticResource Ghost}" Content="Trace route" ToolTip="Trace the route to the target (tracert). Can take a minute or two."/>
              <Button x:Name="btnPathping" Uid="adv" Style="{StaticResource Ghost}" Content="Find packet loss (Pathping)"
                      ToolTip="Per-hop latency AND packet loss to the target (pathping) - the tool for intermittent drops. Takes several minutes."/>
              <Button x:Name="btnDns" Uid="adv"   Style="{StaticResource Ghost}" Content="DNS lookup" ToolTip="Resolve the target name, or reverse-lookup an IP (Resolve-DnsName)."/>
              <Button x:Name="btnPortTest" Uid="adv" Style="{StaticResource Ghost}" Content="Port test"
                      ToolTip="TCP reachability of the target on the Port box's port (Test-NetConnection). Filtered ports take ~20s to time out."/>
              <Button x:Name="btnShareTest" Uid="adv" Style="{StaticResource Ghost}" Content="Shared folder test"
                      ToolTip="UNC reachability ladder for the UNC box: DNS resolve, SMB port 445, share access - PASS/FAIL per step. Runs in the background (a dead server can hang for many seconds)."/>
            </WrapPanel>
            <TextBlock Grid.Row="2" Grid.Column="0" Style="{StaticResource ToolCap}" Text="LOOK UP"/>
            <WrapPanel Grid.Row="2" Grid.Column="1">
              <Button x:Name="btnAdapters" Style="{StaticResource Ghost}" Content="Network adapters" ToolTip="IP configuration for all up adapters: IP, gateway, DNS, MAC."/>
              <Button x:Name="btnArp" Uid="adv" Style="{StaticResource Ghost}" Content="ARP table"
                      ToolTip="ARP cache - IP-to-MAC mappings on the local subnet (arp -a)."/>
              <Button x:Name="btnRoute" Uid="adv" Style="{StaticResource Ghost}" Content="Routing table"
                      ToolTip="IPv4 / IPv6 routing table (route print)."/>
              <Button x:Name="btnMapped" Style="{StaticResource Ghost}" Content="Network drives"
                      ToolTip="SMB drive mappings with live status (Get-SmbMapping) - first check when a network drive is gone."/>
            </WrapPanel>
            <TextBlock Grid.Row="3" Grid.Column="0" Style="{StaticResource ToolCap}" Text="TOOLS"/>
            <WrapPanel Grid.Row="3" Grid.Column="1">
              <Button x:Name="btnFlush" Style="{StaticResource Ghost}" Content="Clear DNS cache" ToolTip="Clear the DNS resolver cache (ipconfig /flushdns). Safe; no admin needed."/>
              <Button x:Name="btnWifiPw" Style="{StaticResource Ghost}" Content="Show Wi-Fi passwords" ToolTip="Show saved WiFi network names and their passwords (netsh wlan). Home-use convenience."/>
              <Button x:Name="btnWifiReport" Style="{StaticResource Ghost}" Content="Wi-Fi report" ToolTip="Generate the deep Windows WLAN report (netsh wlan show wlanreport) - roams, disconnects, signal and session history for the last 3 days - then copy it to the Desktop and open it. Needs admin; takes a few seconds."/>
              <Button x:Name="btnTimeSync" Style="{StaticResource Ghost}" Content="Clock sync status"
                      ToolTip="Windows Time status (w32tm /query /status): source, stratum, last successful sync. Clock skew silently breaks logins and HTTPS."/>
              <Button x:Name="btnPublicIP" Style="{StaticResource Ghost}" Content="My public IP" ToolTip="Look up this machine's public IP address."/>
              <Button x:Name="btnSpeed" Style="{StaticResource Ghost}" Content="Speed test" ToolTip="Internet speed test via fast.com (needs Node.js/fast-cli). Personal only."/>
            </WrapPanel>
          </Grid>
          <TextBox Grid.Row="1" x:Name="netOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="{StaticResource ConsoleBg}" Foreground="{StaticResource ConsoleFg}" Padding="10"/>
        </Grid>

        <!-- Health -->
        <Grid x:Name="pgHealth" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <Grid Grid.Row="0" Margin="0,0,0,2">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <TextBlock Grid.Row="0" Grid.Column="0" Style="{StaticResource ToolCap}" Text="CHECK"/>
            <WrapPanel Grid.Row="0" Grid.Column="1">
              <Button x:Name="btnBattery"   Style="{StaticResource Ghost}" Content="Battery" ToolTip="Charge, design vs full-charge capacity, health and wear %. powercfg fallback needs admin."/>
              <Button x:Name="btnHardware"  Style="{StaticResource Action}" Content="Hardware" ToolTip="Model, serial, CPU, RAM, BIOS."/>
              <Button x:Name="btnGpu"       Style="{StaticResource Ghost}" Content="Graphics card" ToolTip="Video adapters: name, driver, VRAM, resolution."/>
              <Button x:Name="btnDiskHealth" Style="{StaticResource Action}" Content="Disk health" ToolTip="SMART predictive-failure status per physical disk."/>
              <Button x:Name="btnDiskWear" Uid="adv"   Style="{StaticResource Ghost}" Content="Disk wear" ToolTip="Reliability counters per physical disk (Get-StorageReliabilityCounter): SSD wear %, temperature, read/write errors, power-on hours. Needs admin; some consumer disks report blanks."/>
              <Button x:Name="btnProblemDev" Style="{StaticResource Ghost}" Content="Devices with problems" ToolTip="Devices reporting driver errors (Device Manager yellow-bang list)."/>
              <Button x:Name="btnCrashHist"  Style="{StaticResource Ghost}" Content="Crash history" ToolTip="Recent BSOD / critical and application-crash events."/>
              <Button x:Name="btnDefender"   Style="{StaticResource Ghost}" Content="Antivirus" ToolTip="Defender posture: real-time protection, tamper protection, signature age, last scan. Third-party AV listed via SecurityCenter2."/>
              <Button x:Name="btnFirewall"   Style="{StaticResource Ghost}" Content="Firewall" ToolTip="Windows Firewall per-profile status (Domain / Private / Public) - a profile switched off by an 'optimizer' or malware is a common home find."/>
              <Button x:Name="btnBatReport" Uid="adv"  Style="{StaticResource Ghost}"  Content="Battery report (file)" ToolTip="Full battery report (powercfg /batteryreport): capacity history, usage and drain over time - HTML to the Desktop, opened in the browser."/>
              <Button x:Name="btnWinsat" Uid="adv"     Style="{StaticResource Ghost}" Content="Performance scores" ToolTip="Cached WinSAT hardware scores (1.0-9.9): CPU, memory, graphics, disk - is this machine slow, or just old? Instant read; benchmarks nothing."/>
            </WrapPanel>
            <TextBlock Grid.Row="1" Grid.Column="0" Style="{StaticResource ToolCap}" Text="SYSTEM"/>
            <WrapPanel Grid.Row="1" Grid.Column="1">
              <Button x:Name="btnTopProc"   Style="{StaticResource Action}"  Content="Running apps" ToolTip="3-second CPU sample: real CPU % right now (Task Manager math), plus RAM - not cumulative CPU seconds. Runs in the background."/>
              <Button x:Name="btnSoftware"  Style="{StaticResource Ghost}"  Content="Installed programs" ToolTip="Installed software with version and publisher."/>
              <Button x:Name="btnHotfix"    Style="{StaticResource Ghost}"  Content="Installed updates" ToolTip="Installed Windows updates (Get-HotFix), newest first - 'it broke after an update' correlation; pairs with Logs > Events Around."/>
              <Button x:Name="btnPowerPlan" Style="{StaticResource Ghost}"  Content="Power plan" ToolTip="View and switch the active Windows power plan. Personal only (policy-managed on Enterprise)."/>
              <Button x:Name="btnEnvVars" Uid="adv"   Style="{StaticResource Ghost}"  Content="Environment variables" ToolTip="View user and system environment variables. Personal only."/>
              <Button x:Name="btnDrivers" Uid="adv"   Style="{StaticResource Ghost}"  Content="All drivers" ToolTip="Driver inventory (driverquery /v): module, type, state, link date. Takes a few seconds; runs in the background."/>
            </WrapPanel>
            <TextBlock Grid.Row="2" Grid.Column="0" Uid="adv" Style="{StaticResource ToolCap}" Text="MEASURE"/>
            <WrapPanel Grid.Row="2" Grid.Column="1">
              <Button x:Name="btnBenchDisk" Uid="adv" Style="{StaticResource Ghost}" Content="Measure disk speed" ToolTip="Run a fresh disk speed benchmark (winsat disk) - sequential/random read-write MB/s. This is the RUN behind Performance Scores' cached read; proof of 'is my disk actually slow?' before/after a cleanup or SSD swap. Needs admin; ~1 min."/>
              <Button x:Name="btnBenchMem" Uid="adv"  Style="{StaticResource Ghost}" Content="Measure memory speed" ToolTip="Run a fresh memory-bandwidth benchmark (winsat mem) - GB/s. Needs admin; ~30 s."/>
              <Button x:Name="btnEnergyReport" Uid="adv" Style="{StaticResource Ghost}" Content="Energy report" ToolTip="60-second power trace (powercfg /energy): the drivers and devices that block sleep or drain the battery. HTML to the Desktop, opened. Needs admin; takes ~70 s."/>
              <Button x:Name="btnSleepStudy" Uid="adv"   Style="{StaticResource Ghost}" Content="Sleep study" ToolTip="Modern-standby drain report (powercfg /sleepstudy) - the 'laptop died in my bag overnight' ticket. HTML to the Desktop, opened. Needs admin; only meaningful on Modern Standby laptops."/>
            </WrapPanel>
            <TextBlock Grid.Row="3" Grid.Column="0" Style="{StaticResource ToolCap}" Text="FILTER"/>
            <WrapPanel Grid.Row="3" Grid.Column="1">
              <TextBox x:Name="healthFilter" Width="200" Height="30" VerticalContentAlignment="Center" Margin="0,0,8,8"
                       ToolTip="Filters the rows of the list views (software, processes, env vars, GPU, disk, devices, crashes)."/>
            </WrapPanel>
          </Grid>
          <Grid Grid.Row="1">
            <TextBox x:Name="healthOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                     VerticalScrollBarVisibility="Auto" Background="{StaticResource ConsoleBg}" Foreground="{StaticResource ConsoleFg}" Padding="10"/>
            <DataGrid x:Name="healthGrid" Visibility="Collapsed"/>
            <ScrollViewer x:Name="healthKvScroll" Visibility="Collapsed" VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="healthKv"/>
            </ScrollViewer>
          </Grid>
        </Grid>

        <!-- Services -->
        <Grid x:Name="pgServices" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <WrapPanel Grid.Row="0" Margin="0,0,0,10">
            <TextBlock Text="Filter:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
            <TextBox x:Name="svcFilter" Width="200" Height="30" VerticalContentAlignment="Center"/>
            <Button x:Name="btnSvcRefresh" Style="{StaticResource Ghost}"  Content="Show services" Margin="10,0,8,0" ToolTip="Load or reload the services list."/>
            <Button x:Name="btnSvcStart"   Style="{StaticResource Action}" Content="Start" ToolTip="Start the selected service."/>
            <Button x:Name="btnSvcStop"    Style="{StaticResource Danger}" Content="Stop" ToolTip="Stop the selected service (disruptive - asks for confirmation)."/>
            <Button x:Name="btnSvcRestart" Style="{StaticResource Danger}" Content="Restart" ToolTip="Restart the selected service (disruptive - asks for confirmation)."/>
          </WrapPanel>
          <DataGrid Grid.Row="1" x:Name="svcGrid"/>
        </Grid>

        <!-- Apps (debloat) -->
        <Grid x:Name="pgApps" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <TextBlock Grid.Row="0" Margin="0,0,0,8" Foreground="{DynamicResource TextMuted}" FontSize="12" TextWrapping="Wrap"
                     Text="Installed Microsoft Store / UWP apps for the current user. Select one or more and Remove. User-scope only; frameworks and non-removable system apps are hidden."/>
          <WrapPanel Grid.Row="0" Margin="0,28,0,10">
            <TextBlock Text="Filter:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
            <TextBox x:Name="appsFilter" Width="220" Height="30" VerticalContentAlignment="Center"/>
            <Button x:Name="btnAppsLoad"   Style="{StaticResource Action}"  Content="Show apps" Margin="10,0,8,0" ToolTip="List installed Store / UWP (AppX) packages."/>
            <Button x:Name="btnAppsRemove" Style="{StaticResource Danger}" Content="Remove selected" ToolTip="Remove the selected Store/UWP apps for the current user (debloat; asks for confirmation). Personal only."/>
            <TextBlock x:Name="appsCount" VerticalAlignment="Center" Margin="12,0,0,0" Foreground="{DynamicResource TextMuted}" FontSize="12"/>
          </WrapPanel>
          <DataGrid Grid.Row="1" x:Name="appsGrid" AutoGenerateColumns="False" SelectionMode="Extended">
            <DataGrid.Columns>
              <DataGridTextColumn Header="Name"      Binding="{Binding Name}"      Width="2*"/>
              <DataGridTextColumn Header="Publisher" Binding="{Binding Publisher}" Width="*"/>
              <DataGridTextColumn Header="Version"   Binding="{Binding Version}"   Width="120"/>
            </DataGrid.Columns>
          </DataGrid>
        </Grid>

        <!-- Printers -->
        <Grid x:Name="pgPrinters" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <TextBlock Grid.Row="0" x:Name="printerSpool" Margin="0,0,0,10" FontSize="13" Foreground="{DynamicResource TextPrimary}"/>
          <WrapPanel Grid.Row="1" Margin="0,0,0,10">
            <Button x:Name="btnPrintersLoad" Style="{StaticResource Action}" Content="Show printers" ToolTip="List printers with default flag and status."/>
            <Button x:Name="btnPrintQueue"   Style="{StaticResource Ghost}" Content="Show print queue" ToolTip="Jobs waiting in the selected printer's queue."/>
            <Button x:Name="btnTestPage"     Style="{StaticResource Ghost}"  Content="Print test page" ToolTip="Send a Windows test page to the selected printer."/>
            <Button x:Name="btnRestartSpool" Style="{StaticResource Ghost}" Content="Restart printing service" ToolTip="Restart the Print Spooler service (asks for confirmation)."/>
            <Button x:Name="btnClearJobs"    Style="{StaticResource Danger}" Content="Clear stuck jobs" ToolTip="Stop the spooler, delete every queued job, start it again (asks for confirmation)."/>
          </WrapPanel>
          <DataGrid Grid.Row="2" x:Name="printerGrid"/>
        </Grid>

        <!-- Logs -->
        <Grid x:Name="pgLogs" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel Grid.Row="0" Margin="0,0,0,10">
            <WrapPanel>
              <ComboBox x:Name="logType" Width="220" Height="30" SelectedIndex="0" VerticalContentAlignment="Center">
              <ComboBoxItem Content="System errors (last 50)"/>
              <ComboBoxItem Content="Application errors (last 50)"/>
              <ComboBoxItem Content="System warnings (last 30)"/>
              <ComboBoxItem Content="Logon / logoff history"/>
              <ComboBoxItem Content="BSOD / critical (41,1001)"/>
              <ComboBoxItem Content="Application crashes (1000)"/>
            </ComboBox>
              <Button x:Name="btnLogLoad" Style="{StaticResource Action}" Content="Show" Margin="10,0,16,0" ToolTip="Load the selected event-log preset into the grid. Failed logins need admin."/>
              <TextBlock Text="Time:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
              <TextBox x:Name="logAroundTime" Width="70" Height="30" VerticalContentAlignment="Center" Margin="0,0,8,0"
                     ToolTip="'It broke at 14:02' - a time like 14:02 (today) or 2026-07-12 14:02."/>
              <Button x:Name="btnEventsAround" Style="{StaticResource Ghost}" Margin="0" Content="Show around this time"
                    ToolTip="System + Application events +/- 5 minutes around the time in the box, oldest first - correlate a crash with what happened around it."/>
            </WrapPanel>
            <StackPanel Orientation="Horizontal" Margin="0,8,0,0">
              <TextBlock Text="Filter:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
              <TextBox x:Name="logFilter" Width="240" Height="30" VerticalContentAlignment="Center"/>
              <TextBlock x:Name="logCount" VerticalAlignment="Center" Margin="12,0,0,0" Foreground="{DynamicResource TextMuted}" FontSize="12"/>
            </StackPanel>
          </StackPanel>
          <DataGrid Grid.Row="1" x:Name="logGrid"/>
        </Grid>

        <!-- Repair -->
        <Grid x:Name="pgRepair" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <TextBlock Grid.Row="0" x:Name="repairAdminWarn" Margin="0,0,0,10" FontSize="12"/>
          <Grid Grid.Row="1" Margin="0,0,0,2">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <TextBlock Grid.Row="0" Grid.Column="0" Style="{StaticResource ToolCap}" Text="CHECK"/>
            <WrapPanel Grid.Row="0" Grid.Column="1">
              <Button x:Name="btnDismCheck"  Style="{StaticResource Action}" Content="Quick check (DISM)" ToolTip="Quick component-store corruption flag check. Needs admin; seconds."/>
              <Button x:Name="btnDismScan" Uid="adv"   Style="{StaticResource Ghost}" Content="Deep scan (DISM)" ToolTip="Deeper component-store scan (detect only). Needs admin; several minutes."/>
              <Button x:Name="btnChkdsk"     Style="{StaticResource Ghost}" Content="Check disk (chkdsk)"
                      ToolTip="Read-only chkdsk scan of the system drive - reports problems, fixes nothing, schedules no reboot. Needs admin; a few minutes."/>
              <Button x:Name="btnLicense"    Style="{StaticResource Ghost}"  Content="Windows activation" ToolTip="Windows activation and license status (slmgr /xpr)."/>
              <Button x:Name="btnDirtyBit" Uid="adv"   Style="{StaticResource Ghost}"  Content="Disk error flag" ToolTip="Is the system volume flagged dirty / is a boot-time chkdsk scheduled? (fsutil dirty query + BootExecute). Needs admin for the dirty bit."/>
              <Button x:Name="btnDismAnalyze" Uid="adv" Style="{StaticResource Ghost}" Content="Size of update files (DISM)" ToolTip="Analyze the Windows component store (WinSxS): actual size and a 'cleanup recommended: yes/no' verdict. Read-only; a minute or two."/>
              <Button x:Name="btnMemDiag"    Style="{StaticResource Ghost}"  Content="Test memory" ToolTip="Open Windows Memory Diagnostic (mdsched) - its own dialog offers to test RAM at the next restart. For random freezes / BSODs; pairs with Crash History."/>
            </WrapPanel>
            <TextBlock Grid.Row="1" Grid.Column="0" Style="{StaticResource ToolCap}" Text="REPAIR"/>
            <WrapPanel Grid.Row="1" Grid.Column="1">
              <Button x:Name="btnSfc"        Style="{StaticResource Action}" Content="Repair system files (SFC)" ToolTip="System File Checker: scans and repairs protected system files. Needs admin; 5-15 min."/>
              <Button x:Name="btnDismRestore" Style="{StaticResource Action}" Content="Repair Windows image (DISM)" ToolTip="Repairs the component store; may download from Windows Update. Needs admin; 10-30 min (asks for confirmation)."/>
              <Button x:Name="btnDismCleanup" Uid="adv" Style="{StaticResource Danger}" Content="Remove old update files" ToolTip="DISM /StartComponentCleanup: reclaim WinSxS space (often gigabytes on old installs) - the only Microsoft-sanctioned way. No /ResetBase, so update uninstall stays possible. 10-30 min (asks for confirmation)."/>
            </WrapPanel>
            <TextBlock Grid.Row="2" Grid.Column="0" Style="{StaticResource ToolCap}" Text="RESET"/>
            <WrapPanel Grid.Row="2" Grid.Column="1">
              <Button x:Name="btnTcpReset"   Style="{StaticResource Danger}" Content="Reset network (TCP/IP)" ToolTip="netsh int ip reset - rebuilds the TCP/IP stack. Needs admin and a reboot (asks for confirmation)."/>
              <Button x:Name="btnWinsock" Uid="adv"    Style="{StaticResource Danger}" Content="Reset Winsock" ToolTip="netsh winsock reset - clears the Winsock catalog. Needs admin and a reboot (asks for confirmation)."/>
              <Button x:Name="btnRestartTimer" Style="{StaticResource Danger}" Content="Restart in 1 hour" ToolTip="Schedule a restart 60 minutes from now (shutdown /r /t 3600) - a convenient 'reboot after I've left' with a countdown. Asks for confirmation; use Cancel Restart to call it off."/>
              <Button x:Name="btnCancelRestart" Style="{StaticResource Ghost}" Content="Cancel restart" ToolTip="Cancel a pending scheduled restart (shutdown /a)."/>
            </WrapPanel>
          </Grid>
          <TextBox Grid.Row="2" x:Name="repairOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="{StaticResource ConsoleBg}" Foreground="{StaticResource ConsoleFg}" Padding="10"/>
        </Grid>

        <!-- Cleanup -->
        <Grid x:Name="pgCleanup" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel Grid.Row="0" Margin="0,0,0,10">
            <CheckBox x:Name="ckUserTemp" Content="User temp (%TEMP%)" Margin="0,3" IsChecked="True"/>
            <CheckBox x:Name="ckWinTemp"  Content="Windows temp (C:\Windows\Temp)" Margin="0,3" IsChecked="True"/>
            <CheckBox x:Name="ckWuCache"  Content="Windows Update cache" Margin="0,3"/>
            <CheckBox x:Name="ckThumbs"   Content="Thumbnail cache" Margin="0,3"/>
            <CheckBox x:Name="ckPrefetch" Content="Prefetch files" Margin="0,3"/>
            <CheckBox x:Name="ckChrome"   Content="Chrome cache" Margin="0,3"/>
            <CheckBox x:Name="ckEdge"     Content="Edge cache" Margin="0,3"/>
            <CheckBox x:Name="ckFirefox"  Content="Firefox cache (all profiles)" Margin="0,3"/>
            <CheckBox x:Name="ckRecycle"  Content="Permanently empty Recycle Bin" IsChecked="False" Margin="0,3"/>
          </StackPanel>
          <StackPanel Grid.Row="1" Orientation="Horizontal" Margin="0,0,0,10">
            <Button x:Name="btnCalcSizes" Style="{StaticResource Action}"  Content="See what can be cleaned" ToolTip="Measure how much space each ticked category would free. Read-only."/>
            <Button x:Name="btnClean"     Style="{StaticResource Danger}" Content="Clean selected" ToolTip="Delete the ticked categories and report files removed / MB freed (asks for confirmation)."/>
            <Button x:Name="btnCleanmgr"  Style="{StaticResource Ghost}"  Content="Windows Disk Cleanup" ToolTip="Open the built-in Windows Disk Cleanup tool (cleanmgr)."/>
          </StackPanel>
          <TextBox Grid.Row="2" x:Name="cleanOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="{StaticResource ConsoleBg}" Foreground="{StaticResource ConsoleFg}" Padding="10"/>
        </Grid>

        <!-- Optimize -->
        <Grid x:Name="pgOptimize" Visibility="Collapsed">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="150"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <WrapPanel Grid.Row="0" Margin="0,0,0,10">
            <Button x:Name="btnTriage"   Style="{StaticResource Action}" Content="Find what slows this PC" ToolTip="Read-only checklist for slow-device tickets: RAM, disk, uptime, pending reboot, startup count, disk health, reclaimable space - each OK / WARN / FAIL."/>
            <Button x:Name="btnQuickOpt" Style="{StaticResource Danger}" Content="Quick clean-up" ToolTip="Clear temp, thumbnails, prefetch, Chrome and Edge caches plus DNS flush (asks for confirmation)."/>
            <Button x:Name="btnRestartExplorer" Style="{StaticResource Ghost}" Content="Restart desktop (Explorer)" ToolTip="Restart Windows Explorer (explorer.exe) - fixes a hung taskbar / shell. Personal only."/>
            <Button x:Name="btnFlushDns2" Uid="adv" Style="{StaticResource Ghost}" Content="Clear DNS cache" ToolTip="Clear the DNS resolver cache (ipconfig /flushdns)."/>
            <Button x:Name="btnWingetList" Style="{StaticResource Ghost}" Content="Check for app updates" ToolTip="List installed apps with an update available (winget upgrade). Read-only. Outdated apps are the #1 home security gap."/>
            <Button x:Name="btnWingetAll"  Style="{StaticResource Action}" Content="Update all apps" ToolTip="winget upgrade --all: update every app winget can update (asks for confirmation). Installers stream into the console; can take a while."/>
            <Button x:Name="btnWsreset" Uid="adv"    Style="{StaticResource Ghost}"  Content="Reset Store cache" ToolTip="wsreset.exe - clears the Microsoft Store cache (fixes a broken Store / stuck app installs). Store opens when done, ~30 s (asks for confirmation)."/>
            <Button x:Name="btnSchTasks" Uid="adv"   Style="{StaticResource Ghost}"  Content="Scheduled tasks" ToolTip="Non-Microsoft scheduled tasks that are enabled to run - the persistence spot crapware uses that the Startup Manager never shows. Read-only list: name, state, next run. Complements the debloat + startup story."/>
            <Button x:Name="btnDiskAnalyze" Uid="adv" Style="{StaticResource Ghost}" Content="Analyze disk (defrag/TRIM)" ToolTip="Read-only disk analysis: fragmentation level (defrag /A - HDDs still common on home machines) and whether SSD TRIM is enabled. Reports only; defrags nothing."/>
          </WrapPanel>
          <Grid Uid="adv" Grid.Row="1" Margin="0,0,0,10">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <TextBlock Grid.Column="0" Style="{StaticResource ToolCap}" Text="CAREFUL" VerticalAlignment="Center"/>
            <WrapPanel Grid.Column="1">
              <Button x:Name="btnPermFix"   Style="{StaticResource Danger}" Content="Fix folder permissions" ToolTip="Take ownership and reset NTFS permissions on a folder you own but can't open/delete (common after a reinstall or on an external drive). Prompts for the folder; refuses system locations; asks for confirmation. Needs admin."/>
              <Button x:Name="btnProfileBackup" Style="{StaticResource Danger}" Content="Back up my profile" ToolTip="Mirror your user profile to an external/other-drive folder (robocopy /MIR). WARNING: /MIR makes the destination an exact copy - anything already in it that isn't in your profile is deleted. Requires a new local folder outside profiles and system folders."/>
              <Button x:Name="btnFreeWipe"  Style="{StaticResource Danger}" Content="Wipe free space" ToolTip="Overwrite the already-deleted files on a drive so they can't be recovered (cipher /w) - privacy before selling or gifting a device. Existing files are untouched. Prompts for the drive; can take a long time; asks for confirmation."/>
            </WrapPanel>
          </Grid>
          <TextBox Grid.Row="2" x:Name="optimizeOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="{StaticResource ConsoleBg}" Foreground="{StaticResource ConsoleFg}" Padding="10" Margin="0,0,0,14"/>
          <DockPanel Grid.Row="3" Margin="0,0,0,8" LastChildFill="False">
            <TextBlock Text="Apps that start with Windows" DockPanel.Dock="Left" VerticalAlignment="Center"
                       Foreground="{DynamicResource TextPrimary}" FontWeight="SemiBold" FontSize="15"/>
            <TextBox x:Name="startupFilter" DockPanel.Dock="Left" Width="180" Height="28" Margin="14,0,0,0"
                     VerticalContentAlignment="Center" ToolTip="Filter startup entries by name, location or command."/>
            <Button x:Name="btnStartupEnable"  Style="{StaticResource Ghost}"  Content="Turn on selected"  DockPanel.Dock="Right" ToolTip="Re-enable the selected startup entries."/>
            <Button x:Name="btnStartupDisable" Style="{StaticResource Action}" Content="Turn off selected" DockPanel.Dock="Right" ToolTip="Disable the selected startup entries - reversible (Task Manager's mechanism). HKLM entries need admin."/>
            <Button x:Name="btnStartupLoad"    Style="{StaticResource Ghost}"  Content="Show list"             DockPanel.Dock="Right" ToolTip="Load all auto-start entries (Run keys and Startup folders)."/>
          </DockPanel>
          <DataGrid Grid.Row="4" x:Name="startupGrid" AutoGenerateColumns="False" SelectionMode="Extended">
            <DataGrid.Columns>
              <DataGridTextColumn Header="Name"     Binding="{Binding Name}"     Width="190"/>
              <DataGridTextColumn Header="Status"   Binding="{Binding Status}"   Width="90"/>
              <DataGridTextColumn Header="Location" Binding="{Binding Location}" Width="140"/>
              <DataGridTextColumn Header="Command"  Binding="{Binding Command}"  Width="*"/>
            </DataGrid.Columns>
          </DataGrid>
        </Grid>

        <!-- Triage -->
        <Grid x:Name="pgTriage" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <Grid Grid.Row="0" Margin="0,0,0,2">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <TextBlock Grid.Row="0" Grid.Column="0" Style="{StaticResource ToolCap}" Text="COLLECT"/>
            <WrapPanel Grid.Row="0" Grid.Column="1">
              <Button x:Name="btnFullTriage" Style="{StaticResource Action}" Content="Run all deep checks"
                      ToolTip="Run every check below in order and print one readable report - the fastest way to understand this PC. Runs in the background."/>
              <Button x:Name="btnSaveTriage" Style="{StaticResource Ghost}" Content="Save to Desktop"
                      ToolTip="Save the current triage output to a timestamped .txt on the Desktop, ready to attach to a support request."/>
            </WrapPanel>
            <TextBlock Grid.Row="1" Grid.Column="0" Style="{StaticResource ToolCap}" Text="PERFORMANCE"/>
            <WrapPanel Grid.Row="1" Grid.Column="1">
              <Button x:Name="btnMemPressure" Style="{StaticResource Ghost}" Content="Memory use"
                      ToolTip="RAM headroom, commit charge, pagefile use and hard-fault rate - the honest 'is this PC short on RAM / paging to disk?' read."/>
              <Button x:Name="btnBootPerf" Style="{StaticResource Ghost}" Content="Slow startup"
                      ToolTip="Recent boot times and the exact app / driver / service that slowed the last startup (Diagnostics-Performance log)."/>
            </WrapPanel>
            <TextBlock Grid.Row="2" Grid.Column="0" Style="{StaticResource ToolCap}" Text="STABILITY"/>
            <WrapPanel Grid.Row="2" Grid.Column="1">
              <Button x:Name="btnCrashDetail" Style="{StaticResource Ghost}" Content="Crash details"
                      ToolTip="BSOD bugcheck codes + unexpected shutdowns, with minidump count - names the crash instead of just noting one happened."/>
              <Button x:Name="btnErrorRollup" Style="{StaticResource Ghost}" Content="Repeated errors"
                      ToolTip="Top 10 error/critical event IDs by count over 7 days - which fault repeats most, instead of scrolling raw logs."/>
              <Button x:Name="btnSoftTimeline" Style="{StaticResource Ghost}" Content="Recent installs and updates"
                      ToolTip="Installs, removals and updates in the last 30 days - 'it broke after X' gets a date to correlate."/>
            </WrapPanel>
            <TextBlock Grid.Row="3" Grid.Column="0" Style="{StaticResource ToolCap}" Text="NETWORK"/>
            <WrapPanel Grid.Row="3" Grid.Column="1">
              <Button x:Name="btnNetConfig" Style="{StaticResource Ghost}" Content="Network settings"
                      ToolTip="hosts-file overrides, WinHTTP proxy and DNS servers - the quiet causes of 'one site won't load' and broken web sign-in."/>
            </WrapPanel>
          </Grid>
          <TextBox Grid.Row="1" x:Name="triageOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="{StaticResource ConsoleBg}" Foreground="{StaticResource ConsoleFg}" Padding="10"/>
        </Grid>

        <!-- Report -->
        <Grid x:Name="pgReport" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel Grid.Row="0">
            <TextBlock Text="Notes (included in the report and clipboard summary):" Foreground="{DynamicResource TextPrimary}" Margin="0,0,0,4"/>
            <TextBox x:Name="txtNotes" Height="64" TextWrapping="Wrap" AcceptsReturn="True"
                     VerticalScrollBarVisibility="Auto" Margin="0,0,0,10"/>
            <Grid Margin="0,0,0,2">
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
              <TextBlock Grid.Row="0" Grid.Column="0" Style="{StaticResource ToolCap}" Text="SHARE"/>
              <WrapPanel Grid.Row="0" Grid.Column="1">
                <Button x:Name="btnCollect"     Style="{StaticResource Ghost}" Content="Collect details" ToolTip="Gather the full snapshot: system, disk health, updates, crashes, etc."/>
                <Button x:Name="btnGenReport"   Style="{StaticResource Action}" Content="Save report (HTML)" ToolTip="Build the styled HTML report on the Desktop and open it in the browser."/>
                <Button x:Name="btnCopySummary" Style="{StaticResource Ghost}" Content="Copy summary" ToolTip="Copy a plain-text, ticket-ready summary of the collected diagnostics."/>
              </WrapPanel>
              <TextBlock Grid.Row="1" Grid.Column="0" Uid="adv" Style="{StaticResource ToolCap}" Text="MORE"/>
              <WrapPanel Grid.Row="1" Grid.Column="1">
                <Button x:Name="btnBaseline" Uid="adv"    Style="{StaticResource Ghost}"  Content="Remember state before fix" ToolTip="Snapshot disk, RAM, processes, services, temp size and reboot state - for a before/after comparison."/>
                <Button x:Name="btnCompare" Uid="adv"     Style="{StaticResource Ghost}"  Content="Compare with now" ToolTip="Compare the current state against the captured baseline - proof the fix worked."/>
              </WrapPanel>
            </Grid>
          </StackPanel>
          <TextBox Grid.Row="1" x:Name="reportOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="{StaticResource ConsoleBg}" Foreground="{StaticResource ConsoleFg}" Padding="10"/>
        </Grid>

        </Grid>
      </Grid>
    </Grid>

    <!-- Status bar -->
    <Border Grid.Row="2" Background="{DynamicResource StatusBg}" Padding="16,6">
      <DockPanel>
        <TextBlock x:Name="statusText" Text="Ready" Foreground="{DynamicResource TextMuted}" FontSize="12" VerticalAlignment="Center"/>
        <TextBlock x:Name="statusRight" DockPanel.Dock="Right" HorizontalAlignment="Right"
                   Foreground="{DynamicResource TextMuted}" FontSize="12" VerticalAlignment="Center"/>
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
    Services  = & $ctl "pgServices";  Apps    = & $ctl "pgApps";    Logs   = & $ctl "pgLogs"
    Repair    = & $ctl "pgRepair";    Cleanup = & $ctl "pgCleanup"; Report = & $ctl "pgReport"
    Optimize  = & $ctl "pgOptimize";  Printers = & $ctl "pgPrinters"; Triage = & $ctl "pgTriage"
}

# Grid tooltips + hidden "_" helper columns (Enable-GridDetail, itmt-ui.ps1)
foreach ($gn in 'healthGrid','svcGrid','appsGrid','printerGrid','logGrid','startupGrid') {
    $g = & $ctl $gn; if ($g) { Enable-GridDetail $g }
}

# ------ UI helpers ------------------------------------------------------------

$script:navMap = @{
    Dashboard=(& $ctl "navDashboard"); Network=(& $ctl "navNetwork"); Health=(& $ctl "navHealth")
    Services=(& $ctl "navServices"); Apps=(& $ctl "navApps"); Printers=(& $ctl "navPrinters")
    Logs=(& $ctl "navLogs"); Repair=(& $ctl "navRepair"); Cleanup=(& $ctl "navCleanup")
    Optimize=(& $ctl "navOptimize"); Report=(& $ctl "navReport"); Triage=(& $ctl "navTriage")
}
$script:titleMap = @{
    Dashboard='Home'; Network='Internet and network'; Health='This PC'; Services='Windows services'
    Apps='Apps'; Printers='Printers'; Logs='Event logs'; Repair='Repair Windows'
    Cleanup='Free up space'; Optimize='Speed up'; Report='Report'; Triage='Deep checks'
}
$script:currentPage = 'Dashboard'

# ------ home page --------------------------------------------------------------
# Tiles (Key = a Get-ProblemCheck topic), and what a finding's button does: open a page
# and press a button that is already there. Used by Initialize-Home (itmt-ui.ps1).
$script:HOME_TOPICS = @(
    @{ Key='Slow'; Title='PC is slow'; Sub='Apps, memory, disk'; Glyph=0xEC4A; Tip='Checks memory, processor, disk space, startup apps and waiting restarts.' }
    @{ Key='Internet'; Title='No internet'; Sub='Wi-Fi, router, websites'; Glyph=0xE774; Tip='Checks the network adapter, router, internet and website names.' }
    @{ Key='Crash'; Title='It crashes'; Sub='Freezes, blue screens'; Glyph=0xE7BA; Tip='Looks for blue screens, sudden shutdowns, crashing apps and faulty devices.' }
    @{ Key='Print'; Title='Can''t print'; Sub='Printer, stuck jobs'; Glyph=0xE749; Tip='Checks the printing service, printers and stuck documents.' }
    @{ Key='Disk'; Title='Disk is full'; Sub='Free up space'; Glyph=0xEDA2; Tip='Checks free space, temporary files and the condition of the disk.' }
    @{ Key='All'; Title='Not sure'; Sub='Check everything'; Glyph=0xE9D9; Tip='Runs all the general checks. Takes up to a minute.' }
)
$script:HOME_ACTIONS = @{
    CleanDisk       = @{ Page='Cleanup';  Button='btnCalcSizes' }
    Processes       = @{ Page='Health';   Button='btnTopProc' }
    DiskHealth      = @{ Page='Health';   Button='btnDiskHealth' }
    Devices         = @{ Page='Health';   Button='btnProblemDev' }
    NetAdapters     = @{ Page='Network';  Button='btnAdapters' }
    FlushDns        = @{ Page='Network';  Button='btnFlush' }
    NetConfig       = @{ Page='Triage';   Button='btnNetConfig' }
    CrashDetail     = @{ Page='Triage';   Button='btnCrashDetail' }
    RecurringErrors = @{ Page='Triage';   Button='btnErrorRollup' }
    FullTriage      = @{ Page='Triage';   Button='btnFullTriage' }
    Spooler         = @{ Page='Printers'; Button='btnRestartSpool' }
    ClearJobs       = @{ Page='Printers'; Button='btnClearJobs' }
    Queue           = @{ Page='Printers'; Button='btnPrintQueue' }
    Printers        = @{ Page='Printers'; Button='btnPrintersLoad' }
    Restart         = @{ Page='Repair';   Button='btnRestartTimer'; Text='Restart in 1 hour' }
    Startup         = @{ Page='Optimize'; Button='btnStartupLoad' }
    Antivirus       = @{ Page='Health';   Button='btnDefender' }
    Updates         = @{ Page='Health';   Button='btnHotfix' }
}

function Show-Page ($name) {
    $script:currentPage = $name
    foreach ($k in $pages.Keys) {
        $pages[$k].Visibility = if ($k -eq $name) { "Visible" } else { "Collapsed" }
    }
    foreach ($k in $script:navMap.Keys) {
        $script:navMap[$k].Style = if ($k -eq $name) { $win.Resources["NavActive"] } else { $win.Resources["Nav"] }
    }
    (& $ctl "pageTitle").Text = $script:titleMap[$name]
    Update-ToolNav
}

function Show-KvCards ($scrollName, $hostName, $textName, $gridName, $cards) {
    (& $ctl $textName).Visibility = "Collapsed"
    (& $ctl $gridName).Visibility = "Collapsed"
    $h = & $ctl $hostName; $h.Children.Clear()
    foreach ($c in $cards) { $h.Children.Add($c) | Out-Null }
    (& $ctl $scrollName).Visibility = "Visible"
}

# ------ wire: navigation ------------------------------------------------------

(& $ctl "navDashboard").Add_Click({ Show-Page "Dashboard"; Refresh-Dashboard })
(& $ctl "navNetwork").Add_Click({ Show-Page "Network" })
(& $ctl "navHealth").Add_Click({ Show-Page "Health" })
(& $ctl "navServices").Add_Click({ Show-Page "Services" })
(& $ctl "navApps").Add_Click({ Show-Page "Apps" })
(& $ctl "navPrinters").Add_Click({ Show-Page "Printers"; Update-SpoolerStatus })
(& $ctl "navLogs").Add_Click({ Show-Page "Logs" })
(& $ctl "navRepair").Add_Click({
    Show-Page "Repair"
    $w = & $ctl "repairAdminWarn"
    if (Test-IsAdmin) { $w.Text = "Running as Administrator - repair operations available."; $w.Foreground = $script:T.PillOkFg }
    else { $w.Text = "NOT running as Administrator - SFC/DISM and resets will fail. Relaunch elevated."; $w.Foreground = $script:T.PillCritFg }
})
(& $ctl "navCleanup").Add_Click({ Show-Page "Cleanup" })
(& $ctl "navOptimize").Add_Click({ Show-Page "Optimize" })
(& $ctl "navTriage").Add_Click({ Show-Page "Triage" })
(& $ctl "navReport").Add_Click({ Show-Page "Report" })

# ------ wire: triage ----------------------------------------------------------
# The triage reads live in itmt-triage.ps1 and return a text block for triageOut.
function Run-Triage ($fn, $label, $btn) {
    Invoke-AsyncRead -FunctionName $fn -Button $btn -Label $label -OnResult {
        param($result); (& $ctl "triageOut").Text = ($result -join "`r`n")
    } -OnFail { param($e); (& $ctl "triageOut").Text = "Triage failed: $e" }
}
(& $ctl "btnFullTriage").Add_Click({ if (Test-ReadBusy) { return }; (& $ctl "triageOut").Text = "Running full triage (memory, boot, software, errors, crashes, network)...`r`nThis takes a few seconds."; Run-Triage 'Get-FullTriageText' 'full triage' (& $ctl "btnFullTriage") })
(& $ctl "btnMemPressure").Add_Click({ Run-Triage 'Get-MemoryPressureText' 'memory pressure' (& $ctl "btnMemPressure") })
(& $ctl "btnBootPerf").Add_Click({ Run-Triage 'Get-BootPerformanceText' 'boot performance' (& $ctl "btnBootPerf") })
(& $ctl "btnCrashDetail").Add_Click({ Run-Triage 'Get-BsodDetailText' 'crash detail' (& $ctl "btnCrashDetail") })
(& $ctl "btnErrorRollup").Add_Click({ Run-Triage 'Get-ErrorRollupText' 'recurring errors' (& $ctl "btnErrorRollup") })
(& $ctl "btnSoftTimeline").Add_Click({ Run-Triage 'Get-SoftwareTimelineText' 'software timeline' (& $ctl "btnSoftTimeline") })
(& $ctl "btnNetConfig").Add_Click({ Run-Triage 'Get-NetworkConfigText' 'network config' (& $ctl "btnNetConfig") })
(& $ctl "btnSaveTriage").Add_Click({
    $t = (& $ctl "triageOut").Text
    if ([string]::IsNullOrWhiteSpace($t)) { Set-Status "Run a triage check first - nothing to save"; return }
    $f = "$(Get-ItmtDesktop)\ITMT_Triage_$($env:COMPUTERNAME)_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
    Set-Content -Path $f -Value $t -Encoding UTF8
    Start-Process notepad.exe $f
    Set-Status "Triage saved to $f"
})

# ------ wire: network ---------------------------------------------------------

(& $ctl "btnPing").Add_Click({
    $t = (& $ctl "netTarget").Text.Trim(); $o = & $ctl "netOut"
    if (-not (Test-NetTarget $t)) { Set-Status "Invalid target - use a host name or IP (letters, digits, . : -)"; return }
    Invoke-LongOp -Command "ping -n 4 $t" -OutBox $o -Label "Ping $t"
})
(& $ctl "btnTrace").Add_Click({
    $t = (& $ctl "netTarget").Text.Trim(); $o = & $ctl "netOut"
    if (-not (Test-NetTarget $t)) { Set-Status "Invalid target - use a host name or IP (letters, digits, . : -)"; return }
    Invoke-LongOp -Command "tracert $t" -OutBox $o -Label "Traceroute $t"
})
(& $ctl "btnDns").Add_Click({
    $t = (& $ctl "netTarget").Text.Trim()
    if (-not (Test-NetTarget $t)) { Set-Status "Invalid target - use a host name or IP (letters, digits, . : -)"; return }
    Invoke-LongOp -Command "Resolve-DnsName -Name $t -ErrorAction Stop | Out-String" -OutBox (& $ctl "netOut") -Label "DNS lookup $t"
})
(& $ctl "btnAdapters").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-AdapterText' -Label 'network adapters' -Button (& $ctl "btnAdapters") -OnResult {
        param($d)
        $o = & $ctl "netOut"
        $o.AppendText("`r`n=== Network Adapters ===`r`n" + ($d -join "`r`n")); $o.ScrollToEnd()
    }
})
(& $ctl "btnFlush").Add_Click({
    $o = & $ctl "netOut"
    $o.AppendText("`r`n=== Clear DNS cache ===`r`n"); $o.AppendText((ipconfig /flushdns | Out-String)); $o.ScrollToEnd()
    Write-ActionLog "Flushed DNS cache"
})
(& $ctl "btnPathping").Add_Click({
    $t = (& $ctl "netTarget").Text.Trim(); $o = & $ctl "netOut"
    if (-not (Test-NetTarget $t)) { Set-Status "Invalid target - use a host name or IP (letters, digits, . : -)"; return }
    Invoke-LongOp -Command "pathping $t" -OutBox $o -Label "Pathping $t"
})
(& $ctl "btnPortTest").Add_Click({
    $t = (& $ctl "netTarget").Text.Trim(); $o = & $ctl "netOut"
    if (-not (Test-NetTarget $t)) { Set-Status "Invalid target - use a host name or IP (letters, digits, . : -)"; return }
    $p = ConvertTo-PortNumber (& $ctl "netPort").Text
    if ($null -eq $p) { Set-Status "Port must be a whole number 1-65535"; return }
    # $t is Test-NetTarget-validated and $p is a validated integer - no free text reaches the command.
    Invoke-LongOp -Command "Test-NetConnection -ComputerName $t -Port $p -WarningAction SilentlyContinue | Format-List ComputerName, RemoteAddress, RemotePort, PingSucceeded, TcpTestSucceeded | Out-String" `
        -OutBox $o -Label "Port test $t port $p"
})
(& $ctl "btnArp").Add_Click({
    $o = & $ctl "netOut"
    $o.AppendText("`r`n=== ARP cache ===`r`n"); $o.AppendText((arp -a | Out-String)); $o.ScrollToEnd()
})
(& $ctl "btnRoute").Add_Click({
    $o = & $ctl "netOut"
    $o.AppendText("`r`n=== Routing table ===`r`n"); $o.AppendText((route print | Out-String)); $o.ScrollToEnd()
})
(& $ctl "btnWifiPw").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-WifiPasswords' -Label 'saved WiFi profiles' -Button (& $ctl "btnWifiPw") -OnResult {
        param($d)
        $o = & $ctl "netOut"; $wifi = @($d | Where-Object { $_ })
        $o.AppendText("`r`n=== Saved WiFi Networks ===`r`n")
        if (-not $wifi.Count) { $o.AppendText("No saved wireless profiles (or no WiFi adapter).`r`n") }
        else { $o.AppendText(($wifi | Format-Table SSID, Security, Password -AutoSize | Out-String)) }
        $o.ScrollToEnd()
        Set-Status "WiFi profiles: $($wifi.Count)"
    }
})
(& $ctl "btnWifiReport").Add_Click({
    # netsh writes wlan-report-latest.html to ProgramData; copy it to the Desktop
    # (timestamped) and open it. Needs admin - unelevated, netsh prints its own error.
    $dest = ConvertTo-PsLiteral "$(Get-ItmtDesktop)\wlan-report_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
    Invoke-LongOp -OutBox (& $ctl "netOut") -Label "Wi-Fi report" -Command @"
netsh wlan show wlanreport
`$src = "`$env:ProgramData\Microsoft\Windows\WlanReport\wlan-report-latest.html"; `$dest = $dest
if (Test-Path -LiteralPath `$src) { Copy-Item -LiteralPath `$src -Destination `$dest -Force; "Report copied to: `$dest"; Start-Process `$dest }
else { 'wlan-report-latest.html not found - see the netsh output above (no WLAN interface?).' }
"@
})
(& $ctl "btnMapped").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-MappedDrives' -Label 'mapped drives' -Button (& $ctl "btnMapped") -OnResult {
        param($d)
        $o = & $ctl "netOut"; $m = @($d | Where-Object { $_ })
        if ($m.Count) { $o.Text = "MAPPED DRIVES`r`n" + ($m | Format-Table -AutoSize | Out-String).TrimEnd() + "`r`n" }
        else { $o.Text = "No mapped network drives (Get-SmbMapping returned nothing)." }
    }
})
(& $ctl "btnTimeSync").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-TimeSyncStatus' -Label 'time sync' -Button (& $ctl "btnTimeSync") -OnResult {
        param($d); (& $ctl "netOut").Text = "TIME SYNC (w32tm /query /status)`r`n`r`n" + ($d -join "`r`n")
    }
})
(& $ctl "btnShareTest").Add_Click({
    $unc = (& $ctl "shareUnc").Text.Trim()
    if (-not (Test-UncPath $unc)) { Set-Status "Enter a UNC path like \\server\share (letters, digits, dots, dashes, spaces)"; return }
    # Async: a dead server can hang the DNS/SMB probes for many seconds.
    Invoke-AsyncRead -FunctionName 'Get-ShareTest' -Arguments @($unc) -Label "share test $unc" -Button (& $ctl "btnShareTest") -OnResult {
        param($d); $o = & $ctl "netOut"; $o.AppendText("`r`n" + ($d -join "`r`n") + "`r`n"); $o.ScrollToEnd()
    }
})
(& $ctl "btnPublicIP").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-PublicIP' -Label 'public IP' -Button (& $ctl "btnPublicIP") -OnResult {
        param($d)
        $o = & $ctl "netOut"; $ip = @($d)[0]
        $o.AppendText("`r`n=== Public IP ===`r`n")
        if ($ip) { $o.AppendText("Your public IP address: $ip`r`n") }
        else { $o.AppendText("Could not reach a public-IP service (no internet?).`r`n") }
        $o.ScrollToEnd()
    }
})
(& $ctl "btnSpeed").Add_Click({
    $o = & $ctl "netOut"
    if (Get-Command fast -ErrorAction SilentlyContinue) {
        Invoke-LongOp -Command "fast" -OutBox $o -Label "Speed Test (fast.com)"
    } else {
        $o.AppendText("`r`n=== Speed Test ===`r`nfast-cli not installed. Install with:  npm install -g fast-cli`r`nOr use https://fast.com in a browser.`r`n")
        $o.ScrollToEnd()
    }
})

# ------ wire: health ----------------------------------------------------------

function Show-HealthText ($text) {
    (& $ctl "healthGrid").Visibility = "Collapsed"; (& $ctl "healthKvScroll").Visibility = "Collapsed"
    $b = & $ctl "healthOut"; $b.Visibility = "Visible"; $b.Text = $text
}
function Show-HealthGrid ($data) {
    (& $ctl "healthOut").Visibility = "Collapsed"; (& $ctl "healthKvScroll").Visibility = "Collapsed"
    (& $ctl "healthGrid").Visibility = "Visible"
    $script:healthData = @($data)
    Apply-HealthFilter
}

function Show-HealthKv ($cards) { Show-KvCards "healthKvScroll" "healthKv" "healthOut" "healthGrid" $cards }

(& $ctl "btnBattery").Add_Click({
    # Async: the powercfg /batteryreport fallback (when WMI capacity classes are absent) is slow.
    Invoke-AsyncRead -FunctionName 'Get-BatteryInfo' -Label 'battery' -Button (& $ctl "btnBattery") -OnResult {
        param($d)
        $b = @($d)[0]
        if (-not $b) { Show-HealthText "No battery detected (desktop or VM)."; return }
        Show-HealthKv @(New-BatteryCards $b)
    }
})
(& $ctl "btnHardware").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-SystemSummary' -Label 'hardware' -Button (& $ctl "btnHardware") -OnResult { param($d); Show-HealthKv @(New-HardwareCard @($d)[0]) }
})
(& $ctl "btnGpu").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-GpuInfo' -Label 'graphics' -Button (& $ctl "btnGpu") -OnResult { param($d); Show-HealthGrid $d }
})
function Show-PowerPlans {
    $plans  = @(Get-PowerPlans)
    $active = $plans | Where-Object IsActive | Select-Object -First 1
    $c = New-KvCard "Power Plans"
    Add-KvRow $c.Stack "Active plan" $(if($active){$active.ElementName}else{'unknown'}) 'ok'
    $row = New-Object System.Windows.Controls.WrapPanel; $row.Margin = "0,10,0,4"
    foreach ($p in ($plans | Where-Object { -not $_.IsActive })) {
        $b = New-Object System.Windows.Controls.Button
        $b.Style = $win.Resources['Ghost']; $b.Content = "Switch to $($p.ElementName)"; $b.Tag = $p.Guid
        $b.Add_Click({ param($s,$e); Set-PowerPlanByGuid $s.Tag; Show-PowerPlans })
        $row.Children.Add($b) | Out-Null
    }
    if ($row.Children.Count) { $c.Stack.Children.Add($row) | Out-Null }
    else { Add-KvRow $c.Stack "Other plans" "none - Windows offers only the active plan on this device" $null }
    Add-KvRow $c.Stack "Tip" "High Performance speeds up; Power Saver extends battery." $null
    Show-HealthKv @($c.Card)
    Set-Status "Active power plan: $(if($active){$active.ElementName}else{'unknown'})"
}
(& $ctl "btnPowerPlan").Add_Click({ Show-PowerPlans })
(& $ctl "btnEnvVars").Add_Click({
    $vars = [System.Environment]::GetEnvironmentVariables().GetEnumerator() |
        Select-Object @{N="Variable";E={$_.Key}}, @{N="Value";E={$_.Value}} | Sort-Object Variable
    Show-HealthGrid $vars
})
(& $ctl "btnTopProc").Add_Click({
    # Two-point CPU sample (Task Manager math) - the read sleeps 3 s by design.
    Invoke-AsyncRead -FunctionName 'Get-TopProcessSample' -Label 'top processes (3 s CPU sample)' -Button (& $ctl "btnTopProc") -OnResult { param($d); Show-HealthGrid $d }
})
(& $ctl "btnSoftware").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-SoftwareList' -Label 'installed software' -Button (& $ctl "btnSoftware") -OnResult { param($d); Show-HealthGrid $d }
})
(& $ctl "btnDiskHealth").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-DiskHealth' -Label 'disk health' -Button (& $ctl "btnDiskHealth") -OnResult { param($d); Show-HealthGrid $d }
})
(& $ctl "btnProblemDev").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-ProblemDevices' -Label 'problem devices' -Button (& $ctl "btnProblemDev") -OnResult {
        param($d)
        if (-not $d) { Show-HealthText "No problem devices - all hardware reporting OK (ConfigManagerErrorCode 0)." }
        else { Show-HealthGrid $d }
    }
})
(& $ctl "btnCrashHist").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-CrashHistory' -Label 'crash history' -Button (& $ctl "btnCrashHist") -OnResult {
        param($d)
        if (-not $d) { Show-HealthText "No bugchecks or unexpected shutdowns found in the System log." }
        else { Show-HealthGrid $d }
    }
})
(& $ctl "btnDefender").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-DefenderStatus' -Label 'AV posture' -Button (& $ctl "btnDefender") -OnResult {
        param($d)
        $s = @($d)[0]
        if (-not $s) { Show-HealthText "No AV status readable (Defender module and SecurityCenter2 both unavailable)."; return }
        Show-HealthKv @(New-DefenderCard $s)
    }
})
(& $ctl "btnWinsat").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-PerfScores' -Label 'WinSAT scores' -Button (& $ctl "btnWinsat") -OnResult {
        param($d)
        $w = @($d)[0]
        if (-not $w -or $w.Base -le 0) {
            Show-HealthText "No WinSAT assessment stored on this device.`r`n`r`nRun 'winsat formal' from an elevated console (idle maintenance normally keeps this fresh), then check again."
            return
        }
        Show-HealthKv @(New-WinsatCard $w)
        Write-ActionLog "Viewed WinSAT performance scores"
    }
})
(& $ctl "btnDiskWear").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-DiskWear' -Label 'disk reliability counters' -Button (& $ctl "btnDiskWear") -OnResult {
        param($d)
        if ($d) { Show-HealthGrid $d }
        else { Show-HealthText "No physical disks readable - reliability counters need Administrator rights." }
    }
})
(& $ctl "btnFirewall").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-FirewallState' -Label 'firewall profiles' -Button (& $ctl "btnFirewall") -OnResult {
        param($d)
        if (-not $d) { Show-HealthText "Could not read firewall profiles (Get-NetFirewallProfile returned nothing)."; return }
        $c = New-KvCard "Windows Firewall"
        foreach ($p in $d) { Add-KvRow $c.Stack "$($p.Name) profile" $(if ($p.On) { "On" } else { "OFF" }) $(if ($p.On) { 'ok' } else { 'crit' }) }
        Add-KvRow $c.Stack "Healthy default" "all three profiles On" $null
        Show-HealthKv @($c.Card)
    }
})
(& $ctl "btnBatReport").Add_Click({
    $f = ConvertTo-PsLiteral "$(Get-ItmtDesktop)\ITMT_BatteryReport_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
    Show-HealthText ""
    Invoke-LongOp -OutBox (& $ctl "healthOut") -Label 'Battery report (powercfg /batteryreport)' -Command @"
`$f = $f
if (-not (Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)) { 'No battery detected (desktop or VM) - report skipped.'; return }
powercfg /batteryreport /output `$f
if (Test-Path -LiteralPath `$f) { Start-Process `$f; "Battery report saved and opened: `$f" } else { 'powercfg /batteryreport produced no file.' }
"@
})
# Benchmark & power (v1.14). winsat streams text; energy/sleepstudy write HTML to
# a path (like batteryreport/wlanreport) - copied to the Desktop and opened.
(& $ctl "btnBenchDisk").Add_Click({
    Show-HealthText ""
    Invoke-LongOp -Command 'winsat disk' -OutBox (& $ctl "healthOut") -Label 'Disk benchmark (winsat disk)'
})
(& $ctl "btnBenchMem").Add_Click({
    Show-HealthText ""
    Invoke-LongOp -Command 'winsat mem' -OutBox (& $ctl "healthOut") -Label 'Memory benchmark (winsat mem)'
})
(& $ctl "btnEnergyReport").Add_Click({
    $f = ConvertTo-PsLiteral "$(Get-ItmtDesktop)\ITMT_EnergyReport_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
    Show-HealthText ""
    Invoke-LongOp -OutBox (& $ctl "healthOut") -Label 'Energy report (powercfg /energy, ~70 s)' -Command @"
`$f = $f
powercfg /energy /output `$f /duration 60
if (Test-Path -LiteralPath `$f) { Start-Process `$f; "Energy report saved and opened: `$f" }
else { 'powercfg /energy produced no file - needs an elevated session.' }
"@
})
(& $ctl "btnSleepStudy").Add_Click({
    $f = ConvertTo-PsLiteral "$(Get-ItmtDesktop)\ITMT_SleepStudy_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
    Show-HealthText ""
    Invoke-LongOp -OutBox (& $ctl "healthOut") -Label 'Sleep study (powercfg /sleepstudy)' -Command @"
`$f = $f
powercfg /sleepstudy /output `$f
if (Test-Path -LiteralPath `$f) { Start-Process `$f; "Sleep study saved and opened: `$f" }
else { 'powercfg /sleepstudy produced no file - needs admin, and only Modern Standby devices support it.' }
"@
})
(& $ctl "btnHotfix").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-HotfixList' -Label 'installed updates' -Button (& $ctl "btnHotfix") -OnResult {
        param($d); if ($d) { Show-HealthGrid $d } else { Show-HealthText "Get-HotFix returned nothing." }
    }
})
(& $ctl "btnDrivers").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-DriverInventory' -Label 'driver inventory' -Button (& $ctl "btnDrivers") -OnResult { param($d); Show-HealthGrid $d }
})
(& $ctl "healthFilter").Add_TextChanged({ Apply-HealthFilter })

# ------ wire: services --------------------------------------------------------

(& $ctl "btnSvcRefresh").Add_Click({ Load-Services })
(& $ctl "btnSvcStart").Add_Click({
    $n = Selected-Service; if (-not $n) { Set-Status "Select a service first"; return }
    Invoke-ServiceAction $n 'start' (& $ctl "btnSvcStart")
})
(& $ctl "btnSvcStop").Add_Click({
    $n = Selected-Service; if (-not $n) { Set-Status "Select a service first"; return }
    if ([System.Windows.MessageBox]::Show("Stop service '$n'?","Confirm","YesNo","Warning") -ne "Yes") { return }
    Invoke-ServiceAction $n 'stop' (& $ctl "btnSvcStop")
})
(& $ctl "btnSvcRestart").Add_Click({
    $n = Selected-Service; if (-not $n) { Set-Status "Select a service first"; return }
    if ([System.Windows.MessageBox]::Show("Restart service '$n'?","Confirm","YesNo","Warning") -ne "Yes") { return }
    Invoke-ServiceAction $n 'restart' (& $ctl "btnSvcRestart")
})

# ------ wire: apps (debloat) --------------------------------------------------

function Show-AppsView {
    $f = (& $ctl "appsFilter").Text
    $view = @($script:appxItems)
    if ($f) { $view = @($view | Where-Object { $_.Name -like "*$f*" -or $_.Publisher -like "*$f*" }) }
    (& $ctl "appsGrid").ItemsSource = $view
    (& $ctl "appsCount").Text = "$($view.Count) / $(@($script:appxItems).Count) shown"
}
function Load-Apps {
    Invoke-AsyncRead -FunctionName 'Get-AppxList' -Label 'installed apps' -Button (& $ctl "btnAppsLoad") -OnResult {
        param($d)
        $script:appxItems = @($d)
        Show-AppsView
        Set-Status "$($script:appsNote)Installed apps: $(@($script:appxItems).Count)"
        $script:appsNote = ''
    }
}

(& $ctl "btnAppsLoad").Add_Click({ Load-Apps })
(& $ctl "appsFilter").Add_TextChanged({ if (@($script:appxItems).Count) { Show-AppsView } })
(& $ctl "btnAppsRemove").Add_Click({
    $sel = @((& $ctl "appsGrid").SelectedItems)
    if (-not $sel.Count) { Set-Status "Select app(s) to remove first"; return }
    $names = ($sel | ForEach-Object { $_.Name }) -join "`r`n"
    if ([System.Windows.MessageBox]::Show("Remove these $($sel.Count) app(s) for the current user?`r`n`r`n$names","Remove apps","YesNo","Warning") -ne "Yes") { return }
    $pkgs = [string[]]@($sel | ForEach-Object { $_.PackageFullName })
    Invoke-AsyncRead -FunctionName 'Remove-AppxList' -Arguments @(,$pkgs) -Label "remove $($pkgs.Count) app(s)" -Button (& $ctl "btnAppsRemove") -Changes -OnResult {
        param($d)
        $r = @($d)[0]
        $script:appsNote = "Removed $($r.Removed) app(s)$(if (@($r.Failed).Count) { "; $(@($r.Failed).Count) failed (may be provisioned/system)" }). "
        Load-Apps
    }
})

# ------ wire: printers --------------------------------------------------------

(& $ctl "btnPrintersLoad").Add_Click({
    # Async: printer enumeration can hang ~30s if a mapped network printer is offline.
    Invoke-AsyncRead -FunctionName 'Get-Printers' -Label 'printers' -Button (& $ctl "btnPrintersLoad") -OnResult {
        param($d); (& $ctl "printerGrid").ItemsSource = @($d); Update-SpoolerStatus; Write-ActionLog "Loaded printers ($(@($d).Count))"
    }
})
(& $ctl "btnPrintQueue").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-PrintQueue' -Label 'print queue' -Button (& $ctl "btnPrintQueue") -OnResult {
        param($d)
        (& $ctl "printerGrid").ItemsSource = @($d)
        Set-Status "Print queue: $(@($d).Count) job(s)"
        Write-ActionLog "Viewed print queue ($(@($d).Count))"
    }
})
(& $ctl "btnTestPage").Add_Click({
    $row = (& $ctl "printerGrid").SelectedItem
    if (-not $row -or -not $row.Name) { Set-Status "Select a printer first (Show printers)"; return }
    if ([System.Windows.MessageBox]::Show("Print a test page on '$($row.Name)'?","Test page","YesNo","Question") -ne "Yes") { return }
    Invoke-AsyncRead -FunctionName 'Send-TestPage' -Arguments @("$($row.Name)") -Label 'test page' -Button (& $ctl "btnTestPage") -Changes -OnResult {
        param($d); Set-Status "Test page sent to $(@($d)[0])"; Write-ActionLog "Test page sent: $(@($d)[0])"
    }
})
(& $ctl "btnRestartSpool").Add_Click({
    if ([System.Windows.MessageBox]::Show("Restart the Print Spooler service? In-progress jobs will be cleared.","Restart spooler","YesNo","Warning") -ne "Yes") { return }
    Invoke-ServiceAction 'Spooler' 'restart' (& $ctl "btnRestartSpool") { Update-SpoolerStatus }
})
(& $ctl "btnClearJobs").Add_Click({
    if ([System.Windows.MessageBox]::Show("Cancel all queued print jobs on this machine?","Clear jobs","YesNo","Warning") -ne "Yes") { return }
    Invoke-AsyncRead -FunctionName 'Reset-PrintQueue' -Label 'clear print jobs' -Button (& $ctl "btnClearJobs") -Changes -OnResult {
        param($d)
        $r = @($d)[0]
        (& $ctl "printerGrid").ItemsSource = @($r.Jobs)
        Set-Status "Cleared $($r.Removed) print job(s)$(if (@($r.Jobs).Count) { ", $(@($r.Jobs).Count) could not be removed" })"
        Write-ActionLog "Cleared print jobs: $($r.Removed)"
    }
})

# ------ wire: logs ------------------------------------------------------------

(& $ctl "btnLogLoad").Add_Click({
    # Order matches the logType ComboBox.
    $preset = @('SystemErrors','AppErrors','SystemWarnings','LogonHistory','Critical','AppCrashes')[(& $ctl "logType").SelectedIndex]
    Invoke-AsyncRead -FunctionName 'Get-LogPreset' -Arguments @($preset) -Label "log: $preset" -Button (& $ctl "btnLogLoad") -OnResult {
        param($d)
        $script:logData = @($d)
        Apply-LogFilter
        $hint = if (-not $script:logData.Count -and $script:readLabel -like '*LogonHistory' -and -not (Test-IsAdmin)) { ' - the Security log needs Administrator' } else { '' }
        Set-Status "Loaded $($script:logData.Count) entries$hint"
    }
})
(& $ctl "btnEventsAround").Add_Click({
    $t = ConvertTo-AroundTime (& $ctl "logAroundTime").Text
    if (-not $t) { Set-Status "Enter a time like 14:02 (today) or 2026-07-12 14:02"; return }
    Invoke-AsyncRead -FunctionName 'Get-EventsAround' -Arguments @($t, 5) -Label "events around $($t.ToString('yyyy-MM-dd HH:mm'))" -Button (& $ctl "btnEventsAround") -OnResult {
        param($d); $script:logData = @($d); Apply-LogFilter; Set-Status "Loaded $($script:logData.Count) entries: $($script:readLabel) (+/- 5 min)"
    }
})
(& $ctl "logFilter").Add_TextChanged({ Apply-LogFilter })

# ------ wire: repair ----------------------------------------------------------

$repairOps = @(
    # sfc.exe emits UTF-16 output; decode it as Unicode for the duration of the run or every character renders spaced out.
    @{ Btn='btnSfc';        Cmd='$e=[Console]::OutputEncoding; try { [Console]::OutputEncoding=[Text.Encoding]::Unicode; sfc /scannow } finally { [Console]::OutputEncoding=$e }'; Label='SFC /scannow'; Confirm=$null }
    @{ Btn='btnDismCheck';  Cmd='DISM /Online /Cleanup-Image /CheckHealth';  Label='DISM CheckHealth';  Confirm=$null }
    @{ Btn='btnDismScan';   Cmd='DISM /Online /Cleanup-Image /ScanHealth';   Label='DISM ScanHealth';   Confirm=$null }
    @{ Btn='btnDismRestore';Cmd='DISM /Online /Cleanup-Image /RestoreHealth';Label='DISM RestoreHealth';Confirm='Run DISM /RestoreHealth? Takes 10-30 min and needs internet.' }
    # read-only scan: no /f or /r, so it reports problems without locking the volume or scheduling a reboot
    @{ Btn='btnChkdsk';     Cmd='chkdsk $env:SystemDrive';                   Label='chkdsk (read-only scan)'; Confirm=$null }
    @{ Btn='btnTcpReset';   Cmd='netsh int ip reset';                        Label='Reset TCP/IP';      Confirm='Reset TCP/IP stack? Reboot recommended after.' }
    @{ Btn='btnWinsock';    Cmd='netsh winsock reset';                       Label='Reset Winsock';     Confirm='Reset Winsock catalog? Reboot recommended after.' }
    @{ Btn='btnLicense';    Cmd="cscript //Nologo `"$env:SystemRoot\System32\slmgr.vbs`" /xpr"; Label='License Status'; Confirm=$null }
    @{ Btn='btnDismAnalyze';Cmd='DISM /Online /Cleanup-Image /AnalyzeComponentStore'; Label='DISM AnalyzeComponentStore'; Confirm=$null }
    # No /ResetBase on purpose: it makes installed updates permanent (uninstall impossible).
    @{ Btn='btnDismCleanup';Cmd='DISM /Online /Cleanup-Image /StartComponentCleanup'; Label='DISM StartComponentCleanup'; Confirm='Clean up the Windows component store (WinSxS)? Often reclaims gigabytes on older installs. Needs admin; 10-30 min.' }
)
foreach ($op in $repairOps) {
    (& $ctl $op.Btn).Add_Click({
        if ($op.Confirm -and [System.Windows.MessageBox]::Show($op.Confirm,"Confirm","YesNo","Warning") -ne "Yes") { return }
        Invoke-LongOp -Command $op.Cmd -OutBox (& $ctl "repairOut") -Label $op.Label
    }.GetNewClosure())
}
(& $ctl "btnMemDiag").Add_Click({
    # mdsched shows its own restart-now-or-later dialog - no ITMT gate needed.
    try { Start-Process mdsched.exe; Set-Status "Windows Memory Diagnostic opened - it offers to test RAM at the next restart" }
    catch { Set-Status "Could not open mdsched: $($_.Exception.Message)" }
})
# Restart timer (v1.14): schedule a reboot 60 min out, with a cancel. Confirm-gated.
(& $ctl "btnRestartTimer").Add_Click({
    if ([System.Windows.MessageBox]::Show("Schedule a restart in 1 hour (60 min from now)? Save your work before then. Use 'Cancel Restart' to call it off.","Restart in 1 hour","YesNo","Warning") -ne "Yes") { return }
    $o = & $ctl "repairOut"
    $out = (shutdown /r /t 3600 /c "ITMT scheduled restart" 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -eq 0) { $o.AppendText("`r`nRestart scheduled for $((Get-Date).AddHours(1).ToString('HH:mm')). Cancel with 'Cancel Restart'.`r`n") }
    else { $o.AppendText("`r`nCould not schedule restart:`r`n$out`r`n") }
    $o.ScrollToEnd(); Set-Status "Restart scheduled (+1 h)"
})
(& $ctl "btnCancelRestart").Add_Click({
    $o = & $ctl "repairOut"
    $out = (shutdown /a 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -eq 0) { $o.AppendText("`r`nPending restart cancelled.`r`n") }
    else { $o.AppendText("`r`nNo restart was pending (nothing to cancel).`r`n") }
    $o.ScrollToEnd(); Set-Status "Restart cancelled"
})
(& $ctl "btnDirtyBit").Add_Click({
    # Instant reads (fsutil + one registry value) - no runspace needed.
    $o = & $ctl "repairOut"
    $o.AppendText("`r`n=== Dirty Bit Check ($env:SystemDrive) ===`r`n" + (Get-DirtyBitStatus) + "`r`n")
    $o.ScrollToEnd()
})

# ------ wire: cleanup ---------------------------------------------------------

(& $ctl "btnCalcSizes").Add_Click({
    if (Test-ReadBusy) { return }
    (& $ctl "cleanOut").Text = "Calculating...`r`n"
    Invoke-AsyncRead -FunctionName 'Get-PersonalCleanupSizes' -Label 'folder sizes' -Button (& $ctl "btnCalcSizes") -OnResult {
        param($d); foreach ($r in $d) { (& $ctl "cleanOut").AppendText(("  {0,-17}: {1} MB  {2}`r`n" -f $r.Label, $r.MB, $r.Note)) }
    }
})
(& $ctl "btnClean").Add_Click({
    if (Test-ReadBusy) { return }
    $steps    = [string[]](Get-CheckedSteps ([ordered]@{ ckUserTemp='UserTemp'; ckWinTemp='WinTemp'; ckWuCache='WuCache'; ckThumbs='Thumbs'; ckPrefetch='Prefetch'; ckRecycle='Recycle' }))
    $browsers = [string[]](Get-CheckedSteps ([ordered]@{ ckChrome='Chrome'; ckEdge='Edge'; ckFirefox='Firefox' }))
    if (-not ($steps.Count + $browsers.Count)) { Set-Status "Tick at least one item to clean"; return }
    if ([System.Windows.MessageBox]::Show((Get-CleanupPrompt $steps $browsers ([Security.Principal.WindowsIdentity]::GetCurrent().Name)),"Confirm cleanup","YesNo","Warning","No") -ne "Yes") { return }
    (& $ctl "cleanOut").AppendText("`r`n=== Cleanup ===`r`n")
    Invoke-AsyncRead -FunctionName 'Invoke-PersonalCleanup' -Arguments @($steps, $browsers) -Label 'disk cleanup' -Button (& $ctl "btnClean") -Changes -OnResult {
        param($d); $t = Show-CleanupResults (& $ctl "cleanOut") $d; Set-Status "Cleanup complete: $($t.FreedMB) MB freed"
    } -OnFail { param($e); (& $ctl "cleanOut").AppendText("  Cleanup failed: $e`r`n") }
})
(& $ctl "btnCleanmgr").Add_Click({ Start-Process cleanmgr })

# ------ wire: optimize --------------------------------------------------------

function Load-StartupItems {
    Invoke-AsyncRead -FunctionName 'Get-AllStartupItems' -Label 'startup items' -Button (& $ctl "btnStartupLoad") -OnResult {
        param($d)
        $script:startupItems = @($d)
        Apply-StartupFilter
        $en = @($script:startupItems | Where-Object Status -eq 'Enabled').Count
        Set-Status "Startup items: $(@($script:startupItems).Count) ($en enabled)"
    }
}
function Apply-StartupFilter {
    $grid = & $ctl "startupGrid"
    $f = (& $ctl "startupFilter").Text
    if ([string]::IsNullOrWhiteSpace($f)) {
        $grid.ItemsSource = @($script:startupItems)
    } else {
        $grid.ItemsSource = @($script:startupItems | Where-Object {
            $o = $_
            @($o.PSObject.Properties | Where-Object { $_.Name -notlike '_*' -and $_.Value -and $_.Value.ToString() -like "*$f*" }).Count -gt 0
        })
    }
}
(& $ctl "startupFilter").Add_TextChanged({ Apply-StartupFilter })

# winget is inbox on Win11 / Store-delivered on Win10 1809+ - detect and degrade
# gracefully instead of breaking the zero-dependency promise.
function Test-Winget {
    if (Get-Command winget -ErrorAction SilentlyContinue) { return $true }
    (& $ctl "optimizeOut").Text = "winget is not available in this session.`r`n`r`nOn Windows 11 it is inbox; on Windows 10 install 'App Installer' from the Microsoft Store. Elevated sessions on some machines cannot see the per-user winget alias."
    $false
}
(& $ctl "btnWingetList").Add_Click({
    if (-not (Test-Winget)) { return }
    Invoke-LongOp -Command 'winget upgrade --include-unknown' -OutBox (& $ctl "optimizeOut") -Label "winget upgrade (list only)"
})
(& $ctl "btnWingetAll").Add_Click({
    if (-not (Test-Winget)) { return }
    if ([System.Windows.MessageBox]::Show("Update ALL apps winget can update? Installers run one after another and may take a long time. Save your work in open apps first - some installers close the app they update.","Update all apps","YesNo","Warning") -ne "Yes") { return }
    Invoke-LongOp -Command 'winget upgrade --all --include-unknown --accept-source-agreements' -OutBox (& $ctl "optimizeOut") -Label "winget upgrade --all"
})
(& $ctl "btnWsreset").Add_Click({
    if ([System.Windows.MessageBox]::Show("Reset the Microsoft Store cache? Takes ~30 seconds; the Store opens when done.","Reset Store cache","YesNo","Question") -ne "Yes") { return }
    try { Start-Process wsreset.exe; Set-Status "wsreset running - the Store opens when the cache is cleared" }
    catch { Set-Status "Could not run wsreset: $($_.Exception.Message)" }
})
(& $ctl "btnTriage").Add_Click({
    if (Test-ReadBusy) { return }
    (& $ctl "optimizeOut").Text = "SLOWNESS TRIAGE  -  $env:COMPUTERNAME  -  $(Get-Date -Format 'yyyy-MM-dd HH:mm')`r`n`r`n"
    Invoke-AsyncRead -FunctionName 'Get-SlownessTriage' -Label 'slowness triage' -Button (& $ctl "btnTriage") -OnResult {
        param($d)
        $o = & $ctl "optimizeOut"
        foreach ($c in $d) { $o.AppendText(("  [{0,-4}] {1,-24} {2}`r`n" -f $c.Result, $c.Check, $c.Detail)) }
        $o.AppendText("`r`nTip: WARN/FAIL rows are your remediation list. Use Quick clean-up or a reboot.`r`n")
        Set-Status "Triage complete"
    } -OnFail { param($e); (& $ctl "optimizeOut").AppendText("Failed: $e`r`n") }
})
(& $ctl "btnQuickOpt").Add_Click({
    if (Test-ReadBusy) { return }
    if ([System.Windows.MessageBox]::Show("Quick clean-up clears temp files, thumbnails, prefetch, Chrome and Edge caches and flushes DNS. Continue?","Quick clean-up","YesNo","Warning") -ne "Yes") { return }
    (& $ctl "optimizeOut").Text = "QUICK OPTIMIZE  -  $(Get-Date -Format 'HH:mm:ss')`r`n`r`n"
    $steps = [string[]]('UserTemp','WinTemp','Thumbs','Prefetch','Dns')
    Invoke-AsyncRead -FunctionName 'Invoke-PersonalCleanup' -Arguments @($steps, [string[]]('Chrome','Edge')) -Label 'Quick clean-up' -Button (& $ctl "btnQuickOpt") -Changes -OnResult {
        param($d); $t = Show-CleanupResults (& $ctl "optimizeOut") $d; Set-Status "Quick clean-up complete: $($t.FreedMB) MB freed"
    } -OnFail { param($e); (& $ctl "optimizeOut").AppendText("  Quick clean-up failed: $e`r`n") }
})
(& $ctl "btnRestartExplorer").Add_Click({
    if ([System.Windows.MessageBox]::Show("Restart Windows Explorer (taskbar + desktop)? Open Explorer windows will close.","Restart Explorer","YesNo","Warning") -ne "Yes") { return }
    Set-Status "Restarting Explorer..."
    Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 800
    if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
    Set-Status "Explorer restarted"
})
(& $ctl "btnFlushDns2").Add_Click({
    $o = & $ctl "optimizeOut"; $o.AppendText("`r`n"); $o.AppendText((ipconfig /flushdns | Out-String)); $o.ScrollToEnd()
    Set-Status "DNS cache flushed"
})
# Scheduled-task autoruns (v1.14): enabled, NON-Microsoft tasks - the persistence
# spot the Startup Manager can't see. \Microsoft\* is Windows' own; hide it.
(& $ctl "btnSchTasks").Add_Click({
    if (Test-ReadBusy) { return }
    (& $ctl "optimizeOut").Text = "Enabled scheduled tasks outside \Microsoft\ (crapware persistence lives here):`r`n`r`n"
    Invoke-AsyncRead -FunctionName 'Get-TaskAutoruns' -Label 'scheduled-task autoruns' -Button (& $ctl "btnSchTasks") -OnResult {
        param($d)
        $o = & $ctl "optimizeOut"; $rows = @($d | Where-Object { $_ })
        if ($rows.Count) { $o.AppendText(($rows | Format-Table -AutoSize | Out-String -Width 200)) }
        else { $o.AppendText("None found - only Windows' own tasks are enabled. (A clean result.)`r`n") }
        $o.AppendText("`r`nManage these in Task Scheduler (taskschd.msc). ITMT lists them read-only.`r`n")
        $o.ScrollToEnd()
    } -OnFail { param($e); (& $ctl "optimizeOut").AppendText("Could not enumerate scheduled tasks: $e`r`n") }
})
# ------ guarded trio (v1.15): each prompts for a target, validates it with a
# tested lib function, refuses unsafe input, confirms, then runs. All red. ------
(& $ctl "btnPermFix").Add_Click({
    $p = [Microsoft.VisualBasic.Interaction]::InputBox("Folder to take ownership of and reset permissions on.`r`n(A folder you own but can't open/delete - e.g. an external drive or post-reinstall leftovers. System folders are refused.)","Fix Permissions","")
    if (-not $p) { return }
    if (-not (Test-OwnershipTarget $p)) { [System.Windows.MessageBox]::Show("That path is empty, a drive root, a system folder, or contains unsafe characters. Pick a normal folder you own.","Refused","OK","Warning") | Out-Null; return }
    if (-not (Test-Path -LiteralPath $p -PathType Container)) { [System.Windows.MessageBox]::Show("Folder not found:`r`n$p","Not found","OK","Warning") | Out-Null; return }
    if ([System.Windows.MessageBox]::Show("Take ownership and RESET permissions on:`r`n$p`r`n`r`nThis changes NTFS ACLs on every file underneath. Continue?","Fix Permissions - confirm","YesNo","Warning") -ne "Yes") { return }
    $o = & $ctl "optimizeOut"; $o.Text = "Fixing permissions on $p ...`r`n"
    # The path is embedded as a SINGLE-QUOTED literal: Test-OwnershipTarget refuses ' $ and
    # backtick, so nothing in it can expand or break out of the quotes. Trailing '\' is
    # trimmed - PS 5.1 would hand "C:\my dir\" to the exe with an escaped closing quote.
    $q = ConvertTo-PsLiteral $p.Trim().TrimEnd('\')
    Invoke-LongOp -Command "takeown /f $q /r /d y; if (`$LASTEXITCODE) { throw 'takeown failed' }; icacls $q /reset /t /c" -OutBox $o -Label "Fix permissions"
})
(& $ctl "btnProfileBackup").Add_Click({
    if ($script:jobPs) { Set-Status "A task is already running"; return }
    $src = $env:USERPROFILE
    $dest = [Microsoft.VisualBasic.Interaction]::InputBox("Destination folder to MIRROR your profile into.`r`n`r`nProfile: $src`r`n`r`nWARNING: /MIR makes the destination an EXACT copy - anything already in it that is not in your profile will be DELETED. Use a new folder on another drive.","Backup Profile","")
    if (-not $dest) { return }
    try {
        $dest = $dest.TrimEnd('\')
        $profiles = @(Get-CimInstance Win32_UserProfile -ErrorAction Stop | ForEach-Object { $_.LocalPath })
        if (-not $profiles.Count -or -not (Test-BackupDestination $dest $src $profiles)) { throw 'Unsafe destination or unavailable profile inventory.' }
        $drive = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$($dest.Substring(0,2))'" -ErrorAction Stop
        if ($drive.DriveType -notin 2,3) { throw 'Choose a local disk.' }
        $parent = Get-Item -LiteralPath (Split-Path -Parent $dest) -Force -ErrorAction Stop
        if (-not $parent.PSIsContainer) { throw 'Choose an existing parent directory.' }
        while ($parent) {
            if ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked folders are unsafe.' }
            $parent = $parent.Parent
        }
        if (Test-Path -LiteralPath $dest -ErrorAction Stop) { throw 'Choose a new folder. Existing destinations are refused.' }
        if ([System.Windows.MessageBox]::Show("Mirror $src into new folder $dest?`r`nMirroring deletes destination files absent from the source.","Backup Profile - confirm","YesNo","Warning","No") -ne "Yes") { return }
        # Without -Force, a competing creator also causes refusal.
        New-Item -Path $dest -ItemType Directory -ErrorAction Stop | Out-Null
    } catch { [System.Windows.MessageBox]::Show($_.Exception.Message,"Refused","OK","Warning") | Out-Null; return }
    $o = & $ctl "optimizeOut"; $o.Text = "Mirroring profile to $dest ...`r`n(this can take a while)`r`n"
    # /XJ skips junctions (avoids the AppData reparse-loop); /R:1 /W:1 keeps it from hanging on a locked file.
    # Paths as SINGLE-QUOTED literals (the validator refuses ' $ and backtick in $dest; the
    # profile path's quotes are doubled) and without a trailing '\' (PS 5.1 native quoting).
    $qs = ConvertTo-PsLiteral $src.TrimEnd('\')
    $qd = ConvertTo-PsLiteral $dest.Trim().TrimEnd('\')
    Invoke-LongOp -Command "robocopy $qs $qd /MIR /XJ /R:1 /W:1 /NP" -OutBox $o -Label "Profile backup"
})
(& $ctl "btnFreeWipe").Add_Click({
    $d = [Microsoft.VisualBasic.Interaction]::InputBox("Drive letter to wipe FREE space on (already-deleted files become unrecoverable).`r`nExisting files are NOT touched. Example: C","Wipe Free Space","$($env:SystemDrive.TrimEnd(':'))")
    $drv = ConvertTo-WipeDrive $d
    if (-not $drv) { if ($d) { [System.Windows.MessageBox]::Show("Enter a single drive letter (e.g. C).","Refused","OK","Warning") | Out-Null }; return }
    if (-not (Test-Path -LiteralPath $drv)) { [System.Windows.MessageBox]::Show("Drive not found: $drv","Not found","OK","Warning") | Out-Null; return }
    if ([System.Windows.MessageBox]::Show("Overwrite all FREE space on $drv so deleted files can't be recovered?`r`n`r`nYour existing files are safe. This can take a long time on a big/slow drive.","Wipe Free Space - confirm","YesNo","Warning") -ne "Yes") { return }
    $o = & $ctl "optimizeOut"; $o.Text = "Wiping free space on $drv (cipher /w) - this can take a long time...`r`n"
    Invoke-LongOp -Command "cipher /w:$drv" -OutBox $o -Label "Wipe free space"
})
# Analyze disk (v1.14): fragmentation (HDD) + TRIM status (SSD). Read-only.
(& $ctl "btnDiskAnalyze").Add_Click({
    $drv = $env:SystemDrive
    $cmd = "Write-Output '=== Fragmentation ($drv, defrag /A - analyze only) ==='; defrag $drv /A; if (`$LASTEXITCODE) { throw 'defrag failed' }; " +
           "Write-Output ''; Write-Output '=== SSD TRIM status (fsutil) ==='; " +
           "`$t = (fsutil behavior query DisableDeleteNotify) -join ' '; " +
           "if (`$t -match 'DisableDeleteNotify\s*=\s*0|NTFS DisableDeleteNotify = 0') { Write-Output 'TRIM is ENABLED (0 = on) - good for SSDs.' } " +
           "elseif (`$t -match '= 1') { Write-Output 'TRIM is DISABLED (1) - on an SSD this hurts; on an HDD it is irrelevant.' } else { Write-Output `$t }"
    Invoke-LongOp -Command $cmd -OutBox (& $ctl "optimizeOut") -Label "Analyze disk ($drv)"
})
(& $ctl "btnStartupLoad").Add_Click({ Load-StartupItems })
(& $ctl "btnStartupDisable").Add_Click({
    $sel = @((& $ctl "startupGrid").SelectedItems)
    if (-not $sel.Count) { Set-Status "Select startup item(s) first"; return }
    if ([System.Windows.MessageBox]::Show("Disable $($sel.Count) startup item(s)? They won't auto-launch at next logon (reversible).","Disable startup","YesNo","Warning") -ne "Yes") { return }
    foreach ($it in $sel) {
        try { Set-StartupItemState $it $false }
        catch { [System.Windows.MessageBox]::Show("Could not change '$($it.Name)' ($($it._Hive) needs admin):`r`n$($_.Exception.Message)","Startup","OK","Warning") | Out-Null }
    }
    Load-StartupItems
})
(& $ctl "btnStartupEnable").Add_Click({
    $sel = @((& $ctl "startupGrid").SelectedItems)
    if (-not $sel.Count) { Set-Status "Select startup item(s) first"; return }
    foreach ($it in $sel) {
        try { Set-StartupItemState $it $true }
        catch { [System.Windows.MessageBox]::Show("Could not change '$($it.Name)' ($($it._Hive) needs admin):`r`n$($_.Exception.Message)","Startup","OK","Warning") | Out-Null }
    }
    Load-StartupItems
})

# ------ wire: report ----------------------------------------------------------

(& $ctl "btnGenReport").Add_Click({
    if (Test-ReadBusy) { return }
    (& $ctl "reportOut").Text = "Checking this PC and building the report. This can take up to a minute...`r`n"
    Invoke-AsyncRead -FunctionName 'New-ReportFile' -Label 'HTML report' -Button (& $ctl "btnGenReport") -Arguments @(
        '', (& $ctl "txtNotes").Text, $script:DIAG, @($script:CLEANUP_STATS), "$(Get-ItmtDesktop)", $VERSION
    ) -OnResult {
        param($d)
        $path = @($d)[0]
        $extra = if ($script:DIAG) { " (with full diagnostics)" } else { "" }
        (& $ctl "reportOut").Text = "Report saved$extra to:`r`n$path`r`n`r`nOpening in browser..."
        Start-Process $path
        Set-Status "Report generated"
    } -OnFail { param($e); (& $ctl "reportOut").Text = "Report failed: $e" }
})
(& $ctl "btnCollect").Add_Click({
    if (Test-ReadBusy) { return }
    (& $ctl "reportOut").Text = "Collecting full diagnostics (system, disk health, updates, problem devices, crashes)...`r`n"
    Invoke-AsyncRead -FunctionName 'Get-PersonalDiagnostics' -Label 'full diagnostics' -Button (& $ctl "btnCollect") -OnResult {
        param($result)
        $d = @($result)[0]; $script:DIAG = $d
        $o = & $ctl "reportOut"
        $o.AppendText("Done at $($d.CollectedAt.ToString('HH:mm:ss')).`r`n`r`n")
        $o.AppendText("  Reboot pending  : $(if($d.PendingReboot.Pending){'YES'}else{'No'})`r`n")
        $o.AppendText("  Update failures : $($d.Updates.Failures.Count)`r`n")
        $o.AppendText("  Problem devices : $($d.ProblemDevices.Count)`r`n")
        $o.AppendText("  Crash records   : $($d.Crashes.Count)`r`n`r`n")
        $o.AppendText("Now click 'Save report (HTML)' for the full document, or 'Copy summary' for a paste-ready summary.`r`n")
        Set-Status "Diagnostics collected"
    } -OnFail { param($e); (& $ctl "reportOut").AppendText("Collect failed: $e`r`n") }
})
(& $ctl "btnCopySummary").Add_Click({
    if (Test-ReadBusy) { return }
    (& $ctl "reportOut").Text = "Checking this PC and writing the summary. This can take up to a minute...`r`n"
    Invoke-AsyncRead -FunctionName 'New-ReportSummary' -Label 'summary' -Button (& $ctl "btnCopySummary") -Arguments @(
        '', (& $ctl "txtNotes").Text, $script:DIAG, @($script:CLEANUP_STATS), $VERSION
    ) -OnResult {
        param($d)
        $summary = $d -join "`r`n"
        try { [System.Windows.Clipboard]::SetText($summary) } catch { Set-Clipboard -Value $summary }
        (& $ctl "reportOut").Text = "Copied to clipboard:`r`n`r`n$summary"
        Set-Status "Summary copied to clipboard"
    } -OnFail { param($e); (& $ctl "reportOut").Text = "Summary failed: $e" }
})
(& $ctl "btnBaseline").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-Snapshot' -Label 'baseline' -Button (& $ctl "btnBaseline") -OnResult {
        param($d); $script:SNAP_A = @($d)[0]; Show-Baseline $script:SNAP_A; Set-Status "Baseline captured"
    }
})
(& $ctl "btnCompare").Add_Click({
    if (-not $script:SNAP_A) { (& $ctl "reportOut").Text = "Click 'Remember state before fix' first, then compare after the fix."; return }
    Invoke-AsyncRead -FunctionName 'Get-Snapshot' -Label 'comparison' -Button (& $ctl "btnCompare") -OnResult {
        param($d); Show-Comparison $script:SNAP_A @($d)[0]; Set-Status "Comparison complete"
    }
})

# ------ wire: top bar ---------------------------------------------------------

(& $ctl "btnTopStop").Add_Click({ Stop-LongOp })
(& $ctl "btnTopRefresh").Add_Click({
    switch ($script:currentPage) {
        'Dashboard' { Refresh-Dashboard }
        'Services'  { Load-Services }
        'Apps'      { Load-Apps }
        'Printers'  {
            Invoke-AsyncRead -FunctionName 'Get-Printers' -Label 'printers' -Button (& $ctl "btnPrintersLoad") -OnResult {
                param($d); (& $ctl "printerGrid").ItemsSource = @($d); Update-SpoolerStatus; Set-Status "Printers refreshed"
            }
        }
        'Optimize'  { Load-StartupItems }
        default     { Set-Status "Nothing to refresh on this page" }
    }
})
(& $ctl "btnTopExport").Add_Click({
    Invoke-AsyncRead -FunctionName 'New-ReportFile' -Label 'HTML report' -Button (& $ctl "btnTopExport") -Arguments @(
        '', (& $ctl "txtNotes").Text, $script:DIAG, @($script:CLEANUP_STATS), "$(Get-ItmtDesktop)", $VERSION
    ) -OnResult { param($d); Start-Process @($d)[0]; Set-Status "Report exported: $(@($d)[0])" }
})

# ------ startup ---------------------------------------------------------------

(& $ctl "hdrInfo").Text  = "$env:COMPUTERNAME  /  $env:USERNAME   -   v$VERSION"
(& $ctl "sideHost").Text = $env:COMPUTERNAME
Show-RunningAs
Register-CloseGuard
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

# Global safety net: surface unhandled handler errors instead of crashing the app.
$win.Dispatcher.add_UnhandledException({
    param($s, $e)
    [System.Windows.MessageBox]::Show("Unexpected error:`r`n`r`n$($e.Exception.Message)","ITMT Error","OK","Error") | Out-Null
    try { Set-Status "Error: $($e.Exception.Message)" } catch {}
    $e.Handled = $true
})

Initialize-Home
Initialize-ToolView
Show-Page "Dashboard"

# Theme: load saved preference (default Dark), apply, and wire the toggle.
$savedTheme = 'Dark'
if (Test-Path $script:ThemeFile) {
    $sv = (Get-Content $script:ThemeFile -Raw -ErrorAction SilentlyContinue)
    if ($sv) { $sv = $sv.Trim(); if ($script:THEMES.ContainsKey($sv)) { $savedTheme = $sv } }
}
Apply-Theme $savedTheme
(& $ctl "btnTheme").Add_Click({ Apply-Theme $(if ($script:ThemeName -eq 'Dark') { 'Light' } else { 'Dark' }) })

Refresh-Dashboard

# Dashboard auto-refresh, then hand over to WPF. Stop-Background ends every runspace
# (and the native process inside it) so nothing outlives the window.
Start-DashAutoRefresh
$win.ShowDialog() | Out-Null
Stop-Background
