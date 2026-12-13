"""Install and exercise the just-built field APK on a clean emulator."""
from pathlib import Path
import re
import subprocess
import time
import xml.etree.ElementTree as ET

PKG = "ru.zamer.zamer_app.preview.p182"
ACTIVITY = PKG + "/ru.zamer.zamer_app.MainActivity"
OUT = Path("android-proof")
OUT.mkdir(exist_ok=True)


def adb(*args, timeout=30):
    return subprocess.check_output(
        ["adb", "-s", "emulator-5554", *args], timeout=timeout
    )


def capture(name):
    (OUT / (name + ".png")).write_bytes(adb("exec-out", "screencap", "-p"))


def dump():
    adb("shell", "uiautomator", "dump", "/sdcard/field.xml", timeout=15)
    xml = adb("exec-out", "cat", "/sdcard/field.xml")
    nodes = []
    for node in ET.fromstring(xml).iter("node"):
        if node.get("package") != PKG:
            continue
        for key in ("text", "content-desc"):
            label = node.get(key, "").strip()
            if label:
                nodes.append((label, node.get("bounds")))
    return nodes, xml


def screen(name, *markers):
    time.sleep(2)
    for _ in range(6):
        try:
            nodes, xml = dump()
        except (ET.ParseError, subprocess.SubprocessError) as err:
            print("Waiting for UI:", err)
            continue
        if any(m in label for m in markers for label, _ in nodes):
            capture(name)
            (OUT / (name + ".xml")).write_bytes(xml)
            print(name, "verified", [n[0][:44] for n in nodes[:14]], flush=True)
            return nodes
        time.sleep(1)
    capture(name + "-unconfirmed")
    raise AssertionError("Could not verify " + name)


def tap(nodes, caption):
    candidates = [(text, box) for text, box in nodes if caption in text.splitlines()]
    if not candidates:
        candidates = [(text, box) for text, box in nodes if caption in text]
    for _, box in sorted(candidates, key=lambda n: len(n[0])):
        x1, y1, x2, y2 = map(int, re.findall(r"-?\d+", box))
        if x1 < x2 and y1 < y2:
            adb("shell", "input", "tap", str((x1+x2)//2), str((y1+y2)//2))
            return
    raise AssertionError("No control: " + caption)


def home():
    print(adb("shell", "am", "start", "-W", "-n", ACTIVITY, timeout=60).decode())
    return screen("home", "Продолжить работу", "Новый проект", "Недавние проекты")


adb("shell", "input", "keyevent", "82")
adb("shell", "wm", "size", "1080x2340")
adb("shell", "wm", "density", "440")
print(adb("install", "--no-streaming", "--abi", "x86_64", "apk/app-release.apk",
          timeout=170).decode())
adb("logcat", "-c")
tap(home(), "Продолжить")
plan = screen("plan", "Стены", "Проёмы", "Перегородки")
tap(plan, "Пол")
floor = screen("floor", "Подложка", "Плинтус")
tap(floor, "Плинтус")
screen("plinth", "Периметр", "Дверные проёмы")
adb("shell", "input", "keyevent", "4")
time.sleep(1)
adb("shell", "am", "force-stop", PKG)
tap(home(), "Продолжить")
restored = screen("resumed", "Подложка", "Плинтус")
tap(restored, "Объекты")
objects = screen("objects", "Коллизии", "Каталог")
tap(objects, "Электрика")
screen("electric", "Щит", "Нагрузки", "Точки и трассы")
print("Field APK start, room quantity, restart, objects and electrical verified.")
