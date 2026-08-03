import subprocess
import time
import os
from datetime import datetime
import csv
import glob

class SamsungA13Commands:
  def close_all_apps(self):
    try:
      command = f"adb shell input keyevent KEYCODE_APP_SWITCH"
      result  = subprocess.run(command, shell=True, capture_output=True, text=True, timeout=30)
      time.sleep(5)
      
      command = f"adb shell input tap 530 1900"
      result  = subprocess.run(command, shell=True, capture_output=True, text=True, timeout=30)
      time.sleep(15)
    
    except subprocess.TimeoutExpired:
      print("Timeout: Comando ADB expirado.")
      return False
    
    except Exception as e:
      print(f"Erro: {e}")
      return False

class TimestampFileManager:
  def __init__(self):
    self.timestamp_file_location = "/sdcard/Download/pwa_fully_loaded_timestamp.txt"
    self.monitoring_interval = 1
    self.monitoring_timeout = 25
    self.local_directory_path = "./device_timestamp"
  
  def get_fully_loaded_timestamp(self):    
    fully_loaded_timestamp = 0
    
    local_timestamp_file = f"{self.local_directory_path}/pwa_fully_loaded_timestamp.txt"
    with open(local_timestamp_file, "r") as f:
      fully_loaded_timestamp = int(f.read().strip())
    
    os.remove(local_timestamp_file)
    return fully_loaded_timestamp
  
  def check_if_timestamp_file_exists(self):
    try:
      command = f"adb shell test -e '{self.timestamp_file_location}'"
      result  = subprocess.run(command, shell=True, capture_output=True, text=True, timeout=30)
      
      return result.returncode == 0
    
    except subprocess.TimeoutExpired:
      print("Timeout: Comando ADB expirado.")
      return False

    except Exception as e:
      print(f"Erro: {e}")
      return False        
  
  def transfer_timestamp_file(self):
    try:
      command = f"adb pull \"{self.timestamp_file_location}\" \"{self.local_directory_path}\""
      result  = subprocess.run(command, shell=True, capture_output=True, text=True, timeout=60)
      
      if result.returncode == 0:
        return True
      else:
        print(f"Erro no ADB Pull: {result.stderr}")
        return False
      
    except subprocess.TimeoutExpired:
      print(f"Timeout na transferência do arquivo.")
      return False
    
    except Exception as e:
      print(f"Erro no ADB Pull: {e}")
      return False
  
  def remove_timestamp_file(self):
    try:
      command = f"adb shell rm '{self.timestamp_file_location}'"
      result  = subprocess.run(command, shell=True, capture_output=True, text=True, timeout=30)
      
      return result.returncode == 0
  
    except subprocess.TimeoutExpired:
      print(f"Timeout: Comando ADB expirado")
      return False
    
    except Exception as e:
      print(f"Erro: {e}")
      return False
  
  def monitoring_timestamp_file(self):
    print(f"Iniciando monitoramento do arquivo de timestamp: {self.timestamp_file_location}")
    print(f"Intervalo: {self.monitoring_interval}s | Timeout: {self.monitoring_timeout}s ")
    print(f"Pressione Ctrl+C para parar...")
    
    start = time.time()
    transferred = False
    
    try:
      while True:
        if self.monitoring_timeout and (time.time() - start) > self.monitoring_timeout:
          print(f"Timeout atingido ({self.monitoring_timeout}s). Parando monitoramento.")
          return False
        
        if self.check_if_timestamp_file_exists():
          print(f"Arquivo detectado: {self.timestamp_file_location}")
          os.makedirs(self.local_directory_path, exist_ok=True)
          
          if self.transfer_timestamp_file():
            transferred = True
            print(f"Transferencia concluida: {self.local_directory_path}")
            self.remove_timestamp_file()
            
            return True
          else:
            print(f"Falha na transferência. Continuando  monitoramento...")

        time.sleep(self.monitoring_interval)
    
    except KeyboardInterrupt:
      print(f"Monitoramento interrompido pelo usuário")
      return transferred
    
    except Exception as e:
      print(f"Erro durante monitoramento: {e}")
      return False

class PWAManager:
  def __init__(self):
    self.app_package = "com.android.chrome"
    self.url = "https://unmilled-brant-astylar.ngrok-free.dev/login.html"
    
    self.app_pid = None
    self.startup_timestamp = 0
  
  def get_pwa_pid(self):
    command    = f"adb shell pidof {self.app_package}"
    pid_output = subprocess.run(command, shell=True, capture_output=True, text=True, timeout=30).stdout.strip()
    
    if pid_output:
      pids = pid_output.strip().split()
      if pids:
        return pids[0]
    
    return None
  
  def init_pwa(self):
    command = f"adb shell monkey -p org.chromium.webapk.a391ce85e3408646c_v2 1"
    subprocess.run(command, shell=True, capture_output=True, text=True, timeout=30)
    # self.startup_timestamp = int(datetime.now().timestamp() * 1000)
    self.startup_timestamp = int(time.time() * 1000)
    self.app_pid = self.get_pwa_pid()
  
  def kill_pwa(self):
    command = f"adb shell am force-stop {self.app_package}"
    subprocess.run(command, shell=True, capture_output=True, text=True, timeout=30)
    self.restart_state()
  
  def restart_state(self):
    self.app_pid = None
    self.startup_timestamp = 0
  
  def get_startup_timestamp(self):
    return self.startup_timestamp
  
class Benchmark:
  def __init__(self):
    self.timestamp_file_manager = TimestampFileManager()
    self.pwa_manager = PWAManager()
    self.samsungCommands = SamsungA13Commands()
    
    self.result_filename = "startup_time.csv"
    self.startup_time = 0
  
  def start_test(self, iterations = 1):
    self.remove_previous_benchmark_files()
    
    for i in range(iterations):
      print(f"\tIteracao {i+1}:", end="\n\n")
      
      self.pwa_manager.init_pwa()
      self.timestamp_file_manager.monitoring_timestamp_file()
      self.calc_startup_time()
      self.append_startup_time_to_csv()
      self.samsungCommands.close_all_apps()
      self.pwa_manager.kill_pwa()
      self.pwa_manager.restart_state()
      # time.sleep(120)
      time.sleep(30)
      
      print(end="\n\n")

    self.calc_metrics()

  def append_startup_time_to_csv(self):
    result_directory = "./results"
    os.makedirs(result_directory, exist_ok=True)
      
    result_file_path = f"{result_directory}/{self.result_filename}"
    file_exists = os.path.isfile(result_file_path)
    
    with open(result_file_path, "a", newline="", encoding="utf-8") as csvfile:
      writer = csv.writer(csvfile)
      
      if not file_exists:
        writer.writerow(["startup_time"])
      
      writer.writerow([self.startup_time])
  
  def calc_startup_time(self):
    startup_timestamp = self.pwa_manager.get_startup_timestamp()
    loaded_timestamp  = self.timestamp_file_manager.get_fully_loaded_timestamp()

    self.startup_time = loaded_timestamp - startup_timestamp
    time.sleep(10)

  def calc_metrics(self):
    values = []
    
    result_directory = "./results"
    result_file_path = f"{result_directory}/{self.result_filename}"
    
    with open(result_file_path, newline="", encoding="utf-8") as csvfile:
      reader = csv.reader(csvfile)
      next(reader, None)
      
      for line in reader:
        if line:
          values.append(int(line[0]))
    
    mean = sum(values) / len(values)
    maximum = max(values)
    minimum = min(values)
    
    report_file_path = f"{result_directory}/values_report.txt"
    
    with open(report_file_path, "a", newline="", encoding="utf-8") as report_file:
      report_file.write(f"Média: {mean}\n")
      report_file.write(f"Maior Valor: {maximum}\n")
      report_file.write(f"Menor Valor: {minimum}\n")

  def remove_previous_benchmark_files(self):
    result_directory = "./results"
    
    for file in glob.glob(os.path.join(result_directory, "*")):
      if os.path.isfile(file):
        os.remove(file)

if __name__ == "__main__":
  benchmark = Benchmark()
  benchmark.start_test(125)
  # benchmark.calc_metrics()
