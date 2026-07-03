# ITMT Enterprise - window definition (XAML). Dot-sourced by itmt-enterprise-gui.ps1,
# which loads $xaml into the WPF window. No logic here.

# ------ XAML ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="ITMT Enterprise" Height="700" Width="1040" MinHeight="560" MinWidth="900"
        WindowStartupLocation="CenterScreen" Background="{DynamicResource ContentBg}">
  <Window.Resources>
    <!-- design tokens -->
    <SolidColorBrush x:Key="SideBg"        Color="#0F1117"/>
    <SolidColorBrush x:Key="SideText"      Color="#8B93A7"/>
    <SolidColorBrush x:Key="SideTextOn"    Color="#E6ECF7"/>
    <SolidColorBrush x:Key="SideHover"     Color="#161A22"/>
    <SolidColorBrush x:Key="Accent"        Color="#4F8EF7"/>
    <SolidColorBrush x:Key="AccentTint"    Color="#172238"/>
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
    <SolidColorBrush x:Key="Accent2"       Color="#4F8EF7"/>
    <SolidColorBrush x:Key="Ok"            Color="#2D9D78"/>
    <SolidColorBrush x:Key="Warn"          Color="#C08A1E"/>
    <SolidColorBrush x:Key="Crit"          Color="#D45B53"/>
    <FontFamily x:Key="UiFont">Segoe UI</FontFamily>

    <!-- sidebar nav: icon (Tag glyph) + label, inactive -->
    <Style x:Key="Nav" TargetType="Button">
      <Setter Property="Height" Value="42"/>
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
      <Setter Property="Foreground" Value="#5A6172"/>
      <Setter Property="FontSize" Value="10"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="Margin" Value="20,16,0,6"/>
    </Style>

    <!-- action buttons -->
    <Style x:Key="Action" TargetType="Button">
      <Setter Property="Background" Value="{StaticResource Accent}"/>
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Padding" Value="14,8,14,8"/>
      <Setter Property="Margin" Value="0,0,8,8"/>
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
      <Setter Property="Background" Value="{StaticResource Crit}"/>
    </Style>
    <Style x:Key="Ghost" TargetType="Button" BasedOn="{StaticResource Action}">
      <Setter Property="Background" Value="#5B6472"/>
    </Style>
    <Style x:Key="H1" TargetType="TextBlock">
      <Setter Property="FontSize" Value="18"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
      <Setter Property="Margin" Value="0,0,0,12"/>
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
          <TextBlock x:Name="hdrInfo" VerticalAlignment="Center" Foreground="#8B93A7" FontSize="12"/>
          <Button x:Name="btnTheme" Content="Light" Style="{StaticResource Ghost}" Margin="14,0,0,0"/>
          <Button x:Name="btnElevate" Content="Run as Admin" Style="{StaticResource Action}"
                  Margin="8,0,0,0" Visibility="Collapsed"/>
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
              <Button x:Name="navDashboard" Style="{StaticResource Nav}" Content="Dashboard" Tag="&#xE80F;"/>
              <TextBlock Style="{StaticResource NavSection}" Text="DIAGNOSTICS"/>
              <Button x:Name="navNetwork"   Style="{StaticResource Nav}" Content="Network" Tag="&#xE701;"/>
              <Button x:Name="navHealth"    Style="{StaticResource Nav}" Content="System Health" Tag="&#xE95E;"/>
              <Button x:Name="navDevice"    Style="{StaticResource Nav}" Content="Device and Compliance" Tag="&#xE977;"/>
              <TextBlock Style="{StaticResource NavSection}" Text="MANAGE"/>
              <Button x:Name="navServices"  Style="{StaticResource Nav}" Content="Services" Tag="&#xE713;"/>
              <Button x:Name="navPrinters"  Style="{StaticResource Nav}" Content="Printers" Tag="&#xE749;"/>
              <Button x:Name="navLogs"      Style="{StaticResource Nav}" Content="Logs and Events" Tag="&#xE7C3;"/>
              <TextBlock Style="{StaticResource NavSection}" Text="MAINTAIN"/>
              <Button x:Name="navRepair"    Style="{StaticResource Nav}" Content="System Repair" Tag="&#xE90F;"/>
              <Button x:Name="navCleanup"   Style="{StaticResource Nav}" Content="Disk Cleanup" Tag="&#xE74D;"/>
              <Button x:Name="navOptimize"  Style="{StaticResource Nav}" Content="Optimize" Tag="&#xE945;"/>
              <TextBlock Style="{StaticResource NavSection}" Text="REPORT"/>
              <Button x:Name="navReport"    Style="{StaticResource Nav}" Content="Report" Tag="&#xE9F9;"/>
            </StackPanel>
          </ScrollViewer>
          <Border Grid.Row="1" BorderBrush="#1B1F2A" BorderThickness="0,1,0,0" Padding="20,12">
            <StackPanel Orientation="Horizontal">
              <Ellipse Width="8" Height="8" Fill="{StaticResource Ok}" VerticalAlignment="Center"/>
              <TextBlock x:Name="sideHost" Margin="9,0,0,0" Foreground="#8B93A7" FontSize="12" VerticalAlignment="Center"/>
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
            <TextBlock x:Name="pageTitle" Text="Dashboard" DockPanel.Dock="Left" VerticalAlignment="Center"
                       FontSize="18" FontWeight="Medium" Foreground="{DynamicResource TextPrimary}"/>
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
              <Button x:Name="btnTopStop"    Style="{StaticResource Danger}" Content="Stop Task" Margin="0,0,8,0" Visibility="Collapsed"
                      ToolTip="Cancel the running background task (SFC/DISM/ping, etc.)."/>
              <Button x:Name="btnTopRefresh" Style="{StaticResource Ghost}"  Content="Refresh" Margin="0,0,8,0"/>
              <Button x:Name="btnTopExport"  Style="{StaticResource Action}" Content="Export Report" Margin="0"/>
            </StackPanel>
          </DockPanel>
        </Border>

        <Grid Grid.Row="1" Margin="24,4,24,16">

        <!-- Dashboard -->
        <Grid x:Name="pgDashboard">
          <WrapPanel x:Name="dashCards"/>
        </Grid>

        <!-- Network -->
        <Grid x:Name="pgNetwork" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <WrapPanel Grid.Row="1" Margin="0,0,0,10">
            <TextBlock Text="Target:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
            <TextBox x:Name="netTarget" Width="200" Height="30" VerticalContentAlignment="Center" Text="8.8.8.8" Margin="0,0,10,8"/>
            <TextBlock Text="Count:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
            <TextBox x:Name="netCount" Width="52" Height="30" VerticalContentAlignment="Center" Text="4" Margin="0,0,10,8"
                     ToolTip="Number of echo requests (ping -n), 1-10000. Ignored when Continuous is on."/>
            <CheckBox x:Name="netCont" Content="Continuous (-t)" VerticalAlignment="Center" Margin="0,0,14,8"
                      ToolTip="Ping until you press Stop (ping -t)."/>
            <Button x:Name="btnPing"  Style="{StaticResource Action}" Content="Ping"/>
            <Button x:Name="btnTrace" Style="{StaticResource Action}" Content="Traceroute"/>
            <Button x:Name="btnDns"   Style="{StaticResource Action}" Content="DNS Lookup"/>
            <Button x:Name="btnStop"  Style="{StaticResource Danger}" Content="Stop" IsEnabled="False"
                    ToolTip="Stop the running network task (e.g. a continuous ping)."/>
            <Button x:Name="btnAdapters" Style="{StaticResource Ghost}" Content="Adapters"/>
            <Button x:Name="btnFlush" Style="{StaticResource Ghost}" Content="Flush DNS"/>
            <Button x:Name="btnConnectivity" Style="{StaticResource Action}" Content="Connectivity"
                    ToolTip="Gateway to DNS to internal to internet to proxy - each rung PASS/FAIL."/>
            <Button x:Name="btnConnections" Style="{StaticResource Ghost}" Content="Connections"
                    ToolTip="Established TCP connections with the owning process."/>
            <Button x:Name="btnWifi" Style="{StaticResource Ghost}" Content="Wi-Fi"/>
            <Button x:Name="btnVpn"  Style="{StaticResource Ghost}" Content="VPN"/>
            <Button x:Name="btnReleaseRenew" Style="{StaticResource Danger}" Content="Release/Renew IP"
                    ToolTip="Drops and re-requests the DHCP lease (brief disconnect). No admin needed."/>
            <Button x:Name="btnReliability" Style="{StaticResource Ghost}" Content="Reliability Monitor"
                    ToolTip="Open Windows Reliability Monitor (perfmon /rel)."/>
            <Button x:Name="btnNetClear" Style="{StaticResource Ghost}" Content="Clear"/>
          </WrapPanel>
          <TextBox Grid.Row="2" x:Name="netOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="#0B0F19" Foreground="#D1FAE5" Padding="10"/>
        </Grid>

        <!-- Health -->
        <Grid x:Name="pgHealth" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <WrapPanel Grid.Row="1" Margin="0,0,0,10">
            <Button x:Name="btnBattery"   Style="{StaticResource Action}" Content="Battery and Capacity"/>
            <Button x:Name="btnHardware"  Style="{StaticResource Action}" Content="Hardware"/>
            <Button x:Name="btnGpu"       Style="{StaticResource Action}" Content="GPU"/>
            <Button x:Name="btnDiskHealth" Style="{StaticResource Action}" Content="Disk Health (SMART)"/>
            <Button x:Name="btnProblemDev" Style="{StaticResource Action}" Content="Problem Devices"/>
            <Button x:Name="btnCrashHist"  Style="{StaticResource Action}" Content="Crash History"/>
            <Button x:Name="btnRelRecords" Style="{StaticResource Ghost}"  Content="Reliability"
                    ToolTip="Reliability Monitor records (Win32_ReliabilityRecords)."/>
            <Button x:Name="btnTopProc"   Style="{StaticResource Ghost}"  Content="Top Processes"/>
            <Button x:Name="btnSoftware"  Style="{StaticResource Ghost}"  Content="Installed Software"/>
            <Button x:Name="btnDisplays" Style="{StaticResource Ghost}" Content="Displays"
                    ToolTip="Connected monitors (WmiMonitorID): make/model/serial/year."/>
            <Button x:Name="btnAudio"    Style="{StaticResource Ghost}" Content="Audio"/>
            <Button x:Name="btnCamera"   Style="{StaticResource Ghost}" Content="Camera"/>
            <Button x:Name="btnUsb"      Style="{StaticResource Ghost}" Content="USB &amp; Dock"
                    ToolTip="Present USB devices + best-effort dock detection."/>
            <TextBlock Text="Filter:" VerticalAlignment="Center" Margin="14,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
            <TextBox x:Name="healthFilter" Width="200" Height="30" VerticalContentAlignment="Center"
                     ToolTip="Filters the rows of the list views (software, processes, GPU, disk, devices, crashes)."/>
          </WrapPanel>
          <Grid Grid.Row="2">
            <TextBox x:Name="healthOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                     VerticalScrollBarVisibility="Auto" Background="#0B0F19" Foreground="#E0E7FF" Padding="10"/>
            <DataGrid x:Name="healthGrid" Visibility="Collapsed"/>
            <ScrollViewer x:Name="healthKvScroll" Visibility="Collapsed" VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="healthKv"/>
            </ScrollViewer>
          </Grid>
        </Grid>

        <!-- Device and Compliance -->
        <Grid x:Name="pgDevice" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <WrapPanel Grid.Row="1" Margin="0,0,0,10">
            <Button x:Name="btnEnroll"     Style="{StaticResource Action}" Content="Enrollment and Identity"/>
            <Button x:Name="btnBitlocker"  Style="{StaticResource Action}" Content="BitLocker"/>
            <Button x:Name="btnWinUpdate"  Style="{StaticResource Action}" Content="Windows Update"/>
            <Button x:Name="btnPendReboot" Style="{StaticResource Ghost}"  Content="Pending Reboot Check"/>
            <Button x:Name="btnGpResult" Style="{StaticResource Action}" Content="Group Policy"
                    ToolTip="Resultant policy summary (gpresult /r)."/>
            <Button x:Name="btnGpUpdate" Style="{StaticResource Ghost}"  Content="GP Update"
                    ToolTip="Re-apply Group Policy (gpupdate /force)."/>
            <Button x:Name="btnCerts"    Style="{StaticResource Ghost}"  Content="Certificates"
                    ToolTip="Certificates expiring within 60 days (machine + user stores)."/>
            <Button x:Name="btnUserCtx"  Style="{StaticResource Ghost}"  Content="User &amp; Groups"
                    ToolTip="Current user, group memberships and local profiles."/>
          </WrapPanel>
          <Grid Grid.Row="2">
            <TextBox x:Name="deviceOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                     VerticalScrollBarVisibility="Auto" Background="#0B0F19" Foreground="#E0E7FF" Padding="10"/>
            <DataGrid x:Name="deviceGrid" Visibility="Collapsed"/>
            <ScrollViewer x:Name="deviceKvScroll" Visibility="Collapsed" VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="deviceKv"/>
            </ScrollViewer>
          </Grid>
        </Grid>

        <!-- Services -->
        <Grid x:Name="pgServices" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel Grid.Row="1" Orientation="Horizontal" Margin="0,0,0,10">
            <TextBlock Text="Filter:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
            <TextBox x:Name="svcFilter" Width="200" Height="30" VerticalContentAlignment="Center"/>
            <Button x:Name="btnSvcRefresh" Style="{StaticResource Ghost}"  Content="Load" Margin="10,0,8,0"/>
            <Button x:Name="btnSvcStart"   Style="{StaticResource Action}" Content="Start"/>
            <Button x:Name="btnSvcStop"    Style="{StaticResource Action}" Content="Stop"/>
            <Button x:Name="btnSvcRestart" Style="{StaticResource Action}" Content="Restart"/>
          </StackPanel>
          <DataGrid Grid.Row="2" x:Name="svcGrid"/>
        </Grid>

        <!-- Printers -->
        <Grid x:Name="pgPrinters" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <TextBlock Grid.Row="1" x:Name="printerSpool" Margin="0,0,0,10" FontSize="13" Foreground="{DynamicResource TextPrimary}"/>
          <WrapPanel Grid.Row="2" Margin="0,0,0,10">
            <Button x:Name="btnPrintersLoad" Style="{StaticResource Action}" Content="Load Printers"/>
            <Button x:Name="btnPrintQueue"   Style="{StaticResource Action}" Content="Print Queue"/>
            <Button x:Name="btnTestPage"     Style="{StaticResource Ghost}"  Content="Print Test Page"/>
            <Button x:Name="btnRestartSpool" Style="{StaticResource Action}" Content="Restart Spooler"/>
            <Button x:Name="btnClearJobs"    Style="{StaticResource Danger}" Content="Clear Stuck Jobs"/>
          </WrapPanel>
          <DataGrid Grid.Row="3" x:Name="printerGrid"/>
        </Grid>

        <!-- Logs -->
        <Grid x:Name="pgLogs" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel Grid.Row="1" Orientation="Horizontal" Margin="0,0,0,10">
            <ComboBox x:Name="logType" Width="220" Height="30" SelectedIndex="0" VerticalContentAlignment="Center">
              <ComboBoxItem Content="System errors (last 50)"/>
              <ComboBoxItem Content="Application errors (last 50)"/>
              <ComboBoxItem Content="System warnings (last 30)"/>
              <ComboBoxItem Content="Failed logins (4625)"/>
              <ComboBoxItem Content="BSOD / critical (41,1001)"/>
              <ComboBoxItem Content="Application crashes (1000)"/>
              <ComboBoxItem Content="Hardware errors (WHEA)"/>
              <ComboBoxItem Content="Disk errors (7,11,51,...)"/>
            </ComboBox>
            <Button x:Name="btnLogLoad" Style="{StaticResource Action}" Content="Load" Margin="10,0,16,0"/>
            <TextBlock Text="Filter:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
            <TextBox x:Name="logFilter" Width="240" Height="30" VerticalContentAlignment="Center"/>
            <TextBlock x:Name="logCount" VerticalAlignment="Center" Margin="12,0,0,0" Foreground="{DynamicResource TextMuted}" FontSize="12"/>
          </StackPanel>
          <DataGrid Grid.Row="2" x:Name="logGrid"/>
        </Grid>

        <!-- Repair -->
        <Grid x:Name="pgRepair" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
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

        <!-- Optimize -->
        <Grid x:Name="pgOptimize" Visibility="Collapsed">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="160"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <WrapPanel Grid.Row="1" Margin="0,0,0,10">
            <Button x:Name="btnTriage"   Style="{StaticResource Action}" Content="Run Slowness Triage"/>
            <Button x:Name="btnQuickOpt" Style="{StaticResource Danger}" Content="Quick Optimize (clean caches)"/>
          </WrapPanel>
          <TextBox Grid.Row="2" x:Name="optimizeOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="#0B0F19" Foreground="#D1FAE5" Padding="10" Margin="0,0,0,14"/>
          <DockPanel Grid.Row="3" Margin="0,0,0,8" LastChildFill="False">
            <TextBlock Text="Startup Manager" DockPanel.Dock="Left" VerticalAlignment="Center"
                       Foreground="{DynamicResource TextPrimary}" FontWeight="SemiBold" FontSize="15"/>
            <TextBox x:Name="startupFilter" DockPanel.Dock="Left" Width="180" Height="28" Margin="14,0,0,0"
                     VerticalContentAlignment="Center" ToolTip="Filter startup entries by name, location or command."/>
            <Button x:Name="btnStartupEnable"  Style="{StaticResource Ghost}"  Content="Enable Selected"  DockPanel.Dock="Right"/>
            <Button x:Name="btnStartupDisable" Style="{StaticResource Action}" Content="Disable Selected" DockPanel.Dock="Right"/>
            <Button x:Name="btnStartupLoad"    Style="{StaticResource Ghost}"  Content="Load"             DockPanel.Dock="Right"/>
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

        <!-- Report -->
        <Grid x:Name="pgReport" Visibility="Collapsed">
          <StackPanel>
            <StackPanel Orientation="Horizontal" Margin="0,0,0,8">
              <TextBlock Text="Ticket #:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
              <TextBox x:Name="txtTicket" Width="180" Height="30" VerticalContentAlignment="Center"/>
            </StackPanel>
            <TextBlock Text="Notes (included in report and clipboard summary):" Foreground="{DynamicResource TextPrimary}" Margin="0,0,0,4"/>
            <TextBox x:Name="txtNotes" Height="64" TextWrapping="Wrap" AcceptsReturn="True"
                     VerticalScrollBarVisibility="Auto" Margin="0,0,0,10"/>
            <WrapPanel Margin="0,0,0,10">
              <Button x:Name="btnCollect"     Style="{StaticResource Action}" Content="Collect Full Diagnostics"/>
              <Button x:Name="btnGenReport"   Style="{StaticResource Action}" Content="Generate HTML Report"/>
              <Button x:Name="btnBundle"      Style="{StaticResource Action}" Content="Export Handover Bundle (ZIP)"
                      ToolTip="One ZIP on the Desktop: report + dsregcmd + gpresult + ipconfig + connections + recent errors + action log, for the ticket."/>
              <Button x:Name="btnCopySummary" Style="{StaticResource Action}" Content="Copy Summary to Clipboard"/>
              <Button x:Name="btnBaseline"    Style="{StaticResource Ghost}"  Content="Capture Baseline"/>
              <Button x:Name="btnCompare"     Style="{StaticResource Ghost}"  Content="Compare Now"/>
              <Button x:Name="btnOpenLog"     Style="{StaticResource Ghost}"  Content="Open Action Log"/>
              <Button x:Name="btnQuickAssist" Style="{StaticResource Ghost}"  Content="Quick Assist"/>
              <Button x:Name="btnMsra"        Style="{StaticResource Ghost}"  Content="Remote Assistance"/>
            </WrapPanel>
            <TextBox x:Name="reportOut" Height="280" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                     VerticalScrollBarVisibility="Auto" Background="#0B0F19" Foreground="#E0E7FF" Padding="10"/>
          </StackPanel>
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

