[System.Threading.Thread]::CurrentThread.CurrentCulture   = [System.Globalization.CultureInfo]::GetCultureInfo("en-US");
[System.Threading.Thread]::CurrentThread.CurrentUICulture = [System.Globalization.CultureInfo]::GetCultureInfo("en-US");

$Global:MetricsJobs = $null;
$Global:MainMetricsFilePath = "../Metrics/"
$Global:ProcessId = $null;

function Get-PWAProcess
{
  $PWAPackageName = "org.chromium.webapk.a391ce85e3408646c_v2"
  $process = $null

  try
  {
    Write-Host "Buscando processo do PWA" -ForegroundColor Yellow
    $psCommand = "adb -s 192.168.11.3:40241 shell ps -o PID,USER,NAME | Select-String -Pattern $PWAPackageName"
    $processOutput = Invoke-Expression -Command $psCommand

    Write-Host "PWAProcessOutput:"
    Write-Host $processOutput
    Write-Host ""

    foreach ($line in $processOutput)
    {
      if ($line -match $PWAPackageName)
      {
        $outputLine = $line.Line.ToString().Trim()

        $processData = $outputLine -split "\s+", 3
        $process = [PSCustomObject]@{
          PID  = $processData[0]
          USER = $processData[1]
          NAME = $processData[2]
        }
      }
    }
  }
  catch
  {
    Write-Error "Erro ao executar comando ADB: $($_.Exception.Message)"
  }

  return $process
}

function Get-ProcessesByPackageName
{
  param(
    [Parameter(Mandatory=$true)]
    [string]$PackageName
  )

  $processList = [System.Collections.Generic.List[object]]::new();

  try
  {
    Write-Host "Buscando processos para o pacote: $PackageName" -ForegroundColor Yellow
    $psCommand = "adb -s 192.168.11.3:40241 shell ps -o PID,USER,NAME | Select-String -Pattern $PackageName"
    $processOutput = Invoke-Expression -Command $psCommand

    Write-Host "ProcessOutput:"
    Write-Host $processOutput
    Write-Host ""

    foreach ($line in $processOutput)
    {
      if ($line -match $PackageName)
      {
        $outputLine = $line.Line.ToString().Trim()

        $processData = $outputLine -split "\s+", 3
        $processList.Add([PSCustomObject]@{
          PID  = $processData[0]
          USER = $processData[1]
          NAME = $processData[2]
        })
      }
    }
  }
  catch
  {
    Write-Error "Erro ao executar comando ADB: $($_.Exception.Message)"
  }

  return $processList
}

function Stop-AndRemoveAllJobs
{
  [CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact="High")]
  param(
    [Parameter(Mandatory=$false)]
    [string]$Name = "*",

    [Parameter(Mandatory=$false)]
    [switch]$Force
  )

  Write-Host "Parando todos os jobs:" -ForegroundColor Green

  $jobs = Get-Job

  if ($jobs.Count -eq 0)
  {
    Write-Host "`t- Nenhum job encontrado." -ForegroundColor Yellow
    Write-Host ""
    
    return
  }

  Write-Host "`t- Encontrados $($jobs.Count) job(s) para processar..." -ForegroundColor Yellow

  $stoppedCount = 0
  $removedCount = 0
  $errors = [Sytem.Collections.Generic.List[string]]::new()

  foreach($job in $jobs)
  {
    $jobName  = $job.Name
    $jobId    = $job.Id
    $jobState = $job.State

    Write-Host "`t`t- Processando job: '$jobName' (Id: $jobId, Estado: $jobState)" -ForegroundColor Yellow

    if ($job.State -eq "Running" -or $job.State -eq "NotStarted")
    {
      Write-Host "`t`t`t- Parando job..." -ForegroundColor White
      Stop-Job -Job $job -Force:$Force
      $stoppedCount++

      Start-Sleep -Milliseconds 500
    }
      
    Write-Host "`t`t`t- Removendo job..." -ForegroundColor White
    Remove-Job -Job $job -Force:$Force
    $removedCount++

    Write-Host "`t`t`t- Job removido com sucesso" -ForegroundColor Green
    Write-Host ""
  }

  Write-Host "Resumo da operação: " -ForegroundColor Cyan
  Write-Host "`t- Jobs Parados  : $stoppedCount" -ForegroundColor White
  Write-Host "`t- Jobs Removidos: $removedCount" -ForegroundColor White
  Write-Host ""
}

function Start-MetricsCollection
{
  param(
    [Parameter(Mandatory=$false)]
    [string]$PackageName,

    [Parameter(Mandatory=$false)]
    [string]$OutputFile = "metrics",

    [Parameter(Mandatory=$false)]
    [int]$FileCounter = 1,

    [Parameter(Mandatory=$false)]
    [int]$Interval = 1
  )

  Write-Host "Iniciando coleta de métricas:" -ForegroundColor Green

  # Define script para coleta de métricas.
  $scriptBlock = {
    param($ProcessId, $OutputFile, $Interval)

    function Get-Metrics
    {
      param($ProcessId)

      $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

      try
      {
        # Obter PID do aplicativo
        # $pidOutput  = adb shell "pidof $PackageName";
        # $packagePid = $pidOutput.Trim();
        $packagePid = $ProcessId

        if (-not $packagePid)
        {
          return @{
            Timestamp = $timestamp
            PID = "N/A"
            CPU = "0"
            MemoryKB = "0"
            MemoryMB = "0"
            Status = "App não encontrado"
          }
        }

        # Coletar métricas de CPU
        $cpuOutput = adb -s 192.168.11.3:40241 shell "top -n 1 -b -p $packagePid" | Select-String $packagePid
        $cpuUsage  = "0"
        if ($cpuOutput)
        {
          $cpuLine  = $cpuOutput -split '\s+'
          $cpuUsage = $cpuLine[-4]
        }        

        # Coletar métricas de Memória
        $memoryOutput = adb -s 192.168.11.3:40241 shell "dumpsys meminfo $packagePid | grep -E 'TOTAL.*:'"
        $memoryKB     = "0"
        if ($memoryOutput -match 'TOTAL PSS:\s+(\d+)')
        {
          $memoryKB = $matches[1]
        }
        $memoryMB = [math]::Round([double]$memoryKB / 1024, 2)

        return @{
          Timestamp = $timestamp
          PID = $packagePid
          CPU = $cpuUsage
          MemoryKB = $memoryKB
          MemoryMB = $memoryMB
          Status = "OK"
        }
      }
      catch
      {
        return @{
          Timestamp = $timestamp
          PID = "N/A"
          CPU = "0"
          MemoryKB = "0"
          MemoryMB = "0"
          Status = "Erro: $($_.Exception.Message)"
        }
      }
    }

    "Timestamp,PID,CPU(%),Memory(KB),Memory(MB),Status" | Out-File -FilePath $OutputFile -Encoding UTF8

    while ($true)
    {
      $metrics = Get-Metrics -ProcessId $ProcessId

      $line = "{0},{1},{2},{3},{4},{5}" -f $metrics.Timestamp, $metrics.PID, $metrics.CPU, $metrics.MemoryKB, ($metrics.MemoryMB.ToString() -replace ',', '.'), $metrics.Status
      $line | Out-File -FilePath $OutputFile -Append -Encoding UTF8

      Start-Sleep -Seconds $Interval
    }
  }

  $MainScriptBlock = {
    param($ListOfProcesses, $OutputFile, $Interval)

    function Get-Metrics
    {
      param($ProcessId)

      # $Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

      try
      {
        if (-not $ProcessId)
        {
          return @{
            CPU = 0
            MemoryKB = 0
            MemoryMB = 0
          }
        }

        # Coletar métricas de CPU
        $CpuOutput = adb -s 192.168.11.3:40241 shell "top -n 1 -b -p $ProcessId" | Select-String $ProcessId
        $CpuUsage  = "0"
        if ($CpuOutput)
        {
          $CpuLine  = $CpuOutput -split "\s+"
          $CpuUsage = [double]$CpuLine[-4]
        }

        # Coletar métricas de Memória
        $MemoryOutput = adb -s 192.168.11.3:40241 shell "dumpsys meminfo $ProcessId | grep -E 'TOTAL.*:'"
        $MemoryKB = "0"
        if ($MemoryOutput -match "TOTAL PSS:\s+(\d+)")
        {
          $MemoryKB = [double]$matches[1]
        }
        $MemoryMB = [math]::Round([double]$MemoryKB / 1024, 2)

        return @{
          CPU = $CpuUsage
          MemoryKB = $MemoryKB
          MemoryMB = $MemoryMB
        }
      }
      catch
      {
        return @{
          CPU = 0
          MemoryKB = 0
          MemoryMB = 0
        }
      }
    }

    "Timestamp,PackageName,CPU(%),Memory(KB),Memory(MB),Status" | Out-File -FilePath $OutputFile -Encoding UTF8
    $PackageName = "com.android.chrome"
    $Status      = "OK"

    while ($true)
    {
      $Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
      $MainMetrics = @{
        Timestamp = $Timestamp
        PackageName = $PackageName
        CPU = 0
        MemoryKB = 0
        MemoryMB = 0
        Status = $Status
      }

      foreach ($Process in $ListOfProcesses)
      {
        $Metrics = Get-Metrics -ProcessId $Process.PID

        $MainMetrics.CPU += $Metrics.CPU
        $MainMetrics.MemoryKB += $Metrics.MemoryKB
      }

      $MainMetrics.MemoryMB = [math]::Round([double]$MainMetrics.MemoryKB / 1024, 2)

      $MainLine = "{0},{1},{2},{3},{4},{5}" -f $MainMetrics.Timestamp, $MainMetrics.PackageName, ($MainMetrics.CPU.ToString("N2") -replace ",","."), ($MainMetrics.MemoryKB.ToString() -replace ",", "."), ($MainMetrics.MemoryMB.ToString() -replace ",", "."), $MainMetrics.Status
      $MainLine | Out-File -FilePath $OutputFile -Append -Encoding UTF8
      # Start-Sleep -Milliseconds 100
    }
    
  }

  # Obtem a lista de todos os processos por nome do pacote.
  $listOfProcesses = Get-ProcessesByPackageName -PackageName $PackageName
  $PWAProcess = Get-PWAProcess

  # $listOfProcesses.Add($PWAProcess)
  $listOfProcesses += $PWAProcess

  # Para e remove todos os scripts de coleta de métricas, caso ainda exista algum.
  Stop-AndRemoveAllJobs

  # Inicia o script de coleta de métricas para cada processo
  <#
  $Global:MetricsJobs = [System.Collections.ArrayList]@();
  foreach($process in $listOfProcesses)
  {
    $FilePath = "..\Metrics\"+ $FileCounter.ToString("D2") +"_"+ $OutputFile +"_"+ $process.USER +"_"+ $process.PID +".csv";
    $JobName = $process.USER +"_"+ $process.PID +"_"+ "Metric-Collection";
    $CreatedJob = Start-Job -ScriptBlock $scriptBlock -ArgumentList $process.PID, $FilePath, $Interval -Name $JobName
    $MetricsCollector = [PSCustomObject]@{
      Job = $CreatedJob
      MetricsFile = $FilePath
    }
    $Global:MetricsJobs.Add($MetricsCollector);
    Write-Host "`t- Iniciando o Job: $($CreatedJob.Name)" -ForegroundColor Yellow
    Write-Host "`t- Arquivo de coleta de métricas: $($FilePath)" -ForegroundColor Yellow
    Write-Host "`t- Intervalo de coleta: $Interval segundo(s)" -ForegroundColor Yellow
    Write-Host ""
  }
  #>

  $Global:MetricsJobs = [System.Collections.ArrayList]@();

  $MainFilePath = "..\Metrics\"+ $FileCounter.ToString("D2") +"_"+ $OutputFile +".csv"
  $MainJob      = "Main-Metric-Collection"
  $CreatedJob   = Start-Job -ScriptBlock $MainScriptBlock -ArgumentList $listOfProcesses, $MainFilePath, $Interval -Name $MainJob
  $MetricsCollector = [PSCustomObject]@{
    Job = $CreatedJob
    MetricsFile = $MainFilePath
  }
  $Global:MetricsJobs.Add($MetricsCollector)

  $Global:MainMetricsFilePath = $MainFilePath

  Write-Host "`t- Inician o Job Principal: $($CreatedJob.Name)" -ForegroundColor Yellow
  Write-Host "`t- Arquivo de coleta de métricas: $($MainFilePath)" -ForegroundColor Yellow
  Write-Host "`t- Intervalo de coleta: $Interval segundo(s)" -ForegroundColor Yellow
  Write-Host ""
}

function Stop-MetricsCollection
{
  Write-Host "Parando coleta de métricas:" -ForegroundColor Green

  if ($Global:MetricsJobs -eq $null)
  {
    Write-Host "Nenhuma coleta de métricas em andamento." -ForegroundColor Red
    return
  }

  try
  {
    foreach($metricsCollector in $Global:MetricsJobs)
    {
      Stop-Job   -Job $metricsCollector.Job
      Remove-Job -Job $metricsCollector.Job

      Write-Host "    - Coleta de métricas de "+ $metricsCollector.Job.Name +" finalizada!" -ForegroundColor Yellow

      if (Test-Path $metricsCollector.MetricsFile)
      {
        $lines = (Get-Content $metricsCollector.MetricsFile).Length - 1

        Write-Host "        - Métricas salvas em: $($metricsCollector.MetricsFile)" -ForegroundColor Yellow
        Write-Host "        - Total de registros: $line" -ForegroundColor Yellow
        Write-Host "        - Últimas 5 leituras: " -ForegroundColor Yellow
        Get-Content $metricsCollector.MetricsFile | Select-Object -Last 5 | ForEach-Object {
          Write-Host "            - $_" -ForegroundColor White
        }
        Write-Host ""
      }
    }

    $Global:MetricsFilePath = $null
  }
  catch
  {
    Write-Host "Erro ao parar coleta de métricas: $($_.Exception.Message)" -ForegroundColor Red
  }
}

function Measure-MetricsCollectionFile
{
  param(
    [Parameter(Mandatory=$false)]
    [string]$File = $Global:MainMetricsFilePath
  )

  if (-not (Test-Path $File))
  {
    Write-Host "Arquivo não encontrado: $File" -ForegroundColor Red
    return
  }

  # $reportFilename = "..\Metrics\" + [System.IO.Path]::GetFileNameWithoutExtension($File) + "_report.txt";
  $reportFilename = "..\Metrics\"+ [System.IO.Path]::GetFileNameWithoutExtension($File) +"_report.txt";
  $data = Import-Csv $File

  Write-Host "Análise das métricas" -ForegroundColor Green
  Write-Host "====================" -ForegroundColor Green

  # Estatísticas de CPU
  $cpuValues = $data | Where-Object { $_.'CPU(%)' -ne "0" -and $_."CPU(%)" -match '^\d+' } | ForEach-Object { [float]$_."CPU(%)" }
  if ($cpuValues.Count -gt 0)
  {
    $cpuAverage = [math]::Round(($cpuValues | Measure-Object -Average).Average, 2);
    $cpuMaximum = [math]::Round(($cpuValues | Measure-Object -Maximum).Maximum, 2);

    "CPU: Média=$cpuAverage% | Máxima=$cpuMaximum%" | Out-File -FilePath $reportFilename -Encoding UTF8
  }

  # Estatísticas de Memória
  $memoryValues = $data | Where-Object { $_."Memory(MB)" -ne "0" } | ForEach-Object { [float]$_."Memory(MB)" }
  if ($memoryValues.Count -gt 0)
  {
    $memoryAverage = [math]::Round(($memoryValues | Measure-Object -Average).Average, 2);
    $memoryMaximum = [math]::Round(($memoryValues | Measure-Object -Maximum).Maximum, 2);

    "Memória: Média=$memoryAverage MB | Máxima=$memoryMaximum MB" | Out-File -FilePath $reportFilename -Append -Encoding UTF8
  }

  "Total de amostras: $($data.Count)" | Out-File -FilePath $reportFilename -Append -Encoding UTF8
  "Período: $($data[0].Timestamp) até $($data[-1].Timestamp)" | Out-File -FilePath $reportFilename -Append -Encoding UTF8
}

for ($counter = 101; $counter -le 125; $counter++)
{
  # Inicia o aplicativo PWA
  # adb shell am start -a android.intent.action.VIEW -d https://unmilled-brant-astylar.ngrok-free.dev/login.html
  adb -s 192.168.11.3:40241 shell monkey -p org.chromium.webapk.a391ce85e3408646c_v2 1
  Start-Sleep -Seconds 60

  # Inicia a coleta de métricas
  Start-MetricsCollection -PackageName "com.android.chrome" -OutputFile "pwa" -FileCounter $counter -Interval 1
  Start-Sleep -Seconds 15

  # Efetuar Login
  adb -s 192.168.11.3:40241 shell input tap 150 1520;
  Start-Sleep -Seconds 15;
  
  # Abrir a tela de pesquisa de rota
  adb -s 192.168.11.3:40241 shell input tap 522 2170;
  Start-Sleep -Seconds 15;
  
  # Seleciona a caixa de texto de pesquisa de rota
  adb -s 192.168.11.3:40241 shell input tap 480 420;
  Start-Sleep -Seconds 15;
  
  # Entra o texto de destino.
  $destination = "Caetes I";
  foreach ($character in $destination.ToCharArray())
  {
    if ($character -eq " ")
    {
      adb -s 192.168.11.3:40241 shell input keyevent KEYCODE_SPACE;
    }
    else
    {
      adb -s 192.168.11.3:40241 shell input text "$character"
    }
  
    Start-Sleep -Milliseconds 200;
  }
  Start-Sleep -Seconds 15;
  
  # Seleciona o primeiro destino da caixa de sugestões.
  adb -s 192.168.11.3:40241 shell input tap 600 500;
  Start-Sleep -Seconds 15;
  
  # Abrir novamente a tela de pesquisa de rota.
  adb -s 192.168.11.3:40241 shell input tap 520 2170;
  Start-Sleep -Seconds 15;
  
  # Abrir a tela de conta do usuário.
  adb -s 192.168.11.3:40241 shell input tap 840 2160
  Start-Sleep -Seconds 15;
  
  # Efetuar logout.
  adb -s 192.168.11.3:40241 shell input tap 110 750;
  Start-Sleep -Seconds 15;

  # Parar coleta de métricas
  Stop-MetricsCollection
  Start-Sleep -Seconds 15

  # Analisar métrica
  Measure-MetricsCollectionFile
  Start-Sleep -Seconds 15

  # Encerra Processo do Aplicativo PWA
  adb -s 192.168.11.3:40241 shell input keyevent KEYCODE_APP_SWITCH
  Start-Sleep -Seconds 5
  adb -s 192.168.11.3:40241 shell input tap 530 1900
  Start-Sleep -Seconds 30

  # Encerra Processo através do PackageName
  adb -s 192.168.11.3:40241 shell am force-stop com.android.chrome
  adb -s 192.168.11.3:40241 shell am force-stop org.chromium.webapk.a391ce85e3408646c_v2
  Start-Sleep -Seconds 5

  # Tempo de Espera para a próxima iteração
  Start-Sleep -Seconds 30
}
