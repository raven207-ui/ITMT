# ITMT Enterprise - window definition (XAML). Dot-sourced by itmt-enterprise-gui.ps1,
# which loads $xaml into the WPF window. No logic here.

# ------ XAML ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="ITMT Enterprise" Height="700" Width="1040" MinHeight="560" MinWidth="900"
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
         BtnGhost = supporting, BtnPrimary = primary action, BtnDanger = disruptive. -->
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

    <!-- sidebar nav: icon (Tag glyph) + label, inactive -->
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

    <!-- action buttons -->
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
    <!-- themed tooltip: dark card look, follows Apply-Theme via DynamicResource tokens.
         Implicit style, so grid full-text tooltips (v4.3) pick it up too. -->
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
          <TextBlock Text="Enterprise" FontSize="18" FontWeight="Normal" Foreground="White" Margin="6,0,0,0"/>
        </StackPanel>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
          <TextBlock x:Name="hdrInfo" VerticalAlignment="Center" Foreground="{StaticResource SideText}" FontSize="12"/>
          <Button x:Name="btnTheme" Content="Light" Style="{StaticResource Ghost}" Margin="14,0,0,0"
                  ToolTip="Switch between dark and light theme. Your choice is remembered."/>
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
              <Button x:Name="navDashboard" Style="{StaticResource Nav}" Content="Home" Tag="&#xE80F;"
                      ToolTip="Pick a problem and let ITMT check it, or see this PC at a glance."/>
              <TextBlock Style="{StaticResource NavSection}" Text="CHECK"/>
              <Button x:Name="navNetwork"   Style="{StaticResource Nav}" Content="Internet and network" Tag="&#xE701;"
                      ToolTip="Ping, traceroute, DNS, adapters, Wi-Fi, VPN, connectivity ladder and active connections."/>
              <Button x:Name="navHealth"    Style="{StaticResource Nav}" Content="This PC" Tag="&#xE95E;"
                      ToolTip="Battery, hardware, GPU, disk SMART, crashes, processes, software and peripherals."/>
              <Button x:Name="navDevice"    Style="{StaticResource Nav}" Content="Work device" Tag="&#xE977;"
                      ToolTip="Azure AD / domain join, BitLocker, Windows Update, Group Policy, certificates, pending reboot."/>
              <Button x:Name="navMonitor" Uid="adv"   Style="{StaticResource Nav}" Content="Live monitor" Tag="&#xE9D2;"
                      ToolTip="Rolling one-second sparklines: CPU, RAM, disk queue and network - watch a stutter happen instead of reading about it afterwards."/>
              <Button x:Name="navTriage" Uid="adv"    Style="{StaticResource Nav}" Content="Deep checks" Tag="&#xE9D9;"
                      ToolTip="Guided deep diagnostics: memory pressure, slow-boot, software timeline, recurring errors, crash detail, network config - or collect everything at once."/>
              <Button x:Name="navLogs" Uid="adv"      Style="{StaticResource Nav}" Content="Event logs" Tag="&#xE7C3;"
                      ToolTip="Event-log presets: errors, warnings, failed logins, BSOD, app crashes, WHEA, disk errors."/>
              <TextBlock Style="{StaticResource NavSection}" Text="FIX"/>
              <Button x:Name="navOptimize"  Style="{StaticResource Nav}" Content="Speed up" Tag="&#xE945;"
                      ToolTip="Slowness triage checklist, one-click safe cleanup and the startup manager."/>
              <Button x:Name="navCleanup"   Style="{StaticResource Nav}" Content="Free up space" Tag="&#xE74D;"
                      ToolTip="Reclaim disk space: temp files, WU cache, thumbnails, prefetch, recycle bin."/>
              <Button x:Name="navPrinters"  Style="{StaticResource Nav}" Content="Printers" Tag="&#xE749;"
                      ToolTip="Printers and queues, test page, spooler restart, stuck-job cleanup."/>
              <Button x:Name="navRepair"    Style="{StaticResource Nav}" Content="Repair Windows" Tag="&#xE90F;"
                      ToolTip="SFC, DISM, TCP/IP and Winsock reset, license status. Most actions need admin."/>
              <TextBlock Uid="adv" Style="{StaticResource NavSection}" Text="MANAGE"/>
              <Button x:Name="navServices" Uid="adv"  Style="{StaticResource Nav}" Content="Windows services" Tag="&#xE713;"
                      ToolTip="List and filter Windows services; start, stop or restart the selected one."/>
              <TextBlock Style="{StaticResource NavSection}" Text="SHARE"/>
              <Button x:Name="navReport"    Style="{StaticResource Nav}" Content="Report" Tag="&#xE9F9;"
                      ToolTip="Collect diagnostics, generate the HTML report, copy a ticket summary, export the handover ZIP."/>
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
              <Button x:Name="btnTopStop"    Style="{StaticResource Danger}" Content="Stop task" Margin="0,0,8,0" Visibility="Collapsed"
                      ToolTip="Cancel the running background task (SFC/DISM/ping, etc.)."/>
              <Button x:Name="btnTopRefresh" Style="{StaticResource Ghost}"  Content="Refresh" Margin="0,0,8,0"
                      ToolTip="Refresh the current page: dashboard cards, services or printers."/>
              <Button x:Name="btnTopExport"  Style="{StaticResource Action}" Content="Save report" Margin="0"
                      ToolTip="Collect diagnostics and save the HTML report to the Desktop (same as Generate on the Report page)."/>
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
                          ToolTip="Re-polls the tiles in a background runspace - never blocks the window and never collides with a running read. Untick to freeze the numbers."/>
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
4.  Deep checks &#8594; Memory use - is the device paging to disk? (a RAM-upgrade signal)
5.  Deep checks &#8594; Slow startup - the app / driver / service that slows startup.
6.  Report &#8594; Save everything (ZIP) - attach the evidence to the ticket.</TextBlock>
              </Expander>

              <Expander x:Name="guideSignin" Uid="adv" Foreground="{DynamicResource TextPrimary}" Margin="4,0,4,8"
                        Header="Can't sign in / SSO / network drive">
                <TextBlock Foreground="{DynamicResource TextMuted}" FontSize="13" TextWrapping="Wrap" Margin="26,6,0,10"
                           xml:space="preserve">1.  Work device &#8594; Work account and enrollment - is the device still joined / enrolled?
2.  Work device &#8594; Clock sync status - clock skew silently breaks Kerberos and web sign-in.
3.  Work device &#8594; Domain trust - is the machine secure channel healthy?
4.  Work device &#8594; Expiring certificates - an expired client cert breaks 802.1x / VPN / SSO.
5.  Internet and network &#8594; Shared folder test - for a missing mapped drive (DNS &#8594; SMB 445 &#8594; access).
6.  Deep checks &#8594; Network settings - proxy / DNS / hosts overrides behind 'one site won't load'.</TextBlock>
              </Expander>

              <Expander x:Name="guideCrash" Uid="adv" Foreground="{DynamicResource TextPrimary}" Margin="4,0,4,8"
                        Header="App crashing / freezing / BSOD">
                <TextBlock Foreground="{DynamicResource TextMuted}" FontSize="13" TextWrapping="Wrap" Margin="26,6,0,10"
                           xml:space="preserve">1.  Deep checks &#8594; Crash details - the 0x bugcheck code + minidump count names the culprit.
2.  Deep checks &#8594; Repeated errors - which error event repeats most over the last 7 days.
3.  Event logs &#8594; Show around this time - type the crash time, read what happened around it.
4.  Deep checks &#8594; Recent installs and updates - did it start right after an install or update?
5.  Repair Windows &#8594; Repair system files, then Repair Windows image - repair corrupted system files if the OS itself is suspect.
6.  Report &#8594; Save everything (ZIP) - hand it to L3 with the evidence attached.</TextBlock>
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
                                 Text="Deletes, resets, stops or disconnects something. It asks before it starts. The two Stop buttons for a running task are red too, and stop it at once."/>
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
              <TextBox x:Name="netTarget" Width="200" Height="30" VerticalContentAlignment="Center" Text="8.8.8.8" Margin="0,0,8,8"
                       ToolTip="Hostname, FQDN or IP for ping / traceroute / DNS. Validated: letters, digits, dots, dashes and colons only."/>
              <TextBlock Text="Count:" Uid="adv" VerticalAlignment="Center" Margin="0,0,8,8" Foreground="{DynamicResource TextPrimary}"/>
              <TextBox x:Name="netCount" Uid="adv" Width="52" Height="30" VerticalContentAlignment="Center" Text="4" Margin="0,0,8,8"
                       ToolTip="Number of echo requests (ping -n), 1-10000. Ignored when Continuous is on."/>
              <CheckBox x:Name="netCont" Uid="adv" Content="Continuous (-t)" VerticalAlignment="Center" Margin="0,0,14,8"
                        ToolTip="Ping until you press Stop (ping -t)."/>
              <TextBlock Text="Port:" Uid="adv" VerticalAlignment="Center" Margin="0,0,8,8" Foreground="{DynamicResource TextPrimary}"/>
              <TextBox x:Name="netPort" Uid="adv" Width="52" Height="30" VerticalContentAlignment="Center" Text="443" Margin="0,0,8,8"
                       ToolTip="TCP port for the port test, 1-65535. Empty defaults to 443 (HTTPS)."/>
              <TextBlock Uid="adv" Text="Shared folder:" VerticalAlignment="Center" Margin="0,0,8,8" Foreground="{DynamicResource TextPrimary}"/>
              <TextBox x:Name="netUnc" Uid="adv" Width="230" Height="30" VerticalContentAlignment="Center" Margin="0,0,8,8"
                       ToolTip="UNC path for the shared folder test - \\server\share[\folder]. Letters, digits, . _ $ &amp; ( ) - and spaces only."/>
            </WrapPanel>
            <TextBlock Grid.Row="1" Grid.Column="0" Style="{StaticResource ToolCap}" Text="TEST"/>
            <WrapPanel Grid.Row="1" Grid.Column="1">
              <Button x:Name="btnPing"  Style="{StaticResource Action}" Content="Test connection (Ping)"
                      ToolTip="Ping the target (Count box, or Continuous). Streams in the background - Stop to cancel."/>
              <Button x:Name="btnTrace" Uid="adv" Style="{StaticResource Ghost}" Content="Trace route"
                      ToolTip="Trace the route to the target (tracert). Can take a minute or two."/>
              <Button x:Name="btnPathping" Uid="adv" Style="{StaticResource Ghost}" Content="Find packet loss (Pathping)"
                      ToolTip="Per-hop latency AND packet loss to the target (pathping) - the tool for intermittent drops. Takes several minutes; Stop to cancel."/>
              <Button x:Name="btnDns" Uid="adv"   Style="{StaticResource Ghost}" Content="DNS lookup"
                      ToolTip="Resolve the target name, or reverse-lookup an IP (Resolve-DnsName)."/>
              <Button x:Name="btnPortTest" Uid="adv" Style="{StaticResource Ghost}" Content="Port test"
                      ToolTip="TCP reachability of the target on the Port box's port (Test-NetConnection). Filtered ports take ~20s to time out."/>
              <Button x:Name="btnConnectivity" Style="{StaticResource Action}" Content="Check step by step"
                      ToolTip="Gateway to DNS to internal to internet to proxy - each rung PASS/FAIL."/>
              <Button x:Name="btnShareTest" Uid="adv" Style="{StaticResource Ghost}" Content="Shared folder test"
                      ToolTip="UNC reachability ladder for the UNC box: DNS, SMB TCP 445, then access as this user. A dead server can take ~20s; runs in the background."/>
              <Button x:Name="btnStop"  Style="{StaticResource Danger}" Content="Stop" IsEnabled="False"
                      ToolTip="Stop the running network task (e.g. a continuous ping)."/>
              <Button x:Name="btnNetClear" Style="{StaticResource Ghost}" Content="Clear"
                      ToolTip="Clear the output box."/>
            </WrapPanel>
            <TextBlock Grid.Row="2" Grid.Column="0" Style="{StaticResource ToolCap}" Text="LOOK UP"/>
            <WrapPanel Grid.Row="2" Grid.Column="1">
              <Button x:Name="btnAdapters" Style="{StaticResource Ghost}" Content="Network adapters"
                      ToolTip="IP configuration for all adapters: IP, gateway, DNS, MAC, DHCP."/>
              <Button x:Name="btnArp" Uid="adv" Style="{StaticResource Ghost}" Content="ARP table"
                      ToolTip="ARP cache - IP-to-MAC mappings on the local subnet (arp -a)."/>
              <Button x:Name="btnRoute" Uid="adv" Style="{StaticResource Ghost}" Content="Routing table"
                      ToolTip="IPv4 / IPv6 routing table (route print)."/>
              <Button x:Name="btnConnections" Uid="adv" Style="{StaticResource Ghost}" Content="Open connections"
                      ToolTip="Established TCP connections with the owning process."/>
              <Button x:Name="btnWifi" Style="{StaticResource Ghost}" Content="Wi-Fi status"
                      ToolTip="Current Wi-Fi interface: SSID, signal, channel, speeds (netsh wlan)."/>
              <Button x:Name="btnVpn"  Style="{StaticResource Ghost}" Content="VPN status"
                      ToolTip="Configured VPN connections and their current state."/>
              <Button x:Name="btnMappedDrives" Style="{StaticResource Ghost}" Content="Network drives"
                      ToolTip="SMB drive mappings with live status (Get-SmbMapping) - the first check for missing-drive tickets."/>
              <Button x:Name="btnWifiReport" Style="{StaticResource Ghost}" Content="Wi-Fi report"
                      ToolTip="Generate the deep Windows WLAN report (netsh wlan show wlanreport) - roams, disconnects, signal history - then copy it to the Desktop and open it. Takes a few seconds."/>
            </WrapPanel>
            <TextBlock Grid.Row="3" Grid.Column="0" Style="{StaticResource ToolCap}" Text="FIX"/>
            <WrapPanel Grid.Row="3" Grid.Column="1">
              <Button x:Name="btnFlush" Style="{StaticResource Ghost}" Content="Clear DNS cache"
                      ToolTip="Clear the DNS resolver cache (ipconfig /flushdns). Safe; no admin needed."/>
              <Button x:Name="btnReleaseRenew" Style="{StaticResource Danger}" Content="Get a new IP address"
                      ToolTip="Drops and re-requests the DHCP lease (brief disconnect). No admin needed."/>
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
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <TextBlock Grid.Row="0" Grid.Column="0" Style="{StaticResource ToolCap}" Text="HARDWARE"/>
            <WrapPanel Grid.Row="0" Grid.Column="1">
              <Button x:Name="btnBattery"   Style="{StaticResource Ghost}" Content="Battery"
                      ToolTip="Charge, design vs full-charge capacity, health and wear %. Works unelevated when the driver allows; powercfg fallback needs admin."/>
              <Button x:Name="btnHardware"  Style="{StaticResource Action}" Content="Hardware"
                      ToolTip="Model, serial, CPU, RAM modules, BIOS, plus TPM / Secure Boot / power plan."/>
              <Button x:Name="btnGpu"       Style="{StaticResource Ghost}" Content="Graphics card"
                      ToolTip="Video adapters: name, driver version, VRAM, current resolution."/>
              <Button x:Name="btnDiskHealth" Style="{StaticResource Action}" Content="Disk health"
                      ToolTip="SMART predictive-failure status per physical disk. Loads in the background."/>
              <Button x:Name="btnProblemDev" Style="{StaticResource Ghost}" Content="Devices with problems"
                      ToolTip="Devices reporting driver errors (Device Manager yellow-bang list)."/>
              <Button x:Name="btnDrivers" Uid="adv" Style="{StaticResource Ghost}" Content="All drivers"
                      ToolTip="Driver inventory with type, state and link date (driverquery /v) - companion to Problem Devices. Loads in the background."/>
              <Button x:Name="btnWinsat" Uid="adv" Style="{StaticResource Ghost}" Content="Performance scores"
                      ToolTip="Cached WinSAT hardware scores (Win32_WinSAT, 1.0-9.9) - instant hardware-class context for slow tickets. Reads the stored assessment; benchmarks nothing."/>
            </WrapPanel>
            <TextBlock Grid.Row="1" Grid.Column="0" Style="{StaticResource ToolCap}" Text="STABILITY"/>
            <WrapPanel Grid.Row="1" Grid.Column="1">
              <Button x:Name="btnCrashHist"  Style="{StaticResource Ghost}" Content="Crash history"
                      ToolTip="Recent BSOD / critical and application-crash events."/>
              <Button x:Name="btnRelRecords" Uid="adv" Style="{StaticResource Ghost}"  Content="Reliability records"
                      ToolTip="Reliability Monitor records shown in-app (Win32_ReliabilityRecords). Loads in the background."/>
              <Button x:Name="btnReliability" Uid="adv" Style="{StaticResource Ghost}" Content="Reliability Monitor"
                      ToolTip="Open the full Windows Reliability Monitor timeline (perfmon /rel)."/>
              <Button x:Name="btnVssWriters" Uid="adv" Style="{StaticResource Ghost}" Content="Backup writers (VSS)"
                      ToolTip="Volume Shadow Copy writer health (vssadmin list writers) - the standard first check when backups fail. Loads in the background."/>
              <Button x:Name="btnShadows" Uid="adv" Style="{StaticResource Ghost}" Content="Shadow copies"
                      ToolTip="Existing shadow copies (Win32_ShadowCopy): created time and volume. Loads in the background."/>
            </WrapPanel>
            <TextBlock Grid.Row="2" Grid.Column="0" Style="{StaticResource ToolCap}" Text="SOFTWARE"/>
            <WrapPanel Grid.Row="2" Grid.Column="1">
              <Button x:Name="btnTopProc"   Style="{StaticResource Action}"  Content="Running apps"
                      ToolTip="3-second CPU sample: real CPU % right now (Task Manager math), plus RAM - not cumulative CPU seconds. Runs in the background."/>
              <Button x:Name="btnSoftware"  Style="{StaticResource Ghost}"  Content="Installed programs"
                      ToolTip="Installed software with version and publisher. Loads in the background."/>
            </WrapPanel>
            <TextBlock Grid.Row="3" Grid.Column="0" Style="{StaticResource ToolCap}" Text="PERIPHERALS"/>
            <WrapPanel Grid.Row="3" Grid.Column="1">
              <Button x:Name="btnDisplays" Style="{StaticResource Ghost}" Content="Monitors"
                      ToolTip="Connected monitors (WmiMonitorID): make/model/serial/year."/>
              <Button x:Name="btnAudio"    Style="{StaticResource Ghost}" Content="Sound"
                      ToolTip="Sound devices and their status."/>
              <Button x:Name="btnCamera"   Style="{StaticResource Ghost}" Content="Camera"
                      ToolTip="Connected cameras / imaging devices (PnP)."/>
              <Button x:Name="btnUsb"      Style="{StaticResource Ghost}" Content="USB and dock"
                      ToolTip="Present USB devices + best-effort dock detection."/>
            </WrapPanel>
            <TextBlock Grid.Row="4" Grid.Column="0" Style="{StaticResource ToolCap}" Text="FILTER"/>
            <WrapPanel Grid.Row="4" Grid.Column="1">
              <TextBox x:Name="healthFilter" Width="200" Height="30" VerticalContentAlignment="Center" Margin="0,0,8,8"
                       ToolTip="Filters the rows of the list views (software, processes, GPU, disk, devices, crashes)."/>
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

        <!-- Device and Compliance -->
        <Grid x:Name="pgDevice" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <Grid Grid.Row="0" Margin="0,0,0,2">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <TextBlock Grid.Row="0" Grid.Column="0" Style="{StaticResource ToolCap}" Text="DEVICE"/>
            <WrapPanel Grid.Row="0" Grid.Column="1">
              <Button x:Name="btnEnroll"     Style="{StaticResource Action}" Content="Work account and enrollment"
                      ToolTip="dsregcmd summary: Azure AD / domain join, tenant, device ID, MDM enrollment and last sync."/>
              <Button x:Name="btnBitlocker"  Style="{StaticResource Ghost}" Content="Disk encryption (BitLocker)"
                      ToolTip="Protection state, encryption % and recovery key ID per volume. Needs admin."/>
              <Button x:Name="btnWinUpdate"  Style="{StaticResource Ghost}" Content="Windows Update"
                      ToolTip="Last search/install, recent failures with error codes, hotfix history."/>
              <Button x:Name="btnDefender"   Style="{StaticResource Ghost}" Content="Antivirus"
                      ToolTip="Microsoft Defender posture: AV / real-time / tamper protection, signature age, last quick scan. Read-only; reports third-party AV via SecurityCenter2."/>
              <Button x:Name="btnPendReboot" Style="{StaticResource Ghost}"  Content="Is a restart waiting?"
                      ToolTip="Checks CBS, Windows Update, file-rename and computer-rename reboot flags."/>
              <Button x:Name="btnRestart"    Style="{StaticResource Danger}" Content="Restart device"
                      ToolTip="shutdown /r /t 60 - restart this device in 60 seconds with the Windows countdown warning (asks for confirmation). Closes the loop when the fix is a reboot."/>
              <Button x:Name="btnRestartAbort" Style="{StaticResource Ghost}" Content="Cancel restart"
                      ToolTip="Abort a scheduled restart within the countdown window (shutdown /a)."/>
              <Button x:Name="btnMdmDiag" Uid="adv"    Style="{StaticResource Ghost}"  Content="Intune log file (CAB)"
                      ToolTip="Collect the MDM/Autopilot diagnostics CAB (mdmdiagnosticstool) to the Desktop - the artifact the Intune team asks for on escalations. Takes about a minute; runs in the background."/>
            </WrapPanel>
            <TextBlock Grid.Row="1" Grid.Column="0" Style="{StaticResource ToolCap}" Text="POLICY"/>
            <WrapPanel Grid.Row="1" Grid.Column="1">
              <Button x:Name="btnGpResult" Style="{StaticResource Action}" Content="Applied policies"
                      ToolTip="Resultant policy summary (gpresult /r)."/>
              <Button x:Name="btnGpUpdate" Style="{StaticResource Ghost}"  Content="Refresh policies"
                      ToolTip="Re-apply Group Policy (gpupdate /force)."/>
              <Button x:Name="btnCerts" Uid="adv"    Style="{StaticResource Ghost}"  Content="Expiring certificates"
                      ToolTip="Certificates expiring within 60 days (machine + user stores)."/>
            </WrapPanel>
            <TextBlock Grid.Row="2" Grid.Column="0" Style="{StaticResource ToolCap}" Text="USER"/>
            <WrapPanel Grid.Row="2" Grid.Column="1">
              <Button x:Name="btnUserCtx"  Style="{StaticResource Ghost}"  Content="User and groups"
                      ToolTip="Current user, group memberships and local profiles."/>
              <Button x:Name="btnQuser"    Style="{StaticResource Ghost}"  Content="Signed-in users"
                      ToolTip="Console and RDP sessions on this device (quser)."/>
              <Button x:Name="btnTrust"    Style="{StaticResource Ghost}"  Content="Domain trust"
                      ToolTip="Machine-account secure channel to the domain (Test-ComputerSecureChannel) - the 'trust relationship failed' check. Read-only."/>
            </WrapPanel>
            <TextBlock Grid.Row="3" Grid.Column="0" Style="{StaticResource ToolCap}" Text="SIGN-IN"/>
            <WrapPanel Grid.Row="3" Grid.Column="1">
              <Button x:Name="btnKlist" Uid="adv"    Style="{StaticResource Ghost}"  Content="Kerberos tickets"
                      ToolTip="Cached Kerberos tickets (klist) - first check for GPO-not-applying and auth issues. Read-only."/>
              <Button x:Name="btnKlistPurge" Uid="adv" Style="{StaticResource Danger}" Content="Clear Kerberos tickets"
                      ToolTip="klist purge - flush this session's Kerberos tickets so fresh ones are acquired (fixes stale-group / SSO issues). Asks for confirmation."/>
              <Button x:Name="btnTimeSync" Style="{StaticResource Ghost}"  Content="Clock sync status"
                      ToolTip="Windows Time status (w32tm /query /status) - clock skew silently breaks Kerberos and SSO."/>
              <Button x:Name="btnCmdkey" Uid="adv"   Style="{StaticResource Ghost}"  Content="Saved credentials"
                      ToolTip="Credential Manager entries (cmdkey /list) - target names only, never secrets. Stale entries break mapped drives and SSO."/>
              <TextBox x:Name="credTarget" Uid="adv" Width="200" Height="30" VerticalContentAlignment="Center" Margin="0,0,8,8"
                       ToolTip="Exact target name from the Saved credentials list (e.g. TERMSRV/host or Domain:target=...)."/>
              <Button x:Name="btnCmdkeyDel" Uid="adv" Style="{StaticResource Danger}" Content="Delete credential"
                      ToolTip="cmdkey /delete of the target in the box - removes the stale saved credential that breaks mapped drives / SSO. Asks for confirmation."/>
            </WrapPanel>
          </Grid>
          <Grid Grid.Row="1">
            <TextBox x:Name="deviceOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                     VerticalScrollBarVisibility="Auto" Background="{StaticResource ConsoleBg}" Foreground="{StaticResource ConsoleFg}" Padding="10"/>
            <DataGrid x:Name="deviceGrid" Visibility="Collapsed"/>
            <ScrollViewer x:Name="deviceKvScroll" Visibility="Collapsed" VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="deviceKv"/>
            </ScrollViewer>
          </Grid>
        </Grid>

        <!-- Services -->
        <Grid x:Name="pgServices" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <WrapPanel Grid.Row="0" Margin="0,0,0,10">
            <TextBlock Text="Filter:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
            <TextBox x:Name="svcFilter" Width="200" Height="30" VerticalContentAlignment="Center"
                     ToolTip="Filter the services list by name, display name or status."/>
            <Button x:Name="btnSvcRefresh" Style="{StaticResource Ghost}"  Content="Show services" Margin="10,0,8,0"
                    ToolTip="Load or reload the services list."/>
            <Button x:Name="btnSvcStart"   Style="{StaticResource Action}" Content="Start"
                    ToolTip="Start the selected service."/>
            <Button x:Name="btnSvcStop"    Style="{StaticResource Danger}" Content="Stop"
                    ToolTip="Stop the selected service (disruptive - asks for confirmation)."/>
            <Button x:Name="btnSvcRestart" Style="{StaticResource Danger}" Content="Restart"
                    ToolTip="Restart the selected service (disruptive - asks for confirmation)."/>
          </WrapPanel>
          <DataGrid Grid.Row="1" x:Name="svcGrid"/>
        </Grid>

        <!-- Printers -->
        <Grid x:Name="pgPrinters" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <TextBlock Grid.Row="0" x:Name="printerSpool" Margin="0,0,0,10" FontSize="13" Foreground="{DynamicResource TextPrimary}"/>
          <WrapPanel Grid.Row="1" Margin="0,0,0,10">
            <Button x:Name="btnPrintersLoad" Style="{StaticResource Action}" Content="Show printers"
                    ToolTip="List printers with default flag and status. Loads in the background (offline printers can be slow)."/>
            <Button x:Name="btnPrintQueue"   Style="{StaticResource Ghost}" Content="Show print queue"
                    ToolTip="Jobs waiting in the selected printer's queue."/>
            <Button x:Name="btnTestPage"     Style="{StaticResource Ghost}"  Content="Print test page"
                    ToolTip="Send a Windows test page to the selected printer."/>
            <Button x:Name="btnRestartSpool" Style="{StaticResource Ghost}" Content="Restart printing service"
                    ToolTip="Restart the Print Spooler service (asks for confirmation)."/>
            <Button x:Name="btnClearJobs"    Style="{StaticResource Danger}" Content="Clear stuck jobs"
                    ToolTip="Stop the spooler, delete every queued job, start it again (asks for confirmation)."/>
          </WrapPanel>
          <DataGrid Grid.Row="2" x:Name="printerGrid"/>
        </Grid>

        <!-- Logs -->
        <Grid x:Name="pgLogs" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel Grid.Row="0" Margin="0,0,0,10">
            <WrapPanel>
              <ComboBox x:Name="logType" Width="220" Height="30" SelectedIndex="0" VerticalContentAlignment="Center"
                      ToolTip="Which event-log preset to load. Failed logins (4625) needs admin.">
              <ComboBoxItem Content="System errors (last 50)"/>
              <ComboBoxItem Content="Application errors (last 50)"/>
              <ComboBoxItem Content="System warnings (last 30)"/>
              <ComboBoxItem Content="Failed logins (4625)"/>
              <ComboBoxItem Content="BSOD / critical (41,1001)"/>
              <ComboBoxItem Content="Application crashes (1000)"/>
              <ComboBoxItem Content="Hardware errors (WHEA)"/>
              <ComboBoxItem Content="Disk errors (7,11,51,...)"/>
            </ComboBox>
              <Button x:Name="btnLogLoad" Style="{StaticResource Action}" Content="Show" Margin="10,0,16,0"
                    ToolTip="Load the selected event-log preset into the grid. Failed logins need admin."/>
              <TextBlock Text="Time:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
              <TextBox x:Name="logAround" Width="130" Height="30" VerticalContentAlignment="Center" Margin="0,0,8,0"
                     ToolTip="Correlation time: HH:mm (assumes today) or yyyy-MM-dd HH:mm."/>
              <Button x:Name="btnLogAround" Style="{StaticResource Ghost}" Margin="0" Content="Show around this time"
                    ToolTip="System + Application events within +/- 5 minutes of the time in the box - the 'it broke at 14:02' correlation."/>
            </WrapPanel>
            <StackPanel Orientation="Horizontal" Margin="0,8,0,0">
              <TextBlock Text="Filter:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
              <TextBox x:Name="logFilter" Width="240" Height="30" VerticalContentAlignment="Center"
                     ToolTip="Live filter for the loaded events - matches any column."/>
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
              <Button x:Name="btnDismCheck"  Style="{StaticResource Action}" Content="Quick check (DISM)"
                      ToolTip="Quick component-store corruption flag check. Needs admin; seconds."/>
              <Button x:Name="btnDismScan" Uid="adv"   Style="{StaticResource Ghost}" Content="Deep scan (DISM)"
                      ToolTip="Deeper component-store scan (detect only, no repair). Needs admin; several minutes."/>
              <Button x:Name="btnChkdsk"     Style="{StaticResource Ghost}" Content="Check disk (chkdsk)"
                      ToolTip="Read-only chkdsk scan of the system drive - reports problems, fixes nothing, schedules no reboot. Needs admin; a few minutes."/>
              <Button x:Name="btnLicense"    Style="{StaticResource Ghost}"  Content="Windows activation"
                      ToolTip="Windows activation and license status (slmgr /dli)."/>
              <Button x:Name="btnChkntfs" Uid="adv"    Style="{StaticResource Ghost}"  Content="Disk error flag"
                      ToolTip="fsutil dirty query + BootExecute - is the system volume flagged dirty / is a boot-time chkdsk scheduled? Read-only; pairs with chkdsk (scan)."/>
            </WrapPanel>
            <TextBlock Grid.Row="1" Grid.Column="0" Style="{StaticResource ToolCap}" Text="REPAIR"/>
            <WrapPanel Grid.Row="1" Grid.Column="1">
              <Button x:Name="btnSfc"        Style="{StaticResource Action}" Content="Repair system files (SFC)"
                      ToolTip="System File Checker: scans and repairs protected system files from the component store. Needs admin; 5-15 min. Runs in the background - Stop Task to cancel."/>
              <Button x:Name="btnDismRestore" Style="{StaticResource Action}" Content="Repair Windows image (DISM)"
                      ToolTip="Repairs the component store; may download files from Windows Update. Needs admin; 10-30 min (asks for confirmation)."/>
            </WrapPanel>
            <TextBlock Grid.Row="2" Grid.Column="0" Style="{StaticResource ToolCap}" Text="RESET"/>
            <WrapPanel Grid.Row="2" Grid.Column="1">
              <Button x:Name="btnTcpReset"   Style="{StaticResource Danger}" Content="Reset network (TCP/IP)"
                      ToolTip="netsh int ip reset - rebuilds the TCP/IP stack. Needs admin and a reboot to take effect (asks for confirmation)."/>
              <Button x:Name="btnWinsock" Uid="adv"    Style="{StaticResource Danger}" Content="Reset Winsock"
                      ToolTip="netsh winsock reset - clears the Winsock catalog (fixes broken socket/LSP state). Needs admin and a reboot (asks for confirmation)."/>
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
            <CheckBox x:Name="ckWinTemp"  Content="Windows temp (%SystemRoot%\Temp)" Margin="0,3" IsChecked="True"/>
            <CheckBox x:Name="ckWuCache"  Content="Windows Update cache" Margin="0,3"/>
            <CheckBox x:Name="ckThumbs"   Content="Thumbnail cache" Margin="0,3"/>
            <CheckBox x:Name="ckPrefetch" Content="Prefetch files" Margin="0,3"/>
            <CheckBox x:Name="ckRecycle"  Content="Empty Recycle Bin" Margin="0,3"/>
          </StackPanel>
          <StackPanel Grid.Row="1" Orientation="Horizontal" Margin="0,0,0,10">
            <Button x:Name="btnCalcSizes" Style="{StaticResource Action}"  Content="See what can be cleaned"
                    ToolTip="Measure how much space each ticked category would free. Read-only."/>
            <Button x:Name="btnClean"     Style="{StaticResource Danger}" Content="Clean selected"
                    ToolTip="Delete the ticked categories and report files removed / MB freed (asks for confirmation). WU cache needs admin."/>
            <Button x:Name="btnCleanmgr"  Style="{StaticResource Ghost}"  Content="Windows Disk Cleanup"
                    ToolTip="Open the built-in Windows Disk Cleanup tool (cleanmgr)."/>
          </StackPanel>
          <TextBox Grid.Row="2" x:Name="cleanOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="{StaticResource ConsoleBg}" Foreground="{StaticResource ConsoleFg}" Padding="10"/>
        </Grid>

        <!-- Optimize -->
        <Grid x:Name="pgOptimize" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <WrapPanel Grid.Row="0" Margin="0,0,0,10">
            <Button x:Name="btnTriage"   Style="{StaticResource Action}" Content="Find what slows this PC"
                    ToolTip="Read-only checklist for slow-device tickets: RAM pressure, free disk, uptime, pending reboot, startup count, disk health, reclaimable space - each OK / WARN / FAIL."/>
            <Button x:Name="btnQuickOpt" Style="{StaticResource Danger}" Content="Quick clean-up"
                    ToolTip="One-click safe cleanup (temp, WU cache, thumbnails, prefetch, recycle bin) plus DNS flush. Reports MB freed (asks for confirmation)."/>
          </WrapPanel>
          <TextBox Grid.Row="1" x:Name="optimizeOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="{StaticResource ConsoleBg}" Foreground="{StaticResource ConsoleFg}" Padding="10"/>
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
                      ToolTip="Run every check below in order and print one readable report - the fastest way to understand a device before touching it. Runs in the background."/>
              <Button x:Name="btnSaveTriage" Style="{StaticResource Ghost}" Content="Save to Desktop"
                      ToolTip="Save the current triage output to a timestamped .txt on the Desktop, ready to attach to the ticket."/>
            </WrapPanel>
            <TextBlock Grid.Row="1" Grid.Column="0" Style="{StaticResource ToolCap}" Text="PERFORMANCE"/>
            <WrapPanel Grid.Row="1" Grid.Column="1">
              <Button x:Name="btnMemPressure" Style="{StaticResource Ghost}" Content="Memory use"
                      ToolTip="RAM headroom, commit charge, pagefile use and hard-fault rate - the honest 'is this device short on RAM / paging to disk?' read."/>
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

        <!-- Live Monitor (v5.12, M6) -->
        <Grid x:Name="pgMonitor" Visibility="Collapsed">
          <ScrollViewer VerticalScrollBarVisibility="Auto">
            <StackPanel>
              <DockPanel Margin="4,0,4,10" LastChildFill="False">
                <CheckBox x:Name="chkMonRun" IsChecked="True" DockPanel.Dock="Left" VerticalAlignment="Center"
                          Foreground="{DynamicResource TextMuted}" FontSize="12"
                          Content="Sample every second while this page is visible"
                          ToolTip="One background runspace streams Get-Counter samples; leaving the page stops it. Untick to freeze the charts."/>
                <TextBlock x:Name="monStatus" DockPanel.Dock="Right" VerticalAlignment="Center"
                           Foreground="{DynamicResource TextMuted}" FontSize="12" Text=""/>
              </DockPanel>
              <WrapPanel>
                <Border Background="{DynamicResource CardBg}" BorderBrush="{DynamicResource CardBorder}" BorderThickness="1"
                        CornerRadius="12" Width="440" Height="150" Margin="0,0,14,14" Padding="16,12">
                  <DockPanel>
                    <DockPanel DockPanel.Dock="Top" LastChildFill="False">
                      <TextBlock Text="CPU" DockPanel.Dock="Left" Foreground="{DynamicResource TextMuted}" FontSize="11" FontWeight="SemiBold"/>
                      <TextBlock x:Name="monCpuVal" DockPanel.Dock="Right" Foreground="{DynamicResource TextPrimary}" FontSize="20" FontWeight="SemiBold" Text="--"/>
                    </DockPanel>
                    <TextBlock x:Name="monCpuPeak" DockPanel.Dock="Top" Foreground="{DynamicResource TextMuted}" FontSize="10" Text=""/>
                    <Canvas x:Name="monCpuCanvas" ClipToBounds="True" Margin="0,6,0,0">
                      <Polyline x:Name="plCpu" Stroke="#3565D6" StrokeThickness="1.6"/>
                    </Canvas>
                  </DockPanel>
                </Border>
                <Border Background="{DynamicResource CardBg}" BorderBrush="{DynamicResource CardBorder}" BorderThickness="1"
                        CornerRadius="12" Width="440" Height="150" Margin="0,0,14,14" Padding="16,12">
                  <DockPanel>
                    <DockPanel DockPanel.Dock="Top" LastChildFill="False">
                      <TextBlock Text="RAM USED" DockPanel.Dock="Left" Foreground="{DynamicResource TextMuted}" FontSize="11" FontWeight="SemiBold"/>
                      <TextBlock x:Name="monRamVal" DockPanel.Dock="Right" Foreground="{DynamicResource TextPrimary}" FontSize="20" FontWeight="SemiBold" Text="--"/>
                    </DockPanel>
                    <TextBlock x:Name="monRamPeak" DockPanel.Dock="Top" Foreground="{DynamicResource TextMuted}" FontSize="10" Text=""/>
                    <Canvas x:Name="monRamCanvas" ClipToBounds="True" Margin="0,6,0,0">
                      <Polyline x:Name="plRam" Stroke="#3565D6" StrokeThickness="1.6"/>
                    </Canvas>
                  </DockPanel>
                </Border>
                <Border Background="{DynamicResource CardBg}" BorderBrush="{DynamicResource CardBorder}" BorderThickness="1"
                        CornerRadius="12" Width="440" Height="150" Margin="0,0,14,14" Padding="16,12">
                  <DockPanel>
                    <DockPanel DockPanel.Dock="Top" LastChildFill="False">
                      <TextBlock Text="DISK QUEUE" DockPanel.Dock="Left" Foreground="{DynamicResource TextMuted}" FontSize="11" FontWeight="SemiBold"/>
                      <TextBlock x:Name="monDiskVal" DockPanel.Dock="Right" Foreground="{DynamicResource TextPrimary}" FontSize="20" FontWeight="SemiBold" Text="--"/>
                    </DockPanel>
                    <TextBlock x:Name="monDiskPeak" DockPanel.Dock="Top" Foreground="{DynamicResource TextMuted}" FontSize="10" Text=""/>
                    <Canvas x:Name="monDiskCanvas" ClipToBounds="True" Margin="0,6,0,0">
                      <Polyline x:Name="plDisk" Stroke="#3565D6" StrokeThickness="1.6"/>
                    </Canvas>
                  </DockPanel>
                </Border>
                <Border Background="{DynamicResource CardBg}" BorderBrush="{DynamicResource CardBorder}" BorderThickness="1"
                        CornerRadius="12" Width="440" Height="150" Margin="0,0,14,14" Padding="16,12">
                  <DockPanel>
                    <DockPanel DockPanel.Dock="Top" LastChildFill="False">
                      <TextBlock Text="NETWORK" DockPanel.Dock="Left" Foreground="{DynamicResource TextMuted}" FontSize="11" FontWeight="SemiBold"/>
                      <TextBlock x:Name="monNetVal" DockPanel.Dock="Right" Foreground="{DynamicResource TextPrimary}" FontSize="20" FontWeight="SemiBold" Text="--"/>
                    </DockPanel>
                    <TextBlock x:Name="monNetPeak" DockPanel.Dock="Top" Foreground="{DynamicResource TextMuted}" FontSize="10" Text=""/>
                    <Canvas x:Name="monNetCanvas" ClipToBounds="True" Margin="0,6,0,0">
                      <Polyline x:Name="plNet" Stroke="#3565D6" StrokeThickness="1.6"/>
                    </Canvas>
                  </DockPanel>
                </Border>
              </WrapPanel>
              <TextBlock Foreground="{DynamicResource TextMuted}" FontSize="11" Margin="4,2,4,10" TextWrapping="Wrap"
                         Text="Rolling 60-second window, one sample per second. CPU and RAM scale 0-100%; disk queue and network auto-scale to their recent peak. Sampling stops the moment you leave this page - it costs nothing while you are elsewhere."/>
            </StackPanel>
          </ScrollViewer>
        </Grid>

        <!-- Report -->
        <Grid x:Name="pgReport" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel Grid.Row="0">
            <StackPanel Orientation="Horizontal" Margin="0,0,0,8">
              <TextBlock Text="Ticket #:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
              <TextBox x:Name="txtTicket" Width="180" Height="30" VerticalContentAlignment="Center"/>
            </StackPanel>
            <TextBlock Text="Notes (included in report and clipboard summary):" Foreground="{DynamicResource TextPrimary}" Margin="0,0,0,4"/>
            <TextBox x:Name="txtNotes" Height="64" TextWrapping="Wrap" AcceptsReturn="True"
                     VerticalScrollBarVisibility="Auto" Margin="0,0,0,10"/>
            <Grid Margin="0,0,0,2">
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
              <TextBlock Grid.Row="0" Grid.Column="0" Style="{StaticResource ToolCap}" Text="SHARE"/>
              <WrapPanel Grid.Row="0" Grid.Column="1">
                <Button x:Name="btnCollect"     Style="{StaticResource Ghost}" Content="Collect details"
                        ToolTip="Gather the full snapshot: system, enrollment, BitLocker, updates, disk health, problem devices, crashes."/>
                <Button x:Name="btnGenReport"   Style="{StaticResource Action}" Content="Save report (HTML)"
                        ToolTip="Build the styled HTML report on the Desktop and open it in the browser."/>
                <Button x:Name="btnBundle"      Style="{StaticResource Action}" Content="Save everything (ZIP)"
                        ToolTip="One ZIP on the Desktop: report + dsregcmd + gpresult + ipconfig + connections + recent errors + deep triage + action log, for the ticket."/>
                <Button x:Name="btnCopySummary" Style="{StaticResource Ghost}" Content="Copy summary"
                        ToolTip="Copy a plain-text, ticket-ready summary of the collected diagnostics."/>
              </WrapPanel>
              <TextBlock Grid.Row="1" Grid.Column="0" Style="{StaticResource ToolCap}" Text="MORE"/>
              <WrapPanel Grid.Row="1" Grid.Column="1">
                <Button x:Name="btnBaseline" Uid="adv"    Style="{StaticResource Ghost}"  Content="Remember state before fix"
                        ToolTip="Snapshot disk, RAM, processes, services, temp size and reboot state - for a before/after comparison."/>
                <Button x:Name="btnCompare" Uid="adv"     Style="{StaticResource Ghost}"  Content="Compare with now"
                        ToolTip="Compare the current state against the captured baseline - proof the fix worked."/>
                <Button x:Name="btnOpenLog"     Style="{StaticResource Ghost}"  Content="Open action log"
                        ToolTip="Open the local action log of what ITMT ran on this device (LOCALAPPDATA\ITMT)."/>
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

