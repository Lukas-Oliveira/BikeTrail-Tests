[System.Threading.Thread]::CurrentThread.CurrentCulture   = [System.Globalization.CultureInfo]::GetCultureInfo("en-US");
[System.Threading.Thread]::CurrentThread.CurrentUICulture = [System.Globalization.CultureInfo]::GetCultureInfo("en-US");

$Global:MetricsJob      = $null;
$Global:MetricsFilePath = "../Metrics/"

function Start-MetricsCollection
{
  param(
    [Parameter(Mandatory=$true)]
    [string]$PackageName,

    [Parameter(Mandatory=$false)]
    [string]$OutputFile = "metrics",

    [Parameter(Mandatory=$false)]
    [int]$FileCounter = 1,

    [Parameter(Mandatory=$false)]
    [int]$Interval = 1
  )

  $Global:MetricsFilePath = "..\Metrics\" + $OutputFile +"_"+ $FileCounter.ToString("D2") +".csv";

  $scriptBlock = {
    param($PackageName, $OutputFile, $Interval)

    function Get-Metrics
    {
      param($PackageName)

      $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

      try
      {
        # Obter PID do aplicativo
        $pidOutput  = adb shell "pidof $PackageName";
        $packagePid = $pidOutput.Trim();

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
        $cpuOutput = adb shell "top -n 1 -b -p $packagePid" | Select-String $packagePid
        $cpuUsage  = "0"
        if ($cpuOutput)
        {
          $cpuLine  = $cpuOutput -split '\s+'
          $cpuUsage = $cpuLine[-4]
        }

        # Coletar métricas de Memória
        $memoryOutput = adb shell "dumpsys meminfo $PackageName | grep -E 'TOTAL.*:'"
        $memoryKB     = "0"
        # if ($memoryOutput -match '(\d+)\s*$')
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
      $metrics = Get-Metrics -PackageName $PackageName

      $line = "{0},{1},{2},{3},{4},{5}" -f $metrics.Timestamp, $metrics.PID, $metrics.CPU, $metrics.MemoryKB, ($metrics.MemoryMB.ToString() -replace ',', '.'), $metrics.Status
      $line | Out-File -FilePath $OutputFile -Append -Encoding UTF8

      Start-Sleep -Seconds $Interval
    }
  }

  if ($Global:MetricsJob -ne $null)
  {
    Stop-Job -Job $Global:MetricsJob -ErrorAction SilentlyContinue
    Remove-Job -Job $Global:MetricsJob -ErrorAction SilentlyContinue
  }

  # Iniciar job em background
  $Global:MetricsJob = Start-Job -ScriptBlock $scriptBlock -ArgumentList $PackageName, $Global:MetricsFilePath, $Interval -Name "MetricCollection"

  Write-Host "Coleta de métricas iniciada para: $PackageName" -ForegroundColor Green;
  Write-Host "Arquivo: $Global:MetricsFilePath" -ForegroundColor Yellow;
  Write-Host "Intervalo: $Interval segundo(s)" -ForegroundColor Yellow
  Write-Host "Use 'Stop-MetricCollection' para finalizar" -ForegroundColor Cyan
}

function Stop-MetricsCollection
{
  if ($Global:MetricsJob -eq $null)
  {
    Write-Host "Nenhuma coleta de métricas em andamento." -ForegroundColor Red
    return
  }

  try
  {
    Stop-Job -Job $Global:MetricsJob
    Remove-Job -Job $Global:MetricsJob
    $Global:MetricsJob = $null

    Write-Host "Coleta de métricas finalizada!" -ForegroundColor Green

    if (Test-Path $Global:MetricsFilePath)
    {
      $lines = (Get-Content $Global:MetricsFilePath).Length - 1
      
      Write-Host "Métricas salvas em: $Global:MetricsFilePath" -ForegroundColor Yellow
      Write-Host "Total de registros: $line" -ForegroundColor Yellow

      Write-Host "`nÚltimas 5 leituras: " -ForegroundColor Cyan
      Get-Content $Global:MetricsFilePath | Select-Object -Last 5 | ForEach-Object {
        Write-Host " $_" -ForegroundColor White
      }
    }
  }
  catch
  {
    Write-Host "Erro ao para coleta: $($_.Exception.Message)" -ForegroundColor Red
  }
}

function Measure-MetricsCollectionFile
{
  param(
    [Parameter(Mandatory=$false)]
    [string]$File = $Global:MetricsFilePath
  )

  if (-not (Test-Path $File))
  {
    Write-Host "Arquivo não encontrado: $File" -ForegroundColor Red
    return
  }

  $reportFilename = "..\Metrics\" + [System.IO.Path]::GetFileNameWithoutExtension($File) + "_report.txt";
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

function Run-SamsungA13Test
{
  param(
    [Parameter(Mandatory=$true)]
    [int]$Iterations = 1
  )

  for ($counter = 1; $counter -le $Iterations; $counter++)
  {
    # Abre o Aplicativo Android
    adb shell monkey -p com.biketrail -c android.intent.category.LAUNCHER 1
    Start-Sleep -Seconds 60

    # Inicia a coleta de métricas
    Start-MetricsCollection -PackageName "com.biketrail" -OutputFile "android" -FileCounter $counter -Interval 1
    Start-Sleep -Seconds 15

    # Efetuar Login
    adb shell input tap 150 1600;
    Start-Sleep -Seconds 15;
    
    # Abrir a tela de pesquisa de rota
    adb shell input tap 520 2150;
    Start-Sleep -Seconds 15;
    
    # Seleciona a caixa de texto de pesquisa de rota
    adb shell input tap 480 320;
    Start-Sleep -Seconds 15;
    
    # Entra o texto de destino.
    $destination = "Caetes I";
    foreach ($character in $destination.ToCharArray())
    {
      if ($character -eq " ")
      {
        adb shell input keyevent KEYCODE_SPACE;
      }
      else
      {
        adb shell input text "$character"
      }
    
      Start-Sleep -Milliseconds 200;
    }
    Start-Sleep -Seconds 15;
    
    # Seleciona o primeiro destino da caixa de sugestões.
    adb shell input tap 440 440;
    Start-Sleep -Seconds 15;
    
    # Abrir novamente a tela de pesquisa de rota.
    adb shell input tap 520 2150;
    Start-Sleep -Seconds 15;
    
    # Abrir a tela de conta do usuário.
    adb shell input tap 900 2150
    Start-Sleep -Seconds 15;
    
    # Efetuar logout.
    adb shell input tap 80 650;
    Start-Sleep -Seconds 15;

    # Parar coleta de métricas
    Stop-MetricsCollection
    Start-Sleep -Seconds 15

    # Analisar métria
    Measure-MetricsCollectionFile
    Start-Sleep -Seconds 15

    # Fecha o Aplicativo
    adb shell am force-stop com.biketrail
    Start-Sleep -Seconds 5

    # Tempo de Espera para a próxima iteração
    Start-Sleep -Seconds 30
  }
}

function Run-MotorolaEdge60NeoTest
{
  param(
    [Parameter(Mandatory=$true)]
    [int]$Iterations = 1
  )

    for ($counter = 1; $counter -le $Iterations; $counter++)
  {
    # Abre o Aplicativo Android
    adb shell monkey -p com.biketrail -c android.intent.category.LAUNCHER 1
    Start-Sleep -Seconds 60

    # Inicia a coleta de métricas
    Start-MetricsCollection -PackageName "com.biketrail" -OutputFile "android" -FileCounter $counter -Interval 1
    Start-Sleep -Seconds 15

    # Efetuar Login
    adb shell input tap 150 1600;
    Start-Sleep -Seconds 15;
    
    # Abrir a tela de pesquisa de rota
    adb shell input tap 600 2400;
    Start-Sleep -Seconds 15;
    
    # Seleciona a caixa de texto de pesquisa de rota
    adb shell input tap 630 350;
    Start-Sleep -Seconds 15;
    
    # Entra o texto de destino.
    $destination = "Caetes I";
    foreach ($character in $destination.ToCharArray())
    {
      if ($character -eq " ")
      {
        adb shell input keyevent KEYCODE_SPACE;
      }
      else
      {
        adb shell input text "$character"
      }
    
      Start-Sleep -Milliseconds 200;
    }
    Start-Sleep -Seconds 15;
    
    # Seleciona o primeiro destino da caixa de sugestões.
    adb shell input tap 580 500;
    Start-Sleep -Seconds 15;
    
    # Abrir novamente a tela de pesquisa de rota.
    adb shell input tap 600 2400;
    Start-Sleep -Seconds 15;
    
    # Abrir a tela de conta do usuário.
    adb shell input tap 1020 2400
    Start-Sleep -Seconds 15;
    
    # Efetuar logout.
    adb shell input tap 120 750;
    Start-Sleep -Seconds 15;

    # Parar coleta de métricas
    Stop-MetricsCollection
    Start-Sleep -Seconds 15

    # Analisar métria
    Measure-MetricsCollectionFile
    Start-Sleep -Seconds 15

    # Fecha o Aplicativo
    adb shell am force-stop com.biketrail
    Start-Sleep -Seconds 5

    # Tempo de Espera para a próxima iteração
    Start-Sleep -Seconds 30
  }
}

Run-MotorolaEdge60NeoTest -Iterations 5
