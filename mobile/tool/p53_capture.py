"""Capture one already installed P5.3 synthetic profile run. Requires adb."""
import subprocess


def adb(*args, timeout=20):
    return subprocess.check_output(
        ["adb", *args], timeout=timeout, encoding="utf-8", errors="replace"
    )


def show(text, *terms):
    for line in text.splitlines():
        if any(term in line for term in terms):
            print(line.strip(), flush=True)


def conditions():
    show(adb("shell", "dumpsys", "battery"), "level:", "temperature:", "AC powered:")
    show(adb("shell", "dumpsys", "thermalservice"), "Thermal Status:")


package = "com.example.mobile"
launch = ("shell", "am", "start", "-W", "-n", package + "/.MainActivity")
conditions()
print(adb(*launch), flush=True)
pid = adb("shell", "pidof", package).strip().split()[0]
logs = ("logcat", "-b", "main", "--pid=" + pid, "-v", "brief", "flutter:I", "*:S")
try:
    adb(*logs, "-m", "1", "-e", "P53 (DONE|FAILED)", timeout=110)
finally:
    show(adb(*logs, "-d"), "P53 ", "Unhandled Exception", "p53_profile.dart")
show(adb("shell", "dumpsys", "meminfo", package), "TOTAL PSS:", "TOTAL RSS:", "Native Heap:", "Graphics:")
conditions()
adb("shell", "input", "keyevent", "KEYCODE_HOME")
adb("shell", "am", "wait-for-broadcast-idle")
print(adb(*launch), flush=True)
