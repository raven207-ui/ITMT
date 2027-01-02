# ITMT shared UI module - WPF helpers and the async engine used by BOTH GUIs.
# Dot-sourced into the GUI script, so $script: here is the GUI's own script scope.
# Every function runs after the window exists and expects from the GUI:
#   $win, $ctl (control lookup), $script:T / ThemeName / ThemeFile / ThemeBrushKeys /
#   BrushConv, $script:ModuleDir, $script:ReadModules, $script:CLEANUP_STATS,
#   $script:currentPage, navMap, ToolViewFile / AllTools, HOME_TOPICS / HOME_ACTIONS and a
#   Write-ActionLog function.
# No data reads live here (itmt-data.ps1 + the edition data module own those).

# ------ async state --------------------------------------------------------------
# Streaming text jobs (Invoke-LongOp)
$script:jobPs = $null; $script:jobRs = $null; $script:jobOut = $null
$script:jobIdx = 0; $script:jobTimer = $null; $script:jobLabel = ""; $script:jobBox = $null; $script:jobHandle = $null
# Object-returning reads and actions (Invoke-AsyncRead)
$script:readPs = $null; $script:readRs = $null; $script:readOut = $null; $script:readHandle = $null
$script:readTimer = $null; $script:readCallback = $null; $script:readFail = $null
$script:readLabel = ""; $script:readButton = $null; $script:readChanges = $false
# Dashboard poll
$script:dashPollPs = $null; $script:dashPollRs = $null; $script:dashPollHandle = $null; $script:dashPollOut = $null
$script:dashTimer = $null; $script:dashNext = [datetime]::MinValue; $script:dashLoud = $false; $script:dashSnap = $null
# Home page: tile buttons by topic, and the last check
$script:homeTiles = @{}; $script:homeTopic = ''; $script:homeFindings = $null

# ------ theme + status -----------------------------------------------------------

function Apply-Theme ($name) {
    if (-not $script:THEMES.ContainsKey($name)) { $name = 'Dark' }
    $script:ThemeName = $name
    $script:T = $script:THEMES[$name]
    foreach ($k in $script:ThemeBrushKeys) {
        $win.Resources[$k] = $script:BrushConv.ConvertFromString($script:T[$k])
    }
    try {
        $dir = Split-Path $script:ThemeFile
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        Set-Content -Path $script:ThemeFile -Value $name -ErrorAction SilentlyContinue
    } catch {}
    if ((& $ctl "btnTheme")) { (& $ctl "btnTheme").Content = if ($name -eq 'Dark') { 'Light' } else { 'Dark' } }
    # re-render code-built content so cards/pills pick up the new palette
    if ($script:dashSnap) { Update-DashboardTiles $script:dashSnap }
    if ($script:homeFindings) { Show-HomeResult }
}

# Scrollbars, text boxes and drop-downs that follow the theme. Merged into the window's
# resources by Initialize-ToolView, so both editions share one copy. The consoles set
# their own colours and keep them.
$script:SHARED_STYLES = @'
<ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
                    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
  <Style x:Key="SbPage" TargetType="RepeatButton">
    <Setter Property="Focusable" Value="False"/>
    <Setter Property="IsTabStop" Value="False"/>
    <Setter Property="Template"><Setter.Value>
      <ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate>
    </Setter.Value></Setter>
  </Style>
  <Style x:Key="SbThumb" TargetType="Thumb">
    <Setter Property="Template"><Setter.Value>
      <ControlTemplate TargetType="Thumb">
        <Border x:Name="b" Background="{DynamicResource BtnGhost}" CornerRadius="4" Margin="2"/>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="{DynamicResource Accent}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value></Setter>
  </Style>
  <ControlTemplate x:Key="SbVertical" TargetType="ScrollBar">
    <Grid Background="Transparent">
      <Track x:Name="PART_Track" IsDirectionReversed="True">
        <Track.DecreaseRepeatButton><RepeatButton Command="ScrollBar.PageUpCommand" Style="{StaticResource SbPage}"/></Track.DecreaseRepeatButton>
        <Track.Thumb><Thumb Style="{StaticResource SbThumb}"/></Track.Thumb>
        <Track.IncreaseRepeatButton><RepeatButton Command="ScrollBar.PageDownCommand" Style="{StaticResource SbPage}"/></Track.IncreaseRepeatButton>
      </Track>
    </Grid>
  </ControlTemplate>
  <ControlTemplate x:Key="SbHorizontal" TargetType="ScrollBar">
    <Grid Background="Transparent">
      <Track x:Name="PART_Track">
        <Track.DecreaseRepeatButton><RepeatButton Command="ScrollBar.PageLeftCommand" Style="{StaticResource SbPage}"/></Track.DecreaseRepeatButton>
        <Track.Thumb><Thumb Style="{StaticResource SbThumb}"/></Track.Thumb>
        <Track.IncreaseRepeatButton><RepeatButton Command="ScrollBar.PageRightCommand" Style="{StaticResource SbPage}"/></Track.IncreaseRepeatButton>
      </Track>
    </Grid>
  </ControlTemplate>
  <Style TargetType="ScrollBar">
    <Setter Property="Width" Value="12"/>
    <Setter Property="MinWidth" Value="12"/>
    <Setter Property="Template" Value="{StaticResource SbVertical}"/>
    <Style.Triggers>
      <Trigger Property="Orientation" Value="Horizontal">
        <Setter Property="Width" Value="Auto"/>
        <Setter Property="MinWidth" Value="0"/>
        <Setter Property="Height" Value="12"/>
        <Setter Property="MinHeight" Value="12"/>
        <Setter Property="Template" Value="{StaticResource SbHorizontal}"/>
      </Trigger>
    </Style.Triggers>
  </Style>
  <Style TargetType="TextBox">
    <Setter Property="Background" Value="{DynamicResource CardBg}"/>
    <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
    <Setter Property="CaretBrush" Value="{DynamicResource TextPrimary}"/>
    <Setter Property="BorderBrush" Value="{DynamicResource BtnGhost}"/>
    <Setter Property="Padding" Value="4,0,4,0"/>
  </Style>
  <Style TargetType="ComboBoxItem">
    <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
    <Setter Property="Template"><Setter.Value>
      <ControlTemplate TargetType="ComboBoxItem">
        <Border x:Name="b" Background="Transparent" Padding="8,5,8,5"><ContentPresenter/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsHighlighted" Value="True">
            <Setter TargetName="b" Property="Background" Value="{DynamicResource BtnPrimary}"/>
            <Setter Property="Foreground" Value="White"/>
          </Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value></Setter>
  </Style>
  <Style TargetType="ComboBox">
    <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
    <Setter Property="Template"><Setter.Value>
      <ControlTemplate TargetType="ComboBox">
        <Grid>
          <ToggleButton Focusable="False" ClickMode="Press"
                        IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
            <ToggleButton.Template>
              <ControlTemplate TargetType="ToggleButton">
                <Border Background="{DynamicResource CardBg}" BorderBrush="{DynamicResource BtnGhost}" BorderThickness="1">
                  <Path Data="M 0 0 L 4 4 L 8 0" Stroke="{DynamicResource TextMuted}" StrokeThickness="1.5"
                        HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,9,0"/>
                </Border>
              </ControlTemplate>
            </ToggleButton.Template>
          </ToggleButton>
          <ContentPresenter Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"
                            IsHitTestVisible="False" VerticalAlignment="Center" Margin="8,0,24,0"/>
          <Popup x:Name="PART_Popup" Placement="Bottom" AllowsTransparency="True" Focusable="False"
                 IsOpen="{TemplateBinding IsDropDownOpen}">
            <Border Background="{DynamicResource CardBg}" BorderBrush="{DynamicResource BtnGhost}" BorderThickness="1"
                    MinWidth="{TemplateBinding ActualWidth}" MaxHeight="{TemplateBinding MaxDropDownHeight}">
              <ScrollViewer><ItemsPresenter/></ScrollViewer>
            </Border>
          </Popup>
        </Grid>
      </ControlTemplate>
    </Setter.Value></Setter>
  </Style>
</ResourceDictionary>
'@

# ------ simple view / all tools ---------------------------------------------------
# An expert-only element carries Uid="adv" in the XAML. It is hidden, never disabled, until
# "Show all tools" is ticked. A button that a Home finding presses must not be "adv"
# (tests/run-tests.ps1 checks it).

function Get-AdvancedItem ($Root) {
    foreach ($c in [System.Windows.LogicalTreeHelper]::GetChildren($Root)) {
        if ($c -isnot [System.Windows.DependencyObject]) { continue }
        if ($c -is [System.Windows.UIElement] -and $c.Uid -eq 'adv') { $c }
        Get-AdvancedItem $c
    }
}

# The page that is open keeps its menu entry, so a finding can lead to an expert page.
function Update-ToolNav {
    foreach ($k in $script:navMap.Keys) {
        $n = $script:navMap[$k]
        if ($n.Uid -eq 'adv') { $n.Visibility = if ($script:AllTools -or $k -eq $script:currentPage) { 'Visible' } else { 'Collapsed' } }
    }
}

function Set-ToolView ([bool]$All) {
    $script:AllTools = $All
    foreach ($i in $script:advItems) { $i.Visibility = if ($All) { 'Visible' } else { 'Collapsed' } }
    Update-ToolNav
}

function Initialize-ToolView {
    $win.Resources.MergedDictionaries.Add([System.Windows.Markup.XamlReader]::Parse($script:SHARED_STYLES))
    $script:advItems = @(Get-AdvancedItem $win | Where-Object { $_.Name -notlike 'nav*' })
    $saved = "$(Get-Content $script:ToolViewFile -ErrorAction SilentlyContinue | Select-Object -First 1)".Trim()
    Set-ToolView $(if ($saved -in 'on','off') { $saved -eq 'on' } else { $script:AllTools })
    (& $ctl 'chkAllTools').IsChecked = $script:AllTools
    (& $ctl 'chkAllTools').Add_Click({
        Set-ToolView ([bool](& $ctl 'chkAllTools').IsChecked)
        try {
            $dir = Split-Path $script:ToolViewFile
            if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
            Set-Content -Path $script:ToolViewFile -Value $(if ($script:AllTools) { 'on' } else { 'off' }) -ErrorAction SilentlyContinue
        } catch {}
    })
}

function Set-Status ($text) { (& $ctl "statusText").Text = $text }

# ------ grids --------------------------------------------------------------------

# Grid cells are single-line for scannability, so long/multi-line values get
# clipped. Enable-GridDetail gives every row a wrapped tooltip with the full
# text of all its fields (plus the original multi-line message via a hidden
# "_Full" property), and keeps any "_"-prefixed helper columns out of the grid.
function Enable-GridDetail ($grid) {
    $grid.add_AutoGeneratingColumn({ param($s,$e)
        if ($e.PropertyName -like '_*') { $e.Cancel = $true }
    })
    $grid.add_LoadingRow({ param($s,$e)
        try {
            $it = $e.Row.Item
            if (-not $it) { return }
            $full  = $it.PSObject.Properties['_Full']
            $lines = @()
            foreach ($p in $it.PSObject.Properties) {
                if ($p.Name -like '_*') { continue }
                if ($full -and $p.Name -in @('Message','Info','Detail')) { continue }  # shown in full below
                $lines += ("{0}: {1}" -f $p.Name, $p.Value)
            }
            $text = $lines -join "`r`n"
            if ($full -and $full.Value) { $text = ($text + "`r`n`r`n" + [string]$full.Value).Trim() }
            if ([string]::IsNullOrWhiteSpace($text)) { $e.Row.ToolTip = $null; return }
            $tb = New-Object System.Windows.Controls.TextBlock
            $tb.Text = $text; $tb.TextWrapping = 'Wrap'; $tb.MaxWidth = 620
            $e.Row.ToolTip = $tb
        } catch {}
    })
}

# Live filter over whatever list view is currently shown in the health grid.
function Apply-HealthFilter {
    $grid = & $ctl "healthGrid"
    if ($grid.Visibility -ne 'Visible') { return }
    $f = (& $ctl "healthFilter").Text
    if ([string]::IsNullOrWhiteSpace($f)) {
        $grid.ItemsSource = @($script:healthData)
    } else {
        $grid.ItemsSource = @($script:healthData | Where-Object {
            $o = $_
            @($o.PSObject.Properties | Where-Object { $_.Name -notlike '_*' -and $_.Value -and $_.Value.ToString() -like "*$f*" }).Count -gt 0
        })
    }
}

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

# ------ home: "What's the problem?" ------------------------------------------------
# Problem tiles -> one background check -> findings in plain words, each with a button.
# The buttons never fix anything themselves: they open the page and press the button that
# already exists there, so every confirmation dialog and log entry stays in one place.

function New-HomeText ($text, $size, $brushKey, $weight = 'Normal') {
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = "$text"; $tb.FontSize = $size; $tb.FontWeight = $weight; $tb.FontFamily = 'Segoe UI'; $tb.TextWrapping = 'Wrap'
    # Resource reference, not a colour: follows a theme switch by itself.
    $tb.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $brushKey)
    $tb
}

function Initialize-Home {
    foreach ($t in $script:HOME_TOPICS) {
        $b = New-Object System.Windows.Controls.Button
        $b.Style = $win.Resources['Tile']; $b.Tag = $t.Key; $b.ToolTip = $t.Tip
        [System.Windows.Automation.AutomationProperties]::SetName($b, $t.Title)
        $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'
        $ic = New-HomeText ([string][char]$t.Glyph) 20 'TextPrimary'
        $ic.FontFamily = 'Segoe MDL2 Assets'; $ic.Width = 32; $ic.VerticalAlignment = 'Center'
        $sp = New-Object System.Windows.Controls.StackPanel; $sp.Width = 114
        $sp.Children.Add((New-HomeText $t.Title 14 'TextPrimary' 'SemiBold')) | Out-Null
        $sp.Children.Add((New-HomeText $t.Sub 11.5 'TextMuted')) | Out-Null
        $row.Children.Add($ic) | Out-Null; $row.Children.Add($sp) | Out-Null
        $b.Content = $row
        $b.Add_Click({ param($s, $e) Start-HomeCheck "$($s.Tag)" })
        $script:homeTiles[$t.Key] = $b
        (& $ctl "homeTiles").Children.Add($b) | Out-Null
    }
}

function Start-HomeCheck ([string]$Topic) {
    if (Test-ReadBusy) { return }
    $t = @($script:HOME_TOPICS | Where-Object { $_.Key -eq $Topic })[0]
    $what = if ($Topic -eq 'All') { 'everything' } else { "`"$($t.Title)`"" }
    $script:homeTopic = $Topic; $script:homeFindings = $null
    (& $ctl "homeResults").Children.Clear()
    (& $ctl "homeHeadline").Text = "Checking $what ..."
    (& $ctl "homeHint").Text = 'This can take up to a minute. Nothing on this PC is changed.'
    Invoke-AsyncRead -FunctionName 'Get-ProblemCheck' -Arguments @($Topic) -Label "check $what" -Button $script:homeTiles[$Topic] -OnResult {
        param($d)
        $script:homeFindings = @($d)
        Show-HomeResult
        Write-ActionLog "Home check '$($script:homeTopic)': $(Get-HealthHeadline $script:homeFindings)"
    } -OnFail {
        param($e)
        (& $ctl "homeHeadline").Text = 'The check could not finish'
        (& $ctl "homeHint").Text = "Try again. Details: $e"
    }
}

function New-FindingCard ($f) {
    $card = New-Object System.Windows.Controls.Border
    $card.Background = $script:T.CardBg; $card.BorderBrush = $script:T.CardBorder; $card.BorderThickness = 1
    $card.CornerRadius = 10; $card.Padding = '16,12,8,12'; $card.Margin = '0,0,14,8'
    $row = New-Object System.Windows.Controls.DockPanel
    $glyph = switch ($f.Level) { 'crit' { 0xEA39 } 'warn' { 0xE7BA } default { 0xE946 } }
    $ic = New-Object System.Windows.Controls.TextBlock
    $ic.Text = [string][char]$glyph; $ic.FontFamily = 'Segoe MDL2 Assets'; $ic.FontSize = 18; $ic.Width = 34
    $ic.VerticalAlignment = 'Center'; $ic.Foreground = (Get-PillColors $f.Level)[1]
    [System.Windows.Controls.DockPanel]::SetDock($ic, 'Left'); $row.Children.Add($ic) | Out-Null
    $act = if ($f.Action) { $script:HOME_ACTIONS[$f.Action] } else { $null }
    if ($act) {   # an action this edition does not have (startup apps in Enterprise) gets no button
        $b = New-Object System.Windows.Controls.Button
        $b.Style = $win.Resources[$(if ($f.Level -eq 'mut') { 'Ghost' } else { 'Action' })]
        $b.Content = $(if ($act.Text) { $act.Text } else { $f.ActionText }); $b.Tag = $f.Action
        $b.Margin = '12,0,8,0'; $b.VerticalAlignment = 'Center'
        $b.Add_Click({ param($s, $e) Invoke-HomeAction "$($s.Tag)" })
        [System.Windows.Controls.DockPanel]::SetDock($b, 'Right'); $row.Children.Add($b) | Out-Null
    }
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.VerticalAlignment = 'Center'
    $sp.Children.Add((New-HomeText $f.Title 14 'TextPrimary' 'SemiBold')) | Out-Null
    if ($f.Meaning) { $m = New-HomeText $f.Meaning 12.5 'TextMuted'; $m.Margin = '0,2,0,0'; $sp.Children.Add($m) | Out-Null }
    $row.Children.Add($sp) | Out-Null
    $card.Child = $row
    $card
}

function Show-HomeResult {
    $all  = @($script:homeFindings)
    $todo = @($all | Where-Object { $_.Level -eq 'crit' -or $_.Level -eq 'warn' })
    $ok   = @($all | Where-Object { $_.Level -eq 'ok' }  | ForEach-Object { $_.Title })
    $skip = @($all | Where-Object { $_.Level -eq 'mut' } | ForEach-Object { $_.Title })
    (& $ctl "homeHeadline").Text = Get-HealthHeadline $all
    (& $ctl "homeHint").Text = if ($todo.Count) { 'Start at the top. ITMT asks before it restarts, deletes or stops anything.' } else { 'Nothing on this PC was changed.' }
    $h = & $ctl "homeResults"; $h.Children.Clear()
    foreach ($f in $todo) { $h.Children.Add((New-FindingCard $f)) | Out-Null }
    if (-not $todo.Count) { $h.Children.Add((New-FindingCard (Get-HealthNextStep $script:homeTopic))) | Out-Null }
    if ($ok.Count)   { $x = New-HomeText "Looks fine: $($ok -join ', ')." 12.5 'TextMuted'; $x.Margin = '4,4,14,0'; $h.Children.Add($x) | Out-Null }
    if ($skip.Count) { $x = New-HomeText "Could not check: $($skip -join ', ')." 12.5 'TextMuted'; $x.Margin = '4,4,14,0'; $h.Children.Add($x) | Out-Null }
}

function Invoke-Click ($name) {
    (& $ctl $name).RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
}
function Invoke-HomeAction ([string]$Key) {
    if (Test-ReadBusy) { return }
    $a = $script:HOME_ACTIONS[$Key]
    if (-not $a) { return }
    Invoke-Click "nav$($a.Page)"
    Invoke-Click $a.Button
}

# ------ dashboard ----------------------------------------------------------------

# Stat card: muted uppercase label, large value, subtitle, threshold-coloured progress bar.
function Add-StatCard ($title, $value, $subtitle, $pct, $level) {
    $border = New-Object System.Windows.Controls.Border
    $border.Background = $script:T.CardBg; $border.BorderBrush = $script:T.CardBorder; $border.BorderThickness = 1
    $border.CornerRadius = 12; $border.Width = 234; $border.Height = 106
    $border.Margin = "0,0,14,14"; $border.Padding = "16,13"
    $sp = New-Object System.Windows.Controls.StackPanel

    $t1 = New-Object System.Windows.Controls.TextBlock
    $t1.Text = ([string]$title).ToUpper(); $t1.FontSize = 10.5; $t1.Foreground = $script:T.TextMuted; $t1.FontFamily = "Segoe UI"
    $sp.Children.Add($t1) | Out-Null

    $t2 = New-Object System.Windows.Controls.TextBlock
    $t2.Text = [string]$value; $t2.FontSize = 21; $t2.FontWeight = "Medium"; $t2.Foreground = $script:T.TextPrimary
    $t2.Margin = "0,5,0,0"; $t2.TextTrimming = "CharacterEllipsis"
    $sp.Children.Add($t2) | Out-Null

    if ($subtitle) {
        $t3 = New-Object System.Windows.Controls.TextBlock
        $t3.Text = [string]$subtitle; $t3.FontSize = 12; $t3.Foreground = $script:T.TextMuted; $t3.Margin = "0,2,0,0"
        $t3.TextTrimming = "CharacterEllipsis"
        $sp.Children.Add($t3) | Out-Null
    }

    if ($null -ne $pct) {
        $p = [math]::Max(0, [math]::Min(100, [double]$pct))
        $track = New-Object System.Windows.Controls.Border
        $track.Background = $script:T.TrackBg; $track.CornerRadius = 3; $track.Height = 5; $track.Margin = "0,11,0,0"
        $grid = New-Object System.Windows.Controls.Grid
        $c1 = New-Object System.Windows.Controls.ColumnDefinition
        $c2 = New-Object System.Windows.Controls.ColumnDefinition
        $c1.Width = New-Object System.Windows.GridLength($p,       ([System.Windows.GridUnitType]::Star))
        $c2.Width = New-Object System.Windows.GridLength((100 - $p),([System.Windows.GridUnitType]::Star))
        $grid.ColumnDefinitions.Add($c1); $grid.ColumnDefinitions.Add($c2)
        $fill = New-Object System.Windows.Controls.Border
        $fill.Background = (Get-LevelColor $level); $fill.CornerRadius = 3
        [System.Windows.Controls.Grid]::SetColumn($fill, 0)
        $grid.Children.Add($fill) | Out-Null
        $track.Child = $grid
        $sp.Children.Add($track) | Out-Null
    }

    $border.Child = $sp
    (& $ctl "dashCards").Children.Add($border) | Out-Null
}

# One renderer for both data paths (v5.11): the synchronous nav-click refresh
# and the background auto-refresh poll both hand their snapshot here.
function Update-DashboardTiles ($snap) {
    $s = $snap.System; $disk = $snap.DiskC; $bat = $snap.Battery
    (& $ctl "dashCards").Children.Clear()
    Add-StatCard "Hostname"         $s.Hostname                       $s.Model  $null $null
    Add-StatCard "Operating System" ((($s.OS -split '\(')[0] -replace '^Microsoft ','').Trim())   $s.BIOS   $null $null
    Add-StatCard "CPU"              $s.Cores  (($s.CPU -replace '\(R\)|\(TM\)','').Trim()) $null $null
    Add-StatCard "RAM Used"  "$($s.RamPct)%"  "$($s.RamUsed) / $($s.RamTotal) GB"  $s.RamPct (Get-MetricLevel $s.RamPct 'ram')
    if ($disk) {
        Add-StatCard "Disk C:" "$($disk.'Used%')%" "$($disk.'Free(GB)') GB free" $disk.'Used%' (Get-MetricLevel $disk.'Used%' 'diskUsed')
    }
    if ($bat) {
        if ($bat.Health) {
            Add-StatCard "Battery Health" "$($bat.Health)%" "$($bat.Charge)% charge - $($bat.Status)" $bat.Health (Get-MetricLevel $bat.Health 'batHealth')
        } else {
            Add-StatCard "Battery" "$($bat.Charge)%" $bat.Status $bat.Charge (Get-MetricLevel $bat.Charge 'batCharge')
        }
    }
    Add-StatCard "Uptime"       $s.Uptime  "since $($s.LastBoot)"  $null $null
    Add-StatCard "Admin Rights" $(if ($s.IsAdmin){"Yes"}else{"No"})  ""  $null $null
    Update-SideDot $snap.PendingReboot
    (& $ctl "dashUpdated").Text = "updated $(Get-Date -Format 'HH:mm:ss')"
}

# Sidebar dot = tiny health beacon (the rail is always dark, so it uses the
# static Ok/Warn XAML brushes): green = all clear, amber = a reboot is pending.
# Refreshed with the dashboard; a static always-green dot said nothing.
# Takes the poll's snapshot when given one; falls back to a live read.
function Update-SideDot ($pr = $null) {
    $dot = & $ctl "sideDot"
    if (-not $dot) { return }
    if (-not $pr) { $pr = Get-PendingReboot }
    if ($pr.Pending) { $dot.Fill = $win.Resources['Warn']; $dot.ToolTip = "Reboot pending: $($pr.Reasons -join ', ')" }
    else             { $dot.Fill = $win.Resources['Ok'];   $dot.ToolTip = "No reboot pending" }
}

# One path for every dashboard refresh: start a background poll, harvest it from the
# timer. Refresh-Dashboard (nav click, startup, Refresh button) asks for one now and
# reports in the status bar; the auto-refresh is silent. A poll never blocks - or is
# blocked by - Invoke-AsyncRead, and polls never stack: one slot, skip if busy.
function Start-DashPoll {
    if ($script:dashPollPs) { return }
    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $runner = @'
param($moduleDir)
. (Join-Path $moduleDir 'itmt-lib.ps1')
. (Join-Path $moduleDir 'itmt-data.ps1')
Get-DashboardSnapshot
'@
    $ps.AddScript($runner).AddArgument($script:ModuleDir) | Out-Null
    $script:dashPollOut = New-Object System.Management.Automation.PSDataCollection[psobject]
    $inp = New-Object System.Management.Automation.PSDataCollection[psobject]; $inp.Complete()
    $script:dashPollPs = $ps; $script:dashPollRs = $rs
    $script:dashPollHandle = $ps.BeginInvoke($inp, $script:dashPollOut)
}

function Receive-DashPoll {
    $snap = $null
    try { $script:dashPollPs.EndInvoke($script:dashPollHandle); $snap = @($script:dashPollOut)[0] } catch {}
    try { $script:dashPollPs.Dispose(); $script:dashPollRs.Close() } catch {}
    $script:dashPollPs = $null
    $script:dashNext = (Get-Date).AddSeconds(3)
    if ($snap) { $script:dashSnap = $snap; Update-DashboardTiles $snap }
    else { (& $ctl "dashUpdated").Text = "refresh failed $(Get-Date -Format 'HH:mm:ss')" }
    if ($script:dashLoud) { $script:dashLoud = $false; Set-Status $(if ($snap) { "Ready" } else { "Could not refresh" }) }
}

function Refresh-Dashboard {
    Set-Status "Reading this PC..."
    $script:dashLoud = $true
    Start-DashPoll
}

function Start-DashAutoRefresh {
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(300)
    $t.Add_Tick({
        if ($script:dashPollPs) { if ($script:dashPollHandle.IsCompleted) { Receive-DashPoll }; return }
        if ($script:currentPage -ne 'Dashboard' -or -not (& $ctl "chkDashAuto").IsChecked) { return }
        if ((Get-Date) -ge $script:dashNext) { Start-DashPoll }
    })
    $script:dashTimer = $t; $t.Start()
}

# ------ key-value cards + pills ----------------------------------------------------

function New-Pill ($text, $level) {
    $c = Get-PillColors $level
    $b = New-Object System.Windows.Controls.Border
    $b.Background = $c[0]; $b.CornerRadius = 9; $b.Padding = "10,2,10,3"; $b.HorizontalAlignment = "Right"
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = "$text"; $tb.Foreground = $c[1]; $tb.FontSize = 12; $tb.FontFamily = "Segoe UI"
    $b.Child = $tb; $b
}

function New-KvCard ($title) {
    $card = New-Object System.Windows.Controls.Border
    $card.Background = $script:T.CardBg; $card.BorderBrush = $script:T.CardBorder; $card.BorderThickness = 1
    $card.CornerRadius = 12; $card.Padding = "18,6,18,10"; $card.Margin = "0,0,0,14"
    $sp = New-Object System.Windows.Controls.StackPanel
    if ($title) {
        $h = New-Object System.Windows.Controls.TextBlock
        $h.Text = "$title"; $h.FontSize = 13; $h.FontWeight = "Medium"; $h.Foreground = $script:T.TextPrimary
        $h.FontFamily = "Segoe UI"; $h.Margin = "0,8,0,4"
        $sp.Children.Add($h) | Out-Null
    }
    $card.Child = $sp
    [PSCustomObject]@{ Card = $card; Stack = $sp }
}

# Add a key/value row; if $level given the value renders as a coloured pill.
function Add-KvRow ($stack, $key, $value, $level) {
    $wrap = New-Object System.Windows.Controls.Border
    $wrap.BorderBrush = $script:T.Divider; $wrap.BorderThickness = "0,0,0,0.5"; $wrap.Padding = "0,9,0,9"
    $row = New-Object System.Windows.Controls.DockPanel; $row.LastChildFill = $true
    $k = New-Object System.Windows.Controls.TextBlock
    $k.Text = "$key"; $k.Foreground = $script:T.TextMuted; $k.FontSize = 13; $k.FontFamily = "Segoe UI"; $k.VerticalAlignment = "Center"
    [System.Windows.Controls.DockPanel]::SetDock($k, "Left")
    $row.Children.Add($k) | Out-Null
    if ($level) {
        $row.Children.Add((New-Pill $value $level)) | Out-Null
    } else {
        $v = New-Object System.Windows.Controls.TextBlock
        $v.Text = "$value"; $v.Foreground = $script:T.TextPrimary; $v.FontSize = 13; $v.FontFamily = "Segoe UI"
        $v.HorizontalAlignment = "Right"; $v.TextAlignment = "Right"; $v.TextWrapping = "Wrap"
        $row.Children.Add($v) | Out-Null
    }
    $wrap.Child = $row
    $stack.Children.Add($wrap) | Out-Null
}

# Card builders for panels both editions show. Each returns one or more cards.
function New-BatteryCards ($b) {
    $st = New-KvCard "Battery Status"
    Add-KvRow $st.Stack "Charge" "$($b.Charge)%" (Get-MetricLevel $b.Charge 'batCharge')
    Add-KvRow $st.Stack "Status" $b.Status $null
    $cap = New-KvCard "Capacity"
    if ($b.DesignMwh) {
        Add-KvRow $cap.Stack "Design capacity"      ("{0} mWh ({1} Wh)" -f $b.DesignMwh, [math]::Round($b.DesignMwh/1000,1)) $null
        Add-KvRow $cap.Stack "Full charge capacity" ("{0} mWh ({1} Wh)" -f $b.FullMwh, [math]::Round($b.FullMwh/1000,1)) $null
        Add-KvRow $cap.Stack "Health" "$($b.Health)% (wear $($b.Wear)%)" (Get-MetricLevel $b.Health 'batHealth')
        if ($b.Cycle)        { Add-KvRow $cap.Stack "Cycle count"  $b.Cycle $null }
        if ($b.Manufacturer) { Add-KvRow $cap.Stack "Manufacturer" $b.Manufacturer $null }
    } else {
        Add-KvRow $cap.Stack "Capacity data" "unavailable - run as Administrator" 'mut'
    }
    $st.Card; $cap.Card
}

function New-HardwareCard ($s) {
    $c = New-KvCard "Hardware"
    Add-KvRow $c.Stack "Hostname"         $s.Hostname $null
    Add-KvRow $c.Stack "Model"            $s.Model    $null
    Add-KvRow $c.Stack "Serial"           $s.Serial   $null
    Add-KvRow $c.Stack "Operating system" $s.OS       $null
    Add-KvRow $c.Stack "BIOS"             $s.BIOS     $null
    Add-KvRow $c.Stack "CPU"              $s.CPU      $null
    Add-KvRow $c.Stack "Cores"            $s.Cores    $null
    Add-KvRow $c.Stack "RAM"              "$($s.RamTotal) GB" $null
    Add-KvRow $c.Stack "Domain"           $s.Domain   $null
    Add-KvRow $c.Stack "Uptime"           $s.Uptime   $null
    Add-KvRow $c.Stack "Admin rights"     $(if($s.IsAdmin){"Yes"}else{"No"}) $(if($s.IsAdmin){'ok'}else{'mut'})
    $c.Card
}

function New-DefenderCard ($d) {
    $c = New-KvCard "Antivirus"
    if ($d.Kind -eq 'ThirdParty') {
        Add-KvRow $c.Stack "Microsoft Defender" "Not primary (third-party AV registered)" 'mut'
        foreach ($p in $d.Products) { Add-KvRow $c.Stack "Registered AV" $p $null }
    } else {
        Add-KvRow $c.Stack "Antivirus enabled" $d.AntivirusEnabled $(if ($d.AntivirusEnabled) {'ok'} else {'crit'})
        Add-KvRow $c.Stack "Real-time protection" $d.RealTimeProtection $(if ($d.RealTimeProtection) {'ok'} else {'crit'})
        Add-KvRow $c.Stack "Tamper protection" $d.TamperProtected $(if ($d.TamperProtected) {'ok'} else {'warn'})
        Add-KvRow $c.Stack "Signature age" (Format-Count $d.SigAgeDays 'day' 'days') (Get-MetricLevel $d.SigAgeDays 'sigAge')
        Add-KvRow $c.Stack "Signatures updated" $d.SigLastUpdated $null
        if ($d.LastQuickScan) { Add-KvRow $c.Stack "Last quick scan" $d.LastQuickScan $null }
        Add-KvRow $c.Stack "Engine" $d.Engine $null
    }
    $c.Card
}

function New-WinsatCard ($w) {
    $c = New-KvCard "Hardware Performance Scores (WinSAT)"
    Add-KvRow $c.Stack "Assessment" $(if ($w.State -eq 1) {"Valid"} else {"State $($w.State) - may be stale/incomplete"}) $(if ($w.State -eq 1) {'ok'} else {'warn'})
    if ($w.Assessed) { Add-KvRow $c.Stack "Assessed on" $w.Assessed $null }
    Add-KvRow $c.Stack "Base score (lowest component)" ("{0:N1}" -f $w.Base) (Get-MetricLevel $w.Base 'winsat')
    foreach ($k in 'Cpu','Memory','Graphics','Disk') {
        Add-KvRow $c.Stack $(if ($k -eq 'Cpu') {'CPU'} else {$k}) ("{0:N1}" -f $w.$k) (Get-MetricLevel $w.$k 'winsat')
    }
    Add-KvRow $c.Stack "Scale" "1.0 (oldest) to 9.9 - capability class, not health" $null
    $c.Card
}

# ------ streaming jobs -----------------------------------------------------------

# Toggle every Stop affordance at once: the Network tab's Stop button and the
# top-bar Stop (visible from any tab, so a Repair SFC/DISM can also be cancelled).
function Set-JobRunning ([bool]$running) {
    $sb = & $ctl "btnStop";    if ($sb) { $sb.IsEnabled = $running }
    $tb = & $ctl "btnTopStop"; if ($tb) { $tb.Visibility = if ($running) { 'Visible' } else { 'Collapsed' } }
}

# Append one line of streamed job output to the job box. Consecutive progress
# lines that differ only in numbers / bar fill (sfc "Verification 12% complete.",
# DISM "[=== 10.0% ===]") overwrite the previous one in place instead of stacking;
# runs of blank lines collapse to one.
function Add-JobLine {
    param([string]$Text)
    $line = "$Text".TrimEnd()
    if ($line -match '\d\s*%') {
        $key = ($line -replace '[\s=\d.,]+', '#')
        if ($key -eq $script:jobProgKey -and $script:jobProgPos -ge 0) {
            $script:jobBox.Text = $script:jobBox.Text.Substring(0, $script:jobProgPos)
        } else {
            $script:jobProgPos = $script:jobBox.Text.Length
        }
        $script:jobProgKey = $key
    } else {
        $script:jobProgKey = $null; $script:jobProgPos = -1
        if ($line -eq '' -and $script:jobLastBlank) { return }
    }
    $script:jobLastBlank = ($line -eq '')
    $script:jobBox.AppendText($line + "`r`n")
}

# Async runner for long ops (keeps UI responsive)
function Invoke-LongOp {
    param([string]$Command, $OutBox, [string]$Label)
    if ($script:jobPs) { Set-Status "A task is already running - press Stop first"; return }
    $OutBox.AppendText("`r`n=== $Label ===`r`n")
    Set-Status "Running: $Label ..."
    Write-ActionLog "Started: $Label"
    Set-JobRunning $true
    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $script:jobRobocopy = $Command -match '^robocopy\s'
    $ps.AddScript($Command) | Out-Null
    $inp = New-Object System.Management.Automation.PSDataCollection[psobject]; $inp.Complete()
    $script:jobOut = New-Object System.Management.Automation.PSDataCollection[psobject]
    $script:jobIdx = 0; $script:jobBox = $OutBox; $script:jobLabel = $Label
    $script:jobProgKey = $null; $script:jobProgPos = -1; $script:jobLastBlank = $false
    $script:jobPs = $ps; $script:jobRs = $rs
    $script:jobHandle = $ps.BeginInvoke($inp, $script:jobOut)
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(350)
    $t.Add_Tick({
        while ($script:jobIdx -lt $script:jobOut.Count) {
            $line = $script:jobOut[$script:jobIdx]
            if ($null -ne $line) { Add-JobLine $line.ToString() }
            $script:jobIdx++
        }
        $script:jobBox.ScrollToEnd()
        if ($script:jobHandle.IsCompleted) {
            $script:jobTimer.Stop()
            $jobErr = $null
            try { $script:jobPs.EndInvoke($script:jobHandle) } catch { $jobErr = $_.Exception.Message }
            # Surface anything the background command wrote to its error stream (native
            # stderr / cmdlet terminating errors) so a failed op never shows a bare
            # "complete" with no explanation.
            if ($script:jobPs.Streams.Error.Count) {
                foreach ($e in $script:jobPs.Streams.Error) { Add-JobLine "ERROR: $($e.ToString())" }
            }
            if ($jobErr) { Add-JobLine "ERROR: $jobErr" }
            $exitCode = $null
            try { $exitCode = $script:jobRs.SessionStateProxy.GetVariable('LASTEXITCODE') }
            catch { $jobErr = "Could not read exit status: $_"; Add-JobLine "ERROR: $jobErr" }
            $outcome = Get-LongJobOutcome $jobErr $script:jobPs.Streams.Error.Count $exitCode $script:jobRobocopy
            $script:jobPs.Dispose(); $script:jobRs.Close()
            $script:jobPs = $null
            $script:jobBox.AppendText("=== $($script:jobLabel) $outcome ===`r`n`r`n")
            Set-JobRunning $false
            Set-Status "$($script:jobLabel) $outcome"
            Write-ActionLog "$($script:jobLabel) $outcome"
        }
    })
    $script:jobTimer = $t; $t.Start()
}

# Cancel the running long op (used by the Network Stop button; also lets a
# continuous ping -t be ended). Flushes any buffered output, then tears down the
# runspace and clears the single-job slot so the next task can start.
function Stop-LongOp {
    if (-not $script:jobPs) { Set-Status "Nothing to stop"; return }
    try { if ($script:jobTimer) { $script:jobTimer.Stop() } } catch {}
    try { $script:jobPs.Stop() } catch {}
    try {
        while ($script:jobIdx -lt $script:jobOut.Count) {
            $line = $script:jobOut[$script:jobIdx]
            if ($null -ne $line) { Add-JobLine $line.ToString() }
            $script:jobIdx++
        }
    } catch {}
    try { $script:jobPs.Dispose() } catch {}
    try { $script:jobRs.Close() } catch {}
    if ($script:jobBox) {
        $script:jobBox.AppendText("=== $($script:jobLabel) stopped ===`r`n`r`n")
        $script:jobBox.ScrollToEnd()
    }
    $script:jobPs = $null
    Set-JobRunning $false
    Write-ActionLog "Stopped: $($script:jobLabel)"
    Set-Status "Stopped"
}

# ------ async reads and actions ----------------------------------------------------

# For handlers that write "Working..." into a box before starting: check first, so a
# refused start doesn't wipe the box.
function Test-ReadBusy {
    if (-not $script:readPs) { return $false }
    Set-Status "Still working on: $($script:readLabel) - please wait..."
    $true
}

# Run a data-module function OFF the UI thread, then hand the result to a UI-thread
# callback. The runspace is self-contained: it dot-sources $script:ReadModules and calls
# the function by NAME (no closures cross runspaces - CLM-safe), so everything it needs
# travels in -Arguments. One at a time; the triggering button is disabled meanwhile.
#   -OnResult  gets the output array. Callbacks are NOT closures: use $script: state.
#   -OnFail    gets the error message (optional). OnResult is not called on failure.
#   -Changes   marks a state-changing action, so closing the window asks first.
function Invoke-AsyncRead {
    param([string]$FunctionName, [object[]]$Arguments = @(), [scriptblock]$OnResult, [scriptblock]$OnFail,
          [string]$Label, $Button, [switch]$Changes)
    if (Test-ReadBusy) { return }
    Set-Status "Working: $Label ..."
    $script:readButton = $Button
    if ($Button) { $Button.IsEnabled = $false }
    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $runner = @'
param($moduleDir, $modules, $fn, $fnArgs)
foreach ($m in $modules) { . (Join-Path $moduleDir $m) }
& $fn @fnArgs
'@
    $ps.AddScript($runner).AddArgument($script:ModuleDir).AddArgument($script:ReadModules).AddArgument($FunctionName).AddArgument($Arguments) | Out-Null
    $script:readOut = New-Object System.Management.Automation.PSDataCollection[psobject]
    $script:readPs = $ps; $script:readRs = $rs; $script:readLabel = $Label
    $script:readCallback = $OnResult; $script:readFail = $OnFail; $script:readChanges = [bool]$Changes
    $inp = New-Object System.Management.Automation.PSDataCollection[psobject]; $inp.Complete()
    $script:readHandle = $ps.BeginInvoke($inp, $script:readOut)
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(150)
    $t.Add_Tick({
        if (-not $script:readHandle.IsCompleted) { return }
        $script:readTimer.Stop()
        $data = @(); $err = $null
        try { $script:readPs.EndInvoke($script:readHandle); $data = @($script:readOut) } catch { $err = $_.Exception.Message }
        # Even with partial output, an error in the worker is a
        # failure, not an empty result ("no problem devices" must never mean "read broke").
        if (-not $err -and $script:readPs.Streams.Error.Count) { $err = $script:readPs.Streams.Error[0].ToString() }
        try { $script:readPs.Dispose(); $script:readRs.Close() } catch {}
        $script:readPs = $null; $script:readChanges = $false
        if ($script:readButton) { $script:readButton.IsEnabled = $true }
        # Status first, callback second: a callback may set its own status or start the next read.
        if ($err) {
            Set-Status "Failed: $($script:readLabel) - $err"
            Write-ActionLog "FAILED: $($script:readLabel) - $err"
            if ($script:readFail) { & $script:readFail $err }
            return
        }
        Set-Status "Ready"
        try { if ($script:readCallback) { & $script:readCallback $data } } catch { Set-Status "Render failed: $($_.Exception.Message)" }
    })
    $script:readTimer = $t; $t.Start()
}

# ------ services + printers ----------------------------------------------------------

function Load-Services {
    $f = (& $ctl "svcFilter").Text
    $svcs = Get-Service | Sort-Object Status, Name
    if ($f) { $svcs = $svcs | Where-Object { $_.Name -like "*$f*" -or $_.DisplayName -like "*$f*" } }
    (& $ctl "svcGrid").ItemsSource = @($svcs | Select-Object Name, DisplayName, Status, StartType)
    Set-Status "Loaded $(@($svcs).Count) services"
}

function Selected-Service { $row = (& $ctl "svcGrid").SelectedItem; if ($row) { $row.Name } else { $null } }

function Update-SpoolerStatus {
    $svc = Get-Service Spooler -ErrorAction SilentlyContinue
    $lbl = & $ctl "printerSpool"
    if ($svc -and $svc.Status -eq 'Running') { $lbl.Text = "Print Spooler: Running"; $lbl.Foreground = $script:T.PillOkFg }
    elseif ($svc) { $lbl.Text = "Print Spooler: $($svc.Status)"; $lbl.Foreground = $script:T.PillCritFg }
    else { $lbl.Text = "Print Spooler: not found"; $lbl.Foreground = $script:T.PillCritFg }
}

# Start / stop / restart a service in the background, then run -Then (default: reload
# the Services grid). The caller confirms first.
function Invoke-ServiceAction ($name, $action, $button, [scriptblock]$Then = { Load-Services }) {
    $script:svcThen = $Then
    Invoke-AsyncRead -FunctionName 'Set-ServiceState' -Arguments @($name, $action) -Label "$action service $name" -Button $button -Changes -OnResult {
        param($d)
        $r = @($d)[0]
        Write-ActionLog "Service $($r.Action): $($r.Name)"
        & $script:svcThen
        Set-Status "Service $($r.Name): $($r.Status)"
    }
}

# ------ cleanup output -----------------------------------------------------------------

# Print cleanup results into a console box, add them to the report's cleanup list and
# return the totals. Shared by Clean and Quick Optimize in both editions.
function Show-CleanupResults ($box, $results) {
    $results = @($results | Where-Object { $_ })
    foreach ($r in $results) {
        $script:CLEANUP_STATS.Add($r)
        if ($r.Note) { $box.AppendText(("  {0,-20}: {1}`r`n" -f $r.Label, $r.Note)) }
        else { $box.AppendText(("  {0,-20}: {1} files deleted, {2} skipped, {3} MB freed`r`n" -f $r.Label, $r.Deleted, $r.Skipped, $r.FreedMB)) }
    }
    $del = [int]($results | Measure-Object Deleted -Sum).Sum
    $mb  = [math]::Round([double]($results | Measure-Object FreedMB -Sum).Sum, 1)
    $box.AppendText("  ----------------------------------------`r`n")
    $box.AppendText(("  MEASURED TOTAL: {0} files deleted, {1} MB freed`r`n" -f $del, $mb))
    if (@($results | Where-Object { $_.Skipped }).Count) { $box.AppendText("  Skipped files are in use by a running app - they were left alone.`r`n") }
    $box.ScrollToEnd()
    [PSCustomObject]@{ Deleted = $del; FreedMB = $mb }
}

# Names of the ticked boxes in an ordered map (checkbox name -> step name).
function Get-CheckedSteps ($map) {
    @($map.Keys | Where-Object { (& $ctl $_).IsChecked } | ForEach-Object { $map[$_] })
}

# ------ before / after ------------------------------------------------------------------

function Show-Baseline ($a) {
    (& $ctl "reportOut").Text = "Baseline captured at $($a.Time.ToString('HH:mm:ss')):`r`n" +
        "  Free C: $($a.FreeC_GB) GB`r`n  Free RAM: $($a.FreeRAM_GB) GB`r`n" +
        "  Processes: $($a.ProcCount)  Running services: $($a.SvcRunning)`r`n" +
        "  Reboot pending: $($a.PendingReboot)  User temp: $($a.UserTempMB) MB`r`n`r`n" +
        "Now perform your fixes, then click 'Compare Now'."
}

function Show-Comparison ($a, $b) {
    $fmt = {
        param($label, $va, $vb, $unit)
        $delta = [math]::Round($vb - $va, 2)
        $arrow = if ($delta -gt 0) { "+" } else { "" }
        "  {0,-22}: {1} -> {2} {3}  ({4}{5})" -f $label, $va, $vb, $unit, $arrow, $delta
    }
    $o = & $ctl "reportOut"
    $o.Text  = "BEFORE / AFTER  ($($a.Time.ToString('HH:mm:ss')) -> $($b.Time.ToString('HH:mm:ss')))`r`n`r`n"
    $o.AppendText((& $fmt "Free disk C:" $a.FreeC_GB $b.FreeC_GB "GB") + "`r`n")
    $o.AppendText((& $fmt "Free RAM" $a.FreeRAM_GB $b.FreeRAM_GB "GB") + "`r`n")
    $o.AppendText((& $fmt "Process count" $a.ProcCount $b.ProcCount "") + "`r`n")
    $o.AppendText((& $fmt "Running services" $a.SvcRunning $b.SvcRunning "") + "`r`n")
    $o.AppendText((& $fmt "User temp" $a.UserTempMB $b.UserTempMB "MB") + "`r`n")
    $o.AppendText("  Reboot pending        : $($a.PendingReboot) -> $($b.PendingReboot)`r`n")
    $freed = [math]::Round($b.FreeC_GB - $a.FreeC_GB, 2)
    if ($freed -gt 0) { $o.AppendText("`r`nDisk freed: $freed GB`r`n") }
}

# ------ window lifetime --------------------------------------------------------------------

# Say who ITMT runs as. Elevated with a separate admin account, per-user items (User Temp,
# thumbnails, mapped drives, credentials, Kerberos) belong to THAT account - make it visible.
function Show-RunningAs {
    $lbl = & $ctl "statusRight"
    $lbl.Text = if (Test-IsAdmin) { "Administrator" } else { "Standard user" }
    $u = Get-SessionUser
    if ($u.IsOther) {
        $lbl.Text = "Administrator ($env:USERNAME) - signed in: $($u.Name)"
        $lbl.ToolTip = "ITMT runs as $env:USERDOMAIN\$env:USERNAME, but $($u.Name) is signed in. Files are saved to the signed-in user's Desktop. " +
            "Per-user items (User Temp, thumbnails, mapped drives, stored credentials, Kerberos tickets) are those of $env:USERNAME."
    }
}

# Closing the window mid-job used to orphan the native process (a hidden "ping -t" kept
# running). Ask first, then Stop-Background ends whatever is left after the window closes.
function Register-CloseGuard {
    $win.Add_Closing({
        param($s, $e)
        $busy = if ($script:jobPs) { $script:jobLabel } elseif ($script:readPs -and $script:readChanges) { $script:readLabel } else { $null }
        if ($busy -and [System.Windows.MessageBox]::Show("Still running: $busy`r`n`r`nClose ITMT and stop it?","Task running","YesNo","Warning") -ne "Yes") { $e.Cancel = $true }
    })
}
function Stop-Background {
    foreach ($t in $script:dashTimer, $script:jobTimer, $script:readTimer) { if ($t) { $t.Stop() } }
    foreach ($p in $script:dashPollPs, $script:jobPs, $script:readPs) {
        if ($p) { try { $p.Stop() } catch {}; try { $p.Dispose() } catch {} }
    }
}
